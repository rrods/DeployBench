# DeployBench - funzioni comuni (WinPE, primo avvio e console di Studio). PowerShell 5.1.

# ---------------------------------------------------------------- Lingua (it / en)
# Lingua dei testi mostrati sui PC: quella di DeployBench al momento della sincronizzazione (Deploy.json "Language").
# Il dizionario Lang-en.json sta nella stessa cartella di questo file. Caricamento al primo uso; qualsiasi problema
# (file mancante o rovinato) lascia l'italiano: la traduzione non deve mai fermare un'installazione.
$script:StudioCommonDir = $PSScriptRoot
$script:StudioLang = $null
function Initialize-StudioLang([string]$Language) {
    $script:StudioLang = 'it'; $script:StudioTrStrings = @{}; $script:StudioTrPatterns = @()
    try {
        if (-not $Language -and $script:StudioCommonDir) {
            $dj = Join-Path $script:StudioCommonDir 'Deploy.json'
            if (Test-Path $dj) { $Language = [string](Get-Content $dj -Raw -Encoding UTF8 | ConvertFrom-Json).Language }
        }
        if ($Language -ne 'en' -or -not $script:StudioCommonDir) { return }
        $file = Join-Path $script:StudioCommonDir 'Lang-en.json'
        if (-not (Test-Path $file)) { return }
        $j = Get-Content $file -Raw -Encoding UTF8 | ConvertFrom-Json
        $s = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
        foreach ($p in $j.strings.PSObject.Properties) { $s[$p.Name] = [string]$p.Value }
        $pt = @()
        foreach ($p in $j.patterns.PSObject.Properties) {
            $rx = '^' + ([regex]::Escape($p.Name) -replace '\\\{(\d+)}', '(?<p$1>.*?)') + '$'
            $pt += [pscustomobject]@{ Regex = [regex]::new($rx, 'Singleline'); En = [string]$p.Value }
        }
        $script:StudioTrStrings = $s; $script:StudioTrPatterns = $pt; $script:StudioLang = 'en'
    } catch { $script:StudioLang = 'it'; $script:StudioTrStrings = @{}; $script:StudioTrPatterns = @() }
}
# Traduce un testo (resta invariato in italiano o se manca la traduzione). Per i testi con valori: (T 'Disco {0}') -f $n
function T([string]$Text) {
    if ($null -eq $script:StudioLang) { Initialize-StudioLang }
    if ($script:StudioLang -ne 'en' -or -not $Text) { return $Text }
    try {
        if ($script:StudioTrStrings.ContainsKey($Text)) { return $script:StudioTrStrings[$Text] }
        $t = $Text.Replace("`r`n", "`n")
        if ($script:StudioTrStrings.ContainsKey($t)) { return $script:StudioTrStrings[$t] }
        foreach ($p in $script:StudioTrPatterns) {
            $m = $p.Regex.Match($t)
            if ($m.Success) {
                $out = $p.En
                foreach ($g in $m.Groups) { if ($g.Name -match '^p(\d+)$') { $out = $out.Replace("{$($Matches[1])}", $g.Value) } }
                return $out
            }
        }
    } catch {}
    $Text
}
# Risposta scritta in modalita' testuale: vale la parola italiana (SI, ANNULLA) o quella tradotta (YES, CANCEL)
# (nel dizionario come "parola:SI": "Annulla" e "ANNULLA" come chiavi JSON collidono in ConvertFrom-Json di PS 5.1)
function Test-StudioWord([string]$Answer, [string]$Word) { $a = ([string]$Answer).Trim(); ($a -eq $Word) -or ($a -eq (T "parola:$Word")) }

function Get-StudioTokens([string]$s) { ($s -replace '[^A-Za-z0-9\.]+', ' ').Trim().Split(' ') | Where-Object { $_ } }

# Nome dal modello: max 15 caratteri, es. "HP EliteBook 840 G9 Notebook PC" -> "EB-840-G9"
function Get-StudioModelName([string]$Model, [int]$Max = 15) {
    $skip = @('hp','hewlett','packard','dell','inc','lenovo','asus','asustek','acer','msi','micro','star',
              'microsoft','corporation','corp','fujitsu','toshiba','samsung','electronics','gigabyte',
              'technology','co','ltd','notebook','pc','computer','series','system','product','name',
              'to','be','filled','by','o.e.m.','oem','default','string','inch','workstation','desktop',
              'tower','sff','mt','small','form','factor','mobile','all','in','one')
    $clean = ($Model -replace '\d+(\.\d+)?\s*(inch|")', ' ' -replace '\b\d+\.\d+\b', ' ' -replace '[\._]', ' ')
    $tok = @(Get-StudioTokens $clean | Where-Object { $skip -notcontains $_.ToLower() } | Select-Object -Unique)
    if ($tok.Count -eq 0) { return '' }
    $name = $tok -join '-'
    while ($name.Length -gt $Max) {
        $long = $tok | Where-Object { $_ -match '^[A-Za-z]{4,}$' } | Sort-Object Length -Descending | Select-Object -First 1
        if (-not $long) { break }
        $caps = ($long -creplace '[^A-Z]', '')
        $short = if ($caps.Length -ge 2) { $caps } else { $long.Substring(0, 3) }
        $tok = @($tok | ForEach-Object { if ($_ -ceq $long) { $short } else { $_ } })
        $name = $tok -join '-'
    }
    if ($name.Length -gt $Max) { $name = $tok -join '' }
    if ($name.Length -gt $Max) { $name = $name.Substring(0, $Max) }
    return $name.Trim('-').ToUpper()
}

