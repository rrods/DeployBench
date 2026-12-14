<#
.SYNOPSIS
    DeployBench - prova completa con log: prerequisiti, configurazione, build WinPE, ISO, VM Hyper-V,
    e (dopo l'installazione nella VM) raccolta dei log dal disco della VM.
.DESCRIPTION
    Fase 1 (senza -Collect): controlla i prerequisiti, verifica il progetto, sincronizza Config, esegue la
    build (template se manca, workspace se manca, Edit-OSDCloudWinPE, ISO) e crea/avvia una VM di test.
    Poi completa l'installazione nella VM (wizard di Studio) e, quando sei al desktop con le app installate,
    spegni la VM ed esegui la fase 2.
    Fase 2 (-Collect): monta in sola lettura il disco della VM e copia i log di OSDCloud, di Studio e di
    Windows Setup. Alla fine crea uno .zip con tutto, utile per capire un problema o da allegare a una segnalazione.
    Il rapporto e' in <workspace>\Logs\E2E\<data>\.
.EXAMPLE
    .\Test-StudioE2E.ps1 -Workspace C:\DeployBench\Ufficio
.EXAMPLE
    .\Test-StudioE2E.ps1 -Workspace C:\DeployBench\Ufficio -Collect
#>
#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)][string]$Workspace,
    [switch]$Collect,
    [string]$VMName,              # VM da usare per -Collect (predefinita: l'ultima creata con il prefisso del progetto)
    [switch]$NoVM,                # salta la creazione della VM
    [switch]$RebuildTemplate      # ricrea il template anche se esiste
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = Split-Path -Parent $PSScriptRoot
$script:StudioRoot = $Root
. "$Root\src\Studio.Core.ps1"; $script:StudioRoot = $Root
. "$Root\src\Studio.Engine.ps1"

$P = Import-StudioProject $Workspace
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Out = Join-Path $P.Workspace "Logs\E2E\$Stamp$(if ($Collect) { '-collect' })"
New-Item -ItemType Directory -Force $Out | Out-Null
Start-Transcript -Path "$Out\E2E.log" -Force | Out-Null
$Results = New-Object System.Collections.ArrayList

function Invoke-Step([string]$Name, [scriptblock]$Do) {
    Write-Host ""; Write-Host "=== $Name ===" -ForegroundColor Cyan
    $t = Get-Date; $st = 'OK'; $msg = ''
    try { $r = & $Do; if ($r -is [string] -and $r) { $msg = $r } }
    catch { $st = 'ERRORE'; $msg = $_.Exception.Message; Write-Host "ERRORE: $msg" -ForegroundColor Red; Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray }
    $d = [math]::Round(((Get-Date) - $t).TotalMinutes, 1)
    [void]$Results.Add([pscustomobject]@{ Passo = $Name; Esito = $st; Minuti = $d; Note = $msg })
    Write-Host "--> $st ($d min) $msg" -ForegroundColor $(if ($st -eq 'OK') { 'Green' } else { 'Red' })
    return ($st -eq 'OK')
}
function Invoke-Body([string]$Body) { & ([scriptblock]::Create($Body)) | Out-Host }

Write-Host "DeployBench $script:StudioVersion - prova completa - progetto '$($P.Name)' ($($P.Workspace))"
Write-Host "Output: $Out"

if (-not $Collect) {
    $ok = Invoke-Step 'Prerequisiti' {
        $pr = @(Get-StudioPrerequisites)
        $pr | Format-Table -AutoSize | Out-String -Width 200 | Out-Host
        $pr | Export-Csv "$Out\Prerequisiti.csv" -NoTypeInformation -Encoding UTF8
        $miss = @($pr | Where-Object { $_.Stato -eq 'Mancante' })
        if ($miss.Count) { throw "mancano: " + (($miss | ForEach-Object { $_.Componente }) -join ', ') + " (installali da Studio > Prerequisiti)" }
    }
    $okPre = $ok
    $ok = Invoke-Step 'Verifica del progetto' {
        $v = @(Test-StudioProject $P)
        $v | Format-Table -AutoSize | Out-String -Width 250 | Out-Host
        $v | Export-Csv "$Out\Verifica.csv" -NoTypeInformation -Encoding UTF8
        $err = @($v | Where-Object { $_.Livello -eq 'Errore' })
        if ($err.Count) { throw "$($err.Count) errori nella verifica del progetto (vedi Verifica.csv)" }
        "$(@($v | Where-Object { $_.Livello -eq 'Avviso' }).Count) avvisi"
    }
    if (-not ($ok -and $okPre)) { Write-Host "Correggi prerequisiti ed errori del progetto in Studio e riprova." -ForegroundColor Yellow }
    else {
        $ok = Invoke-Step 'Modulo OSD' {
            Import-Module OSD -Force -ErrorAction Stop -WarningAction SilentlyContinue
            "OSD $((Get-Module OSD).Version)"
        }
        $ok = $ok -and (Invoke-Step 'Sincronizzazione configurazione (Config)' { $l = @(Sync-StudioWorkspace $P); $l | Out-Host; "$($l.Count) operazioni" })
        if ($ok) {
            $tpl = Get-StudioTemplatePath $P
            $opt = @{ Template = ($RebuildTemplate -or -not (Test-Path "$tpl\Media\sources\boot.wim")); Workspace = (-not (Test-Path "$($P.Workspace)\Media\sources\boot.wim")); ISO = $true }
            Write-Host "Template da creare: $($opt.Template)  |  Workspace da creare: $($opt.Workspace)"
            $body = Get-StudioJobBody 'Build' $P $opt
            Set-Content "$Out\Build.ps1" $body -Encoding UTF8
            $ok = Invoke-Step 'Build (template, workspace, WinPE, ISO)' {
                Invoke-Body $body
                $iso = Get-ChildItem "$($P.Workspace)\*.iso" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if (-not $iso) { throw "ISO non trovata nel workspace" }
                "$($iso.Name) $([math]::Round($iso.Length / 1MB)) MB"
            }
            if ($ok) {
                [void](Invoke-Step 'Controllo boot.wim' {
                    $wim = "$($P.Workspace)\Media\sources\boot.wim"
                    $img = Get-WindowsImage -ImagePath $wim -Index 1
                    "$($img.ImageName) $($img.Architecture) $([math]::Round((Get-Item $wim).Length / 1MB)) MB"
                })
                [void](Invoke-Step 'Controllo Config nel workspace' {
                    $need = @('Config\Studio\Deploy.json', 'Config\Apps.json', 'Config\Scripts\SetupComplete\SetupComplete.cmd')
                    $miss = @($need | Where-Object { -not (Test-Path (Join-Path $P.Workspace $_)) })
                    if ($miss.Count) { throw "mancano: $($miss -join ', ')" }
                    (Get-ChildItem "$($P.Workspace)\Config" -Recurse -File).Count.ToString() + " file in Config"
                })
            }
            if ($ok -and -not $NoVM) {
                [void](Invoke-Step 'VM di test (New-OSDCloudVM)' {
                    if (-not (Get-Command New-VM -ErrorAction SilentlyContinue)) { throw "Hyper-V non installato" }
                    Invoke-Body (Get-StudioVMCommand $P)
                    $vm = Get-VM | Where-Object { $_.Name -like "$($P.VM.NamePrefix)*" } | Sort-Object CreationTime -Descending | Select-Object -First 1
                    if (-not $vm) { throw "VM non trovata dopo New-OSDCloudVM" }
                    "$($vm.Name) ($($vm.State))"
                })
            }
        }
    }
}
else {
    [void](Invoke-Step 'Raccolta log dalla VM' {
        $vm = if ($VMName) { Get-VM -Name $VMName } else { Get-VM | Where-Object { $_.Name -like "$($P.VM.NamePrefix)*" } | Sort-Object CreationTime -Descending | Select-Object -First 1 }
        if (-not $vm) { throw "Nessuna VM trovata (usa -VMName)" }
        if ($vm.State -ne 'Off') { throw "La VM $($vm.Name) e' accesa: spegnila (Stop-VM '$($vm.Name)') e riprova" }
        $vhd = (Get-VMHardDiskDrive -VM $vm | Select-Object -First 1).Path
        $dst = "$Out\VM-$($vm.Name)"; New-Item -ItemType Directory -Force $dst | Out-Null
        $disk = Mount-VHD -Path $vhd -ReadOnly -Passthru | Get-Disk
        try {
            Start-Sleep 3
            $win = Get-Partition -DiskNumber $disk.Number | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter):" } | Where-Object { Test-Path "$_\Windows\System32" } | Select-Object -First 1
            if (-not $win) {
                $part = Get-Partition -DiskNumber $disk.Number | Sort-Object Size -Descending | Select-Object -First 1
                $part | Add-PartitionAccessPath -AssignDriveLetter; Start-Sleep 2
                $win = "$((Get-Partition -DiskNumber $disk.Number -PartitionNumber $part.PartitionNumber).DriveLetter):"
            }
            Write-Host "Windows della VM in $win"
            foreach ($s in @('OSDCloud\Logs', 'OSDCloud\Studio', 'OSDCloud\Autopilot', 'Windows\Panther', 'Windows\Setup\Scripts', 'Windows\Temp\osdcloud-logs', 'ProgramData\OSDeploy')) {
                if (Test-Path "$win\$s") { robocopy "$win\$s" "$dst\$($s -replace '\\', '_')" *.* /e /r:0 /w:0 /njh /njs /ndl /np /xf *.wim *.esd *.cab *.msu | Out-Null }
            }
            Get-ChildItem "$win\OSDCloud" -File -ErrorAction SilentlyContinue | Copy-Item -Destination $dst -ErrorAction SilentlyContinue
            "$((Get-ChildItem $dst -Recurse -File).Count) file copiati"
        } finally { Dismount-VHD -Path $vhd -ErrorAction SilentlyContinue }
    })
}

