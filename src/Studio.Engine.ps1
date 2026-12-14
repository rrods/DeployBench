# DeployBench - Engine: traduce il progetto in comandi del modulo OSD ed esegue i job.
# Ogni operazione lunga diventa uno script .ps1 in <workspace>\Logs\Studio, eseguito in una console
# visibile (le procedure OSD a volte chiedono conferme, es. la scelta del disco USB) con transcript su file.

# Comando inserito in Startnet.cmd (dentro doppi apici: niente doppi apici qui).
$script:StudioStartCommand = "Get-PSDrive -PSProvider FileSystem | ForEach-Object { Join-Path `$_.Root 'OSDCloud\Config\Studio\Start-Deploy.ps1' } | Where-Object { Test-Path `$_ } | Select-Object -First 1 | ForEach-Object { & `$_ }"

# Avvio del wizard Studio in WinPE: Start-Deploy.ps1 su chiavetta/ISO; se manca e c'e' una deployment share,
# collega la share (chiede la password in console) e lo avvia da li' (avvio PXE/WDS o ISO di rete).
function Get-StudioStartCommand($P) {
    if (-not $P.Share.Enabled -or -not $P.Share.Unc) { return $script:StudioStartCommand }
    $unc = ([string]$P.Share.Unc).TrimEnd('\') -replace "'", ''
    $user = if ($P.Share.UserName) { " /user:$(([string]$P.Share.UserName) -replace "[' ]", '')" } else { '' }
    "`$x = Get-PSDrive -PSProvider FileSystem | ForEach-Object { Join-Path `$_.Root 'OSDCloud\Config\Studio\Start-Deploy.ps1' } | Where-Object { Test-Path `$_ } | Select-Object -First 1; " +
    "if (-not `$x) { Write-Host 'Deployment share $unc' -ForegroundColor Cyan; for (`$i = 0; `$i -lt 5 -and -not (Test-Path 'Z:\OSDCloud\Config\Studio\Start-Deploy.ps1'); `$i++) { net use Z: '$unc'$user /persistent:no }; `$x = 'Z:\OSDCloud\Config\Studio\Start-Deploy.ps1' }; " +
    "if (Test-Path `$x) { & `$x } else { Write-Host 'Start-Deploy.ps1 non trovato' -ForegroundColor Red }"
}

function ConvertTo-PSLiteral($Value) {
    if ($null -eq $Value) { return '$null' }
    if ($Value -is [bool]) { if ($Value) { return '$true' } else { return '$false' } }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [uint16]) { return [string]$Value }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return '@(' + ((@($Value) | ForEach-Object { ConvertTo-PSLiteral $_ }) -join ', ') + ')'
    }
    return "'" + ([string]$Value).Replace("'", "''") + "'"
}

# Da hashtable a riga di comando leggibile: Name -Param 'x' -Switch
function Format-StudioCommand([string]$Name, $Params) {
    $parts = @($Name)
    foreach ($k in $Params.Keys) {
        $v = $Params[$k]
        if ($v -is [switch] -or ($v -is [bool] -and $v -eq $true -and $k -in $script:SwitchNames)) { $parts += "-$k"; continue }
        if ($v -is [bool] -and $v -eq $false -and $k -in $script:SwitchNames) { continue }
        $parts += "-$k $(ConvertTo-PSLiteral $v)"
    }
    return ($parts -join ' ')
}
$script:SwitchNames = @('WinRE','Add7Zip','StartOSDCloudGUI','UpdateUSB','UseDefaultWallpaper','WirelessConnect','fromUsbDrive','Public',
    'PSUpdate','OS','Expand','Firmware','Restart','Shutdown','Screenshot','SkipAutopilot','SkipODT','ZTI','FindImageFile',
    'Silent','SkipDriverPack','NoReboot','DownloadOnly','DynamicUpdate','CreateISO')

# ---------------------------------------------------------------- Comandi OSD
# Nome effettivo del template: con "Public" OSDCloud non aggiunge DaRT (doc "Public Content")
function Get-StudioTemplateName($P) {
    $n = [string]$P.Template.Name
    if (-not $n) { $n = 'Default' }
    if ($P.Template.Public -and $n -notmatch 'public') { $n = if ($n -eq 'Default') { 'Public' } else { "Public $n" } }
    $n
}
function Get-StudioTemplatePath($P) {
    $n = Get-StudioTemplateName $P
    if ($n -eq 'Default') { Join-Path $env:ProgramData 'OSDCloud' } else { Join-Path $env:ProgramData "OSDCloud\Templates\$n" }
}

function Get-StudioTemplateCommand($P) {
    $t = $P.Template
    $h = [ordered]@{ Name = (Get-StudioTemplateName $P) }
    $langs = @($t.Languages | Where-Object { $_ -and $_ -ne 'en-us' })
    if ($langs.Count) { $h.Language = $langs }
    if ($t.SetAllIntl)     { $h.SetAllIntl = $t.SetAllIntl }
    if ($t.SetInputLocale) { $h.SetInputLocale = $t.SetInputLocale }
    if ($t.CumulativeUpdate) { $h.CumulativeUpdate = $t.CumulativeUpdate }
    if ($t.WinRE)   { $h.WinRE = $true }
    if ($t.Add7Zip) { $h.Add7Zip = $true }
    Format-StudioCommand 'New-OSDCloudTemplate' $h
}

# Template + controllo: New-OSDCloudTemplate prosegue anche se i pacchetti WinPE dell'ADK non si applicano
# (0x800f081e, ADK di versione diversa dall'immagine, tipicamente con WinRE) e il job risulterebbe riuscito.
function Get-StudioTemplateJob($P) {
    $cause = if ($P.Template.WinRE) { "Causa: con 'Usa WinRE' l'immagine e' il WinRE di questo PC, di versione diversa dall'ADK. Togli 'Usa WinRE' in Template WinPE e ricrea il template, oppure installa l'ADK della stessa versione del WinRE." }
             else { "L'ADK e l'add-on WinPE devono avere la stessa versione: reinstallali entrambi." }
    $lines = @(
        '    $tplStart = Get-Date'
        '    ' + (Get-StudioTemplateCommand $P)
        '    $bad = @(Get-ChildItem "$env:ProgramData\OSDCloud" -Recurse -Filter ''*Add-WindowsPackage*.log'' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $tplStart } | Where-Object { Select-String -Path $_.FullName -Pattern ''0x800f081e'' -Quiet })'
        '    if ($bad.Count) {'
        # boot.wim del template messo da parte: cosi' "Crea il template se manca" si riattiva da solo e
        # nessun workspace viene creato da un WinPE senza PowerShell
        '        try { $tp = Get-OSDCloudTemplate; if ($tp -and (Test-Path "$tp\Media\sources\boot.wim")) { Move-Item "$tp\Media\sources\boot.wim" "$tp\Media\sources\boot.wim.non-valido" -Force; Write-Host "boot.wim del template rinominato in boot.wim.non-valido" -ForegroundColor Yellow } } catch {}'
        '        $adk = (Get-ChildItem ''HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'' -ErrorAction SilentlyContinue | ForEach-Object { Get-ItemProperty $_.PSPath } | Where-Object { $_.DisplayName -match ''Assessment and Deployment Kit'' } | Select-Object -First 1).DisplayVersion'
        "        throw (""`$(`$bad.Count) pacchetti WinPE dell'ADK (versione `$adk) non applicabili all'immagine (0x800f081e): il template NON e' utilizzabile (manca PowerShell). "" + $(ConvertTo-PSLiteral $cause))"
        '    }'
    )
    $lines -join "`r`n"
}

function Get-StudioWorkspaceCommand($P) {
    $h = [ordered]@{ WorkspacePath = $P.Workspace }
    switch ($P.WorkspaceSource.Mode) {
        'IsoFile'  { $h.fromIsoFile = $P.WorkspaceSource.IsoFile }
        'IsoUrl'   { $h.fromIsoUrl  = $P.WorkspaceSource.IsoUrl }
        'UsbDrive' { $h.fromUsbDrive = $true; if ($P.WorkspaceSource.Public) { $h.Public = $true } }
    }
    $lines = @()
    if ($P.WorkspaceSource.Mode -eq 'Template') { $lines += "Set-OSDCloudTemplate -Name $(ConvertTo-PSLiteral (Get-StudioTemplateName $P))" }
    $lines += Format-StudioCommand 'New-OSDCloudWorkspace' $h
    $lines -join "`r`n"
}

# Cartelle del workspace copiate nel supporto di avvio (Media\OSDCloud): ISO e chiavetta fatta con Rufus
$script:StudioMediaAllSets = @('Config', 'Automate', 'ODT', 'Apps', 'Drivers', 'OS', 'DriverPacks', 'Tools', 'PowerShell')
function Get-StudioMediaSets($P) {
    $sets = @('Config', 'Automate', 'ODT')
    # PowerShell: moduli offline (es. AutopilotOOBE) cercati da Start-Deploy in OSDCloud\PowerShell
    if ($P.Media.ContentInMedia) { $sets += 'Apps', 'Drivers', 'OS', 'DriverPacks', 'Tools', 'PowerShell' }
    $sets
}
# Stessa copia dentro il job: alla prima Build il Media nasce durante il job, dopo la sincronizzazione dell'editor
function Get-StudioMediaCopyLines($P) {
    $ws = $P.Workspace; $mo = Join-Path $ws 'Media\OSDCloud'
    $l = @("    Write-Host 'Copia di configurazione e contenuti in Media\OSDCloud...' -ForegroundColor Cyan")
    foreach ($d in (Get-StudioMediaSets $P)) {
        $l += "    if (Test-Path $(ConvertTo-PSLiteral "$ws\$d")) { `$null = robocopy $(ConvertTo-PSLiteral "$ws\$d") $(ConvertTo-PSLiteral "$mo\$d") *.* /mir /ndl /njh /njs /np /r:1 /w:1; if (`$LASTEXITCODE -ge 8) { throw ""Copia di $d in Media\OSDCloud non riuscita (robocopy `$LASTEXITCODE)"" } }"
    }
    # IdentificaPC.exe nella radice del supporto (chiavetta): copiato da Config\Studio
    $l += "    if (Test-Path $(ConvertTo-PSLiteral "$ws\Config\Studio\IdentificaPC.exe")) { Copy-Item $(ConvertTo-PSLiteral "$ws\Config\Studio\IdentificaPC.exe") $(ConvertTo-PSLiteral "$ws\Media\IdentificaPC.exe") -Force }"
    $l
}

function Get-StudioWinPECommand($P) {
    $w = $P.WinPE
    $h = [ordered]@{ WorkspacePath = $P.Workspace }
    $cd = @($w.CloudDrivers | Where-Object { $_ })
    if ($cd.Count) { $h.CloudDriver = $cd }
    if (@($w.DriverHWID).Count) { $h.DriverHWID = @($w.DriverHWID) }
    $dp = @($w.DriverPaths | Where-Object { $_ })
    if ($dp.Count) { $h.DriverPath = $dp }
    $mods = @($w.PSModuleInstall | Where-Object { $_ })
    if ($w.Startup.Mode -eq 'NewModule' -and $mods -notcontains 'OSDCloud') { $mods += 'OSDCloud' }
    if ($w.Startup.Mode -eq 'CloudSecret') { foreach ($m in 'Az.Accounts', 'Az.KeyVault') { if ($mods -notcontains $m) { $mods += $m } } }
    if ($mods.Count) { $h.PSModuleInstall = $mods }
    if (@($w.PSModuleCopy).Count) { $h.PSModuleCopy = @($w.PSModuleCopy) }
    # Sfondo: quello scelto, o quello di OSDCloud se richiesto, altrimenti quello di DeployBench (assets\Wallpaper.jpg)
    $dbWall = Join-Path $script:StudioRoot 'assets\Wallpaper.jpg'
    if ($w.Wallpaper) { $h.Wallpaper = $w.Wallpaper } elseif ($w.UseDefaultWallpaper) { $h.UseDefaultWallpaper = $true } elseif (Test-Path -LiteralPath $dbWall) { $h.Wallpaper = $dbWall }
    if ($w.Brand) { $h.Brand = $w.Brand }
    if ($w.WifiProfile) { $h.WifiProfile = $w.WifiProfile } elseif ($w.WirelessConnect) { $h.WirelessConnect = $true }
    if ($P.Template.Add7Zip) { $h.Add7Zip = $true }
    $v = $w.Startup.Value
    switch ($w.Startup.Mode) {
        'Studio'      { $h.StartPSCommand = (Get-StudioStartCommand $P) }
        'OSDCloudGUI' {
            # Con -v2 o un modello forzato serve la riga di comando completa (Edit-OSDCloudWinPE ha solo -StartOSDCloudGUI)
            $g = $P.OSDCloudGUI
            if ($g.V2 -or $g.ComputerManufacturer -or $g.ComputerProduct) {
                $cmd = 'Start-OSDCloudGUI'
                if ($g.V2) { $cmd += ' -v2' }
                if ($g.ComputerManufacturer) { $cmd += " -ComputerManufacturer '$($g.ComputerManufacturer -replace "'", '')'" }
                if ($g.ComputerProduct) { $cmd += " -ComputerProduct '$($g.ComputerProduct -replace "'", '')'" }
                if ($w.Brand) { $cmd += " -BrandName '$($w.Brand -replace "'", '')'" }
                $h.StartPSCommand = $cmd
            } else { $h.StartOSDCloudGUI = $true }
        }
        'OSDCloud'    { $h.StartOSDCloud = [string]$v }
        'ZTI'         { $h.StartOSDCloud = (Get-StudioStartOSDCloudArgs $P -ZTI) }
        'OSDPad'      { $h.StartOSDPad = [string]$v }
        'URL'         { $h.StartURL = [string]$v }
        'Command'     { $h.StartPSCommand = [string]$v }
        'Startnet'    { $h.Startnet = [string]$v }
        'NewModule'   { $h.StartPSCommand = 'Deploy-OSDCloud' }
        'Live'        { $h.StartPSCommand = "Invoke-RestMethod 'https://deploy.osdcloud.live' | Invoke-Expression" }
        'LiveTest'    { $h.StartPSCommand = "Invoke-RestMethod 'https://test.osdcloud.live' | Invoke-Expression" }
        'Sandbox'     { $h.StartPSCommand = "Invoke-Expression (Invoke-RestMethod 'https://sandbox.osdcloud.com')" }
        'Azure'       { $h.StartPSCommand = 'Start-OSDCloudAzure' }
        'RecastCLI'   { $h.StartPSCommand = ('Start-RecastOSDCloudCLI ' + [string]$w.Startup.Value).Trim() }
        'CloudSecret' { $cs = $P.Tools.CloudSecret; $h.StartPSCommand = "Connect-AzAccount -UseDeviceAuthentication -ErrorAction Stop; Invoke-CloudSecret -VaultName $(ConvertTo-PSLiteral $cs.VaultName) -Name $(ConvertTo-PSLiteral $cs.Name)" }
    }
    if (-not $cd.Count) { return (Format-StudioCommand 'Edit-OSDCloudWinPE' $h) }
    # Driver WinPE dal cloud: un catalogo del produttore offline (URL vuoto) fa fallire Edit-OSDCloudWinPE
    # a meta' con l'immagine montata. Si controlla prima e si salta solo quel produttore.
    $h.CloudDriver = '__STUDIOCD__'
    $pre = @(
        "`$studioCd = @($((@($cd) | ForEach-Object { ConvertTo-PSLiteral ([string]$_) }) -join ','))"
        "if (`$studioCd -contains '*') { `$studioCd = @('Dell','HP','IntelNet','LenovoDock','Nutanix','Surface','USB','VMware','WiFi') }"
        "`$studioCdChk = @{ Dell = { Get-DellWinPEDriverPack }; HP = { Get-HpWinPEDriverPack }; IntelNet = { (Get-IntelEthernetDriverPack | Where-Object { `$_.OSArch -match 'x64' } | Select-Object -First 1).DriverUrl }; WiFi = { (Get-IntelWirelessDriverPack | Where-Object { `$_.OSArch -match 'x64' } | Select-Object -First 1).DriverUrl } }"
        "`$studioCd = @(`$studioCd | Where-Object { if (-not `$studioCdChk.ContainsKey(`$_)) { `$true } else { `$u = try { & `$studioCdChk[`$_] 3>`$null } catch { `$null }; if (`"`$u`" -match '^https?://') { `$true } else { Write-Warning `"Driver WinPE `$_ non disponibili ora (catalogo del produttore offline): saltati`"; `$false } } })"
    )
    $cmd = (Format-StudioCommand 'Edit-OSDCloudWinPE' $h).Replace("'__STUDIOCD__'", '$studioCd')
    ($pre + $cmd) -join "`r`n    "
}

# Parametri Start-OSDCloud in forma stringa (per -StartOSDCloud e per l'anteprima)
function Get-StudioStartOSDCloudArgs($P, [switch]$ZTI) {
    $o = $P.OS
    $a = @()
    if ($o.Source -eq 'CustomWim') { $a += '-FindImageFile'; $a += "-OSImageIndex $([int]$o.ImageIndex)" }
    elseif ($o.Source -eq 'Url') { $a += "-ImageFileUrl $(ConvertTo-PSLiteral $o.ImageFileUrl)"; $a += "-OSImageIndex $([int]$o.ImageIndex)" }
    else {
        $a += "-OSName $(ConvertTo-PSLiteral $o.Name)"; $a += "-OSEdition $(ConvertTo-PSLiteral $o.Edition)"; $a += "-OSLanguage $($o.Language)"; $a += "-OSActivation $($o.Activation)"
    }
    $d = $P.Rules.Deploy
    if ($d.Manufacturer) { $a += "-Manufacturer $(ConvertTo-PSLiteral $d.Manufacturer)" }
    if ($d.Product) { $a += "-Product $(ConvertTo-PSLiteral $d.Product)" }
    if ($ZTI -or $d.ZTI) { $a += '-ZTI' }
    if ($d.SkipAutopilot) { $a += '-SkipAutopilot' }
    if ($d.SkipODT) { $a += '-SkipODT' }
    if ($d.Firmware) { $a += '-Firmware' }
    if ($d.Screenshot) { $a += '-Screenshot' }
    if ($ZTI) { switch ($d.AfterInstall) { 'restart' { $a += '-Restart' } 'shutdown' { $a += '-Shutdown' } } }
    $a -join ' '
}

function Get-StudioIsoCommand($P) { "New-OSDCloudISO -WorkspacePath $(ConvertTo-PSLiteral $P.Workspace)`r`n" + (Get-StudioIsoCheck $P) }
# New-OSDCloudISO in caso di errore stampa solo un avviso e lascia l'ISO vecchia: si controlla la data
function Get-StudioIsoCheck($P) {
    "    `$studioIso = Get-Item $(ConvertTo-PSLiteral (Join-Path $P.Workspace 'OSDCloud.iso')) -ErrorAction SilentlyContinue`r`n" +
    "    if (-not `$studioIso -or `$studioIso.LastWriteTime -lt `$StudioJobStart) { throw ""ISO non creata (OSDCloud.iso assente o vecchia): controlla gli avvisi sopra. Se l'ISO e' collegata a una VM, scollegala."" }`r`n" +
    "    Write-Host (""ISO: {0} ({1:N1} GB)"" -f `$studioIso.FullName, (`$studioIso.Length / 1GB)) -ForegroundColor Green"
}
# Definizione di Get-StudioAdkStatus (Studio.Core) da mettere dentro i job, che girano in un processo separato
function Get-StudioAdkStatusText { "function Get-StudioWimBuild {" + ${function:Get-StudioWimBuild}.ToString() + "}`r`nfunction Get-StudioAdkStatus {" + ${function:Get-StudioAdkStatus}.ToString() + "}" }

# Installa Windows ADK + add-on WinPE nella versione piu' recente compatibile con il DISM di questo Windows (non
# l'ultima uscita: un ADK piu' nuovo di Windows fa perdere a WinPE i driver di avvio durante la build). Se c'e' un
# ADK incompatibile lo disinstalla prima. Log in un percorso corto: con quello predefinito di winget (oltre 260
# caratteri) un pacchetto dell'ADK non riesce a scrivere il suo log e fallisce con 0x80070057.
function Get-StudioAdkInstallScript {
    (Get-StudioAdkStatusText) + "`r`n" + @'
    $logDir = "$env:ProgramData\DeployBench\Logs"
    New-Item -ItemType Directory -Force $logDir | Out-Null
    Remove-Item "$logDir\adk*.log", "$logDir\winpe*.log" -Force -ErrorAction SilentlyContinue
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # winget scrive spinner (- \ | /) e barre di avanzamento: nel registro diventerebbero una riga ciascuno
    # (senza UTF-8 i caratteri delle barre diventano lettere a caso: si filtrano anche quelle e le righe "12 MB / 3 GB")
    try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
    $wgClean = { process { $l = "$_".Trim(); if ($l -and $l -notmatch '^[-\\|/]+$' -and $l -notmatch '[\u2580-\u259F]|\u00D4\u00FB|\d+(\.\d+)?\s*[KMG]i?B\s*/\s*\d' ) { $l } } }
    # Attende un processo mostrando ogni minuto che e' ancora in corso (l'add-on WinPE scarica ~3 GB senza scrivere nulla)
    function Wait-StudioProc($Proc, [string]$What) {
        $t0 = Get-Date
        while (-not $Proc.WaitForExit(60000)) { Write-Host ("  {0}: ancora in corso ({1} min). E' normale: scarica e installa alcuni GB." -f $What, [int]((Get-Date) - $t0).TotalMinutes) }
        $Proc.WaitForExit(); $Proc.ExitCode
    }
    # Download diretti Microsoft (pagina "Download and install the Windows ADK"), per build: usati senza winget
    # o quando winget non ha la versione giusta (l'add-on WinPE in winget esiste solo dalla 26100).
    $msLinks = [ordered]@{
        28000 = @(2337875, 2337681); 26100 = @(2289980, 2289981); 25398 = @(2243390, 2243391); 22621 = @(2196127, 2196224)
        20348 = @(2162950, 2163233); 19041 = @(2120254, 2120253); 17763 = @(2026036, 2022233)
    }
    $st = Get-StudioAdkStatus
    $hostB = $st.HostBuild
    Write-Host ("DISM di questo Windows: build $hostB. ADK installato: " + $(if ($st.AdkBuild) { "$($st.AdkVersion), WinPE build $($st.PeBuild)" } else { 'nessuno' }))

    $wg = $null
    $wgCmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($wgCmd) { try { $wv = [version](((& $wgCmd.Source --version) -replace '[^\d\.]', '')); if ($wv -ge [version]'1.6') { $wg = $wgCmd.Source } else { Write-Host "winget $wv troppo vecchio: uso il download diretto da Microsoft." } } catch {} }
    else { Write-Host "winget non disponibile (Windows Server/LTSC o account diverso): uso il download diretto da Microsoft." }

    # Blocca l'ADK sulla build compatibile: un "winget upgrade --all" (o Intune/WAU) lo porterebbe a una build piu'
    # nuova di Windows e tutte le build si fermerebbero. Restano possibili gli aggiornamenti della stessa build.
    function Set-AdkPin([int]$B) {
        if (-not $wg) { return }
        foreach ($id in 'Microsoft.WindowsADK', 'Microsoft.WindowsADK.WinPEAddon') {
            & $wg pin remove --id $id -e --source winget --disable-interactivity 2>$null | Out-Null
            & $wg pin add --id $id -e --source winget --version "10.1.$B.*" --accept-source-agreements --disable-interactivity 2>$null | Out-Null
        }
        Write-Host "ADK bloccato in winget sulla build $B (winget pin): gli aggiornamenti automatici non lo cambiano."
    }

    if ($st.AdkBuild -and $st.PeBuild -and $st.Compatible) {
        Write-Host "Windows ADK $($st.AdkVersion) e add-on WinPE gia' installati e compatibili con questo Windows." -ForegroundColor Green
        Set-AdkPin $st.AdkBuild
        $studioBrk = $false; break    # fine del job (esce dal ciclo del job senza segnalare errore)
    }

    # 1. Scelta della versione PRIMA di toccare l'ADK installato: build <= DISM di Windows, ADK e WinPE della stessa build
    function Get-WgVersions([string]$Id) { if (-not $wg) { return @() }; @(& $wg show --id $Id -e --versions --source winget --accept-source-agreements --disable-interactivity 2>$null | ForEach-Object { "$_".Trim() } | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' }) }
    $adkList = Get-WgVersions 'Microsoft.WindowsADK'
    $peList = Get-WgVersions 'Microsoft.WindowsADK.WinPEAddon'
    $keepAdk = $st.AdkBuild -and $st.AdkBuild -le $hostB      # ADK gia' compatibile: manca solo WinPE (o e' sbagliato)
    $wantB = if ($keepAdk) { $st.AdkBuild } else { @($msLinks.Keys | Where-Object { $_ -le $hostB })[0] }
    $wgAdk = @($adkList | Where-Object { ([version]$_).Build -eq $wantB } | Sort-Object { [version]$_ } -Descending)
    $wgPe = @($peList | Where-Object { ([version]$_).Build -eq $wantB } | Sort-Object { [version]$_ } -Descending)
    # stessa versione esatta per ADK e WinPE se possibile
    $pair = @($wgAdk | Where-Object { $wgPe -contains $_ })[0]
    $adkV = if ($pair) { $pair } else { $wgAdk[0] }
    $peV = if ($pair) { $pair } else { $wgPe[0] }
    $useWg = $wg -and $peV -and ($keepAdk -or $adkV)
    if (-not $wantB) { throw "Nessuna versione di Windows ADK compatibile con questo Windows (DISM build $hostB)." }
    if (-not $useWg -and -not $msLinks.Contains($wantB)) { throw "Windows ADK per la build $wantB non disponibile ne' in winget ne' tra i download Microsoft noti." }
    Write-Host ("Versione scelta: build $wantB " + $(if ($useWg) { "via winget (ADK $(if ($keepAdk) { 'gia'' presente' } else { $adkV }), WinPE $peV)" } else { "via download diretto Microsoft" }))

    # 2. Download e verifica (solo download diretto): firma Microsoft valida e build attesa, PRIMA di disinstallare
    $setup = @{}
    if (-not $useWg) {
        $dl = "$env:ProgramData\DeployBench\Setup\$wantB"; New-Item -ItemType Directory -Force $dl | Out-Null
        $files = [ordered]@{}; if (-not $keepAdk) { $files['adksetup.exe'] = $msLinks[$wantB][0] }; $files['adkwinpesetup.exe'] = $msLinks[$wantB][1]
        foreach ($f in $files.Keys) {
            $out = Join-Path $dl $f
            Write-Host "Download di $f (build $wantB) da Microsoft..." -ForegroundColor Cyan
            try { Invoke-WebRequest "https://go.microsoft.com/fwlink/?linkid=$($files[$f])" -OutFile $out -UseBasicParsing -ErrorAction Stop }
            catch { throw "Download di $f non riuscito: $($_.Exception.Message). Controlla la connessione/proxy o installa l'ADK build $wantB a mano." }
            $sig = Get-AuthenticodeSignature $out
            if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { Remove-Item $out -Force; throw "$f scaricato non ha una firma Microsoft valida: non lo eseguo." }
            $fb = (Get-Item $out).VersionInfo.FileBuildPart
            if ($fb -ne $wantB) { Remove-Item $out -Force; throw "$f scaricato e' della build $fb invece di $wantB (il link Microsoft e' cambiato): installa l'ADK build $wantB a mano." }
            $setup[$f] = $out
        }
    }

    # 3. Disinstallazione di cio' che e' incompatibile (WinPE prima dell'ADK). Senza winget o se winget non lo trova:
    #    il programma di installazione in cache (BundleCachePath), che non dipende dalla lingua di Windows.
    function Remove-AdkPart([string]$Id, [string]$Exe) {
        if ($wg) { & $wg uninstall --id $Id -e --source winget --accept-source-agreements --disable-interactivity 2>$null | & $wgClean | Out-Host }
        $keys = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
        foreach ($k in @(Get-ChildItem $keys -ErrorAction SilentlyContinue | ForEach-Object { Get-ItemProperty $_.PSPath } | Where-Object { $_.BundleCachePath -and (Split-Path $_.BundleCachePath -Leaf) -eq $Exe })) {
            if (Test-Path $k.BundleCachePath) { Write-Host "Disinstallazione $Exe $($k.DisplayVersion)..."; Start-Process $k.BundleCachePath -ArgumentList '/uninstall /quiet /norestart' -Wait }
        }
    }
    $peBad = $st.PeBuild -and ($st.PeBuild -gt $hostB -or $st.PeBuild -ne $wantB)
    if ($peBad -or ($st.AdkBuild -and -not $keepAdk)) {
        Write-Host "Rimozione dell'ADK/WinPE non compatibile (prima l'add-on WinPE)." -ForegroundColor Yellow
        if ($wg) { foreach ($id in 'Microsoft.WindowsADK', 'Microsoft.WindowsADK.WinPEAddon') { & $wg pin remove --id $id -e --source winget --disable-interactivity 2>$null | Out-Null } }
        Remove-AdkPart 'Microsoft.WindowsADK.WinPEAddon' 'adkwinpesetup.exe'
        if (-not $keepAdk) { Remove-AdkPart 'Microsoft.WindowsADK' 'adksetup.exe' }
        $st = Get-StudioAdkStatus
        if ($st.PeBuild -or (-not $keepAdk -and $st.AdkBuild)) { throw "Disinstallazione dell'ADK non riuscita: toglilo da Impostazioni > App (Windows Assessment and Deployment Kit e i suoi componenti WinPE), riavvia e riprova." }
    }

    # 4. Installazione
    if ($useWg) {
        $todo = @(); if (-not $keepAdk) { $todo += @{ Id = 'Microsoft.WindowsADK'; V = $adkV; Log = 'adk.log' } }; $todo += @{ Id = 'Microsoft.WindowsADK.WinPEAddon'; V = $peV; Log = 'winpe.log' }
        foreach ($pkg in $todo) {
            Write-Host "`r`nInstallazione $($pkg.Id) $($pkg.V) (alcuni minuti)..." -ForegroundColor Cyan
            $wOut = "$logDir\winget-$($pkg.Log)"
            $pr = Start-Process $wg -ArgumentList "install --id $($pkg.Id) -e --version $($pkg.V) --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity --log `"$logDir\$($pkg.Log)`"" -NoNewWindow -PassThru -RedirectStandardOutput $wOut
            $code = Wait-StudioProc $pr $pkg.Id
            if (Test-Path $wOut) { Get-Content $wOut -Encoding UTF8 | & $wgClean | Out-Host }
            if ($code -ne 0) { Write-Host "winget: codice $code" -ForegroundColor Yellow }
        }
    } else {
        if ($setup['adksetup.exe']) {
            Write-Host "`r`nInstallazione Windows ADK (Deployment Tools e USMT, alcuni minuti)..." -ForegroundColor Cyan
            $pr = Start-Process $setup['adksetup.exe'] -ArgumentList "/quiet /norestart /ceip off /features OptionId.DeploymentTools OptionId.UserStateMigrationTool /log `"$logDir\adk.log`"" -PassThru
            $code = Wait-StudioProc $pr 'Windows ADK'; if ($code -notin 0, 3010, 1641) { Write-Host "adksetup: codice $code" -ForegroundColor Yellow }
        }
        Write-Host "`r`nInstallazione add-on WinPE (alcuni minuti)..." -ForegroundColor Cyan
        $pr = Start-Process $setup['adkwinpesetup.exe'] -ArgumentList "/quiet /norestart /ceip off /features OptionId.WindowsPreinstallationEnvironment /log `"$logDir\winpe.log`"" -PassThru
        $code = Wait-StudioProc $pr 'Add-on WinPE'; if ($code -notin 0, 3010, 1641) { Write-Host "adkwinpesetup: codice $code" -ForegroundColor Yellow }
    }

    # 5. Verifica e blocco della versione
    $st = Get-StudioAdkStatus
    if ($st.AdkBuild -and $st.PeBuild -and $st.Compatible) {
        Write-Host "Windows ADK $($st.AdkVersion) e add-on WinPE installati (compatibili con questo Windows)." -ForegroundColor Green
        Set-AdkPin $st.AdkBuild
    }
    elseif (Select-String -Path "$logDir\adk*.log", "$logDir\winpe*.log" -Pattern '0x80070005' -Quiet -ErrorAction SilentlyContinue) {
        throw "Installazione bloccata da componenti dell'ADK precedente ancora in uso (accesso negato). Riavvia il PC e premi di nuovo 'Installa Windows ADK'."
    } else { throw "Installazione incompleta (ADK build $($st.AdkBuild), WinPE build $($st.PeBuild)). Log in $logDir" }
'@
}

# Prima di creare o modificare WinPE: ADK compatibile con il DISM di Windows (vedi Get-StudioAdkStatus)
function Get-StudioAdkGuard {
    (Get-StudioAdkStatusText) + "`r`n" + @'
    $studioAdk = Get-StudioAdkStatus
    if (-not $studioAdk.Compatible) { throw ("Windows ADK $($studioAdk.AdkVersion) (WinPE build $($studioAdk.PeBuild)) e' piu' nuovo del DISM di questo Windows (build $($studioAdk.HostBuild)): " + "modificandolo WinPE perde i suoi driver di avvio e la chiavetta non parte (0xc000000f). In Prerequisiti premi 'Installa Windows ADK': installa la versione compatibile.") }
    # boot.wim creato con un ADK piu' nuovo di Windows (template o workspace di prima)
    function Test-StudioWimTooNew([string]$Path) { if (-not (Test-Path $Path)) { return $false }; (Get-StudioWimBuild $Path) -gt $studioAdk.HostBuild }
'@
}

# Controllo finale del WinPE: nessun driver (.sys di System32\drivers) del WinPE di partenza deve sparire durante la
# build. Con un ADK piu' nuovo di Windows, aggiungendo driver spariscono quelli di avvio di WinPE e la chiavetta si
# ferma con 0xc000000f. Riferimento: il boot.wim del template (workspace creato dal template) oppure il boot.wim del
# workspace prima di Edit-OSDCloudWinPE. Nessun accesso al registro dell'immagine. Se manca qualcosa le ISO vengono
# rinominate in .non-valida e il job fallisce.
function Get-StudioPeSysFn {
    @'
    function Get-StudioPeSys([string]$Wim) {
        $m = Join-Path $env:TEMP ('StudioPE' + (Get-Random))
        New-Item -ItemType Directory $m | Out-Null
        try {
            Mount-WindowsImage -ImagePath $Wim -Index 1 -Path $m -ReadOnly | Out-Null
            @(Get-ChildItem "$m\Windows\System32\drivers" -Filter *.sys | ForEach-Object { $_.Name.ToLower() })
        } finally {
            Dismount-WindowsImage -Path $m -Discard -ErrorAction SilentlyContinue | Out-Null
            Remove-Item $m -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
'@
}
# Prima di Edit-OSDCloudWinPE: elenco di riferimento
function Get-StudioPeSnapshot($P) {
    $wim = ConvertTo-PSLiteral (Join-Path $P.Workspace 'Media\sources\boot.wim')
    (Get-StudioPeSysFn) + "`r`n" + @"
    `$studioPeRef = @(); `$studioPeRefName = ''
    try {
        `$studioTplWim = if ($(if ($P.WorkspaceSource.Mode -eq 'Template') { '$true' } else { '$false' })) { `$t = try { Get-OSDCloudTemplate 3>`$null } catch { `$null }; if (`$t) { Join-Path `$t 'Media\sources\boot.wim' } }
        if (`$studioTplWim -and (Test-Path `$studioTplWim)) { `$studioPeRef = Get-StudioPeSys `$studioTplWim; `$studioPeRefName = 'template' }
        elseif (Test-Path $wim) { `$studioPeRef = Get-StudioPeSys $wim; `$studioPeRefName = 'WinPE prima della modifica' }
    } catch { Write-Warning "Elenco driver di riferimento non letto: `$(`$_.Exception.Message)" }
"@
}
function Get-StudioWinPECheck($P) {
    $wim = ConvertTo-PSLiteral (Join-Path $P.Workspace 'Media\sources\boot.wim')
    $ws = ConvertTo-PSLiteral $P.Workspace
    @"
    if (`$studioPeRef.Count) {
        Write-Host 'Controllo del WinPE (driver di avvio)...' -ForegroundColor Cyan
        `$studioPeNow = Get-StudioPeSys $wim
        `$studioPeMiss = @(`$studioPeRef | Where-Object { `$studioPeNow -notcontains `$_ })
        if (`$studioPeMiss.Count) {
            foreach (`$i in @(Get-ChildItem $ws -Filter *.iso -ErrorAction SilentlyContinue)) { Move-Item -LiteralPath `$i.FullName (`$i.FullName + '.non-valida') -Force }
            throw ("WinPE rovinato: rispetto al `$studioPeRefName mancano `$(`$studioPeMiss.Count) driver (" + ((`$studioPeMiss | Select-Object -First 6) -join ', ') + "...). La chiavetta non partirebbe (0xc000000f): le ISO sono state rinominate in .non-valida. Di solito succede con un ADK piu' nuovo di Windows: controlla Prerequisiti e rifai la Build.")
        }
        Write-Host "WinPE controllato: `$(`$studioPeNow.Count) driver, nessuno perso rispetto al `$studioPeRefName." -ForegroundColor Green
    } else { Write-Warning 'Controllo del WinPE saltato: elenco driver di riferimento non disponibile.' }
"@
}

# Prima di Edit-OSDCloudWinPE: se il boot.wim del workspace e' stato creato con un ADK piu' nuovo, lo si riprende dal
# template (New-OSDCloudWorkspace) e, se anche quello e' troppo nuovo, ci si ferma.
function Get-StudioWsWimCheck($P) {
    $wim = ConvertTo-PSLiteral (Join-Path $P.Workspace 'Media\sources\boot.wim')
    @(
        "    if (Test-StudioWimTooNew $wim) {"
        "        Write-Warning 'Il WinPE del workspace e'' stato creato con un ADK piu'' nuovo di questo Windows: lo riprendo dal template'"
        ($(Get-StudioWorkspaceCommand $P) -split "`r?`n" | ForEach-Object { "        $_" }) -join "`r`n"
        "        if (Test-StudioWimTooNew $wim) { throw 'Il WinPE del template e'' di una versione piu'' nuova di questo Windows: ricrealo (Build completa con il template) dopo aver installato l''ADK compatibile.' }"
        "    }"
    ) -join "`r`n"
}

function Get-StudioVMCommand($P) {
    $v = $P.VM
    $h = [ordered]@{
        CheckpointVM = [bool]$v.CheckpointVM; Generation = [uint16]$v.Generation; MemoryStartupGB = [uint16]$v.MemoryStartupGB
        NamePrefix = $v.NamePrefix; ProcessorCount = [uint16]$v.ProcessorCount; StartVM = [bool]$v.StartVM
        SwitchName = $v.SwitchName; VHDSizeGB = [uint16]$v.VHDSizeGB
    }
    "Set-OSDCloudWorkspace -WorkspacePath $(ConvertTo-PSLiteral $P.Workspace)`r`n" + (Format-StudioCommand 'New-OSDCloudVM' $h)
}

# ---------------------------------------------------------------- IdentificaPC.exe
# Piccolo exe (tools\PcId.cs) che mostra l'ID del modello, il seriale e l'UUID; legge l'SMBIOS, funziona anche in WinPE.
# Compilato con il csc.exe di .NET Framework gia' presente in Windows, una volta sola (ricompilato se il sorgente cambia).
function Get-StudioPcIdExe {
    $src = Join-Path $script:StudioRoot 'tools\PcId.cs'
    if (-not (Test-Path $src)) { return $null }
    $dirs = @((Join-Path $env:ProgramData 'DeployBench\Bin'), (Join-Path $env:TEMP 'DeployBench\Bin'))
    foreach ($d in $dirs) {
        $exe = Join-Path $d 'IdentificaPC.exe'
        if ((Test-Path $exe) -and (Get-Item $exe).LastWriteTime -ge (Get-Item $src).LastWriteTime) { return $exe }
    }
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
    if (-not (Test-Path $csc)) { return $null }
    $v4 = ((([string]$script:StudioVersion).Split('.') + @('0', '0', '0', '0'))[0..3]) -join '.'
    $ico = Join-Path $script:StudioRoot 'assets\DeployBench.ico'
    foreach ($d in $dirs) {
        try {
            New-Item -ItemType Directory -Force $d -ErrorAction Stop | Out-Null
            $tmpSrc = Join-Path $d 'PcId.cs'
            [IO.File]::WriteAllText($tmpSrc, ([IO.File]::ReadAllText($src)).Replace('%VERSION%', $v4))
            $exe = Join-Path $d 'IdentificaPC.exe'
            $a = @('/nologo', '/target:winexe', '/optimize+', '/platform:anycpu', "/out:$exe", '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll')
            if (Test-Path $ico) { $a += "/win32icon:$ico" }
            $out = & $csc @a $tmpSrc 2>&1
            Remove-Item $tmpSrc -Force -ErrorAction SilentlyContinue
            if ($LASTEXITCODE -eq 0 -and (Test-Path $exe)) { return $exe }
            Write-Verbose ($out -join "`n")
        } catch { Write-Verbose $_.Exception.Message }
    }
    $null
}

# ---------------------------------------------------------------- Payload / configurazione del workspace# Scrive in <workspace>\Config tutto cio' che serve al deploy: script Studio, Deploy.json, Apps.json,
# Autopilot, OSDCloudGUI, script personalizzati. La build copia tutto in Media\OSDCloud, quindi nell'ISO.
# Spazio che un'app occupera' (MB), per il wizard: il valore scritto a mano in "Spazio (GB)", altrimenti quanto pesa la
# sua cartella in Apps (installer + librerie che ci sono dentro). Una stima: gli installer compressi occupano di piu'.
function Get-StudioAppSizeMB([string]$Ws, $App) {
    $g = 0.0; $t = ([string]$App.SizeGB).Trim().Replace(',', '.')
    if ($t -and [double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$g) -and $g -gt 0) { return [int][math]::Ceiling($g * 1024) }
    $f = ([string]$App.Folder).Trim('\', ' '); if (-not $f) { $f = Split-Path ([string]$App.Check) -Parent }
    $p = if ($f) { Join-Path $Ws "Apps\$f" } else { Join-Path $Ws ("Apps\" + [string]$App.Check) }
    $b = (Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if (-not $b -and (Test-Path -LiteralPath $p -PathType Leaf)) { $b = (Get-Item -LiteralPath $p).Length }
    [int][math]::Ceiling([double]$b / 1MB)
}

function Sync-StudioWorkspace($P) {
    $ws = $P.Workspace
    $log = New-Object System.Collections.ArrayList
    $payload = Join-Path $script:StudioRoot 'payload'
    $cfg = Join-Path $ws 'Config'
    foreach ($d in 'Config\Studio', 'Config\Scripts\SetupComplete', 'Config\Scripts\Shutdown', 'Config\Scripts\StartNet', 'Config\Scripts\Steps', 'Config\AutopilotJSON', 'Apps', 'Drivers', 'OS', 'DriverPacks', 'Automate') {
        New-Item -ItemType Directory -Force (Join-Path $ws $d) | Out-Null
    }
    $useStudio = ($P.WinPE.Startup.Mode -eq 'Studio')

    # script Studio (WinPE + primo avvio)
    Copy-Item "$payload\Studio\*" "$cfg\Studio" -Recurse -Force
    [void]$log.Add("Script Studio copiati in Config\Studio")
    # IdentificaPC.exe: in Config\Studio (WinPE) e nella radice della chiavetta (sotto)
    $pcId = Get-StudioPcIdExe
    if ($pcId) { Copy-Item $pcId "$cfg\Studio\IdentificaPC.exe" -Force; [void]$log.Add("IdentificaPC.exe copiato in Config\Studio") }
    else { [void]$log.Add("IdentificaPC.exe non creato (csc.exe di .NET Framework non trovato)") }
    $sc = "$cfg\Scripts\SetupComplete"
    if ($useStudio) {
        Copy-Item "$payload\Scripts\SetupComplete\*" $sc -Recurse -Force
        Copy-Item "$payload\Scripts\Shutdown\*" "$cfg\Scripts\Shutdown" -Recurse -Force
        [void]$log.Add("SetupComplete e Shutdown di DeployBench copiati")
    } else {
        foreach ($f in @(Get-ChildItem "$payload\Scripts\SetupComplete" -File -ErrorAction SilentlyContinue)) {
            $t = Join-Path $sc $f.Name
            if (Test-Path -LiteralPath $t) { $park = Join-Path $ws 'Script-non-usati\SetupComplete'; New-Item -ItemType Directory -Force $park | Out-Null; Move-Item -LiteralPath $t (Join-Path $park $f.Name) -Force; [void]$log.Add("SetupComplete di DeployBench tolto: $($f.Name)") }
        }
    }

    # Deploy.json: regole + scelte del progetto lette dal wizard in WinPE
    # Nome e versione dell'immagine personalizzata (mostrati nel wizard come "Windows 11 Pro 10.0.x")
    $osInfo = [ordered]@{}; foreach ($k in $P.OS.Keys) { $osInfo[$k] = $P.OS[$k] }
    if ($P.OS.Source -eq 'CustomWim' -and $P.OS.CustomWim) {
        $wimPath = Join-Path $ws $P.OS.CustomWim
        if (Test-Path $wimPath) { try { $img = Get-WindowsImage -ImagePath $wimPath -Index ([int]$P.OS.ImageIndex) -ErrorAction Stop; $osInfo.ImageName = $img.ImageName; $osInfo.ImageVersion = [string]$img.Version } catch {} }
    }
    $deploy = [ordered]@{
        Studio = $script:StudioVersion; Project = $P.Name; Created = (Get-Date -Format s)
        # Lingua di DeployBench: wizard, finestra delle app e messaggi sui PC (payload\Studio\Lang-en.json)
        Language = $(if ($script:Lang -eq 'en') { 'en' } else { 'it' })
        Rules = $P.Rules; OS = $osInfo; Media = [ordered]@{ ExternalLogs = [bool]$P.Media.ExternalLogs }; Drivers = [ordered]@{ InjectInWinPE = $P.Drivers.InjectInWinPE; Firmware = $P.Drivers.Firmware }
        Autopilot = [ordered]@{ Profiles = @($P.Autopilot.Profiles); OOBE = [bool]$P.Autopilot.OOBE.Enabled; OOBEName = $(if (($n = (([string]$P.Autopilot.OOBE.Name) -replace '[^A-Za-z0-9 _-]', '').Trim())) { $n } else { 'Studio' }); Hash = $P.Autopilot.Hash }
        TaskSequences = @($P.TaskSequences | Where-Object { $_ -and $_.Enabled }); TaskSteps = @($P.TaskSteps | Where-Object { $_ -and $_.Enabled }); ScriptConditions = $(if ($P.ScriptConditions) { $P.ScriptConditions } else { [ordered]@{} }); ScriptOrder = $(if ($P.ScriptOrder) { $P.ScriptOrder } else { [ordered]@{} }); ScriptSeq = $($m = [ordered]@{}; foreach ($ph in 'SetupComplete', 'Desktop') { $i = 0; foreach ($sp in @(Get-StudioScriptList $P $ph)) { $m["$ph/$(Split-Path $sp -Leaf)"] = ++$i } }; $m); ScriptNoConsole = $(if ($P.ScriptNoConsole) { $P.ScriptNoConsole } else { [ordered]@{} })
        SelectionProfiles = @($P.SelectionProfiles); OperatingSystems = @($P.OperatingSystems)
        DomainJoin = [ordered]@{ Mode = $P.DomainJoin.Mode; Domain = $P.DomainJoin.Domain; OU = $P.DomainJoin.OU; Account = $P.DomainJoin.Account }
        UserState = $P.UserState; Capture = $P.Capture; Monitoring = $P.Monitoring
        Share = [ordered]@{ Enabled = [bool]$P.Share.Enabled; Unc = $P.Share.Unc }
    }
    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText("$cfg\Studio\Deploy.json", ($deploy | ConvertTo-Json -Depth 10), $utf8)
    $apps = [ordered]@{ Version = (Get-Date -Format 'yyyy.MM.dd-HHmm'); Apps = @($P.Apps | ForEach-Object {
        [ordered]@{ Order = [int]$_.Order; Id = $_.Id; Name = $_.Name; Folder = $_.Folder; Check = $_.Check; Type = $_.Type; Args = $_.Args; TimeoutMin = [int]$_.TimeoutMin; Soft = [bool]$_.Soft; Default = [bool]$_.Default; Group = [string]$_.Group; DestAsk = [bool]$_.DestAsk; DestPath = [string]$_.DestPath; SizeGB = [string]$_.SizeGB; SizeMB = (Get-StudioAppSizeMB $ws $_); Verify = [string]$_.Verify; ShowWindow = [bool]$_.ShowWindow }
    }) }
    [IO.File]::WriteAllText("$cfg\Apps.json", ($apps | ConvertTo-Json -Depth 6), $utf8)
    [void]$log.Add("Deploy.json e Apps.json ($(@($P.Apps).Count) app) scritti")

    # Script personalizzati (copiati dalle sorgenti indicate nel progetto). Nelle cartelle delle fasi restano solo
    # gli script dell'elenco: gli altri verrebbero eseguiti lo stesso, quindi si spostano in <workspace>\Script-non-usati.
    $map = Get-StudioScriptDirs
    foreach ($k in $map.Keys) {
        $dest = Join-Path $cfg $map[$k]
        $keep = @(foreach ($s in @($P.Scripts[$k])) { if ($s) { Split-Path (Resolve-StudioPath $P $s) -Leaf } })
        if ($k -eq 'Shutdown' -and $useStudio) { $keep += @(Get-ChildItem "$payload\Scripts\Shutdown" -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) }
        foreach ($f in @(Get-ChildItem $dest -File -ErrorAction SilentlyContinue | Where-Object { ($_.Extension -match '^\.(ps1|cmd|bat|exe|vbs)$' -and $keep -notcontains $_.Name) -or ($_.Extension -eq '.off' -and $keep -notcontains $_.BaseName) })) {
            $park = Join-Path $ws "Script-non-usati\$k"
            New-Item -ItemType Directory -Force $park | Out-Null
            Move-Item -LiteralPath $f.FullName (Join-Path $park $f.Name) -Force
            [void]$log.Add("Script $k`: $($f.Name) non e' nell'elenco, spostato in Script-non-usati\$k")
        }
        $inWs = New-Object System.Collections.Generic.List[string]   # elenco aggiornato: le copie nel workspace
        foreach ($s in @($P.Scripts[$k])) {
            if (-not $s) { continue }
            $orig = $s; $s = Resolve-StudioPath $P $s
            $inWs.Add($(if ((Test-Path $s) -and ((Split-Path $s -Parent).TrimEnd('\') -ne $dest.TrimEnd('\'))) { Join-Path $dest (Split-Path $s -Leaf) } else { $orig }))
            if ((Test-Path $s) -and ((Split-Path $s -Parent).TrimEnd('\') -eq $dest.TrimEnd('\'))) { [void]$log.Add("Script $k`: $(Split-Path $s -Leaf) (gia' nel workspace)") }
            elseif (Test-Path $s) { New-Item -ItemType Directory -Force $dest | Out-Null; Copy-Item $s $dest -Force; [void]$log.Add("Script $k`: $(Split-Path $s -Leaf) copiato nel workspace (ora l'elenco punta alla copia in Config)") }
            elseif (Test-Path -LiteralPath (Join-Path $dest ((Split-Path $s -Leaf) + '.off'))) { }   # spento: il ciclo qui sotto lo tiene .off o lo riattiva
            else { [void]$log.Add("ATTENZIONE: script $k non trovato: $s") }
        }
        $P.Scripts[$k] = @($inWs)
        # Spenti nella pagina Script: rinominati <nome>.off (non vengono eseguiti); riaccesi: tornano col nome giusto
        foreach ($s in @($P.Scripts[$k])) {
            if (-not $s) { continue }
            $leaf = Split-Path $s -Leaf; $on = Join-Path $dest $leaf; $off = "$on.off"
            $dis = $P.ScriptDisabled -is [System.Collections.IDictionary] -and $P.ScriptDisabled.Contains("$k/$leaf") -and $P.ScriptDisabled["$k/$leaf"]
            if ($dis -and (Test-Path -LiteralPath $on)) { Move-Item -LiteralPath $on $off -Force; [void]$log.Add("Script $k`: $leaf spento (non verra' eseguito)") }
            elseif (-not $dis -and -not (Test-Path -LiteralPath $on) -and (Test-Path -LiteralPath $off)) { Move-Item -LiteralPath $off $on -Force; [void]$log.Add("Script $k`: $leaf riattivato") }
        }
    }

    # OSDCloud GUI: default in Automate\Start-OSDCloudGUI.json
    $guiFile = Join-Path $ws 'Automate\Start-OSDCloudGUI.json'
    if ($P.OSDCloudGUI.Enabled) {
        $g = [ordered]@{}
        foreach ($k in $P.OSDCloudGUI.Keys) { if ($k -ne 'Enabled') { $g[$k] = $P.OSDCloudGUI[$k] } }
        [IO.File]::WriteAllText($guiFile, ($g | ConvertTo-Json -Depth 4), $utf8)
        [void]$log.Add("Automate\Start-OSDCloudGUI.json scritto")
    } elseif (Test-Path $guiFile) { Remove-Item $guiFile -Force; [void]$log.Add("Automate\Start-OSDCloudGUI.json rimosso") }

    # OOBEDeploy
    $oobeDir = Join-Path $cfg 'OOBEDeploy'
    if ($P.OOBEDeploy.Enabled) {
        New-Item -ItemType Directory -Force $oobeDir | Out-Null
        $o = [ordered]@{
            Autopilot = @{ Enable = [bool]$P.OOBEDeploy.Autopilot }
            AddNetFX3 = @{ Enable = [bool]$P.OOBEDeploy.AddNetFX3 }; AddRSAT = @{ Enable = [bool]$P.OOBEDeploy.AddRSAT }
            RemoveAppx = @($P.OOBEDeploy.RemoveAppx); UpdateDrivers = @{ Enable = [bool]$P.OOBEDeploy.UpdateDrivers }
            UpdateWindows = @{ Enable = [bool]$P.OOBEDeploy.UpdateWindows }
            SetEdition = $P.OOBEDeploy.SetEdition; ProductKey = $P.OOBEDeploy.ProductKey
        }
        [IO.File]::WriteAllText("$oobeDir\OSDeploy.OOBEDeploy.json", ($o | ConvertTo-Json -Depth 4), $utf8)
        [void]$log.Add("Config\OOBEDeploy\OSDeploy.OOBEDeploy.json scritto")
    }
    # AutopilotOOBE: Config\AutopilotOOBE\<Name>.json (OSDCloud lo copia in C:\ProgramData\OSDeploy\OSDeploy.AutopilotOOBE.json)
    $apoDir = Join-Path $cfg 'AutopilotOOBE'
    $apo = $P.Autopilot.OOBE
    $apoName = (([string]$apo.Name) -replace '[^A-Za-z0-9 _-]', '').Trim(); if (-not $apoName) { $apoName = 'Studio' }
    if ($apo.Enabled) {
        New-Item -ItemType Directory -Force $apoDir | Out-Null
        $j = [ordered]@{ Assign = @{ IsPresent = [bool]$apo.Assign }; Title = $apo.Title; PostAction = $apo.PostAction; Run = $apo.Run }
        if ($apo.GroupTag) { $j.GroupTag = $apo.GroupTag }
        if (@($apo.GroupTagOptions | Where-Object { $_ }).Count) { $j.GroupTagOptions = @($apo.GroupTagOptions | Where-Object { $_ }) }
        if ($apo.AddToGroup) { $j.AddToGroup = $apo.AddToGroup }
        if (@($apo.AddToGroupOptions | Where-Object { $_ }).Count) { $j.AddToGroupOptions = @($apo.AddToGroupOptions | Where-Object { $_ }) }
        if ($apo.AssignedUser) { $j.AssignedUserExample = 'utente@contoso.com' }
        if ($apo.AssignedComputerName) { $j.AssignedComputerNameExample = 'PC-0001' }
        if ($apo.Docs) { $j.Docs = $apo.Docs }
        if (@($apo.Hidden | Where-Object { $_ }).Count) { $j.Hidden = @($apo.Hidden | Where-Object { $_ }) }
        [IO.File]::WriteAllText("$apoDir\$apoName.json", ($j | ConvertTo-Json -Depth 4), $utf8)
        [void]$log.Add("Config\AutopilotOOBE\$apoName.json scritto")
    } elseif (Test-Path "$apoDir\$apoName.json") { Remove-Item "$apoDir\$apoName.json" -Force; [void]$log.Add("Config\AutopilotOOBE\$apoName.json rimosso") }

    if (-not $useStudio) { [void]$log.Add("Avvio WinPE '$($P.WinPE.Startup.Mode)': il wizard di DeployBench non verra' avviato (script copiati comunque)") }

    # Configurazione (e contenuti) nel supporto di avvio Media\OSDCloud: l'ISO e la chiavetta fatta con Rufus sono autosufficienti
    $media = Join-Path $ws 'Media'
    if (Test-Path "$media\sources\boot.wim") {
        $mo = Join-Path $media 'OSDCloud'
        $sets = Get-StudioMediaSets $P
        foreach ($d in $sets) {
            if (Test-Path "$ws\$d") {
                $null = robocopy "$ws\$d" "$mo\$d" *.* /mir /ndl /njh /njs /np /r:1 /w:1
                if ($LASTEXITCODE -ge 8) { [void]$log.Add("ERRORE: Media\OSDCloud\$d non aggiornato (file in uso?): rifai la sincronizzazione") } else { [void]$log.Add("Media\OSDCloud\$d aggiornato") }
            }
        }
        foreach ($d in $script:StudioMediaAllSets | Where-Object { $_ -notin $sets }) {
            if (Test-Path "$mo\$d") { Remove-Item "$mo\$d" -Recurse -Force; [void]$log.Add("Media\OSDCloud\$d rimosso") }
        }
        if ($pcId) { Copy-Item $pcId "$media\IdentificaPC.exe" -Force }
        if ($P.Media.ExternalLogs) { New-Item -ItemType Directory -Force "$media\OSDCloudLogs" | Out-Null; Set-Content "$media\OSDCloudLogs\LEGGIMI.txt" 'Log dei PC per numero di serie (scritti in WinPE).' }
        elseif (Test-Path "$media\OSDCloudLogs") { Remove-Item "$media\OSDCloudLogs" -Recurse -Force }
    }
    Export-StudioProject $P
    return $log
}

# ---------------------------------------------------------------- Job
function Get-StudioJobDir($P) { $d = Join-Path $P.Workspace 'Logs\Studio'; New-Item -ItemType Directory -Force $d | Out-Null; $d }

# Avvia un job: Body e' codice PowerShell. Ritorna l'oggetto job (Process, Log, Name).
function Start-StudioJob($P, [string]$Name, [string]$Body, [switch]$NeedsOSD, [switch]$KeepOpen) {
    $dir = if ($P -and $P.Workspace) { Get-StudioJobDir $P } else { $d = Join-Path $env:TEMP 'DeployBench'; New-Item -ItemType Directory -Force $d | Out-Null; $d }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $safe = ($Name -replace '[^A-Za-z0-9]+', '-').Trim('-')
    $script = Join-Path $dir "$stamp-$safe.ps1"
    $log = Join-Path $dir "$stamp-$safe.log"
    $done = "$log.exit"
    $pre = if ($NeedsOSD) { "Import-Module OSD -Force -ErrorAction Stop -WarningAction SilentlyContinue" } else { "" }
    $text = @"
`$ErrorActionPreference = 'Stop'
`$ProgressPreference = 'SilentlyContinue'
`$Host.UI.RawUI.WindowTitle = 'DeployBench - $($Name.Replace("'", "''"))'
Start-Transcript -LiteralPath '$($log.Replace("'", "''"))' -Force | Out-Null
`$code = 0
`$StudioJobStart = Get-Date
try {
    Write-Host '=== $($Name.Replace("'", "''")) ===' -ForegroundColor Cyan
    $pre
    # Alcune funzioni di OSD si fermano con "Break" (ADK mancante, template assente, ISO non creata...): senza un
    # ciclo intorno lo script finirebbe con codice 0 come se fosse riuscito. Il ciclo lo ferma e si segnala l'errore.
    `$studioBrk = `$true
    foreach (`$studioOnce in 1) {
$Body
        `$studioBrk = `$false
    }
    if (`$studioBrk) { throw "OSD si e' interrotto prima della fine (vedi gli avvisi sopra): operazione NON completata." }
    Write-Host ''
    Write-Host 'Operazione completata.' -ForegroundColor Green
} catch {
    `$code = 1
    Write-Host ''
    Write-Host ("ERRORE: " + `$_.Exception.Message) -ForegroundColor Red
    Write-Host `$_.ScriptStackTrace -ForegroundColor DarkGray
} finally {
    # Immagini WIM rimaste montate da un'operazione fallita: smontate senza salvare (altrimenti bloccano i giri dopo)
    if (`$code -ne 0) {
        try {
            foreach (`$mi in @(Get-WindowsImage -Mounted -ErrorAction Stop)) {
                if (`$mi.ImagePath -like '*\OSDCloud\*' -or `$mi.ImagePath -like '$($(if ($P -and $P.Workspace) { $P.Workspace } else { '?' }).Replace("'", "''"))\*' -or `$mi.Path -like "`$env:TEMP\Mount*") {
                    Write-Host "Smonto l'immagine rimasta montata: `$(`$mi.ImagePath)" -ForegroundColor Yellow
                    Dismount-WindowsImage -Path `$mi.Path -Discard -ErrorAction SilentlyContinue | Out-Null
                }
            }
        } catch {}
    }
    Stop-Transcript | Out-Null
    Set-Content -LiteralPath '$($done.Replace("'", "''"))' -Value `$code
}
$(if ($KeepOpen) { "Read-Host 'Premi Invio per chiudere'" } else { "if (`$code -ne 0) { Read-Host 'Premi Invio per chiudere' }" })
"@
    [IO.File]::WriteAllText($script, $text, (New-Object Text.UTF8Encoding($true)))
    $proc = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script`"") -PassThru -WindowStyle Normal
    [pscustomobject]@{ Name = $Name; Process = $proc; Script = $script; Log = $log; ExitFile = $done; Started = Get-Date }
}

# Lettura progressiva del transcript (FileShare ReadWrite: il file e' aperto dal job)
function Read-StudioLogTail([string]$Path, [ref]$Offset) {
    if (-not (Test-Path $Path)) { return '' }
    try {
        $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -lt $Offset.Value) { $Offset.Value = 0 }
            $fs.Seek($Offset.Value, 'Begin') | Out-Null
            $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true)
            $txt = $sr.ReadToEnd()
            $Offset.Value = $fs.Length
            return $txt
        } finally { $fs.Dispose() }
    } catch { return '' }
}

# ---------------------------------------------------------------- Corpi dei job
# Prima di Install-Module: TLS 1.2, provider NuGet e PSGallery attendibile. Senza, PowerShell 5.1
# chiede conferma nella console del job e l'operazione sembra bloccata.
function Get-StudioGalleryPrep {
    @(
        '    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12'
        '    if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge [version]''2.8.5.201'' })) { Write-Host ''Installazione del provider NuGet...''; Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null }'
        '    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue'
    ) -join "`r`n"
}

function Get-StudioJobBody([string]$Action, $P, $Opt) {
    switch ($Action) {
        'InstallOSD' { (Get-StudioGalleryPrep) + "`r`n" + @"
    Write-Host "Download del modulo OSD dalla PowerShell Gallery: 1-3 minuti senza altri messaggi, attendere..." -ForegroundColor Cyan
    # versione provata con DeployBench; se non e' piu' disponibile, l'ultima
    try { Install-Module OSD -RequiredVersion '$script:StudioOsdTested' -Scope AllUsers -Force -AllowClobber -SkipPublisherCheck -ErrorAction Stop }
    catch { Write-Host "Versione $script:StudioOsdTested non disponibile (`$(`$_.Exception.Message)): installo l'ultima." -ForegroundColor Yellow; Install-Module OSD -Scope AllUsers -Force -AllowClobber -SkipPublisherCheck }
    Get-Module OSD -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1 Name, Version | Out-Host
"@ }
        'InstallOSDCloud' { (Get-StudioGalleryPrep) + "`r`n" + "    Write-Host 'Download del modulo OSDCloud dalla PowerShell Gallery: 1-3 minuti senza altri messaggi, attendere...' -ForegroundColor Cyan`r`n    Install-Module OSDCloud -Scope AllUsers -Force -AllowClobber -SkipPublisherCheck`r`n    Get-Module OSDCloud -ListAvailable | Select-Object -First 1 Name, Version | Out-Host" }
        'InstallADK' { Get-StudioAdkInstallScript }
        'InstallPrereqs' {
            # prima il modulo OSD (se manca o e' piu' vecchio di quello provato), poi l'ADK: lo script dell'ADK puo' terminare il job in anticipo quando e' gia' a posto
            "    Write-Host '== 1/2 Modulo PowerShell OSD ==' -ForegroundColor Cyan`r`n" +
            "    `$osdNow = Get-Module OSD -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1`r`n" +
            "    if (`$osdNow -and `$osdNow.Version -ge [version]'$script:StudioOsdTested') { Write-Host `"Modulo OSD `$(`$osdNow.Version) gia' installato.`" -ForegroundColor Green }`r`n" +
            "    else {`r`n" + (Get-StudioJobBody 'InstallOSD' $P $Opt) + "`r`n    }`r`n" +
            "    Write-Host '== 2/2 Windows ADK + add-on WinPE ==' -ForegroundColor Cyan`r`n" + (Get-StudioAdkInstallScript)
        }
        'EnableHyperV' { "    Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All -NoRestart | Out-Host`r`n    Write-Host 'Riavvia il PC per completare Hyper-V.' -ForegroundColor Yellow" }
        'NewTemplate'  { (Get-StudioAdkGuard) + "`r`n" + (Get-StudioTemplateJob $P) }
        'NewWorkspace' { (Get-StudioWorkspaceCommand $P) }
        'EditWinPE'    { @((Get-StudioAdkGuard), (Get-StudioWsWimCheck $P), (Get-StudioMediaCopyLines $P), (Get-StudioPeSnapshot $P), ("    " + (Get-StudioWinPECommand $P)), (Get-StudioIsoCheck $P), (Get-StudioWinPECheck $P)) -join "`r`n" }
        'Build' {
            # Template (se assente) -> Workspace (se assente) -> WinPE -> ISO
            $b = @(Get-StudioAdkGuard)
            if ($Opt.Template) { $b += Get-StudioTemplateJob $P }
            else {
                # template gia' presente ma creato con un ADK piu' nuovo di Windows: si ricrea
                $b += "    `$studioTpl = try { Get-OSDCloudTemplate 3>`$null } catch { `$null }"
                $b += "    if (`$studioTpl -and (Test-StudioWimTooNew (Join-Path `$studioTpl 'Media\sources\boot.wim'))) {"
                $b += "        Write-Warning 'Il template e'' stato creato con un ADK piu'' nuovo di questo Windows: lo ricreo'"
                $b += Get-StudioTemplateJob $P
                $b += "        `$studioForceWs = `$true"
                $b += "    }"
            }
            if ($Opt.Workspace) { $b += (Get-StudioWorkspaceCommand $P) }
            else { $b += "    if (`$studioForceWs) {"; $b += (Get-StudioWorkspaceCommand $P); $b += "    }" }
            # Prima la verifica del WinPE (puo' ricreare il workspace), poi pulizia lingue e copia nel supporto
            $b += Get-StudioWsWimCheck $P
            if ($P.Media.CleanupLanguages) { $b += Get-StudioMediaCleanup $P }
            $b += Get-StudioMediaCopyLines $P
            # Edit-OSDCloudWinPE crea gia' le ISO alla fine (New-OSDCloudISO): non si rifanno una seconda volta
            $b += Get-StudioPeSnapshot $P
            $b += "    " + (Get-StudioWinPECommand $P)
            $b += Get-StudioIsoCheck $P
            $b += Get-StudioWinPECheck $P
            $b -join "`r`n"
        }
        'NewISO'       { @(Get-StudioMediaCopyLines $P) + @("    " + (Get-StudioIsoCommand $P)) -join "`r`n" }
        'NewVM'        { (Get-StudioVMCommand $P) }
        'DownloadOS' {
            $b = @()
            foreach ($x in @($Opt.Items)) {
                if ($x.Name -match '^Windows 11 2[12]H2') { $b += "    Write-Warning 'Saltato $($x.Name): non piu'' scaricabile con OSD (Windows 11 parte da 23H2)'"; continue }
                $b += "    Write-Host 'Download di $($x.Name) $($x.Language): diversi GB, puo'' richiedere molti minuti senza altri messaggi...' -ForegroundColor Cyan"
                $b += "    Save-FeatureUpdate -DownloadPath $(ConvertTo-PSLiteral (Join-Path $P.Workspace 'OS')) -OSName $(ConvertTo-PSLiteral ($x.Name + ' x64')) -OSLanguage $($x.Language) -OSActivation $($x.Activation) | Out-Host"
            }
            $b -join "`r`n"
        }
        'DownloadDriverPacks' {
            $b = @()
            foreach ($d in @($Opt.Items)) {
                $dest = Join-Path $P.Workspace "DriverPacks\$($d.Manufacturer)"
                $b += "    New-Item -ItemType Directory -Force $(ConvertTo-PSLiteral $dest) | Out-Null"
                $b += "    Write-Host 'Download del driver pack $($d.Manufacturer) (puo'' richiedere diversi minuti)...' -ForegroundColor Cyan"
                $b += "    & (Get-StudioOsdModule) { param(`$g, `$p) Save-OSDCloudDriverPack -Guid `$g -DownloadPath `$p } $(ConvertTo-PSLiteral $d.Guid) $(ConvertTo-PSLiteral $dest) | Out-Host"
            }
            ($script:StudioOsdModuleFn + "`r`n" + ($b -join "`r`n"))
        }
        'CleanupMedia' { Get-StudioMediaCleanup $P }
        'IPU' {
            $i = $P.Tools.IPU
            $h = [ordered]@{ OSName = $i.OSName; Silent = [bool]$i.Silent; SkipDriverPack = [bool]$i.SkipDriverPack; NoReboot = [bool]$i.NoReboot; DownloadOnly = [bool]$i.DownloadOnly; DynamicUpdate = [bool]$i.DynamicUpdate }
            "    " + (Format-StudioCommand 'Invoke-OSDCloudIPU' $h)
        }
        'OSWim' {
            $w = $P.Tools.OSWim
            $h = [ordered]@{ OSName = $w.OSName; OSEdition = $w.OSEdition; OSLanguage = $w.OSLanguage; OSActivation = $w.OSActivation; CreateISO = [bool]$w.CreateISO }
            "    " + (Format-StudioCommand 'New-OSDCloudOSWimFile' $h)
        }
        'EnableODT' { "    Set-OSDCloudWorkspace -WorkspacePath $(ConvertTo-PSLiteral $P.Workspace)`r`n    Enable-OSDCloudODT`r`n    Get-ChildItem $(ConvertTo-PSLiteral (Join-Path $P.Workspace 'ODT')) -Directory -Recurse | Select-Object FullName | Out-Host" }
        'MDTDrivers' {
            $m = $P.Tools.MDT
            $h = [ordered]@{}
            if (@($m.Drivers | Where-Object { $_ }).Count) { $h.Driver = @($m.Drivers | Where-Object { $_ }) }
            if (@($m.DriverHWID | Where-Object { $_ }).Count) { $h.DriverHWID = @($m.DriverHWID | Where-Object { $_ }) }
            if ($m.ShareName) { $h.ShareName = $m.ShareName }
            "    " + (Format-StudioCommand 'Import-OSDCloudWinPEDriverMDT' $h)
        }
        'AzureTools' { (Get-StudioGalleryPrep) + "`r`n    Write-Host 'Installazione strumenti Azure (alcuni minuti)...' -ForegroundColor Cyan`r`n    Install-AzOSDIacTools" }
        'AzureConfig' {
            $a = $P.Tools.Azure
            "    " + (Format-StudioCommand 'Invoke-AzOSDAzureConfig' ([ordered]@{ Location = $a.Location; ResourceGroupName = $a.ResourceGroupName; AzOSDUserNameStart = $a.AzOSDUserNameStart })) + " -UseTerraform `$$([bool]$a.UseTerraform)"
        }
        'AzureTech' { "    Get-AzOSDTechId" + $(if ($P.Tools.Azure.TechUser) { " -AzureAdUserName $(ConvertTo-PSLiteral $P.Tools.Azure.TechUser)" } else { '' }) }
        'OSDCloudRE' { Get-StudioREScript $P }
        'OSDCloudREAzure' { "    Start-OSDCloudREAzure" + $(if ($P.Tools.RE.AzureForce) { ' -Force' } else { '' }) }
        'ADKBootWim' { Get-StudioAdkScript $P }
        'ADKRestore' { Get-StudioAdkScript $P -Restore }
        'SetCloudSecret' {
            $cs = $P.Tools.CloudSecret
            (Get-StudioGalleryPrep) + "`r`n" + @"
    foreach (`$m in 'Az.Accounts', 'Az.KeyVault') { if (-not (Get-Module `$m -ListAvailable)) { Install-Module `$m -Scope AllUsers -Force } }
    Connect-AzAccount -UseDeviceAuthentication | Out-Host
    Set-CloudSecret -VaultName $(ConvertTo-PSLiteral $cs.VaultName) -Name $(ConvertTo-PSLiteral $cs.Name) -File $(ConvertTo-PSLiteral $cs.File)
    Write-Host 'Segreto aggiornato. In WinPE: Invoke-CloudSecret -VaultName $($cs.VaultName) -Name $($cs.Name)'
"@
        }
        'InstallPwsh' { "    winget install --id Microsoft.PowerShell -e --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity | ForEach-Object { `$l = `"`$_`".Trim(); if (`$l -and `$l -notmatch '^[-\\|/]+`$' -and `$l -notmatch '[\u2588\u2592]') { `$l } } | Out-Host" }
        'PublishShare' { Get-StudioShareScript $P }
        'CopyUsmt' {
            $src = Get-StudioUsmtSource; if (-not $src) { return "    throw 'USMT non trovato: installa il Windows ADK con User State Migration Tool'" }
            "    robocopy $(ConvertTo-PSLiteral (Join-Path $src 'amd64')) $(ConvertTo-PSLiteral (Join-Path $P.Workspace 'Tools\USMT\amd64')) *.* /e /ndl /njh /np /nfl | Out-Host`r`n    if (`$LASTEXITCODE -ge 8) { throw ""robocopy codice `$LASTEXITCODE"" }`r`n    Get-Item $(ConvertTo-PSLiteral (Join-Path $P.Workspace 'Tools\USMT\amd64\scanstate.exe')) | Select-Object FullName, @{n='Versione';e={`$_.VersionInfo.FileVersion}} | Out-Host"
        }
        'WdsImport' {
            $wim = ConvertTo-PSLiteral (Join-Path $P.Workspace 'Media\sources\boot.wim')
            $name = if ($P.Share.WdsImageName) { $P.Share.WdsImageName } else { "DeployBench - $($P.Name)" }
            @"
    if (Get-Command Import-WdsBootImage -ErrorAction SilentlyContinue) {
        `$old = Get-WdsBootImage -Architecture X64 -ErrorAction SilentlyContinue | Where-Object ImageName -eq $(ConvertTo-PSLiteral $name)
        if (`$old) { Remove-WdsBootImage -Architecture X64 -ImageName $(ConvertTo-PSLiteral $name) -FileName `$old.FileName }
        Import-WdsBootImage -Path $wim -NewImageName $(ConvertTo-PSLiteral $name) -NewDescription 'DeployBench' -SkipVerify | Out-Host
        Get-WdsBootImage -Architecture X64 | Select-Object ImageName, FileName, Enabled | Out-Host
    } else {
        Write-Host 'Ruolo WDS non presente su questo PC. Sul server WDS esegui:' -ForegroundColor Yellow
        Write-Host ('  Import-WdsBootImage -Path <copia di boot.wim> -NewImageName ''' + $(ConvertTo-PSLiteral $name) + ''' -SkipVerify')
        Write-Host '  oppure: wdsutil /Add-Image /ImageFile:<boot.wim> /ImageType:Boot'
        Write-Host ('boot.wim: ' + $wim)
    }
"@
        }
        'DomainProvision' {
            $d = $P.DomainJoin; $dir = Join-Path $P.Workspace 'Config\DomainJoin'
            $b = @("    New-Item -ItemType Directory -Force $(ConvertTo-PSLiteral $dir) | Out-Null")
            foreach ($n in @($Opt.Names)) {
                $file = Join-Path $dir "$n.txt"
                $ou = if ($d.OU) { " /machineou $(ConvertTo-PSLiteral $d.OU)" } else { '' }
                $b += "    Write-Host 'djoin: $n' -ForegroundColor Cyan; djoin.exe /provision /domain $(ConvertTo-PSLiteral $d.Domain) /machine $n$ou /reuse /savefile $(ConvertTo-PSLiteral $file) | Out-Host; if (`$LASTEXITCODE -ne 0) { Write-Host 'ERRORE djoin per $n (codice ' `$LASTEXITCODE ')' -ForegroundColor Red }"
            }
            $b += "    Write-Host 'I file sono in Config\DomainJoin: crea di nuovo l''ISO (o pubblica la share). Contengono il segreto dell''account computer: trattali come riservati.' -ForegroundColor Yellow"
            $b -join "`r`n"
        }
        'ImportOS' {
            $b = @()
            # La ISO viene smontata anche se la copia fallisce (try/finally)
            $b += "    try {"
            if ($Opt.Iso) { $b += "    `$img = Mount-DiskImage -ImagePath $(ConvertTo-PSLiteral $Opt.Iso) -PassThru; `$dl = (`$img | Get-Volume).DriveLetter; `$src = Get-ChildItem `"`${dl}:\sources`" -Include install.wim, install.esd -Recurse | Select-Object -First 1" }
            else { $b += "    `$src = Get-Item $(ConvertTo-PSLiteral $Opt.Source)" }
            $dst = Join-Path $P.Workspace $Opt.Folder
            $b += "    if (-not `$src) { throw 'install.wim/install.esd non trovato nella ISO' }; `$out = Join-Path $(ConvertTo-PSLiteral $dst) `$src.Name"
            $b += "    New-Item -ItemType Directory -Force $(ConvertTo-PSLiteral $dst) | Out-Null"
            $b += "    Write-Host ('Copia ' + `$src.FullName + ' (' + [math]::Round(`$src.Length / 1GB, 1) + ' GB): qualche minuto senza altri messaggi...') -ForegroundColor Cyan"
            $b += "    Copy-Item `$src.FullName `$out -Force; Set-ItemProperty `$out -Name IsReadOnly -Value `$false"
            $b += "    } finally {"
            if ($Opt.Iso) { $b += "    Dismount-DiskImage -ImagePath $(ConvertTo-PSLiteral $Opt.Iso) -ErrorAction SilentlyContinue | Out-Null" }
            $b += "    }"
            $b += "    Get-WindowsImage -ImagePath `$out | Select-Object ImageIndex, ImageName | Out-Host"
            $b -join "`r`n"
        }
        'Custom' { $Opt.Body }
    }
}

# Pulizia delle lingue di Media (doc OSDCloud "Media Cleanup"): restano boot, efi, sources, fonts,
# resources, en-us e le lingue del template. Riduce le dimensioni di ISO e chiavetta.
function Get-StudioMediaCleanup($P) {
    $keep = @('boot', 'efi', 'en-us', 'sources', 'fonts', 'resources', 'OSDCloud', 'OSDCloudLogs') + @($P.Template.Languages | Where-Object { $_ -and $_ -ne '*' })
    $ws = ConvertTo-PSLiteral $P.Workspace
    @"
    `$keep = $(ConvertTo-PSLiteral ([string[]]$keep))
    foreach (`$sub in 'Media', 'Media\Boot', 'Media\EFI\Microsoft\Boot') {
        `$dir = Join-Path $ws `$sub
        if (Test-Path `$dir) { Get-ChildItem `$dir -Directory | Where-Object { `$_.Name -notin `$keep } | ForEach-Object { Write-Host "Rimuovo `$sub\`$(`$_.Name)"; Remove-Item `$_.FullName -Recurse -Force } }
    }
"@
}

# Integrazione MDT/ADK (doc "ADK: Use the OSDCloud Boot.wim" e "MDT: Use the OSDCloud Boot.wim"): il winpe.wim
# dell'ADK amd64 viene sostituito dal boot.wim del workspace, cosi' MDT/ConfigMgr generano boot image con OSDCloud.
# Backup in amd64.osdcloudstudio-backup; -Restore lo ripristina.
function Get-StudioAdkScript($P, [switch]$Restore) {
    $ws = ConvertTo-PSLiteral $P.Workspace
    $common = @"
    `$kits = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots').KitsRoot10
    `$pe = Join-Path `$kits 'Assessment and Deployment Kit\Windows Preinstallation Environment\amd64'
    `$bak = "`$pe.osdcloudstudio-backup"
    if (-not (Test-Path "`$pe\en-us\winpe.wim")) { throw "WinPE add-on non trovato: `$pe" }
"@
    if ($Restore) {
        return $common + @"
    if (-not (Test-Path "`$bak\en-us\winpe.wim")) { throw 'Nessun backup completo da ripristinare' }
    Remove-Item `$pe -Recurse -Force
    Rename-Item `$bak (Split-Path `$pe -Leaf)
    Write-Host 'WinPE originale dell''ADK ripristinato. In MDT esegui Update Deployment Share (Completely regenerate).' -ForegroundColor Green
"@
    }
    $common + @"
    `$boot = Join-Path $ws 'Media\sources\boot.wim'
    if (-not (Test-Path `$boot)) { throw 'boot.wim del workspace non trovato: esegui prima la build' }
    if (-not (Test-Path "`$bak\en-us\winpe.wim")) {
        Write-Host "Backup: `$bak"; robocopy `$pe `$bak *.* /e /ndl /nfl /njh /njs /np | Out-Null
        if (`$LASTEXITCODE -ge 8 -or -not (Test-Path "`$bak\en-us\winpe.wim")) { Remove-Item `$bak -Recurse -Force -ErrorAction SilentlyContinue; throw 'Backup del WinPE dell''ADK non riuscito: nulla e'' stato sostituito' }
    }
    Copy-Item `$boot "`$pe\en-us\winpe.wim" -Force
    Write-Host 'winpe.wim dell''ADK sostituito con il boot.wim di OSDCloud.' -ForegroundColor Green
    Write-Host 'MDT: Deployment Share > Properties > Windows PE: togli x86, poi Update Deployment Share (Completely regenerate).'
    Write-Host 'Per tornare all''originale usa "Ripristina WinPE dell''ADK".'
"@
}

# Funzioni del modulo OSD non esportate (Save-OSDCloudDriverPack, *-OSDCloudRE*): si chiamano con & (modulo) { ... }
$script:StudioOsdModuleFn = "    function Get-StudioOsdModule { `$m = Get-Module OSD; if (-not `$m) { `$m = Import-Module OSD -PassThru -WarningAction SilentlyContinue }; `$m }`r`n    function Invoke-StudioOsd([string]`$Name, [hashtable]`$Params = @{}) { & (Get-StudioOsdModule) { param(`$n, `$p) & `$n @p } `$Name `$Params }"

# OSDCloudRE locale: copia l'ISO del workspace in una partizione nascosta del PC e la aggiunge al boot
# manager. Il PC potra' reinstallarsi senza chiavetta. Si esegue SUL PC da preparare (stessi passi di Invoke-OSDCloudRE, senza Azure).
function Get-StudioREScript($P, [switch]$Standalone) {
    $iso = if ($P.Media.IsoPath) { $P.Media.IsoPath } else { Join-Path $P.Workspace 'OSDCloud_NoPrompt.iso' }
    $body = @"
    `$iso = $(ConvertTo-PSLiteral $iso)
    if (-not (Test-Path `$iso)) { `$iso = Get-ChildItem (Split-Path `$iso) -Filter *.iso -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName }
    if (-not `$iso) { throw 'ISO OSDCloud non trovata: crea prima l''ISO' }
    Import-Module OSD -Force -WarningAction SilentlyContinue
$script:StudioOsdModuleFn
    if (Invoke-StudioOsd Get-OSDCloudREPartition @{ ErrorAction = 'SilentlyContinue' }) { throw 'Partizione OSDCloudRE gia'' presente su questo PC' }
    `$size = (Get-Item `$iso).Length
    Write-Host "ISO: `$iso (`$([math]::Round(`$size/1MB)) MB)"
    `$mount = Mount-DiskImage -ImagePath `$iso -PassThru
    try {
        `$src = (`$mount | Get-Volume).DriveLetter + ':\'
        `$null = Invoke-StudioOsd New-OSDCloudREVolume @{ IsoSize = `$size; ErrorAction = 'Stop' }
        `$dst = (Invoke-StudioOsd Get-OSDCloudREPSDrive).Root
        robocopy `$src `$dst *.* /e /ndl /njh /njs /np /r:0 /w:0 | Out-Host; if (`$LASTEXITCODE -ge 8) { throw 'Copia nella partizione OSDCloudRE non riuscita: il menu di avvio non viene modificato' }
    } finally { Dismount-DiskImage -ImagePath `$iso | Out-Null }
    Invoke-StudioOsd Set-OSDCloudREBootmgr @{ SetRamdisk = `$true }
    Invoke-StudioOsd Set-OSDCloudREBootmgr @{ SetOSloader = `$true }
    $(if ($P.Tools.RE.BootNow) { 'Invoke-StudioOsd Set-OSDCloudREBootmgr @{ BootToOSDCloudRE = $true }' } else { 'Invoke-StudioOsd Set-OSDCloudREBootmgr @{ OSMenuAdd = $true }' })
    Invoke-StudioOsd Hide-OSDCloudREDrive
    Write-Host 'OSDCloudRE installato: alla prossima accensione e'' disponibile dal menu di avvio.' -ForegroundColor Green
"@
    if ($Standalone) { "#Requires -RunAsAdministrator`r`n# OSDCloudRE - generato da DeployBench $script:StudioVersion`r`n`$ErrorActionPreference = 'Stop'`r`n$body" } else { $body }
}

# Script completo di build (per "Mostra script" / esecuzione manuale)
function Get-StudioFullScript($P) {
    $o = @("# DeployBench $script:StudioVersion - progetto '$($P.Name)' - $(Get-Date -Format s)", "# Eseguire come amministratore", "Import-Module OSD -Force", "")
    $o += "# 1. Template (WinPE da ADK)"; $o += Get-StudioTemplateCommand $P; $o += ""
    $o += "# 2. Workspace"; $o += Get-StudioWorkspaceCommand $P; $o += ""
    if ($P.Media.CleanupLanguages) { $o += "# 2b. Pulizia lingue di Media"; $o += Get-StudioMediaCleanup $P; $o += "" }
    $o += "# 3. Personalizzazione WinPE"; $o += Get-StudioWinPECommand $P; $o += ""
    $o += "# 4. ISO (poi scrivila su chiavetta con Rufus)"; $o += Get-StudioIsoCommand $P; $o += ""
    $o += "# Test in Hyper-V"; $o += (((Get-StudioVMCommand $P) -split "`r`n") | ForEach-Object { "# $_" }); $o += ""
    $o += "# Deploy (in WinPE): Start-OSDCloud $(Get-StudioStartOSDCloudArgs $P)"
    $o -join "`r`n"
}

# ---------------------------------------------------------------- Deployment share (rete) e monitoraggio
# Pubblica i contenuti del workspace in <share>\OSDCloud; se c'e' un percorso locale crea anche la condivisione SMB.
function Get-StudioShareScript($P) {
    $s = $P.Share
    $dest = if ($s.LocalPath) { $s.LocalPath } else { $s.Unc }
    $lines = @("    `$ws = $(ConvertTo-PSLiteral $P.Workspace)", "    `$dst = Join-Path $(ConvertTo-PSLiteral $dest) 'OSDCloud'")
    if ($s.LocalPath) {
        # Administrators/Everyone per SID: i nomi cambiano con la lingua di Windows
        $who = if ($s.UserName) { ConvertTo-PSLiteral $s.UserName } else { "(New-Object Security.Principal.SecurityIdentifier 'S-1-1-0').Translate([Security.Principal.NTAccount]).Value" }
        $lines += @"
    New-Item -ItemType Directory -Force `$dst | Out-Null
    if (-not (Get-SmbShare -Name $(ConvertTo-PSLiteral $s.ShareName) -ErrorAction SilentlyContinue)) {
        `$adm = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value
        New-SmbShare -Name $(ConvertTo-PSLiteral $s.ShareName) -Path $(ConvertTo-PSLiteral $s.LocalPath) -FullAccess `$adm -ChangeAccess ($who) | Out-Host
    } else { Write-Host ('Condivisione ' + $(ConvertTo-PSLiteral $s.ShareName) + ' gia'' presente.') }
"@
    }
    $lines += @"
    foreach (`$d in 'Config', 'Automate', 'Apps', 'Drivers', 'OS', 'DriverPacks', 'PowerShell', 'ODT', 'Tools') {
        if (Test-Path "`$ws\`$d") { Write-Host "`$d..." -ForegroundColor Cyan; robocopy "`$ws\`$d" "`$dst\`$d" *.* /mir /mt /ndl /njh /np /nfl /r:1 /w:1 | Out-Host; if (`$LASTEXITCODE -ge 8) { throw "robocopy `$d codice `$LASTEXITCODE" } }
    }
    foreach (`$d in 'Monitoring', 'UserState', 'Captures', 'Logs') { New-Item -ItemType Directory -Force "`$dst\`$d" | Out-Null }
"@
    if ($s.LocalPath -and $s.UserName) {
        $lines += "    foreach (`$d in 'Monitoring', 'UserState', 'Captures', 'Logs') { icacls `"`$dst\`$d`" /grant $(ConvertTo-PSLiteral ($s.UserName + ':(OI)(CI)M')) /T /Q | Out-Null }"
    }
    $lines += "    Write-Host ('Deployment share aggiornata: ' + $(ConvertTo-PSLiteral ([string]$s.Unc))) -ForegroundColor Green"
    $lines += "    Write-Host 'Per l''avvio da rete: Build completa (il comando di avvio collega la share) e poi Aggiungi a WDS.' -ForegroundColor Green"
    $lines -join "`r`n"
}

# Stato dei deploy (come Monitoring di MDT): file JSON scritti dai PC in <chiavetta o share>\OSDCloud\Monitoring
function Get-StudioMonitoring($P) {
    $dirs = @()
    if ($P -and $P.Share.Unc) { $dirs += ([string]$P.Share.Unc).TrimEnd('\') + '\OSDCloud\Monitoring' }
    if ($P -and $P.Share.LocalPath) { $dirs += ([string]$P.Share.LocalPath).TrimEnd('\') + '\OSDCloud\Monitoring' }
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) { if ($d.Name -ne 'C' -and $d.Root) { $dirs += ($d.Root.TrimEnd('\') + '\OSDCloud\Monitoring') } }
    if ($P) { $dirs += Join-Path $P.Workspace 'Monitoring' }
    $all = foreach ($dir in ($dirs | Select-Object -Unique)) {
        $ok = $false; try { $ok = Test-Path -LiteralPath $dir -ErrorAction Stop } catch {}; if (-not $ok) { continue }
        foreach ($f in Get-ChildItem $dir -Filter *.json -ErrorAction SilentlyContinue) {
            try { $j = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json; $j | Add-Member -NotePropertyName Source -NotePropertyValue $dir -Force; $j } catch {}
        }
    }
    @($all | Group-Object Serial | ForEach-Object { $_.Group | Sort-Object Updated -Descending | Select-Object -First 1 } | Sort-Object Updated -Descending)
}
