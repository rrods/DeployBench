# DeployBench - wizard in WinPE: nome computer, utente, driver, app, Windows, azione finale.
# Legge le regole da Deploy.json e scrive le scelte in -OutFile (Selection.json).
param([string]$Root, [string]$OutFile = 'X:\DeployBench\Selection.json', [switch]$Preview)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot 'Studio.Common.ps1')

function New-Check([string]$Level, [string]$Msg) {
    $p = switch ($Level) { 'OK' { '[OK] ' } 'WARN' { (T '[ATTENZIONE]') + ' ' } default { (T '[ERRORE]') + ' ' } }
    [PSCustomObject]@{ Level = $Level; Msg = $Msg; Text = ($p + $Msg) }
}
# Dischi interni (non USB, non quello della chiavetta): numero, nome, dimensione, partizioni e se contengono un Windows
function Get-InternalDisks {
    $media = Get-StudioMediaDiskNumbers $Root
    try {
        $winDisks = @(Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and (Test-Path "$($_.DriveLetter):\Windows\System32\ntoskrnl.exe") } | ForEach-Object { $_.DiskNumber })
        @(Get-Disk -ErrorAction Stop | Where-Object { (Test-StudioInstallDisk $_ $media) -and $_.OperationalStatus -ne 'No Media' } | Sort-Object Number | ForEach-Object {
            [PSCustomObject]@{ Number = [int]$_.Number; Name = $_.FriendlyName; GB = [math]::Round($_.Size / 1GB); Bus = [string]$_.BusType; Parts = [int]$_.NumberOfPartitions; UniqueId = [string]$_.UniqueId; Size = [uint64]$_.Size; HasWindows = ($winDisks -contains $_.Number) } })
    } catch {
        @(Get-CimInstance Win32_DiskDrive | Where-Object { $_.InterfaceType -ne 'USB' -and $_.MediaType -notmatch 'Removable' -and $media -notcontains [int]$_.Index } | ForEach-Object {
            [PSCustomObject]@{ Number = [int]$_.Index; Name = $_.Model; GB = [math]::Round($_.Size / 1GB); Bus = [string]$_.InterfaceType; Parts = [int]$_.Partitions; HasWindows = $false } })
    }
}
function Get-DiskText($d) { ((T "Disco {0}: {1}, {2} GB, {3}") -f $d.Number, $d.Name, $d.GB, $d.Bus) + $(if ($d.HasWindows) { T ", contiene Windows" } elseif ($d.Parts -eq 0) { T ", vuoto" } else { (T ", {0} partizioni") -f $d.Parts }) }
# Modalita' cloud senza internet: OSDCloud usa il Feature Update della chiavetta solo se il nome del file e' esattamente
# quello del catalogo per versione, lingua e attivazione (l'edizione e' dentro l'ESD). Altrimenti si ferma.
$script:EsdCache = @{}
function Get-CloudEsd($OsdRoot, $Deploy, [string]$Ed, [string]$Lg) {
    $key = "$Ed|$Lg"
    if ($script:EsdCache.ContainsKey($key)) { return $script:EsdCache[$key] }
    $act = if ($Ed -match '^Enterprise') { 'Volume' } elseif ($Ed -match '^Home') { 'Retail' } else { [string]$Deploy.OS.Activation }
    $r = [PSCustomObject]@{ Name = $null; Found = $false }
    try {
        if (Get-Command Get-FeatureUpdate -ErrorAction SilentlyContinue) {
            $r.Name = (Get-FeatureUpdate -OSName ([string]$Deploy.OS.Name) -OSLanguage $Lg -OSActivation $act -ErrorAction Stop | Select-Object -First 1).FileName
            if ($r.Name) { $r.Found = [bool](Get-ChildItem (Join-Path $OsdRoot 'OS') -Recurse -Filter $r.Name -ErrorAction SilentlyContinue | Select-Object -First 1) }
        }
    } catch {}
    $script:EsdCache[$key] = $r
    $r
}
function Get-CloudEsdCheck($OsdRoot, $Deploy, [string]$Ed, [string]$Lg) {
    $e = Get-CloudEsd $OsdRoot $Deploy $Ed $Lg
    if (-not $e.Name) { New-Check 'WARN' ((T "Senza internet: impossibile verificare se Windows {0} {1} e' sulla chiavetta") -f $Ed, $Lg) }
    elseif ($e.Found) { New-Check 'OK' ((T "Windows {0} {1} sulla chiavetta: {2}") -f $Ed, $Lg, $e.Name) }
    else { Write-Host ((T "Senza internet serve in OSDCloud\OS: {0}") -f $e.Name) -ForegroundColor Yellow; New-Check 'FAIL' ((T "Senza internet manca Windows {0} {1} in OSDCloud\OS (Scarica Windows nel workspace)") -f $Ed, $Lg) }
}
function Test-Net { try { $r = Invoke-WebRequest 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 5; return ($r.Content -match 'Microsoft') } catch { return $false } }

function Get-StaticChecks($OsdRoot, $Deploy) {
    $r = @()
    if ($Deploy.OS.Source -eq 'CustomWim') {
        # Solo il file scelto nel progetto: un altro WIM sulla chiavetta sarebbe un Windows diverso
        $wim = Join-Path $OsdRoot ([string]$Deploy.OS.CustomWim)
        if (-not $Deploy.OS.CustomWim -or -not (Test-Path -LiteralPath $wim -PathType Leaf)) { $r += New-Check 'FAIL' ((T "Immagine Windows non trovata in OSDCloud\OS") + $(if ($Deploy.OS.CustomWim) { ": $($Deploy.OS.CustomWim)" } else { '' })) }
        else {
            $f = Get-Item -LiteralPath $wim
            if ($f.Extension -eq '.swm') { $r += New-Check 'FAIL' ((T "{0}: immagine divisa (.swm) non supportata da OSDCloud. Usa un .wim unico su chiavetta NTFS") -f $f.Name) }
            $r += New-Check 'OK' ("Windows: " + $f.Name + " (" + [math]::Round($f.Length / 1GB, 1) + " GB)")
            try { $img = Get-WindowsImage -ImagePath $wim -Index ([int]$Deploy.OS.ImageIndex) -ErrorAction Stop; $r += New-Check 'OK' ((T "Indice {0} = {1}") -f $Deploy.OS.ImageIndex, $img.ImageName) } catch { $r += New-Check 'WARN' ((T "Indice {0} non leggibile") -f $Deploy.OS.ImageIndex) }
        }
    } elseif ($Deploy.OS.Source -eq 'Url') {
        $u = [string]$Deploy.OS.ImageFileUrl
        $ok = $false
        try { $h = Invoke-WebRequest $u -Method Head -UseBasicParsing -TimeoutSec 10; $ok = $true; $len = [double]$h.Headers['Content-Length'] } catch {}
        if ($ok) { $r += New-Check 'OK' ((T "Immagine da URL raggiungibile") + $(if ($len) { " (" + [math]::Round($len / 1GB, 1) + " GB)" } else { '' })) }
        else { $r += New-Check 'FAIL' ((T "Immagine da URL non raggiungibile: {0}") -f $u) }
    } else {
        $esd = @(Get-ChildItem (Join-Path $OsdRoot "OS") -Recurse -Include *.esd, *.wim -ErrorAction SilentlyContinue)
        if ($esd.Count) { $r += New-Check 'OK' ((T "Windows offline sulla chiavetta: {0} file (usati se corrispondono)") -f $esd.Count) }
        $script:NetOk = Test-Net
        if ($script:NetOk) { $r += New-Check 'OK' (T "Connessione a internet attiva") }
        elseif ($esd.Count) { $r += New-Check 'WARN' (T "Nessuna connessione a internet: verra' usata solo la cache della chiavetta") }
        else { $r += New-Check 'FAIL' (T "Nessuna connessione a internet e nessun Windows sulla chiavetta") }
    }
    $d = @(Get-InternalDisks)
    if ($d.Count -eq 0) { $r += New-Check 'FAIL' (T "Nessun disco interno trovato") }
    elseif (-not @($d | Where-Object { $_.GB -ge 64 }).Count) { $r += New-Check 'FAIL' ((T "Nessun disco interno da almeno 64 GB (massimo {0} GB)") -f ($d | Measure-Object GB -Maximum).Maximum) }
    return $r
}
function New-Ctl($Type, $x, $y, $w, $h, $text) {
    $c = New-Object $Type
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size($w, $h)
    if ($text) { $c.Text = $text }
    return $c
}