# Rapporto e pacchetto
Write-Host ""; Write-Host "=== Riepilogo ===" -ForegroundColor Cyan
$Results | Format-Table -AutoSize | Out-String -Width 250 | Out-Host
$Results | Export-Csv "$Out\Riepilogo.csv" -NoTypeInformation -Encoding UTF8
Get-ChildItem "$($P.Workspace)\Logs\Studio" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 10 | Copy-Item -Destination $Out -ErrorAction SilentlyContinue
if (Test-Path "$($P.Workspace)\Logs") { Get-ChildItem "$($P.Workspace)\Logs" -File -Filter *.log -ErrorAction SilentlyContinue | Copy-Item -Destination $Out -ErrorAction SilentlyContinue }
Copy-Item (Get-StudioProjectFile $P.Workspace) $Out -ErrorAction SilentlyContinue
Stop-Transcript | Out-Null
$zip = "$Out.zip"
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($Out, $zip)
Write-Host ""
Write-Host "Rapporto: $Out" -ForegroundColor Green
Write-Host "Pacchetto da inviare: $zip" -ForegroundColor Green
if (-not $Collect -and -not $NoVM) {
    Write-Host ""
    Write-Host "Prossimi passi:" -ForegroundColor Yellow
    Write-Host " 1. Nella VM completa l'installazione con il wizard e aspetta la fine dell'installazione delle app al desktop."
    Write-Host " 2. Spegni la VM, poi esegui:  .\Test-StudioE2E.ps1 -Workspace '$($P.Workspace)' -Collect"
}
