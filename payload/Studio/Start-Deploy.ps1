# DeployBench - deploy in WinPE: wizard -> unattend -> Start-OSDCloud -> driver -> preparazione primo avvio.
$ErrorActionPreference = "Continue"
$Here = Split-Path -Parent $(if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path })
. "$Here\Studio.Common.ps1"

# Variabili globali di OSDCloud rimaste da un giro precedente nella stessa sessione cambierebbero l'immagine
Remove-Variable -Scope Global -Name StartOSDCloudGUI, MyOSDCloud, InvokeOSDCloud, StartOSDCloudCLI, StartOSDCloud -ErrorAction SilentlyContinue
# Radice = la chiavetta da cui gira questo script (<unita'>\OSDCloud\Config\Studio); solo se non lo e', la ricerca fra le unita'
$Root = $null
if ($Here -match '^([A-Za-z]:)\\OSDCloud\\Config\\Studio$' -and (Test-Path (Join-Path $Here 'Deploy.json'))) { $Root = $Matches[1] + '\' }
if (-not $Root) { $Root = Find-StudioRoot }
if (-not $Root) { $Root = (Split-Path -Path $Here -Qualifier) + '\' }
$Osd    = Join-Path $Root 'OSDCloud'
$Work   = 'X:\DeployBench'
New-Item -ItemType Directory -Force $Work | Out-Null
$Deploy = Get-StudioJson "$Osd\Config\Studio\Deploy.json"
if (-not $Deploy) { Read-Host ((T "Deploy.json non trovato in {0}. Premi Invio") -f "$Osd\Config\Studio"); return }
if ($Deploy.Language) { Initialize-StudioLang ([string]$Deploy.Language) }
$R = $Deploy.Rules
try { Start-Transcript -Path "$Work\Start-Deploy.log" -Force | Out-Null } catch {}
Write-Host ((T "DeployBench - {0} (chiavetta {1})") -f $Deploy.Project, $Root) -ForegroundColor Cyan

# QuickEdit spento: un clic nella finestra "seleziona" e ferma tutto lo script (anche il riavvio finale) finche' non si preme un tasto
try {
    $qe = Add-Type -Name ConsoleMode -Namespace DeployBench -PassThru -ErrorAction Stop -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int n); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out uint m); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, uint m);'
    $qh = $qe::GetStdHandle(-10); $qm = [uint32]0
    if ($qe::GetConsoleMode($qh, [ref]$qm)) { [void]$qe::SetConsoleMode($qh, [uint32](($qm -band (-bnot 0x40)) -bor 0x80)) }
} catch {}

# 1. Wizard
try { & "$Here\Wizard.ps1" -Root $Root -OutFile "$Work\Selection.json" }
catch { Read-Host ((T "Installazione annullata ({0}). Premi Invio") -f $_.Exception.Message); return }
$Sel = Get-StudioJson "$Work\Selection.json"
if (-not $Sel) { Read-Host (T "Selezione non creata. Installazione annullata. Premi Invio"); return }
$Ts = Get-StudioTaskSequence $Deploy ([string]$Sel.TaskSequence)
$Deploy.OS = Resolve-StudioOS $Deploy $Ts
$Ser = ((@($Sel.Serial, 'unknown') | Where-Object { $_ }) | Select-Object -First 1) -replace '[^A-Za-z0-9_-]', ''

# Sequenza di acquisizione: immagine WIM del Windows presente (gia' preparato con Sysprep) in OSDCloud\Captures
if ($Sel.Type -eq 'Capture') {
    $CapDir = Join-Path $Osd 'Captures'
    try {
        New-Item -ItemType Directory -Force $CapDir -ErrorAction Stop | Out-Null
        $Wim = Join-Path $CapDir "$($Sel.CaptureName).wim"
        $Comp = if ($Deploy.Capture.Compression) { [string]$Deploy.Capture.Compression } else { 'max' }
        Write-Host ((T "Acquisizione di {0}\ in {1} (compressione {2}, puo' richiedere molto tempo)...") -f $Sel.WindowsVolume, $Wim, $Comp) -ForegroundColor Cyan
        $p = Start-Process dism.exe -NoNewWindow -Wait -PassThru -ArgumentList @('/Capture-Image', "/ImageFile:`"$Wim`"", "/CaptureDir:$($Sel.WindowsVolume)\", "/Name:`"$($Sel.CaptureName)`"", "/Compress:$Comp", '/CheckIntegrity', "/LogPath:`"$Work\Capture.log`"")
        if ($p.ExitCode -ne 0) { throw ((T "DISM codice {0} (log: {1})") -f $p.ExitCode, "$Work\Capture.log") }
        Copy-Item "$Work\Capture.log" $CapDir -Force -ErrorAction SilentlyContinue
        Write-Host ("`n" + ((T "Acquisizione completata: {0}") -f $Wim)) -ForegroundColor Green
        Write-Host (T "In DeployBench: Sistemi operativi > Importa, scegli questo file.") -ForegroundColor Green
    } catch {
        Write-Host ((T "ERRORE acquisizione: {0}") -f $_.Exception.Message) -ForegroundColor Red
    }
    try { Stop-Transcript | Out-Null } catch {}
    Read-Host (T "Premi Invio per terminare")
    return
}

