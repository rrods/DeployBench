<#
.SYNOPSIS
    Installa DeployBench in Programmi, con DeployBench.exe, collegamenti (menu Start e desktop)
    e la voce in "App installate" per disinstallarlo.
.PARAMETER Destination
    Cartella di installazione (predefinita: C:\Program Files\DeployBench).
.PARAMETER NoDesktopShortcut
    Non creare il collegamento sul desktop pubblico.
.PARAMETER Quiet
    Nessun messaggio finale (per installazioni automatiche).
.NOTES
    I progetti (workspace) e le impostazioni dell'utente (%APPDATA%\DeployBench) non vengono toccati.
#>
param([string]$Destination = (Join-Path $env:ProgramFiles 'DeployBench'), [switch]$NoDesktopShortcut, [switch]$Quiet)
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $a = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Destination `"$Destination`"" + $(if ($NoDesktopShortcut) { ' -NoDesktopShortcut' } else { '' }) + $(if ($Quiet) { ' -Quiet' } else { '' })
    Start-Process powershell.exe -Verb RunAs -ArgumentList $a
    return
}

$ver = ([regex]::Match((Get-Content (Join-Path $src 'src\Studio.Core.ps1') -Raw), "StudioVersion\s*=\s*'([\d\.]+)'")).Groups[1].Value
Write-Host "DeployBench $ver -> $Destination" -ForegroundColor Cyan

# File scaricati da internet (zip): rimuove il blocco "Mark of the Web"
Get-ChildItem $src -Recurse -File | Unblock-File -ErrorAction SilentlyContinue

# 1. File del programma (rispecchiati: i file di versioni precedenti vengono rimossi)
New-Item -ItemType Directory -Force $Destination | Out-Null
foreach ($d in 'src', 'payload', 'lang', 'docs', 'tools', 'assets') {
    if (Test-Path (Join-Path $src $d)) { robocopy (Join-Path $src $d) (Join-Path $Destination $d) /MIR /NJH /NJS /NFL /NDL /NP /R:1 /W:1 | Out-Null; if ($LASTEXITCODE -ge 8) { throw "Copia di $d non riuscita (robocopy $LASTEXITCODE)." } }
}
foreach ($f in 'DeployBench.ps1', 'Install-Studio.ps1', 'Uninstall-Studio.ps1', 'README.md', 'LICENSE') {
    if (Test-Path (Join-Path $src $f)) { Copy-Item (Join-Path $src $f) $Destination -Force }
}

# 2. Eseguibile: quello del pacchetto se c'e', altrimenti compilato ora
$exe = Join-Path $Destination 'DeployBench.exe'
$srcExe = Join-Path $src 'DeployBench.exe'
if ((Test-Path $srcExe) -and ((Get-Item $srcExe).VersionInfo.FileVersion -like "$ver*")) { Copy-Item $srcExe $exe -Force }
else { & (Join-Path $Destination 'tools\Build-Exe.ps1') -OutFile $exe | Out-Null }

# 3. Collegamenti per tutti gli utenti
$sh = New-Object -ComObject WScript.Shell
$links = @(Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\DeployBench.lnk')
if (-not $NoDesktopShortcut) { $links += Join-Path $env:PUBLIC 'Desktop\DeployBench.lnk' }
foreach ($l in $links) {
    $s = $sh.CreateShortcut($l); $s.TargetPath = $exe; $s.WorkingDirectory = $Destination; $s.IconLocation = "$exe,0"
    $s.Description = 'DeployBench'; $s.Save()
}
# vecchi collegamenti creati da Studio (menu Strumenti) che puntano allo script
$oldStart = Join-Path ([Environment]::GetFolderPath('Programs')) 'DeployBench'
if (Test-Path $oldStart) { Remove-Item $oldStart -Recurse -Force -ErrorAction SilentlyContinue }

# 4. Voce in App installate
$key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\DeployBench'
New-Item $key -Force | Out-Null
$size = [int]((Get-ChildItem $Destination -Recurse -File | Measure-Object Length -Sum).Sum / 1KB)
$ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$values = @{
    DisplayName = 'DeployBench'; DisplayVersion = $ver; Publisher = 'DeployBench'
    InstallLocation = $Destination; DisplayIcon = "$exe,0"; InstallDate = (Get-Date -Format 'yyyyMMdd')
    UninstallString = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$Destination\Uninstall-Studio.ps1`""
    QuietUninstallString = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$Destination\Uninstall-Studio.ps1`" -Quiet"
    URLInfoAbout = 'https://www.osdcloud.com'
}
foreach ($k in $values.Keys) { Set-ItemProperty $key -Name $k -Value $values[$k] }
Set-ItemProperty $key -Name EstimatedSize -Value $size -Type DWord
Set-ItemProperty $key -Name NoModify -Value 1 -Type DWord
Set-ItemProperty $key -Name NoRepair -Value 1 -Type DWord

Write-Host "Installato. Collegamenti: $($links -join '; ')" -ForegroundColor Green
if (-not $Quiet) {
    Add-Type -AssemblyName PresentationFramework
    $r = [System.Windows.MessageBox]::Show("DeployBench $ver installato in:`n$Destination`n`nAvviarlo ora?`n`n(Installed. Start it now?)", 'DeployBench', 'YesNo', 'Information')
    if ($r -eq 'Yes') { Start-Process $exe }
}