function Test-StudioPCName([string]$n) { ($n -match '^[A-Za-z0-9-]{1,15}$') -and ($n -notmatch '^\d+$') -and ($n -notmatch '^-|-$') }

function Get-StudioDevice {
    $d = [ordered]@{ Manufacturer = ''; Model = ''; Friendly = ''; Serial = ''; HardwareId = '' }
    $sku = ''; $board = ''
    try { $cs = Get-CimInstance Win32_ComputerSystem; $d.Manufacturer = [string]$cs.Manufacturer; $d.Model = [string]$cs.Model; $sku = [string]$cs.SystemSKUNumber } catch {}
    $d.Friendly = $d.Model
    try { $p = Get-CimInstance Win32_ComputerSystemProduct; if ($d.Manufacturer -match 'Lenovo' -and $p.Version) { $d.Friendly = [string]$p.Version } } catch {}
    try { $d.Serial = ([string](Get-CimInstance Win32_BIOS).SerialNumber).Trim() } catch {}
    try { $board = [string](Get-CimInstance Win32_BaseBoard).Product } catch {}
    $d.HardwareId = Get-StudioHardwareId $d.Manufacturer $d.Model $sku $board
    [pscustomobject]$d
}

# Nome breve del produttore, usato per la cartella Drivers\<Produttore> (HP e Hewlett-Packard -> HP).
function Get-StudioVendorKey([string]$Manufacturer) {
    switch -regex ($Manufacturer) {
        '^\s*(HP|Hewlett)' { return 'HP' }
        '^\s*Dell' { return 'Dell' }
        '^\s*Lenovo' { return 'Lenovo' }
        '^\s*Microsoft' { return 'Microsoft' }
        '^\s*ASUS' { return 'ASUS' }   # ASUSTeK COMPUTER INC.
    }
    ((($Manufacturer.Trim() -split '\s+')[0]) -replace '[^A-Za-z0-9]', '')
}

# Codice univoco del modello (non il nome commerciale):
#   HP = Platform ID della scheda madre (es. 880D); Lenovo = machine type, prime 4 lettere del modello (es. 20W0);
#   Dell, Microsoft e altri = SystemSKU (es. 0A21, Surface_Laptop_4_1952).
function Get-StudioHardwareId([string]$Manufacturer, [string]$Model, [string]$Sku, [string]$Board) {
    $junk = '^(|0+|none|n/?a|default string|to be filled.*|system sku.*|sku|not applicable|invalid)$'
    $c = @()
    switch (Get-StudioVendorKey $Manufacturer) {
        'HP' { $c = @($Board, $Sku) }
        'Lenovo' { $m = $Model.Trim(); $c = @($(if ($m.Length -ge 4) { $m.Substring(0, 4) }), $Sku) }
        default { $c = @($Sku, $Board) }
    }
    foreach ($x in $c) { $x = ([string]$x).Trim(); if ($x -and $x -notmatch $junk) { return ($x -replace '[\\/:*?"<>|]', '_') } }
    ''
}

# Fra le cartelle "<Produttore>\<ID> - <descrizione>" quella del PC: indice, -1 se non c'e'. Prima produttore e codice; poi,
# solo per i PC assemblati e le marche minori, il codice da solo: molte schede madri dichiarano un produttore generico
# ("System manufacturer"). HP, Dell, Lenovo e Microsoft restano rigidi: hanno codici corti che possono coincidere fra marche.
function Find-StudioDriverFolder([string[]]$Folders, [string]$Manufacturer, [string]$HardwareId) {
    if (-not $HardwareId) { return -1 }
    $big = 'HP', 'Dell', 'Lenovo', 'Microsoft'; $mine = Get-StudioVendorKey $Manufacturer
    foreach ($exact in $true, $false) {
        if (-not $exact -and $big -contains $mine) { break }
        for ($i = 0; $i -lt $Folders.Count; $i++) {
            $vf, $mf = $Folders[$i] -split '\\', 2
            if (-not $mf -or (Get-StudioDriverFolderId $mf) -ne $HardwareId) { continue }
            $k = Get-StudioVendorKey $vf
            if ($(if ($exact) { $k -eq $mine } else { $big -notcontains $k })) { return $i }
        }
    }
    return -1
}

# Cartella driver "<ID> - <descrizione>": conta solo l'ID prima di " - ", la descrizione e' libera.
function Get-StudioDriverFolderId([string]$Folder) { (($Folder -split ' - ', 2)[0]).Trim() }