# Passi personalizzati prima di cancellare il disco
try { [void](Invoke-StudioSteps $Deploy $Sel 'PreInstall' $Root) }
catch { Read-Host ("$($_.Exception.Message) " + (T "Installazione annullata, il disco non e' stato toccato. Premi Invio")); return }

# Dati utente (USMT, offline): salvati prima che OSDCloud cancelli il disco
$UsmtStore = $null
if ($Sel.UserState -and $Sel.OldWindows) {
    $Usmt = Join-Path $Osd 'Tools\USMT\amd64'
    $UsmtStore = Join-Path $Osd "UserState\$Ser"
    Write-Host ("`n" + ((T "Salvataggio dati utente da {0} in {1} ...") -f $Sel.OldWindows, $UsmtStore)) -ForegroundColor Cyan
    $us = $Deploy.UserState
    $a = @("`"$UsmtStore`"", "/offlineWinDir:`"$($Sel.OldWindows)\Windows`"", '/o', '/c', '/v:5', "/l:`"$Work\scanstate.log`"", "/progress:`"$Work\scanstate-progress.log`"", '/ue:*\defaultuser0')
    if (-not $us -or $us.Docs) { $a += "/i:`"$Usmt\MigDocs.xml`"" }
    if (-not $us -or $us.Apps) { $a += "/i:`"$Usmt\MigApp.xml`"" }
    if ($us -and $us.ExcludeLocal) { $a += '/ue:%computername%\*' }
    if ($us -and $us.Extra) { $a += [string]$us.Extra }
    $code = -1
    try { New-Item -ItemType Directory -Force $UsmtStore -ErrorAction Stop | Out-Null; $p = Start-Process "$Usmt\scanstate.exe" -ArgumentList $a -Wait -PassThru -NoNewWindow -WorkingDirectory $Usmt; $code = $p.ExitCode } catch { Write-Host $_.Exception.Message -ForegroundColor Red }
    Copy-Item "$Work\scanstate*.log" $UsmtStore -Force -ErrorAction SilentlyContinue
    if ($code -in 0, 3) { Write-Host ((T "Dati utente salvati (codice {0}).") -f $code) -ForegroundColor Green }   # USMT: 0 ok, 3 ok con errori saltati (/c); 61 = interrotto
    else {
        Write-Host ((T "scanstate non riuscito (codice {0}, log {1}).") -f $code, "$Work\scanstate.log") -ForegroundColor Red
        if (-not (Test-StudioWord (Read-Host (T "Continuare SENZA i dati utente? Il disco verra' cancellato. Scrivi SI per continuare")) 'SI')) { return }
        $UsmtStore = $null
    }
}

# Windows gia' presente su C: prima del deploy: un file segnaposto lo distingue da quello nuovo (il disco viene
# cancellato da OSDCloud, il segnaposto sparisce). Senza, unattend, driver e script finirebbero nel Windows vecchio.
$OldMark = 'C:\DeployBench-old-windows.txt'
if (Test-Path "C:\Windows\System32\ntoskrnl.exe") { try { Set-Content $OldMark (Get-Date -Format s) -ErrorAction Stop } catch {} }

# 2. Unattend: scritto in C:\Windows\Panther\Unattend appena Windows e' sul disco (e di nuovo alla fine)
$Xml = New-StudioUnattend $R $Sel
[IO.File]::WriteAllText("$Work\Unattend.xml", $Xml, (New-Object System.Text.UTF8Encoding($false)))
$Target = "C:\Windows\Panther\Unattend\Unattend.xml"
$Job = $null
try {
    $Job = Start-Job -ArgumentList $Xml -ScriptBlock {
        param($Xml)
        $Target = "C:\Windows\Panther\Unattend\Unattend.xml"
        while ($true) {
            try {
                if ((Test-Path "C:\Windows\System32\ntoskrnl.exe") -and -not (Test-Path 'C:\DeployBench-old-windows.txt')) {
                    if (-not ((Test-Path $Target) -and ([IO.File]::ReadAllText($Target) -eq $Xml))) {
                        New-Item -ItemType Directory -Force (Split-Path $Target) | Out-Null
                        [IO.File]::WriteAllText($Target, $Xml, (New-Object System.Text.UTF8Encoding($false)))
                    }
                }
            } catch {}
            Start-Sleep -Seconds 3
        }
    }
} catch { Write-Host ((T "Avviso: copia automatica unattend non avviata: {0}") -f $_.Exception.Message) -ForegroundColor Yellow }

# 3. Start-OSDCloud con i parametri del progetto (solo quelli supportati dalla versione di OSD presente)
$Cmd = Get-Command Start-OSDCloud
$Pk  = $Cmd.Parameters.Keys
function Test-Valid($Param, $Value) {
    $vs = $Cmd.Parameters[$Param].Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } | Select-Object -First 1
    return (-not $vs -or $vs.ValidValues -contains $Value)
}
$Run = @{}
$ImageItem = $null
if ($Deploy.OS.Source -eq 'CustomWim') {
    # File e indice esatti (con -FindImageFile OSDCloud chiederebbe quale WIM e quale indice)
    $wimPath = Join-Path $Osd ([string]$Deploy.OS.CustomWim)
    # Manca il file scelto: ci si ferma prima di toccare il disco. Un altro WIM trovato in OS sarebbe un Windows diverso
    if (-not $Deploy.OS.CustomWim -or -not (Test-Path -LiteralPath $wimPath -PathType Leaf)) {
        if ($Job) { Stop-Job $Job -ErrorAction SilentlyContinue; Remove-Job $Job -Force -ErrorAction SilentlyContinue }
        Remove-Item $OldMark -Force -ErrorAction SilentlyContinue
        Read-Host ((T "Immagine Windows non trovata in OSDCloud\OS") + ": $($Deploy.OS.CustomWim). " + (T "Installazione annullata, il disco non e' stato toccato. Premi Invio"))
        return
    }
    $ImageItem = Get-Item -LiteralPath $wimPath; Write-Host ((T "Immagine: {0}, indice {1}") -f $wimPath, [int]$Deploy.OS.ImageIndex)
    # Start-OSDCloud senza parametri immagine usa il set 'Default': chiede edizione, attivazione e lingua e poi
    # cerca il Feature Update su internet (offline si ferma). Con -OSImageIndex si passa al set 'CustomImage' e
    # l'immagine gia' impostata in $Global:StartOSDCloudGUI (copiata in StartOSDCloud) viene usata senza domande.
    if ('OSImageIndex' -in $Pk) { $Run.OSImageIndex = [int]$Deploy.OS.ImageIndex }
    $Global:StartOSDCloudGUI = [ordered]@{ ImageFileItem = $ImageItem; ImageFileFullName = $ImageItem.FullName; ImageFileName = $ImageItem.Name; OSImageIndex = [int]$Deploy.OS.ImageIndex }
} elseif ($Deploy.OS.Source -eq 'Url' -and 'ImageFileUrl' -in $Pk) {
    $Run.ImageFileUrl = [string]$Deploy.OS.ImageFileUrl
    $Run.OSImageIndex = [int]$Deploy.OS.ImageIndex
} else {
    $ed = if ($Sel.OSEdition) { $Sel.OSEdition } else { $Deploy.OS.Edition }
    $lg = if ($Sel.OSLanguage) { $Sel.OSLanguage } else { $Deploy.OS.Language }
    $act = if ($ed -match '^Enterprise') { 'Volume' } elseif ($ed -match '^Home') { 'Retail' } else { $Deploy.OS.Activation }
    # Valore non accettato da OSD: errore, non avviso (senza il parametro OSDCloud chiederebbe in console o
    # installerebbe un'altra edizione/lingua)
    $Bad = @()
    foreach ($kv in @(@('OSName', $Deploy.OS.Name), @('OSEdition', $ed), @('OSLanguage', $lg), @('OSActivation', $act))) {
        if ($kv[1] -and $kv[0] -in $Pk) { if (Test-Valid $kv[0] $kv[1]) { $Run[$kv[0]] = $kv[1] } else { $Bad += "$($kv[0]) '$($kv[1])'" } }
    }
    if ($Bad.Count) {
        if ($Job) { Stop-Job $Job -ErrorAction SilentlyContinue; Remove-Job $Job -Force -ErrorAction SilentlyContinue }
        Remove-Item $OldMark -Force -ErrorAction SilentlyContinue
        Read-Host ((T "Non supportato da questa versione di OSD: {0}. Correggi il progetto e rifai la chiavetta. Premi Invio") -f ($Bad -join ', '))
        return
    }
}
# Driver pack di un altro modello (es. modello nuovo non ancora nel catalogo): -Manufacturer / -Product
if ($R.Deploy.Manufacturer -and 'Manufacturer' -in $Pk) { $Run.Manufacturer = [string]$R.Deploy.Manufacturer }
if ($R.Deploy.Product -and 'Product' -in $Pk) { $Run.Product = [string]$R.Deploy.Product }
# -ZTI sempre: la conferma della cancellazione l'ha gia' chiesta il wizard (se attiva). Senza, OSDCloud chiede di
# nuovo S/N in console e, se si risponde N, si ferma su un disco ancora partizionato.
if ('ZTI' -in $Pk) { $Run.ZTI = $true }
if ($R.Deploy.SkipAutopilot -and 'SkipAutopilot' -in $Pk) { $Run.SkipAutopilot = $true }
if ($R.Deploy.SkipODT -and 'SkipODT' -in $Pk) { $Run.SkipODT = $true }
if (($R.Deploy.Firmware -or $Deploy.Drivers.Firmware) -and 'Firmware' -in $Pk) { $Run.Firmware = $true }
if ($R.Deploy.Screenshot -and 'Screenshot' -in $Pk) { $Run.Screenshot = $true }
# Opzioni avanzate di OSDCloud: solo quelle impostate nel progetto (le altre restano ai valori di OSD)
$My = [ordered]@{}
if ($R.MyOSDCloud) { foreach ($p in $R.MyOSDCloud.PSObject.Properties) { if ($null -ne $p.Value) { $My[$p.Name] = [bool]$p.Value } } }
# Windows Update: mai nel SetupComplete di OSDCloud (PC fermo su "Solo un momento" 30-60 minuti, poi riavvio a meta'
# e errore dell'OOBE). Se il progetto lo chiede, lo fa Finish in background dopo l'OOBE (Deploy.json, Rules.MyOSDCloud).
foreach ($k in 'WindowsUpdate', 'WindowsUpdateDrivers', 'WindowsDefenderUpdate') { $My[$k] = $false }
if ($ImageItem) {
    $My.ImageFileItem = $ImageItem; $My.ImageFileFullName = $ImageItem.FullName; $My.ImageFileName = $ImageItem.Name
    $My.OSImageIndex = [int]$Deploy.OS.ImageIndex; $My.ImageFileUrl = $null; $My.OSEdition = $null; $My.OSEditionId = $null
    $My.CheckSHA1 = $false; $My.ImageFileSHA1 = $null
}
# Driver pack del catalogo OSDCloud: la scelta della pagina Driver di DeployBench (Drivers.CatalogPack) decide se
# OSDCloud abbin e scarica il pack del modello ('Auto') oppure si usano solo i driver della cartella Drivers del
# progetto (selezionata nel wizard, integrata con DISM da questo script). Con 'Auto' ma senza internet il download
# del pack fallirebbe (es. ftp.hp.com irraggiungibile: DNS di WinPE assente o rotto), quindi in quel caso si des-
# eleziona il catalogo e restano i driver del progetto. Start-OSDCloud non ha -DriverPackName: Invoke-OSDCloud
# legge DriverPackName da MyOSDCloud (non impostato = abbinamento automatico del modello).
$CatalogPack = if ($Deploy.Drivers.PSObject.Properties['CatalogPack']) { [string]$Deploy.Drivers.CatalogPack } else { 'Auto' }
if (-not $CatalogPack) { $CatalogPack = 'Auto' }   # progetto vecchio senza il campo
if ($CatalogPack -eq 'Auto' -and -not (Test-StudioInternet)) {
    Write-Host (T "Internet non disponibile: driver pack del catalogo OSDCloud saltato, resto' sui driver del progetto.") -ForegroundColor Yellow
    $CatalogPack = 'None'
}
if ($CatalogPack -ne 'None') { Write-Host (T "Driver pack del catalogo OSDCloud: abbinamento automatico del modello (download se c'e' internet).") -ForegroundColor DarkGray }
else { $My.DriverPackName = 'None' }
# Opzioni che fanno scrivere a OSDCloud un suo unattend di Specialize al posto del nostro (nome PC, account, dominio)
foreach ($k in 'OSDCloudUnattend', 'HPTPMUpdate', 'PauseSpecialize', 'DevMode') {
    if ($My[$k]) { Write-Host ((T "Avviso: {0} disattivato (sostituirebbe l'unattend di DeployBench)") -f $k) -ForegroundColor Yellow }
    $My[$k] = $false
}
# Disco scelto nel wizard: lo cancello io, OSDCloud crea le partizioni solo li' (niente Clear-Disk su tutti i dischi
# e niente domande in console). Con piu' dischi RecoveryPartition=$true: sulle VM OSD altrimenti ignora il numero.
$TargetDisk = $null
if ($null -ne $Sel.DiskNumber -and "$($Sel.DiskNumber)" -ne '') {
    $TargetDisk = [int]$Sel.DiskNumber
    $My.SkipClearDisk = $true
    $My.OSInstallDiskNumber = $TargetDisk
    # OSD (New-OSDisk) conta i dischi fissi non USB oltre 15 GB: se sono piu' di uno e manca RecoveryPartition chiede in console
    $fixed = @(Get-Disk -ErrorAction SilentlyContinue | Where-Object { $_.BusType -notin 'USB', 'SD', 'MMC' -and $_.Size -gt 15GB })
    if ([int]$Sel.DiskCount -gt 1 -or $fixed.Count -gt 1) { $My.RecoveryPartition = $true }
}
if ($My.Count) {
    $Global:MyOSDCloud = $My
    Write-Host ("MyOSDCloud: " + (($My.Keys | Where-Object { $_ -ne 'ImageFileItem' } | ForEach-Object { "$_=$($My[$_])" }) -join ', ')) -ForegroundColor DarkGray
}
Write-Host ("Start-OSDCloud " + (($Run.Keys | ForEach-Object { if ($Run[$_] -is [bool]) { "-$_" } else { "-$_ '$($Run[$_])'" } }) -join " "))
$OsdError = $null
if ($null -eq $TargetDisk) {
    # Senza un disco scelto OSDCloud cancellerebbe i dischi da solo: mai
    if ($Job) { Stop-Job $Job -ErrorAction SilentlyContinue; Remove-Job $Job -Force -ErrorAction SilentlyContinue }
    Remove-Item $OldMark -Force -ErrorAction SilentlyContinue
    Read-Host (T "Nessun disco scelto nel wizard: installazione annullata, nessun disco e' stato toccato. Premi Invio")
    return
}
if ($null -ne $TargetDisk) {
    try {
        $dk = Get-Disk -Number $TargetDisk -ErrorAction Stop
        # Stesso disco scelto nel wizard? Nel frattempo (script, USMT, un disco collegato) i numeri possono cambiare
        if (([string]$Sel.DiskUniqueId -and [string]$dk.UniqueId -ne [string]$Sel.DiskUniqueId) -or ([string]$Sel.DiskSize -and [string]$dk.Size -ne [string]$Sel.DiskSize)) {
            throw ((T "il disco {0} non e' piu' quello scelto nel wizard ({1}): i numeri dei dischi sono cambiati") -f $TargetDisk, $Sel.DiskName)
        }
        if (-not (Test-StudioInstallDisk $dk (Get-StudioMediaDiskNumbers $Root))) { throw ((T "il disco {0} contiene la chiavetta o non e' un disco interno ({1})") -f $TargetDisk, $dk.BusType) }
        Write-Host ((T "Cancellazione del disco {0} ({1}, {2} GB)...") -f $TargetDisk, $dk.FriendlyName, [math]::Round($dk.Size / 1GB)) -ForegroundColor Yellow
        if ($dk.PartitionStyle -ne 'RAW') { Clear-Disk -Number $TargetDisk -RemoveData -RemoveOEM -Confirm:$false -ErrorAction Stop }
    } catch {
        if ($Job) { Stop-Job $Job -ErrorAction SilentlyContinue; Remove-Job $Job -Force -ErrorAction SilentlyContinue }
        Remove-Item $OldMark -Force -ErrorAction SilentlyContinue
        Read-Host ((T "Impossibile cancellare il disco {0}: {1}. Installazione annullata. Premi Invio") -f $TargetDisk, $_.Exception.Message)
        return
    }
}
# Ignora le partizioni USB senza lettera (es. UEFI:NTFS di Rufus): OSDCloud si fermerebbe con "access path is not valid"
& (Get-Command Start-OSDCloud).Module {
    function script:Get-USBPartition {
        Get-OSDPartition | Where-Object { $_.IsUSB -eq $true -and "$($_.DriveLetter)" -match '^[A-Za-z]$' }
    }
}

$OsdReturned = $false
# OSDCloud in alcuni errori usa "Break": senza un ciclo intorno chiuderebbe tutto lo script (prompt X:\).
# do/while($false) lo ferma qui e si arriva al riepilogo degli errori.
do {
    try { Start-OSDCloud @Run; $OsdReturned = $true }
    catch { $OsdReturned = $true; $OsdError = $_.Exception.Message; Write-Host ((T "ERRORE Start-OSDCloud: {0}") -f $OsdError) -ForegroundColor Red }
} while ($false)
if (-not $OsdReturned) { $OsdError = T "OSDCloud si e' interrotto (vedi i messaggi sopra)"; Write-Host ((T "ERRORE: {0}") -f $OsdError) -ForegroundColor Red }
$WinOk = (Test-Path "C:\Windows\System32\ntoskrnl.exe") -and -not (Test-Path $OldMark)
# OSDCloud riassegna le lettere delle unita' USB: la chiavetta puo' aver cambiato lettera
$NewRoot = Find-StudioRoot
if ($NewRoot -and $NewRoot -ne $Root) {
    Write-Host ((T "Chiavetta ora in {0} (era {1})") -f $NewRoot, $Root) -ForegroundColor DarkGray
    if ($Here.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase)) { $Here = Join-Path $NewRoot $Here.Substring($Root.Length) }
    $Root = $NewRoot; $Osd = Join-Path $Root 'OSDCloud'
    if ($UsmtStore) { $UsmtStore = Join-Path $Osd "UserState\$Ser" }
}
try {
    if ($WinOk) {
        New-Item -ItemType Directory -Force (Split-Path $Target) | Out-Null
        [IO.File]::WriteAllText($Target, $Xml, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host (T "Unattend.xml scritto.") -ForegroundColor Green
    }
} catch {}
if ($Job) { Stop-Job $Job -ErrorAction SilentlyContinue; Remove-Job $Job -Force -ErrorAction SilentlyContinue }

# 4. Driver per modello integrati subito nell'immagine (fallback: pnputil al primo avvio)
if ($WinOk -and $Sel.DriverFolder -and $Deploy.Drivers.InjectInWinPE) {
    try {
        $DrvSrc = Join-Path "$Osd\Drivers" $Sel.DriverFolder
        if (Test-Path $DrvSrc) {
            Write-Host ("`n" + ((T "Integrazione driver in Windows: {0} (qualche minuto)...") -f $Sel.DriverFolder)) -ForegroundColor Cyan
            $DLog = "C:\OSDCloud\Logs\Dism-Drivers.log"
            New-Item -ItemType Directory -Force (Split-Path $DLog) | Out-Null
            $p = Start-Process "dism.exe" -NoNewWindow -Wait -PassThru -ArgumentList ('/Image:C:\ /Add-Driver /Driver:"' + $DrvSrc + '" /Recurse /LogPath:"' + $DLog + '"')
            if ($p.ExitCode -eq 0) { Set-Content "C:\OSDCloud\DriversInjected.txt" $Sel.DriverFolder; Write-Host (T "Driver integrati.") -ForegroundColor Green }
            else { Write-Host ((T "DISM exit code {0}: i driver verranno installati al primo avvio.") -f $p.ExitCode) -ForegroundColor Yellow }
        } else { Write-Host ((T "Cartella driver non trovata: {0}") -f $DrvSrc) -ForegroundColor Yellow }
    } catch { Write-Host ((T "Avviso driver: {0}") -f $_.Exception.Message) -ForegroundColor Yellow }
}

