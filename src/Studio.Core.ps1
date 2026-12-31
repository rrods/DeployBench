# DeployBench - Core: modello del progetto, percorsi, prerequisiti.
# Un "progetto" e' un workspace OSDCloud con dentro studio.json (come una deployment share MDT).

$script:StudioVersion = '0.8.16'
# Versione del modulo OSD con cui questa versione di DeployBench e' stata provata: installata da 'Installa' in Prerequisiti
$script:StudioOsdTested = '26.11.26.1'
$script:StudioRoot    = Split-Path -Parent $PSScriptRoot

# ---------------------------------------------------------------- Lingua dell'interfaccia
# Il testo nel codice e nello XAML e' in italiano; lang\<codice>.json contiene le traduzioni:
# "strings" = corrispondenza esatta, "patterns" = testi con parti variabili {0}, {1}...
# Migrazione dalle versioni con il vecchio nome (impostazioni e progetti recenti)
$oldCfg = Join-Path $env:APPDATA 'OSDCloudStudio'; $newCfg = Join-Path $env:APPDATA 'DeployBench'
if ((Test-Path $oldCfg) -and -not (Test-Path $newCfg)) { try { Copy-Item $oldCfg $newCfg -Recurse -ErrorAction Stop } catch {} }
$script:SettingsFile = Join-Path $env:APPDATA 'DeployBench\settings.json'
function Get-StudioSettings {
    $s = [ordered]@{ Language = $null }   # primo avvio: decide Initialize-StudioLanguage
    if (Test-Path $script:SettingsFile) { try { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $s[$p.Name] = $p.Value } } catch {} }
    $s
}
function Set-StudioSetting([string]$Name, $Value) {
    $s = Get-StudioSettings; $s[$Name] = $Value
    New-Item -ItemType Directory -Force (Split-Path $script:SettingsFile) | Out-Null
    [IO.File]::WriteAllText($script:SettingsFile, ($s | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
}
function Initialize-StudioLanguage([string]$Language) {
    if (-not $Language) { $Language = (Get-StudioSettings).Language }
    # primo avvio: inglese, anche su un Windows in italiano (si cambia da ? > Lingua / Language)
    if (-not $Language) { $Language = 'en' }
    $script:Lang = $Language; $script:TrStrings = @{}; $script:TrPatterns = @()
    $file = Join-Path $script:StudioRoot "lang\$Language.json"
    if ($Language -eq 'it' -or -not (Test-Path $file)) { $script:Lang = 'it'; return }
    $j = Get-Content $file -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $j.strings.PSObject.Properties) { $script:TrStrings[$p.Name] = $p.Value }
    foreach ($p in $j.patterns.PSObject.Properties) {
        $rx = '^' + ([regex]::Escape($p.Name) -replace '\\\{(\d+)}', '(?<p$1>.*?)') + '$'
        $script:TrPatterns += [pscustomobject]@{ Regex = [regex]::new($rx, 'Singleline'); En = $p.Value }
    }
}
# Traduce un testo (resta invariato se non c'e' traduzione)
function Tr([string]$Text) {
    if ($script:Lang -eq 'it' -or -not $Text) { return $Text }
    if ($script:TrStrings.ContainsKey($Text)) { return $script:TrStrings[$Text] }
    $t = $Text.Replace("`r`n", "`n")
    if ($script:TrStrings.ContainsKey($t)) { return $script:TrStrings[$t] }
    foreach ($p in $script:TrPatterns) {
        $m = $p.Regex.Match($t)
        if ($m.Success) {
            $out = $p.En
            foreach ($g in $m.Groups) {
                if ($g.Name -match '^p(\d+)$') {
                    # valori tra apici (nomi di profili, sequenze, progetti) restano come li ha scritti l'utente
                    $quoted = $g.Index -gt 0 -and $t[$g.Index - 1] -eq "'"
                    $out = $out.Replace("{$($Matches[1])}", $(if ($quoted) { $g.Value } else { Tr $g.Value }))
                }
            }
            return $out
        }
    }
    $Text
}
Initialize-StudioLanguage

# ---------------------------------------------------------------- JSON <-> hashtable
function ConvertTo-StudioHashtable($InputObject) {
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in $InputObject.Keys) { $h[$k] = ConvertTo-StudioHashtable $InputObject[$k] }
        return $h
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $InputObject.PSObject.Properties) { $h[$p.Name] = ConvertTo-StudioHashtable $p.Value }
        return $h
    }
    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        return , @($InputObject | ForEach-Object { ConvertTo-StudioHashtable $_ })
    }
    return $InputObject
}

# Unisce i default con quanto letto da file: le chiavi nuove dei default compaiono anche nei progetti vecchi.
function Merge-StudioDefaults($Default, $Loaded) {
    # Elenchi: "return ," evita che PowerShell trasformi un array vuoto in $null.
    # Un elenco salvato per errore come {} (versioni precedenti) torna un elenco vuoto.
    if ($Default -is [array]) {
        if ($null -eq $Loaded) { return , @($Default) }
        if ($Loaded -is [System.Collections.IDictionary] -and $Loaded.Count -eq 0) { return , @() }
        if ($Loaded -is [array]) { return , $Loaded }
        return , @($Loaded)
    }
    if ($Default -isnot [System.Collections.IDictionary] -or $Loaded -isnot [System.Collections.IDictionary]) {
        if ($null -eq $Loaded) { return $Default } else { return $Loaded }
    }
    $out = [ordered]@{}
    foreach ($k in $Default.Keys) {
        if ($Loaded.Contains($k)) { $out[$k] = Merge-StudioDefaults $Default[$k] $Loaded[$k] } else { $out[$k] = $Default[$k] }
    }
    foreach ($k in $Loaded.Keys) { if (-not $out.Contains($k)) { $out[$k] = $Loaded[$k] } }
    return $out
}

function Get-StudioValue($Object, [string]$Path) {
    $cur = $Object
    foreach ($part in $Path.Split('.')) {
        if ($null -eq $cur) { return $null }
        if ($cur -is [System.Collections.IDictionary]) { $cur = $cur[$part] } else { $cur = $cur.$part }
    }
    return $cur
}
function Set-StudioValue($Object, [string]$Path, $Value) {
    $parts = $Path.Split('.')
    $cur = $Object
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        if (-not $cur.Contains($parts[$i]) -or $null -eq $cur[$parts[$i]]) { $cur[$parts[$i]] = [ordered]@{} }
        $cur = $cur[$parts[$i]]
    }
    $cur[$parts[-1]] = $Value
}