# Espande la regola del nome computer. Variabili: %MODEL% %SERIAL% %SERIAL4% %MFR% %RAND4%
function Resolve-StudioComputerName([string]$Pattern, $Device) {
    if (-not $Pattern) { return '' }
    $serial = ($Device.Serial -replace '[^A-Za-z0-9]', '').ToUpper()
    if ($serial -match '^(0+|DEFAULTSTRING|TOBEFILLEDBYOEM|SYSTEMSERIALNUMBER|NONE)$') { $serial = '' }
    $oem = '^\s*(to be filled.*|default string|system (manufacturer|product name)|o\.?e\.?m\.?|not applicable|none)?\s*$'
    $mfr = if ($Device.Manufacturer -match $oem) { '' } else { ((($Device.Manufacturer -split '\s+')[0]) -replace '[^A-Za-z0-9]', '').ToUpper() }
    $rand = -join ((48..57) + (65..90) | Get-Random -Count 4 | ForEach-Object { [char]$_ })
    # La parte unica (seriale o casuale) non va mai tagliata a destra: con 15 caratteri si accorcia prima il
    # modello, poi il seriale da sinistra (restano le ultime cifre, che distinguono i PC dello stesso lotto).
    $sv = if ($serial) { $serial } else { $rand }
    $s4 = if ($sv.Length -ge 4) { $sv.Substring($sv.Length - 4) } else { $sv }
    $render = {
        param([string]$Model, [string]$Ser)
        $o = $Pattern -replace '%MODEL%', $Model -replace '%SERIAL4%', $s4 -replace '%SERIAL%', $Ser -replace '%MFR%', $mfr -replace '%RAND4%', $rand
        ((($o -replace '[^A-Za-z0-9-]', '') -replace '-{2,}', '-').Trim('-')).ToUpper()
    }
    $fixed = & $render '' $sv
    if ($fixed.Length -gt 15 -and $Pattern -match '%SERIAL%') {
        $keep = [math]::Max(4, $sv.Length - ($fixed.Length - 15))
        if ($keep -lt $sv.Length) { $sv = $sv.Substring($sv.Length - $keep) }
        $fixed = & $render '' $sv
    }
    $model = ''
    if ($Pattern -match '%MODEL%') {
        $budget = 15 - $fixed.Length - $(if ($fixed) { 1 } else { 0 })   # 1 = trattino di separazione
        if ($budget -ge 2) { $model = if ($Device.Friendly -match $oem) { 'PC' } else { Get-StudioModelName $Device.Friendly $budget }; if (-not $model) { $model = 'PC' } }
    }
    $out = & $render $model $sv
    # ancora troppo lungo (testo fisso lungo): si tiene la parte finale, dove sta la parte unica
    if ($out.Length -gt 15) {
        $k = $out.LastIndexOf('-')
        if ($k -gt 0 -and ($out.Length - $k) -le 9) { $tail = $out.Substring($k); $out = $out.Substring(0, 15 - $tail.Length).TrimEnd('-') + $tail }
        else { $out = $out.Substring($out.Length - 15).Trim('-') }
    }
    if ($out -match '^\d+$' -or $out -in 'SYSTEM', 'NETWORK', 'LOCAL', 'ANONYMOUS', 'BATCH', 'DIALUP', 'INTERACTIVE', 'SERVICE', 'NULL', 'GATEWAY', 'INTERNET', 'BUILTIN', 'DOMAIN') {
        $out = "PC-" + $(if ($out.Length -gt 12) { $out.Substring($out.Length - 12) } else { $out })
    }
    if (-not $out) { $out = "PC-$rand" }
    return $out
}

# Dischi da non proporre mai per l'installazione: quelli che contengono la chiavetta/ISO ($Root) e quelli che
# non sono dischi interni (USB, schede SD/MMC, dischi virtuali montati). Il BusType da solo non basta: alcuni
# box USB/Thunderbolt si presentano come SCSI o NVMe e la chiavetta puo' essere un secondo SSD interno.
$script:StudioNonInstallBus = @('USB', 'SD', 'MMC', 'Virtual', 'File Backed Virtual', 'MAX', 'Unknown', '1394')
function Get-StudioMediaDiskNumbers([string]$Root) {
    $n = @()
    foreach ($p in @($Root, $env:SystemDrive)) {
        if ($p -and $p -match '^[A-Za-z]' -and $p.Substring(0, 1) -notin 'X', 'x') {
            try { $n += @(Get-Partition -DriveLetter $p.Substring(0, 1) -ErrorAction Stop | ForEach-Object { [int]$_.DiskNumber }) } catch {}
        }
    }
    @($n | Select-Object -Unique)
}
function Test-StudioInstallDisk($Disk, [int[]]$MediaDisks) {
    if ([string]$Disk.BusType -in $script:StudioNonInstallBus) { return $false }
    if ($MediaDisks -contains [int]$Disk.Number) { return $false }
    $true
}

# Si puo' scrivere sul supporto? No per ISO/DVD (anche virtuale nelle VM) e chiavette protette: i log restano sul PC.
function Test-StudioWritable([string]$Root) {
    if (-not $Root) { return $false }
    if ($Root -match '^[A-Za-z]:') { try { if ((Get-Volume -DriveLetter $Root.Substring(0, 1) -ErrorAction Stop).DriveType -eq 'CD-ROM') { return $false } } catch {} }
    try { $t = Join-Path $Root (".db-write-test-" + [guid]::NewGuid().ToString('N')); [IO.File]::WriteAllText($t, ''); Remove-Item -LiteralPath $t -Force; $true } catch { $false }
}

