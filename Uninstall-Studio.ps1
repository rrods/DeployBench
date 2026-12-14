<#
.SYNOPSIS
    Disinstalla DeployBench: collegamenti, voce in App installate e cartella del programma.
    I progetti (workspace), i template in ProgramData\OSDCloud e le impostazioni utente restano.
.PARAMETER Quiet
    Nessuna domanda.
#>
param([switch]$Quiet, [string]$InstallDir)
$ErrorActionPreference = 'Stop'
$key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\DeployBench'
if (-not $InstallDir) {
    $InstallDir = if (Test-Path $key) { (Get-ItemProperty $key).InstallLocation } else { $PSScriptRoot }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# Lo script non puo' cancellare la cartella da cui gira: si copia in TEMP e riparte da li' (elevato)
$inside = $PSCommandPath.StartsWith($InstallDir.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
if (-not $isAdmin -or $inside) {
    $tmp = Join-Path $env:TEMP 'DeployBench-Uninstall.ps1'
    Copy-Item $PSCommandPath $tmp -Force
    $a = "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`" -InstallDir `"$InstallDir`"" + $(if ($Quiet) { ' -Quiet' } else { '' })
    if ($isAdmin) { Start-Process powershell.exe -ArgumentList $a -WindowStyle Hidden } else { Start-Process powershell.exe -Verb RunAs -ArgumentList $a -WindowStyle Hidden }
    return
}

Add-Type -AssemblyName PresentationFramework
if (-not $Quiet) {
    $r = [System.Windows.MessageBox]::Show("Disinstallare DeployBench da:`n$InstallDir ?`n`nI progetti e i template restano.`n`n(Uninstall DeployBench? Projects and templates are kept.)", 'DeployBench', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }
}
# Solo la finestra principale (powershell avviato con DeployBench.ps1): le console delle
# operazioni ("DeployBench - Build ...") restano, chiuderle a meta' lascerebbe un WIM montato
$main = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match 'DeployBench\.ps1' } | ForEach-Object { [int]$_.ProcessId })
Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $main -contains $_.Id -and $_.MainWindowTitle -like 'DeployBench*' } | ForEach-Object { $_.CloseMainWindow() | Out-Null }
Start-Sleep 2

foreach ($l in @((Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\DeployBench.lnk'), (Join-Path $env:PUBLIC 'Desktop\DeployBench.lnk'))) {
    Remove-Item $l -Force -ErrorAction SilentlyContinue
}
# Controllo di sicurezza: si cancella solo una cartella che contiene davvero DeployBench
if ($InstallDir -and (Test-Path (Join-Path $InstallDir 'DeployBench.ps1')) -and (Test-Path (Join-Path $InstallDir 'src\Studio.Core.ps1'))) {
    # Solo cio' che installa Install-Studio: altri file messi nella stessa cartella restano
    foreach ($n in 'src', 'payload', 'lang', 'docs', 'tools', 'assets', 'DeployBench.ps1', 'Install-Studio.ps1', 'Uninstall-Studio.ps1', 'README.md', 'LICENSE', 'DeployBench.exe', 'DeployBench.ico') {
        $t = Join-Path $InstallDir $n
        if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if (-not (Get-ChildItem -LiteralPath $InstallDir -Force -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $InstallDir -Force -ErrorAction SilentlyContinue }
}
Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue

if (-not $Quiet) {
    $left = if (Test-Path $InstallDir) { "`n`nNon e' stato possibile rimuovere del tutto $InstallDir (file in uso?)." } else { '' }
    [System.Windows.MessageBox]::Show("DeployBench e' stato disinstallato.$left", 'DeployBench', 'OK', 'Information') | Out-Null
}