# ---------------------------------------------------------------- Progetto
# Lingua, tastiera e fuso dei nuovi progetti: quelli del PC su cui gira DeployBench (non fissi in italiano)
$script:StudioEsdLangs = @('ar-sa','bg-bg','cs-cz','da-dk','de-de','el-gr','en-gb','en-us','es-es','es-mx','et-ee','fi-fi','fr-ca','fr-fr','he-il','hr-hr','hu-hu','it-it','ja-jp','ko-kr','lt-lt','lv-lv','nb-no','nl-nl','pl-pl','pt-br','pt-pt','ro-ro','ru-ru','sk-sk','sl-si','sr-latn-rs','sv-se','th-th','tr-tr','uk-ua','zh-cn','zh-tw')
function Get-StudioHostDefaults {
    if ($script:StudioHostDefaults) { return $script:StudioHostDefaults }
    $ui = 'en-US'; $cul = 'en-US'; $kb = '0409:00000409'; $tz = 'UTC'
    try { $ui = (Get-UICulture).Name } catch {}
    try { $cul = (Get-Culture).Name } catch {}
    try { $tip = [string]@(@(Get-WinUserLanguageList)[0].InputMethodTips)[0]; if ($tip -match '^[0-9a-fA-F]{4}:[0-9a-fA-F]{8}$') { $kb = $tip } } catch {}
    try { $tz = (Get-TimeZone).Id } catch {}
    $os = $ui.ToLower(); if ($script:StudioEsdLangs -notcontains $os) { $os = 'en-us' }
    if (-not $cul) { $cul = $ui }
    $script:StudioHostDefaults = [pscustomobject]@{ OSLanguage = $os; UI = $ui; Culture = $cul; Keyboard = $kb; TimeZone = $tz }
    $script:StudioHostDefaults
}
# Cartella dei progetti, come C:\DeploymentShare di MDT: un progetto = C:\DeployBench\<nome>
$script:ProjectsRoot = "$env:SystemDrive\DeployBench"
# Nome cartella dal nome del progetto: niente caratteri non validi, spazi -> trattino
function Get-StudioProjectFolderName([string]$Name) { (($Name.Trim() -replace '[\\/:*?"<>|\[\]]', '') -replace '\s+', '-').Trim('.', '-') }
# Testo dell'utente -> cartella del progetto: un nome va in ProjectsRoot, un percorso completo resta com'e'
function Resolve-StudioProjectDir([string]$Text) {
    $Text = $Text.Trim().Trim('"')
    if (-not $Text) { return $null }
    if ($Text -match '^[A-Za-z]:\\|^\\\\') { return $Text.TrimEnd('\') }
    $f = Get-StudioProjectFolderName $Text
    if (-not $f) { return $null }
    Join-Path $script:ProjectsRoot $f
}
function New-StudioProjectDefault {
    $hd = Get-StudioHostDefaults
    [ordered]@{
        Studio = [ordered]@{ Version = $script:StudioVersion; Engine = 'OSD'; Created = (Get-Date -Format s); Modified = '' }
        Name      = 'Nuovo progetto'
        Workspace = "$script:ProjectsRoot\Progetto"

        Template = [ordered]@{
            Name = 'Default'; Languages = @($hd.OSLanguage); SetAllIntl = $hd.Culture; SetInputLocale = $hd.Keyboard
            WinRE = $true; Add7Zip = $true; CumulativeUpdate = ''
            Public = $false     # "Public" nel nome: OSDCloud non integra DaRT (licenziato) e l'ISO si puo' condividere
        }
        WorkspaceSource = [ordered]@{ Mode = 'Template'; IsoFile = ''; IsoUrl = ''; Public = $false }   # Template | IsoFile | IsoUrl | UsbDrive; Public = da chiavetta senza Config

        WinPE = [ordered]@{
            CloudDrivers = @('*'); DriverHWID = @(); DriverPaths = @()
            PSModuleInstall = @(); PSModuleCopy = @()
            Wallpaper = ''; UseDefaultWallpaper = $false; Brand = 'DeployBench'
            WirelessConnect = $true; WifiProfile = ''
            Startup = [ordered]@{ Mode = 'Studio'; Value = '' }   # Studio | OSDCloudGUI | ZTI | OSDCloud | OSDPad | URL | Command | Default
        }

        OS = [ordered]@{
            Source = 'Cloud'                     # Cloud | CustomWim | Url
            Name = 'Windows 11 25H2 x64'; Edition = 'Pro'; Language = $hd.OSLanguage; Activation = 'Retail'
            CustomWim = ''; ImageIndex = 1; ImageFileUrl = ''
            Offline = @()                        # @{ Name='Windows 11 25H2'; Language='it-it'; Activation='Retail' }
        }

        Drivers = [ordered]@{
            DriverPacks = @()                    # @{ Name; Manufacturer; Product; Guid; ReleaseDate; Url }
            Custom = @()                         # @{ Vendor; Model; Source }
            CatalogPack = 'Auto'                 # 'Auto' = OSDCloud abbin e scarica il driver pack dal catalogo (se c'e' internet) | 'None' = solo la cartella Drivers del progetto
            InjectInWinPE = $true                # integra i driver del modello nell'immagine subito dopo l'applicazione
            Firmware = $false
        }

        Apps = @()                               # @{ Order; Id; Name; Folder; Check; Type; Args; TimeoutMin; Soft; Default; Source } (Order 0 = in fondo)

        Rules = [ordered]@{
            Wizard = [ordered]@{
                Enabled = $true; Title = (Tr 'Installazione Windows')
                AskComputerName = $true; AskUserName = $true; AskDriver = $true; AskApps = $true; AskOS = $false; AskAfter = $true
                ConfirmDiskErase = $true
            }
            ComputerName = [ordered]@{ Pattern = '%MODEL%'; Fixed = '' }      # %MODEL% | %SERIAL% | %MODEL%-%SERIAL4% | testo con variabili
            Account = [ordered]@{ Create = $true; UserName = ''; DisplayName = ''; Administrator = $true; EmptyPassword = $true; AutoLogon = $false }
            Locale = [ordered]@{ InputLocale = $hd.Keyboard; SystemLocale = $hd.Culture; UILanguage = $hd.UI; UserLocale = $hd.Culture; TimeZone = $hd.TimeZone }
            OOBE = [ordered]@{
                HideEULAPage = $true; HideOEMRegistrationScreen = $true; HideOnlineAccountScreens = $true
                HideWirelessSetupInOOBE = $true; HideLocalAccountScreen = $true; ProtectYourPC = 3; NetworkLocation = 'Work'
            }
            Deploy = [ordered]@{ ZTI = $false; SkipAutopilot = $true; SkipODT = $true; Firmware = $false; Screenshot = $false; AfterInstall = 'restart'; AuditMode = $false; AuditAutopilot = $false; Manufacturer = ''; Product = '' }  # restart | shutdown | none
            # Variabili $Global:MyOSDCloud passate a Start-OSDCloud: $null = valore predefinito di OSDCloud
            MyOSDCloud = [ordered]@{
                RecoveryPartition = $null; OEMActivation = $null; WindowsUpdate = $null; WindowsUpdateDrivers = $null; WindowsDefenderUpdate = $null
                SetTimeZone = $null; CheckSHA1 = $null; SyncMSUpCatDriverUSB = $null; ShutdownSetupComplete = $null; SetupCompleteNoRestart = $null
                ApplyManufacturerDrivers = $null; ApplyCatalogDrivers = $null; ApplyCatalogFirmware = $null
                MSCatalogDiskDrivers = $null; MSCatalogNetDrivers = $null; MSCatalogScsiDrivers = $null
                HPIADrivers = $null; HPIAFirmware = $null; HPIASoftware = $null; HPTPMUpdate = $null; HPBIOSUpdate = $null; SplashScreen = $null; SetWiFi = $null
            }
            Desktop = [ordered]@{ AskInternet = $true; InternetTimeout = 60; ProgressWindow = $true; RemoveDefaultUser0 = $true; CleanupWhenDone = $true }
            # Wi-Fi al primo avvio del sistema installato (SYSTEM, prima del logon): internet e' pronto per app e script.
            # SSID/password per creare il profilo; se vuoti viene usato gia' un profilo presente sul PC. Mai bloccante.
            WiFi = [ordered]@{ AutoConnect = $true; SSID = ''; Password = ''; Security = 'WPA2' }
        }

        OSDCloudGUI = [ordered]@{
            Enabled = $false; BrandName = 'OSDCloud'; BrandColor = '#0078D4'
            V2 = $false; ComputerManufacturer = ''; ComputerProduct = ''   # parametri di Start-OSDCloudGUI (non nel JSON)
            OSName = 'Windows 11 25H2 x64'; OSEdition = 'Pro'; OSLanguage = $hd.OSLanguage; OSActivation = 'Retail'
            ClearDiskConfirm = $true; restartComputer = $true
            updateDiskDrivers = $true; updateFirmware = $false; updateNetworkDrivers = $true; updateSCSIDrivers = $true; SyncMSUpCatDriverUSB = $false
            OEMActivation = $false; WindowsUpdate = $false; WindowsUpdateDrivers = $false; WindowsDefenderUpdate = $false
            HPIAALL = $false; HPIADrivers = $false; HPIAFirmware = $false; HPIASoftware = $false; HPTPMUpdate = $false; HPBIOSUpdate = $false
        }

        Autopilot = [ordered]@{
            Profiles = @(); Provisioning = @()
            # Config\AutopilotOOBE\<Name>.json: impostazioni di Start-AutopilotOOBE (registrazione in OOBE)
            OOBE = [ordered]@{
                Enabled = $false; Name = 'Studio'; Title = 'Registrazione Autopilot'; GroupTag = ''; GroupTagOptions = @(); AddToGroup = ''; AddToGroupOptions = @()
                Assign = $true; AssignedUser = $false; AssignedComputerName = $false; PostAction = 'Quit'; Run = 'NetworkingWireless'; Docs = ''; Hidden = @()
            }
            # Hash hardware: CSV sulla chiavetta (al primo avvio, senza credenziali) e/o caricamento online al primo accesso
            Hash = [ordered]@{ Export = $false; Upload = $false; GroupTag = ''; AssignedUser = '' }
        }
        OOBEDeploy = [ordered]@{
            Enabled = $false; Autopilot = $false; AddNetFX3 = $false; AddRSAT = $false; RemoveAppx = @()
            UpdateDrivers = $false; UpdateWindows = $false; SetEdition = ''; ProductKey = ''
        }

        Scripts = [ordered]@{ StartNet = @(); Shutdown = @(); SetupComplete = @(); Desktop = @(); Startup = @() }   # Desktop: dopo le app, al primo accesso dell'utente

        Media = [ordered]@{
            UsbDiskNumber = -1; IsoPath = ''
            CleanupLanguages = $false      # toglie da Media le cartelle lingua non usate (supporto piu' piccolo)
            ConfigInMedia = $true          # sempre: la configurazione viaggia nell'ISO
            NoPromptIso = $true            # seconda ISO (avvio senza "Premi un tasto"), serve alle VM di test
            ContentInMedia = $true         # Apps, Drivers, OS, DriverPacks e Tools nell'ISO (la chiavetta si crea con Rufus dall'ISO)
            ExternalLogs = $true           # cartella OSDCloudLogs nell'ISO (log per seriale): solo con WriteToUsb
            WriteToUsb = $false            # durante il deploy scrive log e stato sulla chiavetta (OSDCloud\Logs, OSDCloudLogs)
        }
        Tools = [ordered]@{
            IPU = [ordered]@{ OSName = 'Windows 11 24H2 x64'; Silent = $false; SkipDriverPack = $false; NoReboot = $false; DownloadOnly = $false; DynamicUpdate = $false }
            OSWim = [ordered]@{ OSName = 'Windows 11 25H2 x64'; OSEdition = 'Pro'; OSLanguage = $hd.OSLanguage; OSActivation = 'Retail'; CreateISO = $false }
            RE = [ordered]@{ BootNow = $false; AzureForce = $false }
            Azure = [ordered]@{ Location = 'westeurope'; ResourceGroupName = 'OSDCloud'; AzOSDUserNameStart = 'OSD'; UseTerraform = $false; TechUser = '' }
            MDT = [ordered]@{ ShareName = ''; Drivers = @('*'); DriverHWID = @() }
            CloudSecret = [ordered]@{ VaultName = ''; Name = ''; File = '' }
        }
        VM = [ordered]@{ Generation = 2; MemoryStartupGB = 6; ProcessorCount = 2; VHDSizeGB = 64; SwitchName = 'Default Switch'; CheckpointVM = $false; StartVM = $true; NamePrefix = 'OSDCloud' }

        # ---- Come MDT: sistemi operativi importati, sequenze di attivita', profili di selezione
        # Sistemi operativi importati (WIM/ESD nel workspace, anche Windows Server). File relativo al workspace.
        OperatingSystems = @()               # @{ Id; Name; File; Index; ImageName; Version; Server; Active }
        # Sequenze di attivita': il wizard le propone se ce n'e' piu' di una abilitata.
        # Type: Client (installazione) | Capture (acquisizione immagine di riferimento)
        # OS: 'project' = sistema della pagina Sistema operativo, altrimenti Id di OperatingSystems
        TaskSequences = @(
            [ordered]@{ Enabled = $true; Id = 'STD'; Name = (Tr 'Installazione standard'); Type = 'Client'; OS = 'project'; AppsProfile = (Tr 'Tutto'); DriversProfile = (Tr 'Tutto'); UserState = $false; DomainJoin = $false; Description = (Tr 'Windows, driver del modello e applicazioni') }
        )
        # Passi personalizzati delle sequenze (Ts = Id della sequenza). Phase: PreInstall (WinPE, prima di
        # cancellare il disco) | PostInstall (WinPE, Windows in C:) | FirstBoot (SYSTEM) | Desktop (dopo le app)
        # Type: Script (file relativo a OSDCloud, es. Config\Scripts\Steps\x.ps1) | Command (PowerShell)
        # Condition: espressione PowerShell con $Model, $Manufacturer, $Serial, $ComputerName, $Apps (app scelte) (vuoto = sempre)
        TaskSteps = @()                      # @{ Ts; Enabled; Name; Phase; Type; Value; Condition; ContinueOnError }
        ScriptConditions = [ordered]@{}      # condizioni degli script della pagina Script: "Fase/nome file" = espressione
        ScriptDisabled = [ordered]@{}        # script spenti (restano nell'elenco): "Fase/nome file" = 1
        ScriptNoConsole = [ordered]@{}       # script del desktop senza finestra di PowerShell: "Desktop/nome file" = 1 (predefinito: finestra visibile)
        ScriptNoWait = [ordered]@{}          # script del desktop che resta attivo mentre si installano le app: "Desktop/nome file" = 1 (predefinito: si aspetta che finisca)
        ScriptSeq = [ordered]@{}             # ordine degli script (SetupComplete e Desktop): "Fase/nome file" = numero (vuoto = in fondo, per nome)
        ScriptOrder = [ordered]@{}           # momento degli script del desktop: "Desktop/nome file" = before:all | before:<Id app> | after:<Id app>
        # Profili di selezione: quali app e cartelle driver vede una sequenza (elenchi separati da ; con * e ?)
        SelectionProfiles = @(
            [ordered]@{ Name = (Tr 'Tutto'); Apps = '*'; Drivers = '*' }
        )
        # Join al dominio: Unattend = credenziali chieste nel wizard (non salvate nel progetto);
        # Offline = file djoin per nome computer in Config\DomainJoin (nessuna password sulla chiavetta)
        DomainJoin = [ordered]@{ Mode = 'None'; Domain = ''; OU = ''; Account = ''; ProvisionNames = '' }
        # Migrazione dati utente con USMT (offline da WinPE prima della cancellazione, ripristino al primo avvio)
        UserState = [ordered]@{ Docs = $true; Apps = $true; ExcludeLocal = $false; Extra = '' }   # archivio in <chiavetta o share>\OSDCloud\UserState\<seriale>
        # Acquisizione dell'immagine di riferimento (sequenza di tipo Capture)
        Capture = [ordered]@{ Name = 'Riferimento'; Compression = 'max' }   # WIM in <chiavetta o share>\OSDCloud\Captures
        # Deployment share in rete (SMB) e avvio PXE con WDS
        Share = [ordered]@{ Enabled = $false; Unc = ''; LocalPath = ''; ShareName = 'OSDCloudShare$'; UserName = ''; WdsImageName = '' }
    }
}

function Get-StudioProjectFile([string]$Workspace) { Join-Path $Workspace 'studio.json' }

# Cartelle degli script personalizzati (sotto Config) per fase
function Get-StudioScriptDirs {
    [ordered]@{ StartNet = 'Scripts\StartNet'; Shutdown = 'Scripts\Shutdown'; SetupComplete = 'Scripts\SetupComplete\Custom'; Desktop = 'Scripts\Desktop'; Startup = 'Scripts\Startup' }
}

# Campi che contengono percorsi di file: nel file di progetto quelli dentro il workspace sono salvati
# relativi (".\..."), cosi' la cartella del progetto si puo' copiare su un altro PC o in un'altra posizione.
$script:StudioPathFields = @('Template.CumulativeUpdate', 'WorkspaceSource.IsoFile', 'WinPE.Wallpaper', 'WinPE.WifiProfile', 'WinPE.DriverPaths',
    'Scripts.StartNet', 'Scripts.Shutdown', 'Scripts.SetupComplete', 'Scripts.Desktop', 'Scripts.Startup', 'Tools.CloudSecret.File', 'Apps[].Source', 'Drivers.Custom[].Source')

function Resolve-StudioPath($Project, [string]$Path) {
    if (-not $Path) { return $Path }
    if ($Path -match '^\.[\\/]') { return (Join-Path $Project.Workspace $Path.Substring(2)) }
    $Path
}
function ConvertTo-StudioRelative($Project, [string]$Path) {
    if (-not $Path -or -not $Project.Workspace) { return $Path }
    $ws = $Project.Workspace.TrimEnd('\') + '\'
    if ($Path.StartsWith($ws, [StringComparison]::OrdinalIgnoreCase)) { return '.\' + $Path.Substring($ws.Length) }
    $Path
}
function Convert-StudioProjectPaths($Project, [switch]$ToRelative) {
    $conv = { param($v) if ($ToRelative) { ConvertTo-StudioRelative $Project $v } else { Resolve-StudioPath $Project $v } }
    foreach ($f in $script:StudioPathFields) {
        if ($f -match '^(.+)\[\]\.(.+)$') {
            foreach ($row in @(Get-StudioValue $Project $Matches[1])) { if ($row -is [System.Collections.IDictionary] -and $row[$Matches[2]]) { $row[$Matches[2]] = & $conv ([string]$row[$Matches[2]]) } }
            continue
        }
        $v = Get-StudioValue $Project $f
        if ($null -eq $v) { continue }
        if ($v -is [array] -or $v -is [System.Collections.IList]) { Set-StudioValue $Project $f @($v | ForEach-Object { & $conv ([string]$_) }) }
        else { Set-StudioValue $Project $f (& $conv ([string]$v)) }
    }
}
# Percorsi indicati nel progetto che su questo PC non esistono (es. progetto copiato da un altro PC).
# Solo valori con '\': etichette come 'Export-WindowsDriver (questo PC)' non sono percorsi.
function Get-StudioMissingPaths($Project) {
    $out = @()
    # Drivers.Custom[].Source e' solo la cartella di origine dell'import: la build usa la copia in Drivers del workspace
    foreach ($f in ($script:StudioPathFields | Where-Object { $_ -ne 'Drivers.Custom[].Source' })) {
        $vals = if ($f -match '^(.+)\[\]\.(.+)$') { $k = $Matches[2]; @(Get-StudioValue $Project $Matches[1]) | ForEach-Object { if ($_ -is [System.Collections.IDictionary]) { $_[$k] } } } else { @(Get-StudioValue $Project $f) }
        foreach ($v in $vals) { if ($v -and $v -notmatch '^https?://' -and ([string]$v).Contains('\') -and -not (Test-Path (Resolve-StudioPath $Project ([string]$v)))) { $out += [pscustomobject]@{ Campo = $f; Percorso = [string]$v } } }
    }
    $out
}

function Import-StudioProject([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Container) { $Path = Get-StudioProjectFile $Path }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Progetto non trovato: $Path" }
    try { $loaded = ConvertTo-StudioHashtable (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) }
    catch { throw "studio.json non leggibile ($Path): $($_.Exception.Message). Ripristina il file da un backup o dal pacchetto del progetto." }
    $p = Merge-StudioDefaults (New-StudioProjectDefault) $loaded
    $p.Workspace = Split-Path -Parent (Resolve-Path -LiteralPath $Path).Path
    Convert-StudioProjectPaths $p
    return $p
}

function Export-StudioProject($Project) {
    if (-not $Project.Workspace) { throw "Percorso del workspace non impostato." }
    New-Item -ItemType Directory -Force $Project.Workspace | Out-Null
    $Project.Studio.Modified = (Get-Date -Format s)
    $Project.Studio.Version  = $script:StudioVersion
    Convert-StudioProjectPaths $Project -ToRelative
    try { $json = $Project | ConvertTo-Json -Depth 12 } finally { Convert-StudioProjectPaths $Project }
    [IO.File]::WriteAllText((Get-StudioProjectFile $Project.Workspace), $json, (New-Object Text.UTF8Encoding($false)))
}

# Cartelle del workspace che possono finire nel pacchetto
$script:StudioPackageDirs = @('Config', 'Automate', 'Apps', 'Drivers', 'OS', 'DriverPacks', 'PowerShell', 'Tools', 'ODT')
function Test-StudioExcluded([string]$Rel, [string[]]$Exclude) {
    $r = $Rel -replace '\\', '/'
    foreach ($e in @($Exclude | Where-Object { $_ })) {
        $x = ($e -replace '\\', '/').TrimEnd('/')
        if ($r -eq $x -or $r.StartsWith("$x/", [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}
# Copia a blocchi: chiama $Progress (byte fatti, byte totali), che per annullare lancia un errore
function Copy-StudioStream($In, $Out, [hashtable]$State, [scriptblock]$Progress) {
    $buf = New-Object byte[] (4MB)
    while (($n = $In.Read($buf, 0, $buf.Length)) -gt 0) {
        $Out.Write($buf, 0, $n); $State.Done += $n
        if ($Progress) { & $Progress $State.Done $State.Total }
    }
}
# Pacchetto portabile: studio.json + Config + Automate (+ opzionalmente tutto il contenuto) in uno .zip.
# -Exclude: percorsi relativi al workspace da lasciare fuori (es. 'OS', 'Apps\Office'); 'Import' = file esterni.
# Scrive direttamente nello zip: nessuna copia temporanea in %TEMP% (C:).
function Export-StudioPackage($Project, [string]$ZipPath, [switch]$WithContent, [string[]]$Exclude = @(), [scriptblock]$Progress) {
    Export-StudioProject $Project
    $ws = (Get-Item -LiteralPath $Project.Workspace).FullName.TrimEnd('\', '/')
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $copy = ConvertTo-StudioHashtable (Get-Content -LiteralPath (Get-StudioProjectFile $ws) -Raw -Encoding UTF8 | ConvertFrom-Json)
    $ext = @(); $external = [ordered]@{}
    if (-not (Test-StudioExcluded 'Import' $Exclude)) {
        foreach ($f in $script:StudioPathFields | Where-Object { $_ -notmatch '\[\]' }) {
            $v = Get-StudioValue $copy $f
            $new = @(@($v) | ForEach-Object {
                $s = [string]$_
                if ($s -and $s -notmatch '^\.[\\/]' -and $s -notmatch '^https?://' -and (Test-Path -LiteralPath $s -PathType Leaf)) {
                    $leaf = Split-Path $s -Leaf; $external["Import/$leaf"] = (Get-Item -LiteralPath $s).FullName; $ext += $s; ".\Import\$leaf"
                } else { $s }
            })
            if ($v -is [array] -or $v -is [System.Collections.IList]) { Set-StudioValue $copy $f $new } elseif ($null -ne $v) { Set-StudioValue $copy $f $new[0] }
        }
    }
    $copy.Workspace = ''
    $part = "$ZipPath.part"
    $files = [ordered]@{}; $empty = @()
    $dirs = @('Config', 'Automate'); if ($WithContent) { $dirs = $script:StudioPackageDirs }
    $skip = @($ZipPath, $part) | ForEach-Object { [IO.Path]::GetFileName($_) }
    foreach ($d in $dirs) {
        $root = Join-Path $ws $d
        if ((Test-StudioExcluded $d $Exclude) -or -not (Test-Path -LiteralPath $root)) { continue }
        foreach ($i in @(Get-ChildItem -LiteralPath $root -Recurse -Force)) {
            $rel = $i.FullName.Substring($ws.Length + 1) -replace '\\', '/'
            if ((Test-StudioExcluded $rel $Exclude) -or $skip -contains $i.Name) { continue }
            if ($i.PSIsContainer) { if (-not (Get-ChildItem -LiteralPath $i.FullName -Force | Select-Object -First 1)) { $empty += "$rel/" } }
            else { $files[$rel] = $i.FullName }
        }
    }
    foreach ($k in $external.Keys) { $files[$k] = $external[$k] }
    $state = @{ Done = [long]0; Total = [long]0 }
    foreach ($f in $files.Values) { $state.Total += (Get-Item -LiteralPath $f -Force).Length }
    # file gia' compressi: ricomprimerli costa tempo e non riduce quasi nulla
    $packed = '\.(wim|esd|swm|iso|zip|cab|7z|msi|msu|msix|exe)$'
    $rootZip = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($ZipPath))
    if ($rootZip -match '^[A-Za-z]:') {
        $need = [long]0; foreach ($f in $files.Values) { if ($f -match $packed) { $need += (Get-Item -LiteralPath $f -Force).Length } }
        $free = (New-Object IO.DriveInfo($rootZip)).AvailableFreeSpace
        if ($need -gt $free) { throw ('Spazio insufficiente su {0}: servono almeno {1:N0} GB, liberi {2:N0} GB' -f $rootZip, ($need / 1GB), ($free / 1GB)) }
    }
    if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part -Force }
    $zip = [IO.Compression.ZipFile]::Open($part, 'Create')
    $ok = $false
    try {
        $w = New-Object IO.StreamWriter($zip.CreateEntry('studio.json').Open(), (New-Object Text.UTF8Encoding($false)))
        try { $w.Write(($copy | ConvertTo-Json -Depth 12)) } finally { $w.Dispose() }
        foreach ($e in $empty) { [void]$zip.CreateEntry($e) }
        foreach ($k in $files.Keys) {
            $level = [IO.Compression.CompressionLevel]::Fastest
            if ($files[$k] -match $packed) { $level = [IO.Compression.CompressionLevel]::NoCompression }
            $entry = $zip.CreateEntry($k, $level)
            $t = (Get-Item -LiteralPath $files[$k] -Force).LastWriteTime
            if ($t.Year -ge 1980 -and $t.Year -le 2107) { $entry.LastWriteTime = [DateTimeOffset]$t }
            $in = [IO.File]::OpenRead($files[$k])
            try { $out = $entry.Open(); try { Copy-StudioStream $in $out $state $Progress } finally { $out.Dispose() } } finally { $in.Dispose() }
        }
        $ok = $true
    } finally {
        $zip.Dispose()
        if (-not $ok) { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue }
    }
    Move-Item -LiteralPath $part -Destination $ZipPath -Force
    $ext
}
# Spazio che il pacchetto occupa una volta estratto (byte)
function Get-StudioPackageSize([string]$ZipPath) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try { [long]($z.Entries | Measure-Object Length -Sum).Sum } finally { $z.Dispose() }
}
function Import-StudioPackage([string]$ZipPath, [string]$Workspace, [scriptblock]$Progress) {
    if ((Test-Path (Get-StudioProjectFile $Workspace))) { throw "In $Workspace esiste gia' un progetto." }
    # il controllo dello spazio vale per le unita' con lettera: DriveInfo non accetta percorsi di rete (\\server\...)
    $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Workspace))
    if ($root -match '^[A-Za-z]:') {
        $drive = New-Object IO.DriveInfo($root)
        if ($drive.IsReady -and (Get-StudioPackageSize $ZipPath) -gt $drive.AvailableFreeSpace) { throw "Spazio insufficiente su $($drive.Name)" }
    }
    New-Item -ItemType Directory -Force $Workspace | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $base = [IO.Path]::GetFullPath($Workspace).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    $z = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    $made = New-Object System.Collections.ArrayList; $ok = $false
    try {
        $state = @{ Done = [long]0; Total = [long]($z.Entries | Measure-Object Length -Sum).Sum }
        foreach ($e in $z.Entries) {
            $to = [IO.Path]::GetFullPath([IO.Path]::Combine($base, $e.FullName))
            if (-not $to.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { throw "Percorso non valido nello zip: $($e.FullName)" }
            if ($e.FullName -match '[\\/]$') { [void][IO.Directory]::CreateDirectory($to); continue }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
            $in = $e.Open()
            try {
                $out = New-Object IO.FileStream($to, [IO.FileMode]::CreateNew)
                [void]$made.Add($to)
                try { Copy-StudioStream $in $out $state $Progress } finally { $out.Dispose() }
            } finally { $in.Dispose() }
        }
        $ok = $true
    } finally {
        $z.Dispose()
        # annullato o fallito: toglie solo i file creati da questo import
        if (-not $ok) { foreach ($f in $made) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } }
    }
    Import-StudioProject $Workspace
}
# Script di una fase nell'ordine in cui girano: l'ordine dell'elenco. I progetti fatti con la 0.7.2 avevano numeri
# scritti a mano (ScriptSeq): finche' la fase non viene riordinata con Su/Giu', i numerati restano davanti.
function Get-StudioScriptList($Project, [string]$Phase) {
    $list = @($Project.Scripts[$Phase] | Where-Object { $_ })
    $seq = $Project.ScriptSeq
    if (-not $seq -or $Phase -notin 'SetupComplete', 'Desktop') { return $list }
    $ix = 0
    @($list | ForEach-Object { $n = 0; [void][int]::TryParse([string]$seq["$Phase/$(Split-Path $_ -Leaf)"], [ref]$n)
        [pscustomobject]@{ P = $_; K = $(if ($n -gt 0) { $n } else { [int]::MaxValue }); I = $ix++ } } | Sort-Object K, I | ForEach-Object { $_.P })
}

# ---------------------------------------------------------------- Backup dei progetti
# Copie piccole (studio.json, Config\Scripts, Automate, script delle app ps1) in %APPDATA%\DeployBench\Backups\<progetto>,
# fuori dal workspace: se il workspace si rovina o si cancella, la configurazione resta. Al salvataggio, al massimo
# una ogni 15 minuti; ne restano le ultime 30. Il contenuto grande (Apps, OS, Drivers) non e' incluso.
$script:BackupRoot = Join-Path $env:APPDATA 'DeployBench\Backups'
function Get-StudioBackupDir($Project) {
    # Nome della cartella del workspace (non il nome del progetto, che puo' cambiare) + impronta del percorso
    $name = ((Split-Path ([string]$Project.Workspace).TrimEnd('\') -Leaf) -replace '[^\w\.-]', '_'); if (-not $name) { $name = 'Progetto' }
    $sha = [Security.Cryptography.SHA256]::Create()   # non MD5: vietato sui PC con criterio FIPS
    $h = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(([string]$Project.Workspace).TrimEnd('\').ToLower()))[0..3] | ForEach-Object { $_.ToString('x2') })
    Join-Path $script:BackupRoot "$name-$h"
}
function Get-StudioBackups($Project) {
    $d = Get-StudioBackupDir $Project
    @(Get-ChildItem $d -Filter '*.zip' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
}
# Restituisce il file creato, oppure $null se saltato (troppo vicino all'ultimo, senza -Force)
function Backup-StudioProject($Project, [switch]$Force, [int]$MinMinutes = 15, [int]$Keep = 30) {
    $ws = [string]$Project.Workspace
    if (-not $ws -or -not (Test-Path -LiteralPath (Get-StudioProjectFile $ws))) { return $null }
    $dir = Get-StudioBackupDir $Project
    $last = @(Get-StudioBackups $Project) | Select-Object -First 1
    if (-not $Force -and $last -and ((Get-Date) - $last.LastWriteTime).TotalMinutes -lt $MinMinutes) { return $null }
    New-Item -ItemType Directory -Force $dir | Out-Null
    $tmp = Join-Path $env:TEMP ("studio-bak-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force $tmp | Out-Null
    try {
        Copy-Item -LiteralPath (Get-StudioProjectFile $ws) $tmp
        foreach ($d in 'Config\Scripts', 'Automate') { if (Test-Path -LiteralPath "$ws\$d") { New-Item -ItemType Directory -Force (Split-Path "$tmp\$d") | Out-Null; Copy-Item -LiteralPath "$ws\$d" "$tmp\$d" -Recurse -Force } }
        # App di tipo script: solo i .ps1/.cmd (gli installer sono grandi e si recuperano)
        foreach ($f in @(Get-ChildItem -LiteralPath "$ws\Apps" -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.ps1', '.cmd', '.bat' -and $_.Length -lt 2MB })) {
            $rel = $f.FullName.Substring($ws.TrimEnd('\').Length + 1); New-Item -ItemType Directory -Force (Split-Path "$tmp\$rel") | Out-Null; Copy-Item -LiteralPath $f.FullName "$tmp\$rel" -Force
        }
        # Script dell'elenco che stanno fuori dal workspace (non ancora sincronizzati): copia in Esterni\<fase>
        foreach ($ph in @((Get-StudioScriptDirs).Keys)) {
            foreach ($sp in @($Project.Scripts[$ph] | Where-Object { $_ })) {
                $full = Resolve-StudioPath $Project $sp
                if ((Test-Path -LiteralPath $full -PathType Leaf) -and -not $full.StartsWith($ws.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
                    New-Item -ItemType Directory -Force "$tmp\Esterni\$ph" | Out-Null; Copy-Item -LiteralPath $full "$tmp\Esterni\$ph\" -Force
                }
            }
        }
        $zip = Join-Path $dir ((Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip')
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($tmp, $zip)
        @(Get-StudioBackups $Project) | Select-Object -Skip $Keep | Remove-Item -Force -ErrorAction SilentlyContinue
        Get-Item -LiteralPath $zip
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
# Rimette nel workspace i file del backup (sovrascrive quelli con lo stesso nome, non cancella gli altri)
function Restore-StudioBackup([string]$Workspace, [string]$ZipPath) {
    $tmp = Join-Path $env:TEMP ("studio-rst-" + [guid]::NewGuid().ToString('N'))
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $tmp)
        if (-not (Test-Path -LiteralPath (Join-Path $tmp 'studio.json'))) { throw "Il file non e' un backup di DeployBench (manca studio.json): $ZipPath" }
        try { $null = Get-Content -LiteralPath (Join-Path $tmp 'studio.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch { throw "studio.json nel backup non e' leggibile: $($_.Exception.Message)" }
        foreach ($f in @(Get-ChildItem -LiteralPath $tmp -Recurse -File)) {
            $rel = $f.FullName.Substring($tmp.Length + 1); $dst = Join-Path $Workspace $rel
            New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null; Copy-Item -LiteralPath $f.FullName $dst -Force
        }
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# Progetti recenti (per utente)
$script:RecentFile = Join-Path $env:APPDATA 'DeployBench\recent.json'
function Get-StudioRecent {
    # un recent.json rovinato non deve impedire l'avvio
    if (-not (Test-Path -LiteralPath $script:RecentFile)) { return @() }
    try { $list = Get-Content -LiteralPath $script:RecentFile -Raw | ConvertFrom-Json } catch { return @() }
    @($list | ForEach-Object { [string]$_ } | Where-Object { $_ -and $(try { Test-Path -LiteralPath (Get-StudioProjectFile $_) } catch { $false }) })
}
function Add-StudioRecent([string]$Workspace) {
    $list = @($Workspace) + @(Get-StudioRecent | Where-Object { $_ -ne $Workspace }) | Select-Object -First 10
    New-Item -ItemType Directory -Force (Split-Path $script:RecentFile) | Out-Null
    ConvertTo-Json @($list) | Set-Content $script:RecentFile -Encoding UTF8
}

# ---------------------------------------------------------------- Verifiche progetto
# File WIM/ESD mancanti o illeggibili, uno per file con le edizioni che contiene. Entries: oggetti con Name, File, Index.
$script:StudioWimCache = @{}
function Get-StudioBrokenOs([string]$Workspace, $Entries) {
    foreach ($g in @($Entries | Where-Object { $_ -and $_.File } | Group-Object { [string]$_.File })) {
        $path = Join-Path $Workspace $g.Name
        $why = ''
        $item = if (Test-Path -LiteralPath $path -PathType Leaf) { Get-Item -LiteralPath $path }
        if (-not $item) { $why = Tr 'mancante' }
        elseif (-not $item.Length) { $why = Tr 'danneggiato' }
        elseif (Test-StudioAdmin) {
            # Get-WindowsImage richiede l'amministratore; il risultato si ricorda finche' il file non cambia
            $key = "$path|$($item.Length)|$($item.LastWriteTimeUtc.Ticks)"
            if (-not $script:StudioWimCache.ContainsKey($key)) {
                try { $script:StudioWimCache[$key] = @(Get-WindowsImage -ImagePath $path -ErrorAction Stop | ForEach-Object { [int]$_.ImageIndex }) }
                catch { $script:StudioWimCache[$key] = @() }
            }
            $idx = @($script:StudioWimCache[$key])
            if (-not $idx.Count) { $why = Tr 'danneggiato' }
            elseif (@($g.Group | Where-Object { [int]$_.Index -and $idx -notcontains [int]$_.Index }).Count) { $why = Tr 'indice non presente nel file' }
        }
        if ($why) { [pscustomobject]@{ File = $g.Name; Reason = $why; Names = (@($g.Group | ForEach-Object { [string]$_.Name } | Select-Object -Unique) -join ', ') } }
    }
}

# Windows che il wizard installerebbe ma che non c'e' piu': un messaggio (gia' tradotto) per ogni problema, niente se va
# tutto bene. Salva lo segnala, la creazione dell'ISO si ferma. Contano anche tutti i Windows importati.
function Get-StudioOsProblems($Project) {
    $mode = [string]$Project.WinPE.Startup.Mode
    if ($mode -notin 'Studio', 'ZTI') { return }   # le altre modalita' non usano l'immagine del progetto
    $ws = $Project.Workspace
    $on = @($Project.TaskSequences | Where-Object { $_ -and $_.Enabled -and $mode -eq 'Studio' })   # ZTI non legge le sequenze
    $ts = @($on | Where-Object { $_.Type -ne 'Capture' })
    if ($Project.OS.Source -eq 'CustomWim' -and (-not $on.Count -or @($ts | Where-Object { -not $_.OS -or $_.OS -eq 'project' }).Count)) {
        $f = [string]$Project.OS.CustomWim
        if (-not $f) { Tr "Nessun Windows scelto per l'installazione." }
        elseif (-not (Test-Path -LiteralPath (Join-Path $ws $f) -PathType Leaf)) { (Tr "Il Windows da installare non esiste piu' in questo percorso: {0}") -f (Join-Path $ws $f) }
        else { foreach ($b in @(Get-StudioBrokenOs $ws ([pscustomobject]@{ Name = 'project'; File = $f; Index = $Project.OS.ImageIndex }))) { (Tr "Windows {0}: {1} ({2})") -f $b.Reason, $b.File, $b.Names } }
    }
    foreach ($t in @($ts | Where-Object { $_.OS -and $_.OS -ne 'project' })) {
        $o = @($Project.OperatingSystems | Where-Object { $_ -and $_.Id -eq $t.OS }) | Select-Object -First 1
        if (-not $o) { (Tr "Sequenza '{0}': il sistema operativo {1} non e' piu' nell'elenco.") -f $t.Name, $t.OS }
    }
    foreach ($b in @(Get-StudioBrokenOs $ws $Project.OperatingSystems)) { (Tr "Windows {0}: {1} ({2})") -f $b.Reason, $b.File, $b.Names }
}
# Cartelle dei driver per modello del progetto: "Produttore\Cartella", come le confronta il wizard con i profili
function Get-StudioDriverFolders([string]$Workspace) {
    foreach ($v in @(Get-ChildItem -LiteralPath (Join-Path $Workspace 'Drivers') -Directory -ErrorAction SilentlyContinue)) { foreach ($m in @(Get-ChildItem -LiteralPath $v.FullName -Directory -ErrorAction SilentlyContinue)) { "$($v.Name)\$($m.Name)" } }
}
function Test-StudioProject($Project) {
    $r = New-Object System.Collections.ArrayList
    function Add-R($lvl, $area, $msg) { [void]$r.Add([pscustomobject]@{ Livello = $lvl; Area = (Tr $area); Messaggio = (Tr $msg) }) }
    $ws = $Project.Workspace
    if (-not (Test-Path "$ws\Media\sources\boot.wim")) { Add-R 'Errore' 'Workspace' "Media\sources\boot.wim assente: crea il workspace e modifica WinPE." }
    if ($Project.OS.Source -eq 'CustomWim') {
        if (-not $Project.OS.CustomWim -or -not (Test-Path -LiteralPath (Join-Path $ws $Project.OS.CustomWim) -PathType Leaf)) { Add-R 'Errore' 'Sistema operativo' "WIM personalizzato non trovato: $($Project.OS.CustomWim)" }
    }
    $pcn = $Project.Rules.ComputerName.Pattern
    if (-not $pcn) { Add-R 'Avviso' 'Regole' "Nessuna regola per il nome computer: Windows ne generera' uno casuale." }
    if ($Project.Rules.Account.Create -and -not $Project.Rules.Wizard.AskUserName -and -not $Project.Rules.Account.UserName) { Add-R 'Errore' 'Regole' "Account da creare ma nome utente non chiesto e non impostato." }
    foreach ($a in @($Project.Apps)) {
        $chk = Join-Path $ws ("Apps\" + $a.Check)
        if (-not (Get-ChildItem $chk -ErrorAction SilentlyContinue)) { Add-R 'Avviso' 'Applicazioni' "$($a.Name): file non trovato ($($a.Check))" }
        if ($a.Type -eq 'office' -and -not (Test-Path (Join-Path $ws "Apps\$($a.Folder)\configuration.xml"))) { Add-R 'Avviso' 'Applicazioni' "$($a.Name): configuration.xml mancante" }
    }
    foreach ($d in @($Project.Drivers.Custom)) {
        if (-not (Test-Path (Join-Path $ws "Drivers\$($d.Vendor)\$($d.Model)"))) { Add-R 'Avviso' 'Driver' "Cartella driver mancante: $($d.Vendor)\$($d.Model)" }
        $hid = Get-StudioDriverFolderId $d.Model
        $fmt = switch (Get-StudioVendorKey $d.Vendor) { 'HP' { '^[0-9A-Fa-f]{4}$' } 'Dell' { '^[0-9A-Fa-f]{4}$' } 'Lenovo' { '^[0-9A-Za-z]{4}$' } default { '^\S+$' } }
        if ($hid -notmatch $fmt) { Add-R 'Avviso' 'Driver' "$($d.Vendor)\$($d.Model): il nome non inizia con il codice hardware del modello (es. HP\880D - EliteBook 840 G8), quindi non verra' scelta in automatico." }
    }
    # Cartelle in Drivers che non sono nell'elenco: finiscono lo stesso nell'ISO e il wizard le usa
    $known = @(@($Project.Drivers.Custom) | ForEach-Object { "$($_.Vendor)\$($_.Model)".ToLower() })
    foreach ($v in Get-ChildItem (Join-Path $ws 'Drivers') -Directory -ErrorAction SilentlyContinue) { foreach ($m in Get-ChildItem $v.FullName -Directory -ErrorAction SilentlyContinue) {
        if ($known -notcontains "$($v.Name)\$($m.Name)".ToLower()) { Add-R 'Avviso' 'Driver' "Cartella $($v.Name)\$($m.Name) non e' nell'elenco dei driver ma finisce lo stesso nell'ISO: Driver > Rileggi cartella Drivers per vederla, poi Rimuovi se non serve." }
    } }
    foreach ($p in @($Project.Autopilot.Profiles)) { if (-not (Test-Path (Join-Path $ws "Config\AutopilotJSON\$p"))) { Add-R 'Avviso' 'Autopilot' "Profilo mancante: $p" } }
    if ($Project.WinPE.Startup.Mode -eq 'OSDCloudGUI' -and -not $Project.OSDCloudGUI.Enabled) { Add-R 'Avviso' 'OSDCloud GUI' "Avvio con OSDCloud GUI ma i default (Start-OSDCloudGUI.json) non sono attivi." }
    if ($Project.OS.Source -eq 'Url' -and $Project.OS.ImageFileUrl -notmatch '^https?://') { Add-R 'Errore' 'Sistema operativo' "Immagine da URL: indirizzo mancante o non valido." }
    $mode = $Project.WinPE.Startup.Mode
    if ($mode -notin 'Studio', 'Default') {
        $ign = if ($mode -in 'NewModule', 'RecastCLI', 'Live', 'LiveTest', 'Sandbox', 'Azure', 'CloudSecret') { 'wizard, regole, app, driver per modello e opzioni di DeployBench' } else { 'wizard, nome PC, account, app e driver per modello' }
        Add-R 'Avviso' 'Avvio WinPE' "Modalita' '$mode': $ign non vengono usati (restano copiati sulla chiavetta)."
    }
    if ($mode -in 'Live', 'LiveTest', 'Sandbox', 'Azure', 'CloudSecret' -and -not $Project.WinPE.WirelessConnect -and -not $Project.WinPE.WifiProfile) { Add-R 'Avviso' 'Avvio WinPE' "La modalita' '$mode' richiede internet: senza cavo serve il Wi-Fi in WinPE." }
    if ($mode -eq 'RecastCLI' -and [string]$Project.WinPE.Startup.Value -notmatch '-Force') { Add-R 'Avviso' 'Avvio WinPE' "Recast CLI senza -Force: prepara la selezione ma non installa. Serve anche una licenza Recast Core." }
    if ($mode -eq 'CloudSecret' -and (-not $Project.Tools.CloudSecret.VaultName -or -not $Project.Tools.CloudSecret.Name)) { Add-R 'Errore' 'Avvio WinPE' "CloudSecret: indica Key Vault e nome del segreto in Strumenti avanzati." }
    if ($mode -in 'URL', 'OSDCloud', 'OSDPad', 'Command', 'Startnet' -and -not $Project.WinPE.Startup.Value) { Add-R 'Errore' 'Avvio WinPE' "Modalita' '$mode' senza valore." }
    if ($Project.Autopilot.OOBE.Enabled -and $Project.Rules.Account.Create) { Add-R 'Avviso' 'Autopilot' "AutopilotOOBE attivo ma il wizard crea un account locale e salta l'OOBE: la registrazione va avviata a mano (Start-AutopilotOOBE)." }
    if ($Project.Rules.Deploy.AuditAutopilot -and -not $Project.Rules.Deploy.AuditMode) { Add-R 'Avviso' 'Regole' "Autopilot in modalita' controllo richiede la modalita' Audit." }
    if ($Project.Autopilot.Hash.Upload -and -not $Project.Rules.Account.Create -and -not $Project.Rules.Deploy.AuditMode) { Add-R 'Avviso' 'Autopilot' "Il caricamento online dell'hash avviene al primo accesso al desktop: serve un account (o la modalita' Audit)." }
    $g = $Project.OSDCloudGUI
    if (($g.V2 -or $g.ComputerManufacturer -or $g.ComputerProduct) -and $mode -ne 'OSDCloudGUI') { Add-R 'Avviso' 'OSDCloud GUI' "Parametri di Start-OSDCloudGUI impostati ma l'avvio di WinPE non e' 'OSDCloud GUI'." }
    if ($Project.Rules.Deploy.Product -and -not $Project.Rules.Deploy.Manufacturer) { Add-R 'Avviso' 'Regole' "Prodotto forzato senza produttore: indica anche il produttore del driver pack." }
    foreach ($m in @(Get-StudioMissingPaths $Project)) { Add-R 'Avviso' 'File' "Non trovato su questo PC: $($m.Percorso) ($($m.Campo))." }
    # Sequenze di attivita', sistemi operativi, profili, dominio, USMT, share
    $tsOn = @($Project.TaskSequences | Where-Object { $_ -and $_.Enabled })
    if ($tsOn.Count -eq 0) { Add-R 'Errore' 'Sequenze di attivita' "Nessuna sequenza di attivita' abilitata." }
    $ids = @($Project.TaskSequences | ForEach-Object { $_.Id })
    if (@($ids | Group-Object | Where-Object Count -gt 1).Count) { Add-R 'Errore' 'Sequenze di attivita' "Id delle sequenze duplicati." }
    $osIds = @($Project.OperatingSystems | ForEach-Object { $_.Id })
    $inactiveOsIds = @($Project.OperatingSystems | Where-Object { $_.Active -eq $false } | ForEach-Object { $_.Id })
    $profNames = @($Project.SelectionProfiles | ForEach-Object { $_.Name })
    foreach ($t in $tsOn) {
        if ($t.Type -ne 'Capture' -and $t.OS -and $t.OS -ne 'project' -and $osIds -notcontains $t.OS) { Add-R 'Errore' 'Sequenze di attivita' "$($t.Name): sistema operativo '$($t.OS)' non importato." }
        if ($t.Type -ne 'Capture' -and $t.OS -and $t.OS -ne 'project' -and $inactiveOsIds -contains $t.OS) { Add-R 'Errore' 'Sequenze di attivita' "$($t.Name): il sistema operativo '$($t.OS)' non e' attivo (spunta Attiva in PE): attivalo o scegline un altro." }
        foreach ($pp in @($t.AppsProfile, $t.DriversProfile)) { if ($pp -and $profNames -notcontains $pp) { Add-R 'Errore' 'Sequenze di attivita' "$($t.Name): profilo di selezione '$pp' inesistente." } }
        # Profilo driver che non lascia passare nessuna cartella: nel wizard resterebbe solo "nessun driver"
        $dp = @($Project.SelectionProfiles | Where-Object { $_ -and $_.Name -eq $t.DriversProfile })[0]
        if ($t.Type -ne 'Capture' -and $dp -and (Get-Command Test-StudioMatch -ErrorAction SilentlyContinue)) {
            $df = @(Get-StudioDriverFolders $ws)
            if ($df.Count -and -not @($df | Where-Object { Test-StudioMatch $_ ([string]$dp.Drivers) }).Count) { Add-R 'Avviso' 'Sequenze di attivita' "$($t.Name): nessuna cartella driver corrisponde al profilo '$($dp.Name)' ($($dp.Drivers))." }
        }
        if ($t.UserState -and -not (Test-Path "$ws\Tools\USMT\amd64\scanstate.exe")) { Add-R 'Errore' 'Dati utente' "$($t.Name): USMT non copiato nel workspace (pagina Dominio e dati utente)." }
        if ($t.DomainJoin -and $Project.DomainJoin.Mode -eq 'None') { Add-R 'Errore' 'Dominio' "$($t.Name): join al dominio richiesto ma modalita' 'Nessuno'." }
        if ($t.Type -eq 'Capture' -and $Project.WinPE.Startup.Mode -ne 'Studio') { Add-R 'Avviso' 'Sequenze di attivita' "$($t.Name): l'acquisizione funziona solo con l'avvio 'Wizard di DeployBench'." }
    }
    foreach ($b in @(Get-StudioBrokenOs $ws $Project.OperatingSystems)) { Add-R 'Errore' 'Sistema operativo' ((Tr "Windows {0}: {1} ({2})") -f $b.Reason, $b.File, $b.Names) }
    foreach ($s in @($Project.TaskSteps | Where-Object { $_ -and $_.Enabled -and $_.Type -eq 'Script' })) {
        if (-not (Test-Path (Join-Path $ws $s.Value))) { Add-R 'Avviso' 'Sequenze di attivita' "Passo '$($s.Name)': script non trovato ($($s.Value))." }
    }
    $dj = $Project.DomainJoin
    if ($dj.Mode -ne 'None' -and -not $dj.Domain) { Add-R 'Errore' 'Dominio' "Join al dominio senza nome di dominio." }
    if ($dj.Mode -eq 'Offline' -and -not (Get-ChildItem "$ws\Config\DomainJoin" -Filter *.txt -ErrorAction SilentlyContinue)) { Add-R 'Avviso' 'Dominio' "Join offline: nessun file djoin in Config\DomainJoin (usa Crea file di provisioning)." }
    if ($dj.Mode -ne 'None' -and $Project.Rules.Account.Create) { Add-R 'Avviso' 'Dominio' "Join al dominio con account locale del wizard: va bene, ma valuta di disattivarlo." }
    if (-not $Project.Media.ContentInMedia -and -not $Project.Share.Enabled) { Add-R 'Avviso' "Crea l'ISO e prova" "App, driver e Windows non sono inclusi nell'ISO e la deployment share non e' attiva: la chiavetta fatta dall'ISO non avra' i contenuti da installare." }
    if ($Project.Share.Enabled -and $Project.Share.Unc -notmatch '^\\\\[^\\]+\\[^\\]+') { Add-R 'Errore' 'Deployment share' "Percorso UNC della share non valido (es. \\server\OSDCloudShare$)." }
    if ($r.Count -eq 0) { Add-R 'OK' 'Progetto' 'Nessun problema rilevato.' }
    return $r
}

# ---------------------------------------------------------------- Prerequisiti
# USMT del Windows ADK (componente "User State Migration Tool")
function Get-StudioUsmtSource {
    $roots = @("${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool", "$env:ProgramFiles\Windows Kits\10\Assessment and Deployment Kit\User State Migration Tool")
    foreach ($r in $roots) { if (Test-Path "$r\amd64\scanstate.exe") { return $r } }
    $null
}
# Windows ADK e DISM di questo Windows: un WinPE piu' nuovo del DISM del PC che fa la build viene rovinato quando
# OSD ci aggiunge driver (spariscono i driver di avvio di WinPE: la chiavetta si ferma con 0xc000000f).
# Compatibile = ADK e WinPE con build non superiore a quella del DISM di Windows. Usata anche dentro i job.
# Build di Windows dell'immagine 1 di un .wim, letta dall'XML nell'intestazione (senza DISM ne' privilegi); 0 se non leggibile
function Get-StudioWimBuild([string]$Path) {
    try {
        $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        try {
            $br = New-Object IO.BinaryReader($fs)
            if ([Text.Encoding]::ASCII.GetString($br.ReadBytes(8)) -ne "MSWIM`0`0`0") { return 0 }
            $fs.Position = 0x48; $sz = $br.ReadBytes(8); $size = [BitConverter]::ToInt64(($sz[0..6] + [byte]0), 0); $off = $br.ReadInt64()
            if ($size -le 0 -or $size -gt 50MB) { return 0 }
            $fs.Position = $off; $x = [Text.Encoding]::Unicode.GetString($br.ReadBytes([int]$size))
            $m = [regex]::Match($x, '<BUILD>(\d+)</BUILD>'); if ($m.Success) { [int]$m.Groups[1].Value } else { 0 }
        } finally { $fs.Dispose() }
    } catch { 0 }
}
function Get-StudioAdkStatus {
    $kits = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -ErrorAction SilentlyContinue).KitsRoot10
    $o = [ordered]@{ HostBuild = (Get-Item "$env:SystemRoot\System32\dism.exe").VersionInfo.FileBuildPart; AdkBuild = 0; AdkVersion = ''; PeBuild = 0; Compatible = $true }
    if ($kits) {
        $api = Join-Path $kits 'Assessment and Deployment Kit\Deployment Tools\amd64\DISM\dismapi.dll'
        if (Test-Path $api) { $vi = (Get-Item $api).VersionInfo; $o.AdkBuild = $vi.FileBuildPart; $o.AdkVersion = "$($vi.FileMajorPart).$($vi.FileMinorPart).$($vi.FileBuildPart).$($vi.FilePrivatePart)" }
        # build letta dentro winpe.wim (bootmgr.efi no: gli ADK aggiornati lo hanno di una build piu' nuova)
        $pw = Join-Path $kits 'Assessment and Deployment Kit\Windows Preinstallation Environment\amd64\en-us\winpe.wim'
        if (Test-Path $pw) { $o.PeBuild = Get-StudioWimBuild $pw }
    }
    $o.Compatible = ($o.AdkBuild -le $o.HostBuild) -and ($o.PeBuild -le $o.HostBuild)
    [pscustomobject]$o
}
function Test-StudioAdmin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }

function Get-StudioPrerequisites {
    $list = New-Object System.Collections.ArrayList
    function Add-P($name, $ok, $detail, $action) { [void]$list.Add([pscustomobject]@{ Componente = (Tr $name); Stato = $(if ($ok -is [string]) { $ok } elseif ($ok -eq $true) { 'OK' } elseif ($ok -eq $false) { 'Mancante' } else { 'Avviso' }); Dettagli = (Tr $detail); Azione = $action }) }

    Add-P 'Amministratore' (Test-StudioAdmin) $(if (Test-StudioAdmin) { 'Sessione con privilegi elevati' } else { 'Avvia DeployBench come amministratore' }) ''

    $kits = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -ErrorAction SilentlyContinue).KitsRoot10
    $adkVer = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -eq 'Windows Assessment and Deployment Kit' } | Select-Object -First 1).DisplayVersion
    $dism = if ($kits) { Join-Path $kits 'Assessment and Deployment Kit\Deployment Tools' } else { $null }
    $as = Get-StudioAdkStatus
    $adkIn = [bool]($dism -and (Test-Path $dism))
    if ($adkIn -and $as.AdkBuild -gt $as.HostBuild) { Add-P 'Windows ADK (Deployment Tools)' 'Errore' "Versione $($as.AdkVersion) piu' nuova di questo Windows (DISM build $($as.HostBuild)): la build rovinerebbe WinPE. Premi Installa prerequisiti per passare alla versione compatibile" 'InstallADK' }
    else { Add-P 'Windows ADK (Deployment Tools)' $adkIn $(if ($adkVer) { "Versione $adkVer" } else { 'Non installato' }) 'InstallADK' }
    $pe = if ($kits) { Join-Path $kits 'Assessment and Deployment Kit\Windows Preinstallation Environment\amd64\en-us\winpe.wim' } else { $null }
    $peIn = [bool]($pe -and (Test-Path $pe))
    if ($peIn -and $as.PeBuild -gt $as.HostBuild) { Add-P 'Windows PE add-on' 'Errore' "WinPE build $($as.PeBuild) piu' nuovo di questo Windows (DISM build $($as.HostBuild)): la build rovinerebbe WinPE. Premi Installa prerequisiti per passare alla versione compatibile" 'InstallADK' }
    else { Add-P 'Windows PE add-on' $peIn $(if ($peIn) { $pe } else { 'Non installato' }) 'InstallADK' }

    $osd = Get-Module OSD -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1
    if (-not $osd) { Add-P 'Modulo PowerShell OSD' $false 'Non installato' 'InstallOSD' }
    elseif ($osd.Version -lt [version]$script:StudioOsdTested) { Add-P 'Modulo PowerShell OSD' $null "Installata la $($osd.Version), piu' vecchia di quella provata ($script:StudioOsdTested): premi Installa prerequisiti" 'InstallOSD' }
    else { Add-P 'Modulo PowerShell OSD' $true "Installata la $($osd.Version) (provata con $script:StudioOsdTested)" 'InstallOSD' }
    $new = Get-Module OSDCloud -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1
    Add-P 'Modulo PowerShell OSDCloud (nuovo)' $(if ($new) { $true } else { $null }) $(if ($new) { "Versione $($new.Version)" } else { "Facoltativo: per l'avvio 'Nuovo modulo' viene comunque installato in WinPE" }) 'InstallOSDCloud'

    $pw7 = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    Add-P 'PowerShell 7' $(if ($pw7) { $true } else { $null }) $(if ($pw7) { "$($pw7.Version) - richiesto da OSDCloud Boot (Recast)" } else { 'Facoltativo: serve solo per OSDCloud Boot' }) 'InstallPwsh'
    $mdt = Test-Path "$env:ProgramFiles\Microsoft Deployment Toolkit\Templates\DartConfig8.dat"
    $mdtOk = Test-Path "$env:ProgramFiles\Microsoft Deployment Toolkit"
    Add-P 'MDT / DaRT' $(if ($mdt) { $true } else { $null }) $(if ($mdt) { 'DaRT trovato: New-OSDCloudTemplate lo integra in WinPE' } elseif ($mdtOk) { 'MDT presente, DaRT non configurato' } else { 'Facoltativo: DaRT aggiunge strumenti di ripristino a WinPE' }) ''

    $hv = $null
    try { $f = Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -ErrorAction Stop; $hv = ($f.State -eq 'Enabled') } catch {}
    Add-P 'Hyper-V (test in VM)' $(if ($hv) { $true } else { $null }) $(if ($hv) { 'Attivo' } elseif ($null -eq $hv) { 'Stato non leggibile (serve amministratore)' } else { 'Facoltativo: non attivo' }) 'EnableHyperV'

    $tpl = Join-Path $env:ProgramData 'OSDCloud'
    Add-P 'Template OSDCloud' $(if (Test-Path "$tpl\Media\sources\boot.wim") { $true } else { $null }) $(if (Test-Path $tpl) { $tpl } else { 'Nessun template creato' }) ''
    return $list
}

function Get-StudioOsdLatestVersion {
    try {
        $r = Invoke-RestMethod "https://www.powershellgallery.com/api/v2/FindPackagesById()?id='OSD'&`$filter=IsLatestVersion" -TimeoutSec 20
        return [string](@($r)[0].properties.Version)
    } catch { return $null }
}

function Get-StudioTemplates {
    $base = Join-Path $env:ProgramData 'OSDCloud'
    $out = @()
    if (Test-Path "$base\Media") { $out += [pscustomobject]@{ Nome = 'default'; Percorso = $base } }
    if (Test-Path "$base\Templates") {
        Get-ChildItem "$base\Templates" -Directory | ForEach-Object { $out += [pscustomobject]@{ Nome = $_.Name; Percorso = $_.FullName } }
    }
    return $out
}