# Volume che contiene la configurazione Studio (chiavetta). Esclude X: (RAM WinPE) e C:.
# La configurazione puo' essere sia sulla partizione dati (NTFS) sia nel supporto di avvio (Media\OSDCloud,
# per ISO e VM): si preferisce l'unita' che ha anche i contenuti (Apps/Drivers/OS), poi una NTFS.
function Find-StudioRoot {
    $best = $null; $bestScore = -1
    # [IO.DriveInfo] e non Get-PSDrive: una chiavetta inserita mentre lo script gira compare subito
    $drv = @(try { [IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady } | ForEach-Object { [pscustomobject]@{ Name = $_.Name.Substring(0, 1).ToUpper(); Root = $_.Name } } } catch { Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue })
    foreach ($d in $drv) {
        if ($d.Name -eq 'X') { continue }
        # C: si esclude solo se ha Windows (in WinPE su un PC vuoto la chiavetta puo' essere C:)
        if ($d.Name -eq 'C' -and (Test-Path 'C:\Windows\System32' -ErrorAction SilentlyContinue)) { continue }
        $p = Join-Path $d.Root 'OSDCloud\Config\Studio\Deploy.json'
        if (-not (Test-Path $p -ErrorAction SilentlyContinue)) { continue }
        $score = 0
        foreach ($c in 'Apps', 'Drivers', 'OS', 'DriverPacks') { if (Get-ChildItem (Join-Path $d.Root "OSDCloud\$c") -ErrorAction SilentlyContinue | Select-Object -First 1) { $score += 2 } }
        try { if ((Get-Volume -DriveLetter $d.Name -ErrorAction Stop).FileSystem -eq 'NTFS') { $score += 1 } } catch {}
        if ($score -gt $bestScore) { $best = $d.Root; $bestScore = $score }
    }
    # In Windows (primo avvio, desktop): copia locale fatta in WinPE (deploy da rete o chiavetta tolta)
    if (-not $best -and $env:SystemDrive -ne 'X:' -and (Test-Path 'C:\DeployBenchCache\OSDCloud\Config\Studio\Deploy.json')) { $best = 'C:\DeployBenchCache\' }
    return $best
}

# ---------------------------------------------------------------- Sequenze di attivita' (come MDT)
function Get-StudioTaskSequence($Deploy, [string]$Id) {
    $all = @($Deploy.TaskSequences | Where-Object { $_ -and $_.Enabled })
    $t = $all | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if (-not $t) { $t = $all | Select-Object -First 1 }
    if (-not $t) { $t = [pscustomobject]@{ Id = 'STD'; Name = (T 'Installazione standard'); Type = 'Client'; OS = 'project'; AppsProfile = ''; DriversProfile = ''; UserState = $false; DomainJoin = $false } }
    $t
}
# Sistema operativo della sequenza: quello del progetto o uno importato (WIM nel workspace, anche Server)
function Resolve-StudioOS($Deploy, $Ts) {
    if ($Ts -and $Ts.OS -and $Ts.OS -ne 'project') {
        $o = @($Deploy.OperatingSystems) | Where-Object { $_.Id -eq $Ts.OS } | Select-Object -First 1
        if ($o) {
            return [pscustomobject]@{ Source = 'CustomWim'; CustomWim = [string]$o.File; ImageIndex = [int]$o.Index; ImageName = [string]$o.ImageName; ImageVersion = [string]$o.Version
                Name = [string]$o.Name; Edition = ''; Language = [string]$Deploy.OS.Language; Activation = ''; Server = [bool]$o.Server; Imported = $true }
        }
        # Windows della sequenza non piu' in elenco: mai quello del progetto al suo posto, il file inesistente ferma il wizard
        return [pscustomobject]@{ Source = 'CustomWim'; CustomWim = "OS\$($Ts.OS)"; ImageIndex = 1; ImageName = ''; ImageVersion = ''
            Name = [string]$Ts.OS; Edition = ''; Language = [string]$Deploy.OS.Language; Activation = ''; Server = $false; Imported = $true }
    }
    $Deploy.OS
}
# Elenco "a;b*;c?" -> vero se Name corrisponde a uno dei modelli
function Test-StudioMatch([string]$Name, [string]$Patterns) {
    if (-not $Patterns -or $Patterns.Trim() -eq '*') { return $true }
    # Un nome senza '\' (es. 'HP', come lo salva l'editor) vale per tutta la cartella del produttore: 'HP\*'
    foreach ($p in ($Patterns -split ';')) { $p = $p.Trim(); if ($p -and ($Name -eq $p -or $Name -like $p -or ($Name.Contains('\') -and -not $p.Contains('\') -and $Name -like ($p + '\*')))) { return $true } }
    return $false
}
function Get-StudioProfile($Deploy, [string]$Name) {
    if (-not $Name) { return $null }
    @($Deploy.SelectionProfiles) | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
}
# Volume con un Windows gia' installato (da WinPE): per USMT e per l'acquisizione
function Get-StudioWindowsVolume([int]$DiskNumber = -1) {
    if ($DiskNumber -ge 0) {
        foreach ($p in @(Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })) {
            $r = "$($p.DriveLetter):"; if ($r -ne 'X:' -and (Test-Path "$r\Windows\System32\config\SOFTWARE" -ErrorAction SilentlyContinue)) { return $r }
        }
        return $null
    }
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        if ($d.Name -eq 'X') { continue }
        if (Test-Path (Join-Path $d.Root 'Windows\System32\config\SOFTWARE') -ErrorAction SilentlyContinue) { return $d.Root.TrimEnd('\') }
    }
    $null
}
# Scrittura su $Root durante il deploy (log): sempre su una deployment share; sulla chiavetta solo se il
# progetto lo chiede (Supporti > "Durante il deploy scrivi i log sulla chiavetta", spento di serie)
function Test-StudioRootWriteAllowed($Root, $Deploy) {
    if (-not $Root) { return $false }
    if ($Deploy -and $Deploy.Media -and $Deploy.Media.WriteToUsb) { return $true }
    if ([string]$Root -like '\\*') { return $true }
    try { return ([IO.DriveInfo]::new(([string]$Root).Substring(0, 1)).DriveType -eq 'Network') } catch { return $false }
}
# Attende un processo con un tempo massimo (poi chiude tutto l'albero); con una finestra WinForms aperta la tiene viva
function Wait-StudioProc($P, [int]$TimeoutMin = 60) {
    # Handle letto subito: senza, un processo che finisce in fretta perde il codice di uscita (ExitCode vuoto)
    $null = $P.Handle
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $forms = [bool]('System.Windows.Forms.Application' -as [type])
    while (-not $P.HasExited) {
        if ($forms) { [System.Windows.Forms.Application]::DoEvents() }
        Start-Sleep -Milliseconds 200
        if ($sw.Elapsed.TotalMinutes -gt $TimeoutMin) {
            & "$env:SystemRoot\System32\taskkill.exe" /PID $P.Id /T /F 2>$null | Out-Null
            throw ((T "tempo massimo ({0} min) superato") -f $TimeoutMin)
        }
    }
    $P.WaitForExit()
    return $P.ExitCode
}
# Condizione di un passo o di uno script (vuota = sempre): espressione PowerShell con
# $Model, $Manufacturer, $Serial, $ComputerName e $Apps (app scelte nel wizard, nome e Id)
function Test-StudioCondition([string]$Condition, $Sel, [string]$What) {
    if (-not $Condition -or -not $Condition.Trim()) { return $true }
    $Model = [string]$Sel.Model; $Manufacturer = [string]$Sel.Manufacturer; $Serial = [string]$Sel.Serial; $ComputerName = [string]$Sel.ComputerName
    $Apps = @(@($Sel.AppNames) + @($Sel.Apps) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    try { return [bool](Invoke-Expression $Condition) }
    catch { Write-Host ((T "Condizione non valida in '{0}': {1}") -f $What, $_.Exception.Message) -ForegroundColor Yellow; return $false }
}
# Condizione di uno script delle pagina Script (Deploy.json, ScriptConditions["Fase/nome file"])
function Get-StudioScriptCondition($Deploy, [string]$Phase, [string]$Name) {
    if (-not $Deploy -or -not $Deploy.ScriptConditions) { return '' }
    $p = $Deploy.ScriptConditions.PSObject.Properties["$Phase/$Name"]
    if ($p) { [string]$p.Value } else { '' }
}
# Ordine di uno script della pagina Script (Deploy.json, ScriptSeq["Fase/nome file"]): numero > 0, altrimenti 0 (= in fondo, per nome)
function Get-StudioScriptSeq($Deploy, [string]$Phase, [string]$Name) {
    if (-not $Deploy -or -not $Deploy.ScriptSeq) { return 0 }
    $p = $Deploy.ScriptSeq.PSObject.Properties["$Phase/$Name"]; $n = 0
    if ($p -and [int]::TryParse([string]$p.Value, [ref]$n) -and $n -gt 0) { $n } else { 0 }
}

# Esegue i passi personalizzati di una fase (PreInstall | PostInstall | FirstBoot | Desktop)
function Invoke-StudioSteps($Deploy, $Sel, [string]$Phase, $Root) {
    $ts = [string]$Sel.TaskSequence
    $steps = @($Deploy.TaskSteps | Where-Object { $_ -and $_.Enabled -and $_.Phase -eq $Phase -and (-not $_.Ts -or $_.Ts -eq $ts) })
    $failed = @()
    foreach ($s in $steps) {
        if (-not (Test-StudioCondition ([string]$s.Condition) $Sel $s.Name)) { Write-Host ((T "Passo '{0}': condizione falsa, saltato.") -f $s.Name) -ForegroundColor DarkGray; continue }
        Write-Host ((T "Passo '{0}' ({1})...") -f $s.Name, $Phase) -ForegroundColor Cyan
        $code = 0
        try {
            if ($s.Type -eq 'Command') {
                $p = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', [string]$s.Value) -PassThru -NoNewWindow
                $code = Wait-StudioProc $p $(if ($s.TimeoutMin) { [int]$s.TimeoutMin } else { 60 })
            } else {
                $file = $null
                foreach ($base in @($(if ($Root) { Join-Path $Root 'OSDCloud' }), 'C:\OSDCloud\Studio\Steps')) {
                    if (-not $base) { continue }
                    $c = Join-Path $base ([string]$s.Value); if (Test-Path $c) { $file = $c; break }
                    $c = Join-Path $base (Split-Path ([string]$s.Value) -Leaf); if (Test-Path $c) { $file = $c; break }
                }
                if (-not $file) { throw ((T "script non trovato: {0}") -f $s.Value) }
                $p = switch -Regex ($file) {
                    '\.ps1$' { Start-Process powershell.exe -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$file`"") -PassThru -NoNewWindow }
                    '\.(cmd|bat)$' { Start-Process cmd.exe -ArgumentList @('/c', "`"`"$file`" < nul`"") -PassThru -NoNewWindow }
                    default { Start-Process $file -PassThru -NoNewWindow }
                }
                $code = Wait-StudioProc $p $(if ($s.TimeoutMin) { [int]$s.TimeoutMin } else { 60 })
            }
        } catch { $code = -1; Write-Host ((T "ERRORE passo '{0}': {1}") -f $s.Name, $_.Exception.Message) -ForegroundColor Red }
        if ($code -ne 0) {
            Write-Host ((T "Passo '{0}': codice {1}") -f $s.Name, $code) -ForegroundColor Yellow
            $failed += "$($s.Name) ($code)"
            if (-not $s.ContinueOnError) { throw ((T "Passo '{0}' non riuscito (codice {1}).") -f $s.Name, $code) }
        }
    }
    $failed
}

# ---------------------------------------------------------------- Verifica dopo l'installazione (colonna "Verifica")
# Uno o piu' percorsi separati da ';' che devono esistere dopo l'installazione: variabili d'ambiente (%ProgramFiles%,
# $env:ProgramFiles), {Dest} = cartella sul disco scelto e caratteri jolly. Restituisce quelli che mancano.
function Get-StudioVerifyPaths([string]$Verify, [string]$Dest = '') {
    @(foreach ($v in ($Verify -split ';')) {
        $v = $v.Trim().Trim('"'); if (-not $v) { continue }
        $v = [regex]::Replace($v, '\$env:([A-Za-z0-9_()]+)', { param($m) [Environment]::GetEnvironmentVariable($m.Groups[1].Value) })
        $v = [Environment]::ExpandEnvironmentVariables($v)
        if ($Dest) { $v = $v.Replace('{Dest}', $Dest.TrimEnd('\')) } elseif ($v.Contains('{Dest}')) { continue }   # nessun disco scelto
        $v
    })
}
function Get-StudioVerifyMissing([string]$Verify, [string]$Dest = '') {
    @(foreach ($p in (Get-StudioVerifyPaths $Verify $Dest)) { if (-not (Test-Path -Path $p -ErrorAction SilentlyContinue)) { $p } })
}

# ---------------------------------------------------------------- Disco scelto per un'app (colonna "Disco")
# Nel wizard (WinPE): partizioni con lettera dei dischi interni (non la chiavetta), NTFS/ReFS, almeno 1 GB.
# Il disco si ricorda per l'identificativo della partizione (GPT) o firma del disco + posizione (MBR), non per la
# lettera: in WinPE e in Windows le lettere possono essere diverse.
function Get-StudioDestVolumes([string]$Root) {
    $media = Get-StudioMediaDiskNumbers $Root
    $out = @()
    try {
        $disks = @{}; foreach ($d in @(Get-Disk -ErrorAction Stop)) { if (Test-StudioInstallDisk $d $media) { $disks[[int]$d.Number] = $d } }
        foreach ($p in @(Get-Partition -ErrorAction Stop | Where-Object { $_.DriveLetter -and $disks.ContainsKey([int]$_.DiskNumber) } | Sort-Object DiskNumber, Offset)) {
            $v = $p | Get-Volume -ErrorAction SilentlyContinue
            if (-not $v -or [string]$v.FileSystem -notin 'NTFS', 'ReFS' -or $v.Size -lt 1GB) { continue }
            $d = $disks[[int]$p.DiskNumber]
            $pg = [string]$p.Guid; $sig = $(if ($d.Signature) { [string]$d.Signature } else { '' })
            $out += [pscustomobject][ordered]@{
                Key = $(if ($pg) { $pg } else { "$sig/$($p.Offset)" }); PartGuid = $pg; DiskSig = $sig; Offset = [string]$p.Offset
                DiskNumber = [int]$p.DiskNumber; Letter = [string]$p.DriveLetter; Label = [string]$v.FileSystemLabel
                SizeGB = [math]::Round($v.Size / 1GB); FreeGB = [math]::Round($v.SizeRemaining / 1GB); DiskName = [string]$d.FriendlyName }
        }
    } catch {}
    $out
}
function Get-StudioDestText($v) {
    if (-not $v -or $v.Key -eq 'system') { return (T "Disco di Windows (C:)") }
    $n = if ($v.Label) { $v.Label } else { (T "Disco {0}") -f $v.DiskNumber }
    (T "{0} ({1}:)  -  {2} GB liberi di {3}  -  {4}") -f $n, $v.Letter, $v.FreeGB, $v.SizeGB, $v.DiskName
}
# In Windows: radice (es. "D:\") del disco scelto nel wizard; $null se non si trova. Una partizione senza lettera ne riceve una.
function Resolve-StudioDestRoot($d) {
    if (-not $d -or [string]$d.Key -eq 'system' -or -not $d.Key) { return "$env:SystemDrive\" }
    try {
        $p = $null
        if ($d.PartGuid) { $p = @(Get-Partition -ErrorAction Stop | Where-Object { [string]$_.Guid -eq [string]$d.PartGuid })[0] }
        if (-not $p -and $d.DiskSig) {
            $dk = @(Get-Disk -ErrorAction Stop | Where-Object { [string]$_.Signature -eq [string]$d.DiskSig })[0]
            if ($dk) { $p = @(Get-Partition -DiskNumber $dk.Number -ErrorAction Stop | Where-Object { [string]$_.Offset -eq [string]$d.Offset })[0] }
        }
        if ($p -and -not $p.DriveLetter) {
            $p | Add-PartitionAccessPath -AssignDriveLetter -ErrorAction Stop
            $p = Get-Partition -DiskNumber $p.DiskNumber -PartitionNumber $p.PartitionNumber
        }
        if ($p -and $p.DriveLetter) { return "$($p.DriveLetter):\" }
    } catch {}
    $null
}
# Cartella finale di un'app: <radice>\<Sottocartella>, con {Name} {Id} {Folder}. Predefinita: il nome dell'app.
function Get-StudioAppDestPath([string]$RootPath, $App) {
    $sub = [string]$App.DestPath; if (-not $sub.Trim()) { $sub = '{Name}' }
    $clean = { param($x) ([string]$x -replace '[\\/:*?"<>|]', '').Trim() }
    # {Folder} puo' avere sottocartelle (Vendor\App): si tengono
    $fold = ((([string]$App.Folder) -split '[\\/]') | ForEach-Object { & $clean $_ } | Where-Object { $_ }) -join '\'
    $sub = $sub.Replace('{Name}', (& $clean $App.Name)).Replace('{Id}', (& $clean $App.Id)).Replace('{Folder}', $fold)
    # Ogni pezzo del percorso ripulito: niente lettera di unita', niente '..' o '.', niente caratteri non validi
    $parts = @(($sub -replace '^[A-Za-z]:', '') -split '[\\/]' | ForEach-Object { ([string]$_ -replace '[:*?"<>|]', '').Trim().TrimEnd('.') } | Where-Object { $_ -and $_ -ne '.' -and $_ -ne '..' })
    $base = $RootPath.TrimEnd('\') + '\'
    if (-not $parts.Count) { return $base }
    $base + ($parts -join '\')
}

function Get-StudioJson([string]$Path) { if (Test-Path $Path) { Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null } }

function ConvertTo-XmlText([string]$s) { [System.Security.SecurityElement]::Escape([string]$s) }

# unattend.xml dalle regole (Deploy.json) e dalle scelte del wizard (Selection)
# Nome account locale come lo scrive l'unattend (usato anche per toglierlo dagli amministratori)
function Get-StudioSamName([string]$Name) {
    $sam = ($Name -replace '[^a-zA-Z0-9._-]', '')
    if ($sam.Length -gt 20) { $sam = $sam.Substring(0, 20) }
    $sam.TrimEnd('.')
}
# Nome dell'account locale: '' se valido, altrimenti il motivo. Vale per wizard grafico e testuale.
function Test-StudioUserName([string]$Name, [string]$ComputerName = '') {
    $n = $Name.Trim()
    if (-not $n) { return (T "nome vuoto") }
    if ($n -match '[\\/:*?"<>|@\[\];=+,]') { return (T "caratteri non ammessi") }
    $sam = Get-StudioSamName $n
    if (-not $sam) { return (T "usa lettere, numeri, punto, trattino o underscore") }
    if ($sam -match '^(administrator|admin|guest|defaultaccount|wdagutilityaccount|defaultuser\d*|system|none|everyone|users|administrators)$') { return (T "nome riservato da Windows") }
    if ($ComputerName -and $sam -eq $ComputerName) { return (T "uguale al nome del computer") }
    ''
}
# Password nell'unattend: formato "non in chiaro" di Setup (Base64 UTF-16 di password + 'Password')
function Get-StudioUnattendPassword([string]$Pass) {
    if (-not $Pass) { return '<Password><Value></Value><PlainText>true</PlainText></Password>' }
    '<Password><Value>' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Pass + 'Password')) + '</Value><PlainText>false</PlainText></Password>'
}
function New-StudioUnattend($Rules, $Sel) {
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'amd64' }
    $ns = 'processorArchitecture="' + $arch + '" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"'
    $pc = [string]$Sel.ComputerName
    if (-not (Test-StudioPCName $pc)) { $pc = '*' }
    $L = $Rules.Locale
    $O = $Rules.OOBE
    $A = $Rules.Account
    function B($v) { if ($v) { 'true' } else { 'false' } }

    $acct = ''
    $auto = ''
    if ($A.Create -and $Sel.UserName) {
        $sam = Get-StudioSamName ([string]$Sel.UserName)
        $disp = if ($A.DisplayName) { $A.DisplayName } else { $Sel.UserName }
        # Utente standard (DemoteUser): amministratore fino alla fine delle app del primo accesso, poi Install-Apps lo toglie
        $grp = if ($A.Administrator -or $Sel.DemoteUser) { 'Administrators' } else { 'Users' }
        $pw = Get-StudioUnattendPassword ([string]$Sel.Password)
        $acct = @"
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>$(ConvertTo-XmlText $sam)</Name>
            <DisplayName>$(ConvertTo-XmlText $disp)</DisplayName>
            <Group>$grp</Group>
            $pw
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
"@
        if ($A.AutoLogon) {
            $auto = @"
      <AutoLogon>
        <Enabled>true</Enabled>
        <LogonCount>1</LogonCount>
        <Username>$(ConvertTo-XmlText $sam)</Username>
        $pw
      </AutoLogon>
"@
        }
    }
    $tz = if ($L.TimeZone) { "      <TimeZone>$(ConvertTo-XmlText $L.TimeZone)</TimeZone>`r`n" } else { '' }
    # Modalita' controllo (Audit): Windows si avvia come Administrator integrato invece dell'OOBE
    $audit = ''
    if ($Rules.Deploy.AuditMode) {
        $audit = @"
    <component name="Microsoft-Windows-Deployment" $ns>
      <Reseal><Mode>Audit</Mode></Reseal>
    </component>
"@
    }
    # Audit + Autopilot (come Set-OSDCloudUnattendAuditModeAutopilot): all'avvio in Audit registra il PC con Get-WindowsAutopilotInfo
    $auditUser = ''
    if ($Rules.Deploy.AuditMode -and $Rules.Deploy.AuditAutopilot) {
        $auditUser = @"
  <settings pass="auditUser">
    <component name="Microsoft-Windows-Deployment" $ns>
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Description>DeployBench - hash Autopilot</Description>
          <Path>PowerShell -NoProfile -ExecutionPolicy Bypass -File C:\OSDCloud\Studio\Autopilot-Hash.ps1 -Export -Upload</Path>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
"@
    }
    # Join al dominio (Microsoft-Windows-UnattendedJoin): credenziali dal wizard o blob djoin offline
    $join = ''
    $D = $Sel.Domain
    if ($D -and $D.Domain) {
        if ($D.Blob) {
            $ident = "        <Provisioning><AccountData>$(ConvertTo-XmlText ([string]$D.Blob).Trim())</AccountData></Provisioning>"
        } else {
            $u = [string]$D.User; $ud = [string]$D.Domain
            if ($u -match '^(.+)\\(.+)$') { $ud = $Matches[1]; $u = $Matches[2] } elseif ($u -match '^(.+)@(.+)$') { $u = $Matches[1]; $ud = $Matches[2] }
            $ou = if ($D.OU) { "`r`n        <MachineObjectOU>$(ConvertTo-XmlText $D.OU)</MachineObjectOU>" } else { '' }
            $ident = @"
        <Credentials>
          <Domain>$(ConvertTo-XmlText $ud)</Domain>
          <Username>$(ConvertTo-XmlText $u)</Username>
          <Password>$(ConvertTo-XmlText $D.Password)</Password>
        </Credentials>
        <JoinDomain>$(ConvertTo-XmlText $D.Domain)</JoinDomain>$ou
"@
        }
        $join = @"
    <component name="Microsoft-Windows-UnattendedJoin" $ns>
      <Identification>
$ident
      </Identification>
    </component>
"@ + "`r`n"
    }
    $intl = ''
    if ($L.UILanguage -or $L.InputLocale) {
        $intl = @"
    <component name="Microsoft-Windows-International-Core" $ns>
      <InputLocale>$(ConvertTo-XmlText $L.InputLocale)</InputLocale>
      <SystemLocale>$(ConvertTo-XmlText $L.SystemLocale)</SystemLocale>
      <UILanguage>$(ConvertTo-XmlText $L.UILanguage)</UILanguage>
      <UserLocale>$(ConvertTo-XmlText $L.UserLocale)</UserLocale>
    </component>
"@
    }
    @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" $ns>
      <ComputerName>$pc</ComputerName>
$tz    </component>
$join  </settings>
  <settings pass="oobeSystem">
$intl    <component name="Microsoft-Windows-Shell-Setup" $ns>
      <OOBE>
        <HideEULAPage>$(B $O.HideEULAPage)</HideEULAPage>
        <HideOEMRegistrationScreen>$(B $O.HideOEMRegistrationScreen)</HideOEMRegistrationScreen>
        <HideOnlineAccountScreens>$(B $O.HideOnlineAccountScreens)</HideOnlineAccountScreens>
        <HideWirelessSetupInOOBE>$(B $O.HideWirelessSetupInOOBE)</HideWirelessSetupInOOBE>
        <HideLocalAccountScreen>$(B ($O.HideLocalAccountScreen -and $acct))</HideLocalAccountScreen>
        <ProtectYourPC>$(if ([int]$O.ProtectYourPC -in 1, 2, 3) { [int]$O.ProtectYourPC } else { 3 })</ProtectYourPC>
        <NetworkLocation>$($O.NetworkLocation)</NetworkLocation>
      </OOBE>
$acct$auto$tz    </component>
$audit  </settings>
$auditUser</unattend>
"@
}