try {
    if (-not $Root) { $Root = Find-StudioRoot }
    if (-not $Root) { throw (T "Chiavetta con OSDCloud\Config\Studio\Deploy.json non trovata") }
    $OsdRoot = Join-Path $Root "OSDCloud"
    $Deploy  = Get-StudioJson (Join-Path $OsdRoot "Config\Studio\Deploy.json")
    # Lingua dei testi: quella del Deploy.json letto (la chiavetta trovata), se ce l'ha
    if ($Deploy -and $Deploy.Language) { Initialize-StudioLang ([string]$Deploy.Language) }
    $Cancelled = T "Installazione annullata."
    $CapCancelled = T "Acquisizione annullata."
    $R  = $Deploy.Rules
    $Wz = $R.Wizard
    $Title = if ($Wz.Title) { [string]$Wz.Title } else { T "Installazione Windows" }

    # Sequenza di attivita' (come la prima pagina del wizard di MDT): scelta solo se ce n'e' piu' di una
    $TsList = @($Deploy.TaskSequences | Where-Object { $_ -and $_.Enabled })
    $Ts = Get-StudioTaskSequence $Deploy ''
    if ($TsList.Count -gt 1) {
        $picked = $null
        try {
            Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing
            [System.Windows.Forms.Application]::EnableVisualStyles()
            $f = New-Object System.Windows.Forms.Form
            $f.Text = $Title; $f.Size = New-Object System.Drawing.Size(620, 420); $f.StartPosition = 'CenterScreen'
            $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.TopMost = $true
            $f.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
            $lb0 = New-Ctl 'System.Windows.Forms.Label' 18 14 570 24 (T "Scegli la sequenza di attivita' da eseguire su questo computer:")
            $lb0.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold); $f.Controls.Add($lb0)
            $list = New-Ctl 'System.Windows.Forms.ListBox' 18 46 570 230 ""; $list.IntegralHeight = $false
            foreach ($t in $TsList) { [void]$list.Items.Add("$($t.Name)" + $(if ($t.Type -eq 'Capture') { "   [" + (T "acquisizione") + "]" } else { '' })) }
            $list.SelectedIndex = 0; $f.Controls.Add($list)
            $desc = New-Ctl 'System.Windows.Forms.Label' 18 284 570 40 ""; $desc.ForeColor = [System.Drawing.SystemColors]::GrayText; $f.Controls.Add($desc)
            $list.Add_SelectedIndexChanged({ $desc.Text = [string]$TsList[$list.SelectedIndex].Description })
            $desc.Text = [string]$TsList[0].Description
            $ok = New-Ctl 'System.Windows.Forms.Button' 390 334 95 28 (T "Avanti >"); $ok.DialogResult = 'OK'; $f.Controls.Add($ok); $f.AcceptButton = $ok
            $no = New-Ctl 'System.Windows.Forms.Button' 492 334 95 28 (T "Annulla"); $no.DialogResult = 'Cancel'; $f.Controls.Add($no); $f.CancelButton = $no
            $list.Add_DoubleClick({ $f.DialogResult = 'OK'; $f.Close() })
            if ($f.ShowDialog() -ne 'OK') { throw $Cancelled }
            $picked = $TsList[$list.SelectedIndex]
        } catch {
            if ($_.Exception.Message -eq $Cancelled) { throw }
            for ($i = 0; $i -lt $TsList.Count; $i++) { Write-Host "  [$i] $($TsList[$i].Name) - $($TsList[$i].Description)" }
            $s = Read-Host (T "Sequenza di attivita' (Invio = 0)"); $picked = $TsList[$(if ($s -match '^\d+$' -and [int]$s -lt $TsList.Count) { [int]$s } else { 0 })]
        }
        $Ts = $picked
    }
    Write-Host ((T "Sequenza di attivita': {0}") -f $Ts.Name) -ForegroundColor Cyan
    $Deploy.OS = Resolve-StudioOS $Deploy $Ts

    # Acquisizione dell'immagine di riferimento: nessun wizard di installazione, il disco non viene toccato
    if ($Ts.Type -eq 'Capture') {
        $winVol = Get-StudioWindowsVolume
        if (-not $winVol) { throw (T "Nessun Windows da acquisire trovato sui dischi di questo PC.") }
        $sysprepOk = Test-Path "$winVol\Windows\System32\Sysprep\Sysprep_succeeded.tag"
        $capName = (([string]$Deploy.Capture.Name) -replace '[^A-Za-z0-9_-]', '') + '-' + (Get-Date -Format 'yyyyMMdd-HHmm')
        $msg = ((T "Acquisizione di {0}\Windows in OSDCloud\Captures\{1}.wim") -f $winVol, $capName) + $(if ($sysprepOk) { "." } else { "`n`n" + (T "ATTENZIONE: Sysprep non risulta eseguito su questo Windows (Sysprep_succeeded.tag assente). Un'immagine non generalizzata non va distribuita su altri PC.") })
        try {
            Add-Type -AssemblyName Microsoft.VisualBasic
            $n = [Microsoft.VisualBasic.Interaction]::InputBox("$msg`n`n" + (T "Nome del file WIM:"), $Title, $capName)
            if (-not $n) { throw $CapCancelled }
            $capName = $n -replace '[^A-Za-z0-9_.-]', ''
        } catch {
            if ($_.Exception.Message -eq $CapCancelled) { throw }
            Write-Host $msg -ForegroundColor Yellow
            $n = Read-Host ((T "Nome del file WIM (Invio = {0}, ANNULLA per uscire)") -f $capName); if (Test-StudioWord $n 'ANNULLA') { throw $CapCancelled }; if ($n) { $capName = $n -replace '[^A-Za-z0-9_.-]', '' }
        }
        $Dev = Get-StudioDevice
        $Sel = [ordered]@{ TaskSequence = $Ts.Id; TaskSequenceName = $Ts.Name; Type = 'Capture'; CaptureName = $capName; WindowsVolume = $winVol
            Manufacturer = $Dev.Manufacturer; Model = $Dev.Friendly; HardwareId = $Dev.HardwareId; Serial = $Dev.Serial; ComputerName = ''; Timestamp = (Get-Date).ToString("o"); AfterInstall = 'none' }
        if ($Preview) { $Sel | ConvertTo-Json | Write-Host; return }
        New-Item -ItemType Directory -Force (Split-Path $OutFile) | Out-Null
        $Sel | ConvertTo-Json -Depth 4 | Set-Content -Path $OutFile -Encoding UTF8
        return
    }

    $Dev = Get-StudioDevice
    $DefaultPC = Resolve-StudioComputerName ([string]$R.ComputerName.Pattern) $Dev
    Write-Host ((T "Modello rilevato: {0} (ID {1})  ->  nome PC proposto: {2}") -f $Dev.Friendly, $Dev.HardwareId, $DefaultPC)

    # Driver per modello
    $Options = @([PSCustomObject]@{ Name = (T "Nessun driver personalizzato"); Folder = "" })
    $DrvRoot = Join-Path $OsdRoot "Drivers"
    if (Test-Path $DrvRoot) {
        foreach ($v in Get-ChildItem $DrvRoot -Directory) { foreach ($m in Get-ChildItem $v.FullName -Directory) {
            $Options += [PSCustomObject]@{ Name = "$($v.Name) - $($m.Name)"; Folder = "$($v.Name)\$($m.Name)" }
        } }
    }
    # Profilo di selezione dei driver della sequenza (es. "HP\*;Dell\Latitude*")
    $dp = Get-StudioProfile $Deploy ([string]$Ts.DriversProfile)
    if ($dp) { $Options = @($Options[0]) + @($Options | Select-Object -Skip 1 | Where-Object { Test-StudioMatch $_.Folder ([string]$dp.Drivers) }) }
    # Scelta automatica: solo per codice hardware (Drivers\<Produttore>\<ID> - <descrizione>), mai per nome del modello
    $DefaultIndex = 0
    $MyVendor = Get-StudioVendorKey $Dev.Manufacturer
    if ($Dev.HardwareId) {
        for ($i = 1; $i -lt $Options.Count; $i++) {
            $vf, $mf = $Options[$i].Folder -split '\\', 2
            if ((Get-StudioVendorKey $vf) -eq $MyVendor -and (Get-StudioDriverFolderId $mf) -eq $Dev.HardwareId) { $DefaultIndex = $i; break }
        }
    }
    if ($DefaultIndex -eq 0 -and $Options.Count -gt 1) { Write-Host ((T "Nessuna cartella driver per {0} ID {1}: crea Drivers\{0}\{1} - <descrizione>") -f $MyVendor, $Dev.HardwareId) -ForegroundColor Yellow }

    # Applicazioni
    $Catalog = @()
    $cj = Get-StudioJson (Join-Path $OsdRoot "Config\Apps.json")
    if ($cj) { $Catalog = @($cj.Apps) }
    $ap = Get-StudioProfile $Deploy ([string]$Ts.AppsProfile)
    if ($ap) { $Catalog = @($Catalog | Where-Object { Test-StudioMatch $_.Id ([string]$ap.Apps) }) }
    foreach ($a in $Catalog) {
        $a | Add-Member -NotePropertyName Present -NotePropertyValue ([bool]([string]$a.Check).Trim() -and [bool](Get-ChildItem (Join-Path (Join-Path $OsdRoot "Apps") $a.Check) -ErrorAction SilentlyContinue)) -Force
        if ($null -eq $a.Default) { $a | Add-Member -NotePropertyName Default -NotePropertyValue $true -Force }
    }
    $PresentApps = @($Catalog | Where-Object { $_.Present })

    $AfterOpts = @(
        [PSCustomObject]@{ Key = 'restart';  Text = (T "Riavvia automaticamente a fine installazione") },
        [PSCustomObject]@{ Key = 'none';     Text = (T "Non riavviare (lo faccio io)") },
        [PSCustomObject]@{ Key = 'shutdown'; Text = (T "Spegni a fine installazione") }
    )
    $AfterDefault = [string]$R.Deploy.AfterInstall
    if (-not $AfterDefault) { $AfterDefault = 'restart' }
    $AfterIndex = [math]::Max(0, [array]::IndexOf(@($AfterOpts.Key), $AfterDefault))

    $Editions = @('Pro', 'Pro N', 'Home', 'Home N', 'Home Single Language', 'Education', 'Education N', 'Enterprise', 'Enterprise N')
    $script:NetOk = $true
    $IsCloud = ($Deploy.OS.Source -ne 'CustomWim' -and $Deploy.OS.Source -ne 'Url')
    $Langs = @('it-it', 'en-us', 'en-gb', 'de-de', 'fr-fr', 'es-es', 'pt-pt', 'pt-br', 'nl-nl', 'pl-pl')
    if ($Langs -notcontains $Deploy.OS.Language) { $Langs = @($Deploy.OS.Language) + $Langs }

    $Disks = @(Get-InternalDisks | Where-Object { $_.GB -ge 64 })
    $DiskDefault = -1
    if ($Disks.Count -eq 1) { $DiskDefault = 0 }
    elseif (@($Disks | Where-Object { $_.HasWindows }).Count -eq 1) { $DiskDefault = [array]::IndexOf($Disks, @($Disks | Where-Object { $_.HasWindows })[0]) }
    $AskUser = [bool]($R.Account.Create -and $Wz.AskUserName)
    # "Senza password" spento: la password si chiede qui e va solo nell'unattend (mai nel progetto o sulla chiavetta)
    $AskPass = [bool]($R.Account.Create -and -not $R.Account.EmptyPassword)
    $Static = @(Get-StaticChecks $OsdRoot $Deploy)
    $State_Static = $Static
    $State = @{ Ok = $false; Name = [string]$R.Account.UserName; PC = $DefaultPC; Driver = $DefaultIndex
        Apps = @($PresentApps | Where-Object { $_.Default } | ForEach-Object { $_.Id }); After = $AfterDefault
        Edition = [string]$Deploy.OS.Edition; Language = [string]$Deploy.OS.Language; Busy = $false; Pass = ''; Static = $State_Static; Disk = $(if ($DiskDefault -ge 0) { $Disks[$DiskDefault] } else { $null }) }
    $UseGui = [bool]$Wz.Enabled
    # Dati utente (USMT) e dominio, se previsti dalla sequenza
    $OldWin = Get-StudioWindowsVolume
    $CanUsmt = [bool]($Ts.UserState -and $OldWin -and (Test-Path (Join-Path $OsdRoot 'Tools\USMT\amd64\scanstate.exe')))
    $State.UserState = $CanUsmt
    $Dj = $Deploy.DomainJoin
    $AskDomain = [bool]($Ts.DomainJoin -and $Dj -and $Dj.Mode -eq 'Unattend')
    $UseBlob = [bool]($Ts.DomainJoin -and $Dj -and $Dj.Mode -eq 'Offline')
    $State.DomUser = [string]$Dj.Account; $State.DomPass = ''
    function Get-DomainBlob([string]$pc) { $b = Join-Path $OsdRoot "Config\DomainJoin\$pc.txt"; if ($pc -and (Test-Path $b)) { (Get-Content $b -Raw).Trim([char]0xFEFF, ' ', "`r", "`n", [char]0) } else { $null } }

    if ($UseGui) { try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        [System.Windows.Forms.Application]::EnableVisualStyles()
        $cGray = [System.Drawing.SystemColors]::GrayText
        $cOk = [System.Drawing.Color]::Green; $cWarn = [System.Drawing.Color]::DarkOrange; $cErr = [System.Drawing.Color]::Firebrick

        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $fw = [int][math]::Min(800, $wa.Width - 10)
        $fh = [int][math]::Min(840, $wa.Height - 30)
        $Form = New-Object System.Windows.Forms.Form
        $Form.Text = $Title
        $Form.Size = New-Object System.Drawing.Size($fw, $fh)
        $Form.StartPosition = "CenterScreen"; $Form.FormBorderStyle = "FixedDialog"
        $Form.MaximizeBox = $false; $Form.MinimizeBox = $false; $Form.TopMost = $true
        $Form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

        $Header = New-Object System.Windows.Forms.Panel
        $Header.Dock = "Top"; $Header.Height = 64; $Header.BackColor = [System.Drawing.SystemColors]::Window
        $Form.Controls.Add($Header)
        $HLine = New-Object System.Windows.Forms.Label; $HLine.Dock = "Bottom"; $HLine.Height = 2; $HLine.BorderStyle = "Fixed3D"; $Header.Controls.Add($HLine)
        $TitleLbl = New-Ctl 'System.Windows.Forms.Label' 18 10 ($fw - 40) 24 $Title
        $TitleLbl.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold); $Header.Controls.Add($TitleLbl)
        $osText = if ($Deploy.OS.Source -eq 'CustomWim' -and $Deploy.OS.ImageName) { "$($Deploy.OS.ImageName) $($Deploy.OS.ImageVersion)".Trim() } elseif ($Deploy.OS.Source -eq 'CustomWim') { (T "Immagine {0}, indice {1}") -f (([string]$Deploy.OS.CustomWim) -split '[\\/]')[-1], $Deploy.OS.ImageIndex } elseif ($Deploy.OS.Source -eq 'Url') { (T "Immagine da URL, indice {0}") -f $Deploy.OS.ImageIndex } else { "$($Deploy.OS.Name) $($Deploy.OS.Edition) $($Deploy.OS.Language)" }
        $Ver = New-Ctl 'System.Windows.Forms.Label' 20 36 ($fw - 40) 20 ("$osText   |   " + ((T "{0} app   |   {1} pacchetti driver") -f $Catalog.Count, ($Options.Count - 1)) + $(if ($Deploy.Created) { "   |   " + ((T "chiavetta del {0} (DeployBench {1})") -f ([string]$Deploy.Created -replace 'T', ' ' -replace ':\d\d$', ''), $Deploy.Studio) } else { '' }))
        $Ver.ForeColor = $cGray; $Ver.Font = New-Object System.Drawing.Font("Segoe UI", 8.5); $Header.Controls.Add($Ver)

        $Bottom = New-Object System.Windows.Forms.Panel; $Bottom.Dock = "Bottom"; $Bottom.Height = 52; $Form.Controls.Add($Bottom)
        $BLine = New-Object System.Windows.Forms.Label; $BLine.Dock = "Top"; $BLine.Height = 2; $BLine.BorderStyle = "Fixed3D"; $Bottom.Controls.Add($BLine)
        $Content = New-Object System.Windows.Forms.Panel; $Content.Dock = "Fill"; $Content.AutoScroll = $true; $Form.Controls.Add($Content); $Content.BringToFront()

        $CX = 14
        $CW = $fw - 2 * $CX - [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth - 16
        $script:CY = 10
        function Add-Card([string]$Caption, [int]$H) { $card = New-Ctl 'System.Windows.Forms.GroupBox' $CX $script:CY $CW $H $Caption; $Content.Controls.Add($card); $script:CY += $H + 8; return $card }
        function Add-Field($Parent, $x, $y, $w, $Caption) { $l = New-Ctl 'System.Windows.Forms.Label' $x $y $w 20 $Caption; $Parent.Controls.Add($l) }
        $Half = [int](($CW - 45) / 2)

        # Computer
        $PCCard = Add-Card (T "Computer") 82
        Add-Field $PCCard 15 24 $Half (T "Modello rilevato:")
        $Shown = $Dev.Friendly
        $Brand = ($Dev.Manufacturer -split '\s+')[0]
        if ($Brand -and $Shown -notmatch ('^\s*' + [regex]::Escape($Brand))) { $Shown = "$($Dev.Manufacturer) $Shown" }
        if ($Dev.HardwareId) { $Shown = "$Shown  (ID $($Dev.HardwareId))" }
        $PCLabel = New-Ctl 'System.Windows.Forms.Label' 15 46 $Half 22 $Shown
        $PCLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold); $PCLabel.AutoEllipsis = $true; $PCCard.Controls.Add($PCLabel)
        Add-Field $PCCard (30 + $Half) 24 $Half (T "Nome computer (max 15 caratteri):")
        $PCBox = New-Ctl 'System.Windows.Forms.TextBox' (30 + $Half) 44 $Half 25 $DefaultPC
        $PCBox.MaxLength = 15; $PCBox.CharacterCasing = "Upper"; $PCBox.Enabled = [bool]$Wz.AskComputerName
        if (-not $R.ComputerName.Pattern -and -not $Wz.AskComputerName) { $PCBox.Text = (T '(automatico)') }
        $PCCard.Controls.Add($PCBox)

        $UserBox = $null; $PassBox = $null; $Pass2Box = $null
        if ($AskUser -or $AskPass) {
            $acc = (T "Account Windows") + $(if ($R.Account.Administrator) { T " (amministratore" } else { T " (utente standard: amministratore solo per il primo accesso)" }) + $(if ($R.Account.EmptyPassword) { T ", senza password)" } elseif ($R.Account.Administrator) { ")" } else { "" })
            $UserCard = Add-Card $acc $(if ($AskUser -and $AskPass) { 92 } else { 62 })
            $uy = 24
            if ($AskUser) {
                Add-Field $UserCard 15 ($uy + 3) 100 (T "Nome utente:")
                $UserBox = New-Ctl 'System.Windows.Forms.TextBox' 120 $uy ($CW - 140) 25 ([string]$R.Account.UserName)
                $UserCard.Controls.Add($UserBox); $uy += 31
            }
            if ($AskPass) {
                Add-Field $UserCard 15 ($uy + 3) 100 (T "Password:")
                $PassBox = New-Ctl 'System.Windows.Forms.TextBox' 120 $uy ($Half - 100) 25 ""; $PassBox.UseSystemPasswordChar = $true; $UserCard.Controls.Add($PassBox)
                Add-Field $UserCard (30 + $Half) ($uy + 3) 70 (T "Ripeti:")
                $Pass2Box = New-Ctl 'System.Windows.Forms.TextBox' (100 + $Half) $uy ($Half - 80) 25 ""; $Pass2Box.UseSystemPasswordChar = $true; $UserCard.Controls.Add($Pass2Box)
            }
        }

        $UsmtChk = $null
        if ($CanUsmt) {
            $UsCard = Add-Card (T "Dati utente (USMT)") 62
            $UsmtChk = New-Ctl 'System.Windows.Forms.CheckBox' 15 26 ($CW - 30) 24 ((T "Salva documenti e impostazioni degli utenti del Windows presente ({0}) e ripristinali nel nuovo Windows") -f $OldWin)
            $UsmtChk.Checked = $true; $UsCard.Controls.Add($UsmtChk)
        }
        $DomUserBox = $null; $DomPassBox = $null
        if ($AskDomain) {
            $DomCard = Add-Card (((T "Dominio {0}") -f $Dj.Domain) + $(if ($Dj.OU) { " (OU: $($Dj.OU))" })) 92
            Add-Field $DomCard 15 27 100 (T "Utente:")
            $DomUserBox = New-Ctl 'System.Windows.Forms.TextBox' 120 24 ($CW - 140) 25 $State.DomUser; $DomCard.Controls.Add($DomUserBox)
            Add-Field $DomCard 15 58 100 (T "Password:")
            $DomPassBox = New-Ctl 'System.Windows.Forms.TextBox' 120 55 ($CW - 140) 25 ""; $DomPassBox.UseSystemPasswordChar = $true; $DomCard.Controls.Add($DomPassBox)
        }
        $EdCombo = $null; $LangCombo = $null
        if ($Wz.AskOS -and $Deploy.OS.Source -eq 'Cloud') {
            $OSCard = Add-Card "Windows ($($Deploy.OS.Name))" 62
            Add-Field $OSCard 15 27 70 (T "Edizione:")
            $EdCombo = New-Ctl 'System.Windows.Forms.ComboBox' 90 24 ($Half - 80) 25 ""; $EdCombo.DropDownStyle = "DropDownList"
            foreach ($e in $Editions) { [void]$EdCombo.Items.Add($e) }; $EdCombo.SelectedItem = $State.Edition; if ($EdCombo.SelectedIndex -lt 0) { $EdCombo.SelectedIndex = 0 }
            $OSCard.Controls.Add($EdCombo)
            Add-Field $OSCard (30 + $Half) 27 60 (T "Lingua:")
            $LangCombo = New-Ctl 'System.Windows.Forms.ComboBox' (95 + $Half) 24 ($Half - 70) 25 ""; $LangCombo.DropDownStyle = "DropDownList"
            foreach ($l in $Langs) { [void]$LangCombo.Items.Add($l) }; $LangCombo.SelectedItem = $State.Language; if ($LangCombo.SelectedIndex -lt 0) { $LangCombo.SelectedIndex = 0 }
            $OSCard.Controls.Add($LangCombo)
        }

        $Combo = New-Ctl 'System.Windows.Forms.ComboBox' 15 24 ($CW - 30) 25 ""
        $Combo.DropDownStyle = "DropDownList"
        foreach ($o in $Options) { [void]$Combo.Items.Add($o.Name) }
        if ($Wz.AskDriver -and $Options.Count -gt 1) { $DrvCard = Add-Card (T "Driver (preselezionati in base al modello)") 62; $DrvCard.Controls.Add($Combo) }

        $Checks = @()
        # Selezione e disco di ogni app: le app senza gruppo hanno la loro casella qui, quelle di un gruppo si scelgono
        # nella finestra del gruppo (molte app, una riga ciascuna, con ricerca e disco)
        $Wzs = @{ On = New-Object 'System.Collections.Generic.HashSet[string]'; Dest = @{}; ById = @{}; GroupLbl = @{} }
        foreach ($a in $PresentApps) { if ($a.Default) { [void]$Wzs.On.Add([string]$a.Id) } }
        $DestVols = @(); if (@($PresentApps | Where-Object { $_.DestAsk }).Count) { $DestVols = @(Get-StudioDestVolumes $Root) }
        $Loose = @($Catalog | Where-Object { -not ([string]$_.Group).Trim() })
        $gSeen = @{}; $GroupNames = @($Catalog | ForEach-Object { ([string]$_.Group).Trim() } | Where-Object { $_ -and -not $gSeen.ContainsKey($_) } | ForEach-Object { $gSeen[$_] = 1; $_ })
        function Test-WzOn([string]$Id) { if ($Wzs.ById.ContainsKey($Id)) { [bool]$Wzs.ById[$Id].Checked } else { $Wzs.On.Contains($Id) } }
        function Set-WzOn([string]$Id, [bool]$On) { if ($Wzs.ById.ContainsKey($Id)) { $Wzs.ById[$Id].Checked = $On } elseif ($On) { [void]$Wzs.On.Add($Id) } else { [void]$Wzs.On.Remove($Id) } }
        function Get-WzSelected { @($Catalog | Where-Object { $_.Present -and (Test-WzOn ([string]$_.Id)) }) }
        # Dischi proposti: quello di Windows + gli altri interni, tranne quello che verra' cancellato
        function Get-WzDestOpts {
            $erase = if ($DiskCombo -and $DiskCombo.SelectedIndex -ge 0) { [int]$Disks[$DiskCombo.SelectedIndex].Number } else { -1 }
            @([pscustomobject]@{ Key = 'system'; Vol = $null }) + @($DestVols | Where-Object { $_.DiskNumber -ne $erase } | ForEach-Object { [pscustomobject]@{ Key = $_.Key; Vol = $_ } })
        }
        function Format-WzSize([double]$Mb) { if ($Mb -lt 1024) { "{0:0} MB" -f $Mb } else { "{0:0.#} GB" -f ($Mb / 1024) } }
        function Get-WzDestName($v) { if (-not $v) { 'C:' } elseif ($v.Label) { "$($v.Label) ($($v.Letter):)" } else { "$($v.Letter):" } }
        # Spazio per disco con le scelte attuali (On/Dest: valori non ancora confermati della finestra di un gruppo).
        # Disco di Windows: la sua dimensione meno ~30 GB per Windows. Gli altri: lo spazio libero di adesso.
        function Get-WzSpace([hashtable]$On = @{}, [hashtable]$Dest = @{}) {
            $res = [ordered]@{}
            $sysGB = if ($DiskCombo -and $DiskCombo.SelectedIndex -ge 0) { [double]$Disks[$DiskCombo.SelectedIndex].GB - 30 } else { $null }
            $res['system'] = [pscustomobject]@{ Name = (T 'Windows (C:)'); NeedMB = 0.0; FreeGB = $sysGB }
            foreach ($a in @($Catalog | Where-Object { $_.Present })) {
                $id = [string]$a.Id; $isOn = if ($On.ContainsKey($id)) { $On[$id] } else { Test-WzOn $id }
                if (-not $isOn) { continue }
                $k = 'system'
                if ($a.DestAsk) { $k = if ($Dest.ContainsKey($id)) { [string]$Dest[$id] } else { [string]$Wzs.Dest[$id] }; if (-not $k) { $k = 'system' } }
                $v = if ($k -ne 'system') { @($DestVols | Where-Object { $_.Key -eq $k })[0] } else { $null }
                if ($k -ne 'system' -and -not $v) { $k = 'system' }
                if (-not $res.Contains($k)) { $res[$k] = [pscustomobject]@{ Name = (Get-WzDestName $v); NeedMB = 0.0; FreeGB = [double]$v.FreeGB } }
                $res[$k].NeedMB += [double]$a.SizeMB
            }
            $res
        }
        function Get-WzSpaceText($sp) {
            (@($sp.Values | Where-Object { $_.NeedMB -gt 0 } | ForEach-Object {
                if ($null -eq $_.FreeGB) { "$($_.Name) " + (Format-WzSize $_.NeedMB) }
                else { (T "{0}: {1}, ne restano {2}") -f $_.Name, (Format-WzSize $_.NeedMB), (Format-WzSize ($_.FreeGB * 1024 - $_.NeedMB)) } })) -join '   |   '
        }
        function Update-WzGroups {
            foreach ($g in $GroupNames) {
                $ga = @($Catalog | Where-Object { ([string]$_.Group).Trim() -eq $g -and $_.Present })
                $sel = @($ga | Where-Object { Test-WzOn ([string]$_.Id) })
                $txt = (T "{0} di {1} selezionate") -f $sel.Count, $ga.Count
                # dove andranno (solo se qualcuna non va sul disco di Windows): "Dati (D:) 24, C: 1"
                $by = [ordered]@{}
                foreach ($a in @($sel | Where-Object { $_.DestAsk })) {
                    $k = [string]$Wzs.Dest[[string]$a.Id]; $v = if ($k -and $k -ne 'system') { @($DestVols | Where-Object { $_.Key -eq $k })[0] } else { $null }
                    $n = if ($v) { $(if ($v.Label) { "$($v.Label) ($($v.Letter):)" } else { "$($v.Letter):" }) } else { 'C:' }
                    $by[$n] = 1 + [int]$by[$n]
                }
                if (@($by.Keys | Where-Object { $_ -ne 'C:' }).Count) { $txt += '   |   ' + ((@($by.Keys) | ForEach-Object { "$_ $($by[$_])" }) -join ', ') }
                $Wzs.GroupLbl[$g].Text = $txt
            }
        }
        # Finestra con l'elenco di un gruppo: una riga per app, ricerca, tutte/nessuna, disco per app e per tutto il gruppo
        function Show-WzAppPicker([string]$Caption, $Apps) {
            $opts = @(Get-WzDestOpts); $multi = $opts.Count -gt 1
            $hasDest = $multi -and @($Apps | Where-Object { $_.DestAsk }).Count -gt 0
            $dlg = New-Object System.Windows.Forms.Form
            $dlg.Text = $Caption; $dlg.Font = $Form.Font; $dlg.StartPosition = 'CenterParent'; $dlg.TopMost = $true; $dlg.ShowInTaskbar = $false
            $dlg.MinimizeBox = $false; $dlg.MaximizeBox = $false; $dlg.FormBorderStyle = 'Sizable'
            $dlg.Size = New-Object System.Drawing.Size([int][math]::Min(780, $wa.Width - 40), [int][math]::Min(640, $wa.Height - 60)); $dlg.MinimumSize = New-Object System.Drawing.Size(560, 360)
            $top = New-Object System.Windows.Forms.Panel; $top.Dock = 'Top'; $top.Height = $(if ($hasDest) { 118 } else { 82 }); $dlg.Controls.Add($top)
            $top.Controls.Add((New-Ctl 'System.Windows.Forms.Label' 14 16 55 20 (T "Cerca:")))
            $find = New-Ctl 'System.Windows.Forms.TextBox' 72 13 260 25 ""; $top.Controls.Add($find)
            $all = New-Ctl 'System.Windows.Forms.Button' 345 11 110 27 (T "Seleziona tutte"); $top.Controls.Add($all)
            $none = New-Ctl 'System.Windows.Forms.Button' 461 11 90 27 (T "Nessuna"); $top.Controls.Add($none)
            $top.Controls.Add((New-Ctl 'System.Windows.Forms.Label' 14 50 160 20 (T "Ordina per:")))
            $sortBy = New-Ctl 'System.Windows.Forms.ComboBox' 176 46 220 25 ""; $sortBy.DropDownStyle = 'DropDownList'
            foreach ($x in (T "Nome"), (T "Peso"), (T "Disco"), (T "Prima le scelte"), (T "Come nel progetto")) { [void]$sortBy.Items.Add($x) }
            $sortBy.SelectedIndex = 4; $top.Controls.Add($sortBy)
            $allDest = $null
            if ($hasDest) {
                $top.Controls.Add((New-Ctl 'System.Windows.Forms.Label' 14 86 160 20 (T "Installa le scelte su:")))
                $allDest = New-Ctl 'System.Windows.Forms.ComboBox' 176 82 375 25 ""; $allDest.DropDownStyle = 'DropDownList'
                [void]$allDest.Items.Add((T "(disco per disco, qui sotto)")); foreach ($o in $opts) { [void]$allDest.Items.Add((Get-StudioDestText $o.Vol)) }
                $allDest.SelectedIndex = 0; $top.Controls.Add($allDest)
            }
            $bot = New-Object System.Windows.Forms.Panel; $bot.Dock = 'Bottom'; $bot.Height = 70; $dlg.Controls.Add($bot)
            $cnt = New-Ctl 'System.Windows.Forms.Label' 14 8 520 20 ""; $cnt.ForeColor = $cGray; $bot.Controls.Add($cnt)
            $spc = New-Ctl 'System.Windows.Forms.Label' 14 30 520 36 ""; $bot.Controls.Add($spc)
            $ok = New-Object System.Windows.Forms.Button; $ok.Text = T "OK"; $ok.Size = New-Object System.Drawing.Size(95, 28); $ok.DialogResult = 'OK'; $ok.Anchor = 'Right,Top'; $bot.Controls.Add($ok)
            $no = New-Object System.Windows.Forms.Button; $no.Text = T "Annulla"; $no.Size = New-Object System.Drawing.Size(95, 28); $no.DialogResult = 'Cancel'; $no.Anchor = 'Right,Top'; $bot.Controls.Add($no)
            $dlg.CancelButton = $no   # niente AcceptButton: Invio nella ricerca non deve chiudere la finestra
            $list = New-Object System.Windows.Forms.Panel; $list.Dock = 'Fill'; $list.AutoScroll = $true; $list.BorderStyle = 'FixedSingle'; $dlg.Controls.Add($list); $list.BringToFront()
            $rows = New-Object System.Collections.ArrayList
            $busy = @{ On = $false }
            foreach ($a in $Apps) {
                $cb = New-Object System.Windows.Forms.CheckBox; $cb.AutoEllipsis = $true; $cb.Height = 26
                $cb.Text = if ($a.Present) { [string]$a.Name } else { "$($a.Name) " + (T "(manca)") }
                $cb.Enabled = [bool]$a.Present; $cb.Checked = [bool]$a.Present -and (Test-WzOn ([string]$a.Id))
                $list.Controls.Add($cb)
                $sz = New-Object System.Windows.Forms.Label; $sz.TextAlign = 'MiddleRight'; $sz.ForeColor = $cGray; $sz.Text = $(if ([double]$a.SizeMB -gt 0) { Format-WzSize ([double]$a.SizeMB) } else { '' }); $list.Controls.Add($sz)
                $dc = $null
                if ($multi -and $a.DestAsk) {
                    $dc = New-Object System.Windows.Forms.ComboBox; $dc.DropDownStyle = 'DropDownList'
                    foreach ($o in $opts) { [void]$dc.Items.Add((Get-StudioDestText $o.Vol)) }
                    $cur = [string]$Wzs.Dest[[string]$a.Id]; $ix = [array]::IndexOf(@($opts.Key), $cur); $dc.SelectedIndex = [math]::Max(0, $ix)
                    $dc.Enabled = $cb.Checked; $list.Controls.Add($dc)
                }
                [void]$rows.Add([pscustomobject]@{ App = $a; Cb = $cb; Dc = $dc; Sz = $sz; Ix = $rows.Count })
            }
            $updCount = {
                $on = @($rows | Where-Object { $_.Cb.Checked }); $mb = 0.0; foreach ($r in $on) { $mb += [double]$r.App.SizeMB }
                $cnt.Text = ((T "{0} di {1} selezionate") -f $on.Count, @($rows | Where-Object { $_.Cb.Enabled }).Count) + $(if ($mb -gt 0) { "   |   " + (Format-WzSize $mb) } else { '' })
                # spazio sui dischi con le scelte di questa finestra (non ancora confermate)
                $hOn = @{}; $hDest = @{}
                foreach ($r in $rows) { $hOn[[string]$r.App.Id] = [bool]$r.Cb.Checked; if ($r.Dc) { $hDest[[string]$r.App.Id] = $opts[$r.Dc.SelectedIndex].Key } }
                $sp = Get-WzSpace $hOn $hDest
                $spc.Text = (T "Spazio:") + ' ' + (Get-WzSpaceText $sp)
                $spc.ForeColor = if (@($sp.Values | Where-Object { $null -ne $_.FreeGB -and $_.NeedMB -gt $_.FreeGB * 1024 }).Count) { $cErr } else { [System.Drawing.SystemColors]::ControlText }
            }
            $layout = {
                $q = $find.Text.Trim(); $y = 6; $w = $list.ClientSize.Width
                $nameW = if ($multi -and $hasDest) { [math]::Max(160, $w - 500) } else { $w - 110 }
                $list.SuspendLayout(); $list.AutoScrollPosition = New-Object System.Drawing.Point(0, 0)
                $ordered = switch ($sortBy.SelectedIndex) {
                    0 { @($rows | Sort-Object { [string]$_.App.Name }) }
                    1 { @($rows | Sort-Object @{ Expression = { [double]$_.App.SizeMB }; Descending = $true }, @{ Expression = { [string]$_.App.Name } }) }
                    2 { @($rows | Sort-Object @{ Expression = { if ($_.Dc) { $_.Dc.SelectedIndex } else { -1 } } }, @{ Expression = { [string]$_.App.Name } }) }
                    3 { @($rows | Sort-Object @{ Expression = { -not $_.Cb.Checked } }, @{ Expression = { $_.Ix } }) }
                    default { @($rows) }
                }
                foreach ($r in $ordered) {
                    $show = (-not $q) -or ([string]$r.App.Name).IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0
                    $r.Cb.Visible = $show; $r.Sz.Visible = $show; if ($r.Dc) { $r.Dc.Visible = $show }
                    if (-not $show) { continue }
                    $r.Cb.SetBounds(12, $y, $nameW, 26); $r.Sz.SetBounds($nameW + 14, $y, 70, 26)
                    if ($r.Dc) { $r.Dc.SetBounds($nameW + 94, $y, [math]::Max(200, $w - $nameW - 118), 26) }
                    $y += 32
                }
                $list.ResumeLayout()
                $ok.Location = New-Object System.Drawing.Point(($bot.ClientSize.Width - 210), 11); $no.Location = New-Object System.Drawing.Point(($bot.ClientSize.Width - 108), 11)
            }
            foreach ($r in $rows) { $r.Cb.Tag = $r; $r.Cb.Add_CheckedChanged({ if ($this.Tag.Dc) { $this.Tag.Dc.Enabled = $this.Checked }; if (-not $busy.On) { & $updCount } })
                if ($r.Dc) { $r.Dc.Add_SelectedIndexChanged({ if (-not $busy.On) { & $updCount } }) } }
            $find.Add_TextChanged({ & $layout }); $sortBy.Add_SelectedIndexChanged({ & $layout })
            $setVis = { param([bool]$On) $busy.On = $true; foreach ($r in $rows) { if ($r.Cb.Visible -and $r.Cb.Enabled) { $r.Cb.Checked = $On } }; $busy.On = $false; & $updCount }
            $all.Add_Click({ & $setVis $true }); $none.Add_Click({ & $setVis $false })
            if ($allDest) { $allDest.Add_SelectedIndexChanged({ if ($allDest.SelectedIndex -gt 0) { $busy.On = $true; foreach ($r in $rows) { if ($r.Dc -and $r.Cb.Visible) { $r.Dc.SelectedIndex = $allDest.SelectedIndex - 1 } }; $busy.On = $false; & $updCount } }) }
            $dlg.Add_Resize({ & $layout }); $dlg.Add_Shown({ & $layout; $find.Focus() })
            & $updCount
            if ($dlg.ShowDialog($Form) -ne 'OK') { $dlg.Dispose(); return }
            foreach ($r in $rows) {
                if ($r.Cb.Enabled) { Set-WzOn ([string]$r.App.Id) ([bool]$r.Cb.Checked) }
                if ($r.Dc) { $Wzs.Dest[[string]$r.App.Id] = $opts[$r.Dc.SelectedIndex].Key }
            }
            $dlg.Dispose()
            Update-WzGroups; & $Refresh
        }
        if ($Wz.AskApps -and $Catalog.Count -gt 0) {
            # Molte app: elenco a scorrimento di altezza fissa (max 6 righe) con ricerca, cosi' la finestra resta
            # ordinata anche con 30-50 app e il disco/le verifiche restano visibili senza scorrere tutta la pagina
            $Cols = 3; $MaxRows = 6
            $ColW = [int](($CW - 30 - [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth) / $Cols)
            $rows = [int][math]::Ceiling($Loose.Count / [double]$Cols)
            $ListH = if ($Loose.Count) { 26 * [math]::Max(1, [math]::Min($rows, $MaxRows)) + 4 } else { 0 }
            $GroupH = 34 * $GroupNames.Count
            $AppCard = Add-Card (T "Applicazioni") (62 + $GroupH + $ListH + 8)
            $AllBtn = New-Ctl 'System.Windows.Forms.Button' 15 24 110 26 (T "Seleziona tutte"); $AppCard.Controls.Add($AllBtn)
            $NoneBtn = New-Ctl 'System.Windows.Forms.Button' 131 24 110 26 (T "Nessuna"); $AppCard.Controls.Add($NoneBtn)
            $AppFind = $null
            $LooseDest = @($Loose | Where-Object { $_.DestAsk -and $_.Present })
            if ($LooseDest.Count -and $DestVols.Count) {
                $DestBtn = New-Ctl 'System.Windows.Forms.Button' 247 24 150 26 (T "Dove installare..."); $AppCard.Controls.Add($DestBtn)
                $DestBtn.Add_Click({ Show-WzAppPicker (T "Dove installare le applicazioni") $LooseDest })
            }
            if ($rows -gt $MaxRows) {
                $fx = if ($LooseDest.Count -and $DestVols.Count) { 410 } else { 262 }
                $fl = New-Ctl 'System.Windows.Forms.Label' $fx 28 55 20 (T "Cerca:"); $AppCard.Controls.Add($fl)
                $AppFind = New-Ctl 'System.Windows.Forms.TextBox' ($fx + 58) 25 ($CW - $fx - 88) 25 ""; $AppCard.Controls.Add($AppFind)
            }
            # Gruppi: una riga per cartella, con quante app sono scelte e il pulsante che apre l'elenco
            $gy = 60
            foreach ($g in $GroupNames) {
                $ga = @($Catalog | Where-Object { ([string]$_.Group).Trim() -eq $g })
                $gb = New-Ctl 'System.Windows.Forms.Button' 15 $gy 230 28 ([string][char]0x25B8 + "  $g  (" + $ga.Count + ")"); $gb.TextAlign = 'MiddleLeft'; $gb.Tag = $g
                $gb.Font = New-Object System.Drawing.Font($Form.Font, [System.Drawing.FontStyle]::Bold)
                $gl = New-Ctl 'System.Windows.Forms.Label' 256 ($gy + 5) ($CW - 280) 20 ""; $gl.ForeColor = $cGray
                $AppCard.Controls.Add($gb); $AppCard.Controls.Add($gl); $Wzs.GroupLbl[$g] = $gl
                $gb.Add_Click({ $g = [string]$this.Tag; Show-WzAppPicker $g @($Catalog | Where-Object { ([string]$_.Group).Trim() -eq $g }) })
                $gy += 34
            }
            Update-WzGroups
            if ($Loose.Count) {
                $AppPanel = New-Ctl 'System.Windows.Forms.Panel' 15 (60 + $GroupH) ($CW - 30) $ListH ""; $AppPanel.AutoScroll = $true; $AppCard.Controls.Add($AppPanel)
                $AppTip = New-Object System.Windows.Forms.ToolTip
                for ($i = 0; $i -lt $Loose.Count; $i++) {
                    $a = $Loose[$i]
                    $txt = if ($a.Present) { $a.Name } else { "$($a.Name) " + (T "(manca)") }
                    $cb = New-Ctl 'System.Windows.Forms.CheckBox' ($ColW * ($i % $Cols)) (26 * [int][math]::Floor($i / $Cols)) ($ColW - 6) 24 $txt
                    $cb.AutoEllipsis = $true; $AppTip.SetToolTip($cb, $txt)
                    $cb.Tag = $a; $cb.Enabled = [bool]$a.Present; $cb.Checked = ([bool]$a.Present -and [bool]$a.Default)
                    $AppPanel.Controls.Add($cb); $Checks += $cb; $Wzs.ById[[string]$a.Id] = $cb
                }
            }
            if ($AppFind) {
                $AppFind.Add_TextChanged({
                    $q = $AppFind.Text.Trim(); $n = 0
                    $AppPanel.SuspendLayout(); $AppPanel.AutoScrollPosition = New-Object System.Drawing.Point(0, 0)
                    foreach ($cb in $Checks) {
                        $show = (-not $q) -or ($cb.Text.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0)
                        $cb.Visible = $show
                        if ($show) { $cb.Location = New-Object System.Drawing.Point(($ColW * ($n % $Cols)), (26 * [int][math]::Floor($n / $Cols))); $n++ }
                    }
                    $AppPanel.ResumeLayout()
                })
            }
        }

        $AfterCombo = New-Ctl 'System.Windows.Forms.ComboBox' 15 24 ($CW - 30) 25 ""
        $AfterCombo.DropDownStyle = "DropDownList"
        foreach ($o in $AfterOpts) { [void]$AfterCombo.Items.Add($o.Text) }
        $AfterCombo.SelectedIndex = $AfterIndex
        if ($Wz.AskAfter) { $AfterCard = Add-Card (T "A fine installazione") 62; $AfterCard.Controls.Add($AfterCombo) }

        # Disco da cancellare: scelto qui (OSDCloud non chiede nulla in console e non tocca gli altri dischi)
        $DiskCard = Add-Card (T "Disco su cui installare Windows (verra' cancellato)") 62
        $DiskCombo = New-Ctl 'System.Windows.Forms.ComboBox' 15 24 ($CW - 30) 25 ""; $DiskCombo.DropDownStyle = "DropDownList"
        foreach ($dk in $Disks) { [void]$DiskCombo.Items.Add((Get-DiskText $dk)) }
        $DiskCombo.SelectedIndex = $DiskDefault
        $DiskCard.Controls.Add($DiskCombo)

        $ChkCard = Add-Card (T "Verifiche prima di cancellare il disco") 160

        $StartButton = New-Ctl 'System.Windows.Forms.Button' ($fw - 222) 12 100 28 (T "Installa"); $Bottom.Controls.Add($StartButton)
        $CancelButton = New-Ctl 'System.Windows.Forms.Button' ($fw - 114) 12 90 28 (T "Annulla"); $Bottom.Controls.Add($CancelButton)
        $Hint = New-Ctl 'System.Windows.Forms.Label' 14 17 ($fw - 250) 20 ""; $Hint.ForeColor = $cGray; $Bottom.Controls.Add($Hint)
        $Form.CancelButton = $CancelButton   # niente AcceptButton: un Invio in una casella non deve avviare la cancellazione

        $Refresh = {
            $lines = @(); $fail = $false
            foreach ($s in @($State.Static)) { $lines += $s; if ($s.Level -eq 'FAIL') { $fail = $true } }
            $sel = @(if ($Checks.Count -or $GroupNames.Count) { Get-WzSelected } else { $PresentApps | Where-Object { $State.Apps -contains $_.Id } })
            if ($Catalog.Count) { $lines += New-Check 'OK' ((T "Applicazioni selezionate: {0} di {1}") -f $sel.Count, $PresentApps.Count) }
            # Spazio sui dischi per le app (stima: peso dei file sulla chiavetta, o il valore del progetto)
            if (@($Catalog | Where-Object { [double]$_.SizeMB -gt 0 }).Count -and (Get-Command Get-WzSpace -ErrorAction SilentlyContinue)) {
                foreach ($d in @((Get-WzSpace).Values | Where-Object { $_.NeedMB -gt 0 })) {
                    if ($null -eq $d.FreeGB) { $lines += New-Check 'OK' ((T "Spazio per le app su {0}: {1}") -f $d.Name, (Format-WzSize $d.NeedMB)) }
                    elseif ($d.NeedMB -gt $d.FreeGB * 1024) { $lines += New-Check 'WARN' ((T "Spazio per le app su {0}: servono {1}, ce ne sono {2}") -f $d.Name, (Format-WzSize $d.NeedMB), (Format-WzSize ($d.FreeGB * 1024))) }
                    else { $lines += New-Check 'OK' ((T "Spazio per le app su {0}: {1}, ne restano {2}") -f $d.Name, (Format-WzSize $d.NeedMB), (Format-WzSize ($d.FreeGB * 1024 - $d.NeedMB))) }
                }
            }
            foreach ($a in $sel) { if ($a.Type -eq 'office' -and -not (Test-Path (Join-Path $OsdRoot ("Apps\" + $a.Folder + "\configuration.xml")))) { $lines += New-Check 'WARN' ((T "{0}: configuration.xml mancante") -f $a.Name) } }
            $opt = $Options[[math]::Max(0, $Combo.SelectedIndex)]
            if ($opt.Folder) {
                $inf = @(Get-ChildItem (Join-Path $DrvRoot $opt.Folder) -Recurse -Filter *.inf -ErrorAction SilentlyContinue).Count
                if ($inf -gt 0) { $lines += New-Check 'OK' ((T "Driver: {0} file .inf ({1})") -f $inf, $opt.Name) } else { $lines += New-Check 'WARN' (T "Driver: nessun file .inf nella cartella") }
            } elseif ($Options.Count -gt 1) { $lines += New-Check 'WARN' (T "Driver: nessun pacchetto per modello selezionato") }
            if ($UseBlob) {
                $pcNow = $PCBox.Text.Trim().ToUpper()
                if (Get-DomainBlob $pcNow) { $lines += New-Check 'OK' ((T "Dominio {0}: file djoin presente per {1}") -f $Dj.Domain, $pcNow) }
                else { $lines += New-Check 'WARN' ((T "Dominio: nessun file djoin per '{0}' in Config\DomainJoin (il PC non verra' aggiunto al dominio)") -f $pcNow) }
            }
            if ($CanUsmt -and $UsmtChk) {
                $ow = if ($State.Disk) { Get-StudioWindowsVolume ([int]$State.Disk.Number) } else { $null }
                $UsmtChk.Enabled = [bool]$ow
                if ($ow) { $UsmtChk.Text = (T "Salva documenti e impostazioni degli utenti del Windows presente ({0}) e ripristinali nel nuovo Windows") -f $ow }
                else { $UsmtChk.Text = T "Dati utente: sul disco scelto non c'e' un Windows da salvare" }
                if ($ow -and $UsmtChk.Checked) { $lines += New-Check 'OK' ((T "Dati utente: verranno salvati da {0} prima della cancellazione") -f $ow) }
            }
            if ($IsCloud -and -not $script:NetOk) {
                $ed = if ($EdCombo) { [string]$EdCombo.SelectedItem } else { $State.Edition }; $lg = if ($LangCombo) { [string]$LangCombo.SelectedItem } else { $State.Language }
                $lines += Get-CloudEsdCheck $OsdRoot $Deploy $ed $lg
            }
            if ($DiskCombo.SelectedIndex -lt 0) { if ($Disks.Count) { $lines += New-Check 'FAIL' (T "Scegli il disco su cui installare Windows") } }
            else {
                $dk = $Disks[$DiskCombo.SelectedIndex]
                $lines += New-Check $(if ($Disks.Count -gt 1) { 'WARN' } else { 'OK' }) (((T "Verra' cancellato il disco {0} ({1}, {2} GB)") -f $dk.Number, $dk.Name, $dk.GB) + $(if ($Disks.Count -gt 1) { T ": gli altri dischi non vengono toccati" } else { '' }))
            }
            if (@($lines | Where-Object { $_.Level -eq 'FAIL' }).Count) { $fail = $true }
            $ChkCard.SuspendLayout(); $ChkCard.Controls.Clear()
            $yy = 24; $bold = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
            foreach ($l in $lines) {
                $col = switch ($l.Level) { 'OK' { $cOk } 'WARN' { $cWarn } default { $cErr } }
                $tag = switch ($l.Level) { 'OK' { "OK" } 'WARN' { T "Attenzione" } default { T "Errore" } }
                $st = New-Ctl 'System.Windows.Forms.Label' 15 $yy 85 20 $tag; $st.ForeColor = $col; $st.Font = $bold; $ChkCard.Controls.Add($st)
                $t = New-Ctl 'System.Windows.Forms.Label' 100 $yy ($CW - 120) 20 $l.Msg; $t.AutoEllipsis = $true; $ChkCard.Controls.Add($t)
                $yy += 21
            }
            $ChkCard.Height = [math]::Max(60, $yy + 10)
            $ChkCard.ResumeLayout()
            $StartButton.Enabled = (-not $fail)
            if ($fail) { $Hint.Text = (T "Verifiche non superate: impossibile installare."); $Hint.ForeColor = $cErr }
            else { $Hint.Text = (T "Attenzione: il disco interno verra' cancellato."); $Hint.ForeColor = $cGray }
        }
        if ($AllBtn -and ($Checks.Count -or $GroupNames.Count)) {
            # con la ricerca: solo le app trovate (e i gruppi restano come sono)
            $SetAll = { param([bool]$On) $State.Busy = $true; $q = if ($AppFind) { $AppFind.Text.Trim() } else { '' }; foreach ($cb in $Checks) { if ($q -and $cb.Text.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }; $cb.Checked = ($On -and $cb.Enabled) }
                if (-not $q) { foreach ($a in @($Catalog | Where-Object { ([string]$_.Group).Trim() -and $_.Present })) { Set-WzOn ([string]$a.Id) $On } }; Update-WzGroups; $State.Busy = $false; & $Refresh }
            $AllBtn.Add_Click({ & $SetAll $true }); $NoneBtn.Add_Click({ & $SetAll $false })
            foreach ($cb in $Checks) { $cb.Add_CheckedChanged({ if (-not $State.Busy) { & $Refresh } }) }
        }
        $Combo.Add_SelectedIndexChanged({ & $Refresh })
        $DiskCombo.Add_SelectedIndexChanged({ & $Refresh })
        if ($EdCombo) { $EdCombo.Add_SelectedIndexChanged({ & $Refresh }); $LangCombo.Add_SelectedIndexChanged({ & $Refresh }) }
        if ($UseBlob) { $PCBox.Add_TextChanged({ & $Refresh }) }
        if ($UsmtChk) { $UsmtChk.Add_CheckedChanged({ & $Refresh }) }
        $Combo.SelectedIndex = $DefaultIndex
        & $Refresh
        $Form.Add_Shown({ if ($UserBox) { $UserBox.Focus() } elseif ($PCBox.Enabled) { $PCBox.Focus() } })
        $CancelButton.Add_Click({ $Form.Close() })
        $StartButton.Add_Click({
            if ($UserBox) {
                $n = $UserBox.Text.Trim()
                if ([string]::IsNullOrWhiteSpace($n)) { [System.Windows.Forms.MessageBox]::Show((T "Inserisci il nome dell'utente."), (T "Dato mancante"), "OK", "Warning") | Out-Null; $UserBox.Focus(); return }
                $why = Test-StudioUserName $n $State.PC
                if ($why) { [System.Windows.Forms.MessageBox]::Show(((T "Nome utente non valido ({0}): usa lettere, numeri, punto, trattino o underscore.") -f $why), (T "Nome non valido"), "OK", "Warning") | Out-Null; $UserBox.Focus(); return }
                $State.Name = $n
            }
            if ($PassBox) {
                if (-not $PassBox.Text) { [System.Windows.Forms.MessageBox]::Show((T "Inserisci la password dell'account Windows."), (T "Dato mancante"), "OK", "Warning") | Out-Null; $PassBox.Focus(); return }
                if ($PassBox.Text -cne $Pass2Box.Text) { [System.Windows.Forms.MessageBox]::Show((T "Le due password non coincidono."), "Password", "OK", "Warning") | Out-Null; $Pass2Box.Text = ''; $PassBox.Focus(); return }
                $State.Pass = $PassBox.Text
            }
            if ($PCBox.Enabled) {
                $pc = $PCBox.Text.Trim().ToUpper()
                if (-not (Test-StudioPCName $pc)) { [System.Windows.Forms.MessageBox]::Show((T "Nome computer non valido.") + "`n" + (T "Da 1 a 15 caratteri tra lettere, numeri e trattino (non solo numeri, non iniziare o finire con il trattino)."), (T "Nome computer non valido"), "OK", "Warning") | Out-Null; $PCBox.Focus(); return }
                $State.PC = $pc
            }
            if ($AskDomain) {
                if (-not $DomUserBox.Text.Trim() -or -not $DomPassBox.Text) { [System.Windows.Forms.MessageBox]::Show(((T "Inserisci utente e password per il join al dominio {0}.") -f $Dj.Domain), (T "Dato mancante"), "OK", "Warning") | Out-Null; $DomUserBox.Focus(); return }
                $State.DomUser = $DomUserBox.Text.Trim(); $State.DomPass = $DomPassBox.Text
            }
            if ($UsmtChk) { $State.UserState = [bool]$UsmtChk.Checked }
            $State.Driver = [math]::Max(0, $Combo.SelectedIndex)
            if ($Checks.Count -or $GroupNames.Count) { $State.Apps = @(Get-WzSelected | ForEach-Object { $_.Id }) }
            $State.After = $AfterOpts[$AfterCombo.SelectedIndex].Key
            if ($EdCombo) { $State.Edition = [string]$EdCombo.SelectedItem; $State.Language = [string]$LangCombo.SelectedItem }
            if ($DiskCombo.SelectedIndex -lt 0) { [System.Windows.Forms.MessageBox]::Show((T "Scegli il disco su cui installare Windows."), (T "Disco"), "OK", "Warning") | Out-Null; $DiskCombo.Focus(); return }
            $State.Disk = $Disks[$DiskCombo.SelectedIndex]
            # App da installare su un disco scelto: non su quello che verra' cancellato
            $State.AppDest = [ordered]@{}
            foreach ($a in @(Get-WzSelected | Where-Object { $_.DestAsk })) {
                $k = [string]$Wzs.Dest[[string]$a.Id]; $v = if ($k -and $k -ne 'system') { @($DestVols | Where-Object { $_.Key -eq $k })[0] } else { $null }
                if ($v -and $v.DiskNumber -eq [int]$State.Disk.Number) {
                    [System.Windows.Forms.MessageBox]::Show(((T "{0} e' da installare sul disco {1}, che verra' cancellato: scegli un altro disco per l'app.") -f $a.Name, (Get-StudioDestText $v)), (T "Disco"), "OK", "Warning") | Out-Null; return
                }
                if ($v) { $State.AppDest[[string]$a.Id] = $v }
            }
            if ($Wz.ConfirmDiskErase) {
                $ok = [System.Windows.Forms.MessageBox]::Show(((T "Il disco {0} ({1}, {2} GB) verra' cancellato completamente.") -f $State.Disk.Number, $State.Disk.Name, $State.Disk.GB) + "`n" + (T "Procedere con l'installazione?"), $Title, "YesNo", "Warning", "Button2")
                if ($ok -ne 'Yes') { return }
            }
            $State.Ok = $true
            $Form.Close()
        })
        # Rete non ancora pronta all'avvio (DHCP, Wi-Fi): le verifiche si ripetono ogni 20 secondi finche' qualcosa non va
        $ReTimer = New-Object System.Windows.Forms.Timer; $ReTimer.Interval = 20000
        $ReTimer.Add_Tick({
            if (-not @($State.Static | Where-Object { $_.Level -eq 'FAIL' }).Count) { $ReTimer.Stop(); return }
            $State.Static = @(Get-StaticChecks $OsdRoot $Deploy); & $Refresh
        })
        $ReTimer.Start()
        [void]$Form.ShowDialog()
        $ReTimer.Stop()
    } catch {
        Write-Host ((T "Interfaccia grafica non disponibile ({0}): uso la modalita' testuale.") -f $_.Exception.Message) -ForegroundColor Yellow
        $UseGui = $false
        $TextMode = $true
    } }

    if (-not $UseGui) {
        $interactive = [bool]$TextMode -or $false
        if ($Wz.Enabled -or $interactive) {
            if ($AskUser) {
                while ($true) {
                    $n = (Read-Host ((T "Nome dell'utente (Invio = {0})") -f $State.Name)).Trim(); if (-not $n) { $n = $State.Name }
                    $why = Test-StudioUserName $n; if (-not $why) { break }; Write-Host ((T "Nome non valido: {0}") -f $why) -ForegroundColor Yellow
                }
                $State.Name = $n
            }
            if ($Wz.AskComputerName) { $pc = ""; while (-not (Test-StudioPCName $pc)) { $pc = (Read-Host ((T "Nome computer (Invio = {0})") -f $DefaultPC)).Trim().ToUpper(); if (-not $pc) { $pc = $DefaultPC } }; $State.PC = $pc }
            if ($Wz.AskDriver -and $Options.Count -gt 1) {
                for ($i = 0; $i -lt $Options.Count; $i++) { Write-Host "  [$i] $($Options[$i].Name)" }
                $s = Read-Host ((T "Driver (Invio = {0})") -f $DefaultIndex); if ($s -match '^\d+$' -and [int]$s -lt $Options.Count) { $State.Driver = [int]$s }
            }
            if ($Wz.AskApps -and $PresentApps.Count) {
                for ($i = 0; $i -lt $PresentApps.Count; $i++) { Write-Host ("  [$i] $($PresentApps[$i].Name)" + $(if ($PresentApps[$i].Default) { ' *' } else { '' })) }
                $s = Read-Host (T "Numeri delle app da installare separati da virgola (Invio = quelle con *)")
                if ($s.Trim()) { $idx = @($s -split '[,\s]+' | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ }); $State.Apps = @(for ($i = 0; $i -lt $PresentApps.Count; $i++) { if ($idx -contains $i) { $PresentApps[$i].Id } }) }
            }
            if ($AskDomain) {
                $u = Read-Host ((T "Utente per il dominio {0} (Invio = {1})") -f $Dj.Domain, $State.DomUser); if ($u) { $State.DomUser = $u }
                $sec = Read-Host "Password" -AsSecureString
                $State.DomPass = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
            }
            if ($CanUsmt) { $State.UserState = ((Read-Host ((T "Salvare e ripristinare i dati utente di {0}? (S/n)") -f $OldWin)) -notmatch '^[nN]') }
            if ($Disks.Count -gt 1) {
                for ($i = 0; $i -lt $Disks.Count; $i++) { Write-Host "  [$i] $(Get-DiskText $Disks[$i])" }
                $s = ''; while ($s -notmatch '^\d+$' -or [int]$s -ge $Disks.Count) { $s = Read-Host (T "Disco su cui installare Windows (verra' cancellato)") }
                $State.Disk = $Disks[[int]$s]
            }
            foreach ($s in $Static) { Write-Host $s.Text }
            if ($Static | Where-Object { $_.Level -eq 'FAIL' }) { throw (T "Verifiche non superate: installazione annullata.") }
            if ($Wz.ConfirmDiskErase -and -not (Test-StudioWord (Read-Host ((T "Il disco {0} ({1}) verra' cancellato. Scrivi SI per continuare") -f $State.Disk.Number, $State.Disk.Name)) 'SI')) { throw $Cancelled }
        } else {
            Write-Host (T "Wizard disattivato: uso i valori del progetto.") -ForegroundColor Cyan
            if ($Static | Where-Object { $_.Level -eq 'FAIL' }) { foreach ($s in $Static) { Write-Host $s.Text }; throw (T "Verifiche non superate: installazione annullata.") }
            if ($Disks.Count -ne 1) { throw (T "Piu' dischi interni e nessuno scelto: attiva il wizard per scegliere quale cancellare.") }
            $State.Disk = $Disks[0]
            # Ultima occasione per fermarsi (chiavetta avviata sul PC sbagliato): 30 secondi, un tasto annulla
            for ($i = 30; $i -gt 0; $i--) {
                Write-Host ("`r" + ((T "Il disco {0} ({1}) verra' cancellato fra {2} s: premi un tasto per annullare.") -f $State.Disk.Number, $State.Disk.Name, $i) + '   ') -NoNewline -ForegroundColor Yellow
                $t = [Diagnostics.Stopwatch]::StartNew()
                while ($t.ElapsedMilliseconds -lt 1000) { try { if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); Write-Host ''; throw $Cancelled } } catch { if ($_.Exception.Message -eq $Cancelled) { throw } }; Start-Sleep -Milliseconds 100 }
            }
            Write-Host ''
        }
        if ($R.Account.Create -and -not $State.Name) { throw (T "Nessun nome utente: impostalo nel progetto o attiva la richiesta nel wizard.") }
        if ($IsCloud -and -not $script:NetOk) {
            $c = Get-CloudEsdCheck $OsdRoot $Deploy $State.Edition $State.Language
            if ($c.Level -eq 'FAIL') { throw $c.Msg }
        }
        while ($AskPass -and -not $State.Pass) {
            $p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR((Read-Host ((T "Password dell'account {0}") -f $State.Name) -AsSecureString)))
            $p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR((Read-Host (T "Ripeti la password") -AsSecureString)))
            if ($p1 -and $p1 -ceq $p2) { $State.Pass = $p1 } else { Write-Host (T "Password vuota o diversa: riprova.") -ForegroundColor Yellow }
        }
        $State.Ok = $true
    }
    if (-not $State.Ok) { throw (T "Configurazione annullata.") }

    # Dati utente: si salvano dal Windows che sta sul disco da cancellare (non dal primo trovato)
    $SelOldWin = if ($State.Disk) { Get-StudioWindowsVolume ([int]$State.Disk.Number) } else { $null }
    $Choice = $Options[$State.Driver]
    $pcOut = if ($R.ComputerName.Pattern -or $Wz.AskComputerName) { $State.PC } else { '' }
    $Sel = [ordered]@{
        UserName = $(if ($R.Account.Create) { $State.Name } else { '' }); ComputerName = $pcOut
        # Utente standard: creato amministratore per installare app e script al primo accesso, poi tolto dagli amministratori
        Password = $(if ($R.Account.Create -and $State.Pass) { $State.Pass } else { '' }); DemoteUser = [bool]($R.Account.Create -and -not $R.Account.Administrator)
        DiskNumber = $(if ($State.Disk) { [int]$State.Disk.Number } else { $null }); DiskName = $(if ($State.Disk) { Get-DiskText $State.Disk } else { '' }); DiskCount = $Disks.Count
        DiskUniqueId = $(if ($State.Disk) { [string]$State.Disk.UniqueId } else { '' }); DiskSize = $(if ($State.Disk) { [string]$State.Disk.Size } else { '' })
        Manufacturer = $Dev.Manufacturer; Model = $Dev.Friendly; HardwareId = $Dev.HardwareId; Serial = $Dev.Serial
        DriverName = $Choice.Name; DriverFolder = $Choice.Folder
        AppDest = $(if ($State.AppDest) { $State.AppDest } else { [ordered]@{} })
        Apps = @($State.Apps); AppNames = @($PresentApps | Where-Object { @($State.Apps) -contains $_.Id } | ForEach-Object { [string]$_.Name }); AfterInstall = $State.After
        OSEdition = $State.Edition; OSLanguage = $State.Language
        TaskSequence = $Ts.Id; TaskSequenceName = $Ts.Name; Type = [string]$Ts.Type
        UserState = [bool]($State.UserState -and $SelOldWin); OldWindows = $SelOldWin
        Domain = $(if ($AskDomain -and $State.DomPass) { [ordered]@{ Domain = $Dj.Domain; OU = $Dj.OU; User = $State.DomUser; Password = $State.DomPass } }
                   elseif ($UseBlob -and (Get-DomainBlob $pcOut)) { [ordered]@{ Domain = $Dj.Domain; Blob = (Get-DomainBlob $pcOut) } } else { $null })
        Timestamp = (Get-Date).ToString("o")
    }
    if ($Preview) {
        Write-Host (T "ANTEPRIMA (nulla scritto):") -ForegroundColor Cyan
        $show = $Sel | ConvertTo-Json -Depth 4 | ConvertFrom-Json
        if ($show.Password) { $show.Password = '********' }; if ($show.Domain -and $show.Domain.Password) { $show.Domain.Password = '********' }
        $show | ConvertTo-Json -Depth 4 | Write-Host; return
    }
    New-Item -ItemType Directory -Force (Split-Path $OutFile) | Out-Null
    $Sel | ConvertTo-Json -Depth 4 | Set-Content -Path $OutFile -Encoding UTF8
    Write-Host ((T "Nome computer: {0} | Utente: {1} | Driver: {2} | App: {3}") -f $pcOut, $Sel.UserName, $Choice.Name, ($State.Apps -join ', ')) -ForegroundColor Green
}
catch {
    Write-Host ((T "ERRORE: {0}") -f $_.Exception.Message) -ForegroundColor Red
    throw
}
