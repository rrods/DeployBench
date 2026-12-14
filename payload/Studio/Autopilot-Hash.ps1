# DeployBench - hash hardware Windows Autopilot.
#  -Export : salva il CSV (seriale, Product ID, hash) in C:\OSDCloud\Autopilot e sulla chiavetta (OSDCloud\Autopilot).
#            Funziona come SYSTEM o amministratore, senza credenziali: il CSV si importa poi in Intune.
#  -Upload : carica l'hash in Intune con Get-WindowsAutopilotInfo -Online (accesso interattivo con account Entra ID).
param([switch]$Export, [switch]$Upload, [string]$GroupTag = '', [string]$AssignedUser = '', [string]$Root = '')
$ErrorActionPreference = 'Continue'
$Here = Split-Path -Parent $(if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path })
$Logs = 'C:\OSDCloud\Logs'
New-Item -ItemType Directory -Force $Logs | Out-Null
try { Start-Transcript -Path "$Logs\Autopilot-Hash.log" -Append | Out-Null } catch {}

$Deploy = $null
foreach ($p in "$Here\Deploy.json", 'C:\OSDCloud\Studio\Deploy.json') { if (-not $Deploy -and (Test-Path $p)) { try { $Deploy = Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json } catch {} } }
$H = if ($Deploy -and $Deploy.Autopilot) { $Deploy.Autopilot.Hash } else { $null }
if (-not $GroupTag -and $H) { $GroupTag = [string]$H.GroupTag }
if (-not $AssignedUser -and $H) { $AssignedUser = [string]$H.AssignedUser }

if ($Export) {
    try {
        $dev = Get-CimInstance -Namespace root/cimv2/mdm/dmmap -ClassName MDM_DevDetail_Ext01 -Filter "InstanceID='Ext' AND ParentID='./DevDetail'" -ErrorAction Stop
        $serial = (Get-CimInstance Win32_BIOS).SerialNumber
        $pkid = try { (Get-CimInstance -ClassName SoftwareLicensingService).OA3xOriginalProductKeyPartNumber } catch { '' }
        $row = [ordered]@{ 'Device Serial Number' = $serial; 'Windows Product ID' = $pkid; 'Hardware Hash' = $dev.DeviceHardwareData }
        if ($GroupTag) { $row['Group Tag'] = $GroupTag }
        if ($AssignedUser) { $row['Assigned User'] = $AssignedUser }
        $safe = ($serial -replace '[^A-Za-z0-9_-]', '')
        if (-not $safe) { $safe = $env:COMPUTERNAME }
        $out = 'C:\OSDCloud\Autopilot'
        New-Item -ItemType Directory -Force $out | Out-Null
        $csv = Join-Path $out "$safe.csv"
        # formato accettato da Intune: intestazione e valori senza virgolette superflue
        $lines = @(($row.Keys -join ','), (($row.Values | ForEach-Object { [string]$_ }) -join ','))
        [IO.File]::WriteAllLines($csv, $lines, (New-Object Text.UTF8Encoding($false)))
        Write-Host "Hash Autopilot salvato: $csv"
        if (-not $Root -and (Get-Command Find-StudioRoot -ErrorAction SilentlyContinue)) { $Root = Find-StudioRoot }
        if (-not $Root -and (Test-Path "$Here\Studio.Common.ps1")) { . "$Here\Studio.Common.ps1"; $Root = Find-StudioRoot }
        if ($Root) {
            $u = Join-Path $Root 'OSDCloud\Autopilot'
            New-Item -ItemType Directory -Force $u | Out-Null
            Copy-Item $csv $u -Force
            Write-Host "Copiato sulla chiavetta: $u"
        } else { Write-Host 'Chiavetta non trovata: il CSV resta in C:\OSDCloud\Autopilot' }
    } catch { Write-Host "ERRORE export hash: $($_.Exception.Message)" }
}

$ExitCode = 0
if ($Upload) {
    try {
        # Al primo accesso la rete puo' non esserci ancora: si aspetta fino a 10 minuti, poi si riprova al prossimo accesso
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalMinutes -lt 10) {
            try { $null = Invoke-WebRequest 'https://www.powershellgallery.com' -UseBasicParsing -Method Head -TimeoutSec 15; break } catch { Start-Sleep -Seconds 15 }
        }
        if ($sw.Elapsed.TotalMinutes -ge 10) { throw "nessuna connessione a internet: nuovo tentativo al prossimo accesso" }
        $script = Get-ChildItem 'C:\Program Files\WindowsPowerShell\Scripts\Get-WindowsAutopilotInfo.ps1' -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $script) {
            Write-Host 'Installo Get-WindowsAutopilotInfo dalla PowerShell Gallery...'
            if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue)) { Install-PackageProvider -Name NuGet -Force | Out-Null }
            Install-Script -Name Get-WindowsAutopilotInfo -Force -Scope AllUsers
            $script = Get-ChildItem 'C:\Program Files\WindowsPowerShell\Scripts\Get-WindowsAutopilotInfo.ps1' | Select-Object -First 1
        }
        $a = @{ Online = $true }
        if ($GroupTag) { $a.GroupTag = $GroupTag }
        if ($AssignedUser) { $a.AssignedUser = $AssignedUser }
        Write-Host "Registrazione in Autopilot (accedi con un account che puo' registrare dispositivi)..." -ForegroundColor Cyan
        $global:LASTEXITCODE = 0
        & $script.FullName @a
        if (-not $? -or $LASTEXITCODE) { $ExitCode = 1 }
    } catch { Write-Host "ERRORE caricamento hash: $($_.Exception.Message)"; $ExitCode = 1 }
}
try { Stop-Transcript | Out-Null } catch {}
exit $ExitCode