# Passi personalizzati con Windows in C: (es. file, registro offline)
$StepErrors = @()
if ($WinOk) { try { $StepErrors += Invoke-StudioSteps $Deploy $Sel 'PostInstall' $Root } catch { $StepErrors += $_.Exception.Message; Write-Host $_.Exception.Message -ForegroundColor Red } }

# 5. Stato per il primo avvio: C:\OSDCloud\Studio
if ($WinOk) {
    $St = "C:\OSDCloud\Studio"
    New-Item -ItemType Directory -Force $St | Out-Null
    # Selection.json senza password/blob del dominio (le credenziali restano solo nell'unattend, rimosso al primo avvio)
    $SelSafe = Get-Content "$Work\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($SelSafe.Domain) { $SelSafe.Domain = [pscustomobject]@{ Domain = $SelSafe.Domain.Domain; Joined = $true } }
    $Secrets = [bool]($Sel.Domain -or $Sel.Password)
    if ($SelSafe.PSObject.Properties['Password']) { $SelSafe.Password = '' }
    $SelSafe | Add-Member -NotePropertyName HasSecrets -NotePropertyValue $Secrets -Force
    $SelSafe | ConvertTo-Json -Depth 4 | Set-Content "$St\Selection.json" -Encoding UTF8
    Copy-Item "$Work\Unattend.xml" $St -Force -ErrorAction SilentlyContinue
    if ($Secrets) { Remove-Item "$St\Unattend.xml" -Force -ErrorAction SilentlyContinue }
    # Copia locale (C:\DeployBenchCache): app e driver scelti, dati utente, script dei passi.
    # Serve per il deploy da rete (al primo avvio la share non e' collegata) e se la chiavetta viene tolta.
    $Cache = 'C:\DeployBenchCache\OSDCloud'
    $cacheIt = ($Root -match '^\\\\') -or ((Get-PSDrive ($Root.Substring(0, 1)) -ErrorAction SilentlyContinue).DisplayRoot -match '^\\\\') -or $UsmtStore
    if ($cacheIt) {
        Write-Host (T "Copia locale dei contenuti per il primo avvio...") -ForegroundColor Cyan
        New-Item -ItemType Directory -Force "$Cache\Config\Studio" | Out-Null
        Copy-Item "$Osd\Config\Studio\Deploy.json", "$Osd\Config\Apps.json" "$Cache\Config\Studio\" -Force -ErrorAction SilentlyContinue
        Copy-Item "$Osd\Config\Apps.json" "$Cache\Config\" -Force -ErrorAction SilentlyContinue
        $catalog = Get-StudioJson "$Osd\Config\Apps.json"
        foreach ($id in @($Sel.Apps)) { $ap = @($catalog.Apps) | Where-Object { $_.Id -eq $id } | Select-Object -First 1; if ($ap -and $ap.Folder -and (Test-Path "$Osd\Apps\$($ap.Folder)")) { robocopy "$Osd\Apps\$($ap.Folder)" "$Cache\Apps\$($ap.Folder)" /e /ndl /njh /njs /np /nfl /r:1 /w:1 | Out-Null } }
        if ($Sel.DriverFolder -and -not (Test-Path 'C:\OSDCloud\DriversInjected.txt')) { robocopy "$Osd\Drivers\$($Sel.DriverFolder)" "$Cache\Drivers\$($Sel.DriverFolder)" /e /ndl /njh /njs /np /nfl /r:1 /w:1 | Out-Null }
        if ($UsmtStore) { robocopy $UsmtStore "$Cache\UserState\$Ser" /e /ndl /njh /njs /np /nfl /r:1 /w:1 | Out-Null; robocopy "$Osd\Tools\USMT" "$Cache\Tools\USMT" /e /ndl /njh /njs /np /nfl /r:1 /w:1 | Out-Null }
    }
    if (Test-Path "$Osd\Config\Scripts\Steps") { robocopy "$Osd\Config\Scripts\Steps" "$St\Steps\Config\Scripts\Steps" /e /ndl /njh /njs /np /nfl /r:1 /w:1 | Out-Null }
    if ($UsmtStore) { Set-Content "$St\UserState.txt" "UserState\$Ser" }
    Copy-Item "$Osd\Config\Studio\Deploy.json", "$Osd\Config\Apps.json", "$Here\Studio.Common.ps1", "$Here\Install-Apps.ps1", "$Here\Autopilot-Hash.ps1", "$Here\Lang-en.json" $St -Force -ErrorAction SilentlyContinue
    # Script da eseguire sul desktop dell'utente dopo le app (Config\Scripts\Desktop)
    if (Test-Path "$Osd\Config\Scripts\Desktop") { robocopy "$Osd\Config\Scripts\Desktop" "$St\Desktop" *.* /e /ndl /njh /njs /np /r:0 /w:0 | Out-Null }

    # AutopilotOOBE: impostazioni + modulo, per Start-AutopilotOOBE in OOBE (Shift+F10) o al desktop
    $Ap = $Deploy.Autopilot
    if ($Ap -and $Ap.OOBE) {
        $src = Join-Path "$Osd\Config\AutopilotOOBE" "$($Ap.OOBEName).json"
        if (Test-Path $src) {
            New-Item -ItemType Directory -Force 'C:\ProgramData\OSDeploy' | Out-Null
            Copy-Item $src 'C:\ProgramData\OSDeploy\OSDeploy.AutopilotOOBE.json' -Force
            Write-Host ((T "AutopilotOOBE: {0}.json applicato") -f $Ap.OOBEName) -ForegroundColor DarkGray
        }
        $modDst = 'C:\Program Files\WindowsPowerShell\Modules'
        if (-not (Test-Path "$modDst\AutopilotOOBE")) {
            $off = Get-ChildItem "$Osd\PowerShell" -Recurse -Directory -Filter AutopilotOOBE -ErrorAction SilentlyContinue | Select-Object -First 1
            try {
                if ($off) { Copy-Item $off.FullName $modDst -Recurse -Force } else { Save-Module -Name AutopilotOOBE -Path $modDst -Force -ErrorAction Stop }
                Write-Host (T 'Modulo AutopilotOOBE installato') -ForegroundColor DarkGray
            } catch { Write-Host ((T "Avviso: modulo AutopilotOOBE non installato ({0})") -f $_.Exception.Message) -ForegroundColor Yellow }
        }
    }
    # SetupComplete: OSDCloud copia Config\Scripts\SetupComplete in C:\OSDCloud\Scripts\SetupComplete; se manca il richiamo lo creo.
    $ScDir = "C:\OSDCloud\Scripts\SetupComplete"
    if (-not (Test-Path "$ScDir\SetupComplete.ps1") -and (Test-Path "$Osd\Config\Scripts\SetupComplete\SetupComplete.ps1")) {
        New-Item -ItemType Directory -Force $ScDir | Out-Null
        Copy-Item "$Osd\Config\Scripts\SetupComplete\*" $ScDir -Recurse -Force
    }
    $Cmd2 = "C:\Windows\Setup\Scripts\SetupComplete.cmd"
    if (-not (Test-Path $Cmd2)) {
        New-Item -ItemType Directory -Force (Split-Path $Cmd2) | Out-Null
        Set-Content $Cmd2 "%windir%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\OSDCloud\Scripts\SetupComplete\SetupComplete.ps1" -Encoding ASCII
    } elseif ((Get-Content $Cmd2 -Raw) -notmatch 'SetupComplete\.ps1') {
        Add-Content $Cmd2 "`r`n%windir%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\OSDCloud\Scripts\SetupComplete\SetupComplete.ps1" -Encoding ASCII
    }
}

# Invoke-OSDCloud apre una sua trascrizione e non la chiude: la prima Stop chiude quella, la seconda la nostra
for ($i = 0; $i -lt 2; $i++) { try { Stop-Transcript | Out-Null } catch {} }
if ($WinOk) { New-Item -ItemType Directory -Force "C:\OSDCloud\Logs" | Out-Null; Copy-Item "$Work\Start-Deploy.log" "C:\OSDCloud\Logs\" -Force -ErrorAction SilentlyContinue }

# Log esterni: <chiavetta>\OSDCloudLogs\<seriale> (stessa convenzione del modulo OSDCloud)
if ($Deploy.Media.ExternalLogs -and (Test-StudioRootWriteAllowed $Root $Deploy) -and $Root -and (Test-Path "$Root\OSDCloudLogs") -and (Test-StudioWritable $Root)) {
    try {
        $ser = (($Sel.Serial, (Get-CimInstance Win32_BIOS).SerialNumber, 'unknown') | Where-Object { $_ } | Select-Object -First 1) -replace '[^A-Za-z0-9_-]', ''
        $LogDst = Join-Path "$Root\OSDCloudLogs" $ser
        New-Item -ItemType Directory -Force $LogDst | Out-Null
        # Selection.json e Unattend.xml possono contenere la password del dominio: non vanno sulla chiavetta
        Copy-Item "$Work\*" $LogDst -Exclude 'Selection.json', 'Unattend.xml' -Force -ErrorAction SilentlyContinue
        foreach ($c in 'Win32_ComputerSystem', 'Win32_BIOS', 'Win32_BaseBoard', 'Win32_DiskDrive', 'Win32_NetworkAdapter') { Get-CimInstance $c -ErrorAction SilentlyContinue | Format-List * | Out-File "$LogDst\$c.txt" -Width 200 }
        Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object { $_.ConfigManagerErrorCode -ne 0 } | Format-List Name, DeviceID, ConfigManagerErrorCode | Out-File "$LogDst\Win32_PnPEntityError.txt" -Width 200
        foreach ($l in 'C:\OSDCloud\Logs', 'C:\Windows\Temp\osdcloud-logs', 'X:\OSDCloud\Logs') { if (Test-Path $l) { Copy-Item "$l\*" $LogDst -Recurse -Force -ErrorAction SilentlyContinue } }
        Write-Host ((T "Log copiati in {0}") -f $LogDst) -ForegroundColor DarkGray
    } catch { Write-Host ((T "Avviso log esterni: {0}") -f $_.Exception.Message) -ForegroundColor Yellow }
}

$Missing = @()
if ($OsdError) { $Missing += "Start-OSDCloud: $OsdError" }
if (-not $WinOk) { $Missing += T "Windows non trovato su C:" }
if (-not (Test-Path $Target)) { $Missing += T "Unattend.xml non scritto" }
if (-not (Test-Path "C:\Windows\Setup\Scripts\SetupComplete.cmd")) { $Missing += T "SetupComplete.cmd assente" }
if ($WinOk -and -not (Test-Path "C:\OSDCloud\Studio\Install-Apps.ps1")) { $Missing += (T "C:\OSDCloud\Studio\Install-Apps.ps1 non copiato (chiavetta {0})") -f $Root }
if (Test-Path $OldMark) { Remove-Item $OldMark -Force -ErrorAction SilentlyContinue; if (-not $WinOk) { $Missing += T "Il disco non e' stato reinstallato: il Windows su C: e' quello di prima" } }
if ($Missing.Count -gt 0) {
    Write-Host ("`n" + (T "Installazione non completata o incompleta: NON riavvio automaticamente.")) -ForegroundColor Red
    foreach ($m in $Missing) { Write-Host " - $m" -ForegroundColor Red }
    Read-Host (T "Controlla l'output sopra. Premi Invio")
    return
}

function Wait-Countdown([int]$Seconds, [string]$What) {
    # Tasti premuti durante l'installazione: non devono annullare il riavvio
    try { $Host.UI.RawUI.FlushInputBuffer() } catch {}
    for ($i = $Seconds; $i -gt 0; $i--) {
        Write-Host ((T "{0} tra {1} s (premi un tasto per annullare)...") -f $What, $i)
        # [Console] e non RawUI: RawUI.KeyAvailable e' vero anche per il solo rilascio di un tasto, e ReadKey restava ad aspettare per sempre
        try { if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); return $false } } catch {}
        Start-Sleep -Seconds 1
    }
    return $true
}
# wpeutil torna subito: se dopo 30 secondi WinPE e' ancora acceso si prova con il comando di PowerShell
function Stop-WinPE([switch]$Reboot) {
    if ($Reboot) { wpeutil reboot } else { wpeutil shutdown }
    Start-Sleep -Seconds 30
    if ($Reboot) { Restart-Computer -Force } else { Stop-Computer -Force }
}
switch ([string]$Sel.AfterInstall) {
    'shutdown' { Write-Host ("`n" + (T "Installazione completata.")) -ForegroundColor Green; if (Wait-Countdown 15 (T "Spegnimento")) { Stop-WinPE } }
    'none'     { Write-Host ("`n" + (T "Installazione completata. Riavvia quando vuoi con: wpeutil reboot")) -ForegroundColor Green }
    default    { Write-Host ("`n" + (T "Installazione completata. Lascia la chiavetta inserita fino alla fine della finestra al desktop.")) -ForegroundColor Green; if (Wait-Countdown 15 (T "Riavvio")) { Stop-WinPE -Reboot } else { Write-Host (T "Riavvio annullato: wpeutil reboot") } }
}
