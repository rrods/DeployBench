# DeployBench - interfaccia WPF
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, Microsoft.VisualBasic

. (Join-Path $script:StudioRoot 'payload\Studio\Studio.Common.ps1')

$xaml = [xml](Get-Content (Join-Path $PSScriptRoot 'MainWindow.xaml') -Raw -Encoding UTF8)
# Tema (colori, misure, stili): Theme.xaml entra nelle risorse della finestra prima del caricamento,
# cosi' le pagine lo usano con StaticResource; i dialog lo ricevono da Set-StudioDialogStyle
$theme = [xml](Get-Content (Join-Path $PSScriptRoot 'Theme.xaml') -Raw -Encoding UTF8)
$winRes = $xaml.DocumentElement.ChildNodes | Where-Object { $_.LocalName -eq 'Window.Resources' } | Select-Object -First 1
foreach ($n in @($theme.DocumentElement.ChildNodes)) { if ($n.NodeType -eq 'Element') { [void]$winRes.AppendChild($xaml.ImportNode($n, $true)) } }
$Win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$UI = @{}
foreach ($n in $xaml.SelectNodes("//*")) {
    $nm = $n.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
    if ($nm) { $UI[$nm] = $Win.FindName($nm) }
}

# Traduzione dell'interfaccia (lang\<lingua>.json): testi, intestazioni, suggerimenti e colonne
function Convert-StudioUiLanguage($Root) {
    if ($script:Lang -eq 'it') { return }
    $stack = New-Object System.Collections.Stack; $stack.Push($Root)
    while ($stack.Count) {
        $c = $stack.Pop()
        if ($c -is [System.Windows.Controls.TextBlock] -and $c.Text) { $c.Text = Tr $c.Text }
        if ($c -is [System.Windows.Controls.ContentControl] -and $c.Content -is [string]) { $c.Content = Tr $c.Content }
        if ($c -is [System.Windows.Controls.HeaderedContentControl] -and $c.Header -is [string]) { $c.Header = Tr $c.Header }
        if ($c -is [System.Windows.Controls.HeaderedItemsControl] -and $c.Header -is [string]) { $c.Header = Tr $c.Header }
        if ($c -is [System.Windows.FrameworkElement] -and $c.ToolTip -is [string]) { $c.ToolTip = Tr $c.ToolTip }
        if ($c -is [System.Windows.Controls.DataGrid]) { foreach ($col in $c.Columns) { if ($col.Header -is [string]) { $col.Header = Tr $col.Header } } }
        if ($c -is [System.Windows.Controls.ListView] -and $c.View -is [System.Windows.Controls.GridView]) { foreach ($col in $c.View.Columns) { if ($col.Header -is [string]) { $col.Header = Tr $col.Header } } }
        if ($c -is [System.Windows.DependencyObject]) { foreach ($ch in [System.Windows.LogicalTreeHelper]::GetChildren($c)) { if ($ch -is [System.Windows.DependencyObject]) { $stack.Push($ch) } } }
    }
}
Convert-StudioUiLanguage $Win

$script:Project = $null
$script:Job = $null
$script:JobOffset = 0
$script:Wizard = $null
$script:DriverPacks = $null
$script:Tables = @{}

# ---------------------------------------------------------------- Valori statici
$Languages = @('ar-sa','bg-bg','cs-cz','da-dk','de-de','el-gr','en-gb','en-us','es-es','es-mx','et-ee','fi-fi','fr-ca','fr-fr','he-il','hr-hr','hu-hu',
    'it-it','ja-jp','ko-kr','lt-lt','lv-lv','nb-no','nl-nl','pl-pl','pt-br','pt-pt','ro-ro','ru-ru','sk-sk','sl-si','sr-latn-rs','sv-se','th-th','tr-tr','uk-ua','zh-cn','zh-tw')
$OSNames = @('Windows 11 26H2 x64','Windows 11 25H2 x64','Windows 11 24H2 x64','Windows 11 23H2 x64','Windows 10 22H2 x64')
$Editions = @('Pro','Pro N','Home','Home N','Home Single Language','Education','Education N','Enterprise','Enterprise N')
$Cultures = @('it-IT','en-US','en-GB','de-DE','fr-FR','es-ES','pt-PT','pt-BR','nl-NL','pl-PL','ru-RU','ja-JP','zh-CN')
$InputLocales = @('0410:00000410','0409:00000409','0809:00000809','0407:00000407','040c:0000040c','0c0a:0000040a','0816:00000816','0416:00010416','0413:00020409')
$CloudDrivers = @('*','Dell','HP','IntelNet','LenovoDock','Surface','Nutanix','USB','VMware','WiFi')
$OfflineMfr = @('ThisPC','Dell','HP','Lenovo','Microsoft','*')

function Set-Items($Combo, $Items) { $Combo.Items.Clear(); foreach ($i in $Items) { [void]$Combo.Items.Add($i) } }
# Tastiere: nel menu "Nome (codice)", nel progetto solo il codice lingua:layout (formato di DISM/unattend)
$KeyboardNames = [ordered]@{
    'it-IT' = 'Italiano, tastiera predefinita'; 'en-US' = 'Inglese (Stati Uniti), tastiera predefinita'
    '0410:00000410' = 'Italiano'; '0409:00000409' = 'Inglese (Stati Uniti)'; '0809:00000809' = 'Inglese (Regno Unito)'
    '0407:00000407' = 'Tedesco'; '040c:0000040c' = 'Francese'; '0c0a:0000040a' = 'Spagnolo'
    '0816:00000816' = 'Portoghese (Portogallo)'; '0416:00010416' = 'Portoghese (Brasile, ABNT2)'
    '0413:00020409' = 'Olandese, tastiera Stati Uniti internazionale'
}
function Get-KeyboardItems([string[]]$Codes) { foreach ($k in $Codes) { if ($KeyboardNames[$k]) { "$(Tr $KeyboardNames[$k]) ($k)" } else { $k } } }
# valori del PC su cui gira DeployBench (predefiniti dei nuovi progetti) sempre nei menu
$hdef = Get-StudioHostDefaults
foreach ($v in $hdef.Culture, $hdef.UI) { if ($v -and $Cultures -notcontains $v) { $Cultures += $v } }
if ($InputLocales -notcontains $hdef.Keyboard) { $InputLocales += $hdef.Keyboard }
# Combo modificabile con voci "Nome (codice)": si salva il codice; un testo scritto a mano resta com'e'
function Get-ComboCode($c) {
    $t = ([string]$c.Text).Trim()
    if ($t -match '\(([^()]+)\)$' -and (@($c.Items) -contains $t)) { return $Matches[1] }
    $t
}
function Set-ComboCode($c, [string]$v) {
    $hit = @($c.Items) | Where-Object { $_ -is [string] -and $v -and $_.EndsWith("($v)") } | Select-Object -First 1
    $c.Text = if ($hit) { $hit } else { $v }
}
Set-Items $UI.TplIntl $Cultures; Set-Items $UI.TplInput (Get-KeyboardItems $InputLocales)
foreach ($c in 'OsName', 'GuiName') { Set-Items $UI[$c] $OSNames }
foreach ($c in 'OsEdition', 'GuiEdition') { Set-Items $UI[$c] $Editions }
foreach ($c in 'OsLang', 'GuiLang') { Set-Items $UI[$c] ($Languages) }
foreach ($c in 'OsAct', 'GuiAct') { Set-Items $UI[$c] @('Retail', 'Volume') }
foreach ($c in 'RuUi', 'RuUser', 'RuSys') { Set-Items $UI[$c] $Cultures }
Set-Items $UI.RuInput (Get-KeyboardItems (@('it-IT','en-US') + $InputLocales))
Set-Items $UI.RuPcPattern @('%MODEL%', '%MFR%-%SERIAL4%', '%SERIAL%', 'PC-%SERIAL4%', '%MODEL%-%RAND4%', '')
try { Set-Items $UI.RuTz ([System.TimeZoneInfo]::GetSystemTimeZones() | ForEach-Object { $_.Id }) } catch {}
$UI.AppTypeCol.ItemsSource = @('exe', 'msi', 'ps1', 'office')
Set-Items $UI.TlIpuName @('Windows 11 24H2 x64', 'Windows 11 24H2 ARM64', 'Windows 11 23H2 x64', 'Windows 11 23H2 ARM64', 'Windows 11 22H2 x64', 'Windows 10 22H2 x64', 'Windows 10 22H2 ARM64')
Set-Items $UI.TlWimName @('Windows 11 26H2 x64', 'Windows 11 26H2 ARM64', 'Windows 11 25H2 x64', 'Windows 11 25H2 ARM64', 'Windows 11 24H2 x64', 'Windows 11 24H2 ARM64', 'Windows 11 23H2 x64', 'Windows 10 22H2 x64')
Set-Items $UI.TlWimEdition $Editions; Set-Items $UI.TlWimLang $Languages; Set-Items $UI.TlWimAct @('Retail', 'Volume')
Set-Items $UI.TlTsCmd @(
    "PowerShell -ExecutionPolicy Bypass -Command `"Invoke-Expression (Invoke-RestMethod 'sandbox.osdcloud.com')`"",
    'cmd.exe /c start /wait PowerShell -ExecutionPolicy Bypass -Command Invoke-OSDCloudDriverPackMDT',
    'cmd.exe /c start /wait PowerShell -ExecutionPolicy Bypass -Command Invoke-OSDCloudDriverPackCM',
    'PowerShell -ExecutionPolicy Bypass -Command Invoke-OSDCloudDriverPackPPKG')
Set-Items $UI.TlLiveCmd @(
    "Invoke-RestMethod 'https://deploy.osdcloud.live' | Invoke-Expression",
    "Invoke-RestMethod 'https://test.osdcloud.live' | Invoke-Expression",
    "Invoke-RestMethod 'https://exportoem.osdcloud.live' | Invoke-Expression",
    "Invoke-Expression (Invoke-RestMethod 'https://sandbox.osdcloud.com')",
    "Invoke-Expression (Invoke-RestMethod 'https://functions.osdcloud.com')",
    'powershell iex (irm az.osdcloud.com)')
$UI.TlTsCmd.SelectedIndex = 0; $UI.TlLiveCmd.SelectedIndex = 0
Set-Items $UI.DrvMfr @((Tr 'Tutti'), 'Dell', 'HP', 'Lenovo', 'Microsoft')
$UI.DrvMfr.SelectedIndex = 0

function Add-MultiChecks($Panel, $Path, $Values) {
    foreach ($v in $Values) { $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $v; $cb.Tag = "m:$Path`:$v"; $cb.MinWidth = 70; [void]$Panel.Children.Add($cb) }
}
Add-MultiChecks $UI.TplLangs 'Template.Languages' ($Languages | Where-Object { $_ -ne 'en-us' })
Add-MultiChecks $UI.PeCloud 'WinPE.CloudDrivers' $CloudDrivers

# Opzioni $Global:MyOSDCloud: caselle a tre stati (null = predefinito di OSDCloud)
$MyOsdLabels = [ordered]@{
    RecoveryPartition = 'Partizione di ripristino'; OEMActivation = 'Attivazione OEM (chiave nel BIOS)'; WindowsUpdate = 'Windows Update'
    WindowsUpdateDrivers = 'Driver da Windows Update'; WindowsDefenderUpdate = 'Aggiorna Defender'; SetTimeZone = 'Imposta fuso orario'
    CheckSHA1 = "Verifica hash dell'immagine"; SyncMSUpCatDriverUSB = 'Salva driver del catalogo sulla chiavetta'; ShutdownSetupComplete = 'Spegni dopo SetupComplete'
    SetupCompleteNoRestart = 'Nessun riavvio dopo SetupComplete'; ApplyManufacturerDrivers = 'Driver pack del produttore'; ApplyCatalogDrivers = 'Driver dal catalogo Microsoft'
    ApplyCatalogFirmware = 'Firmware dal catalogo Microsoft'; MSCatalogDiskDrivers = 'Catalogo: driver disco'; MSCatalogNetDrivers = 'Catalogo: driver rete'
    MSCatalogScsiDrivers = 'Catalogo: driver SCSI'; HPIADrivers = 'HP: driver (HPIA)'; HPIAFirmware = 'HP: firmware (HPIA)'; HPIASoftware = 'HP: software (HPIA)'
    HPTPMUpdate = 'HP: aggiorna TPM'; HPBIOSUpdate = 'HP: aggiorna BIOS'; SplashScreen = 'Dati Windows nel registro (SplashScreen)'; SetWiFi = 'Chiedi SSID e password Wi-Fi per Windows (SetWiFi)'
}
foreach ($k in $MyOsdLabels.Keys) {
    $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = (Tr $MyOsdLabels[$k]); $cb.ToolTip = $k; $cb.IsThreeState = $true
    if ($k -in 'WindowsUpdate', 'WindowsUpdateDrivers', 'WindowsDefenderUpdate') {
        $cb.Content = (Tr $MyOsdLabels[$k]) + (Tr ' (dopo il primo avvio)')
        $cb.ToolTip = Tr "Gli aggiornamenti si scaricano e installano in background dopo la configurazione di Windows (OOBE), mentre si usa il PC. Possono servire 30-60 minuti e alla fine un riavvio."
    }
    $cb.Tag = "t:Rules.MyOSDCloud.$k"; $cb.Width = 270; [void]$UI.MyOsdPanel.Children.Add($cb)
}

# ---------------------------------------------------------------- Messaggi
function Show-Msg([string]$Text, [string]$Icon = 'Information', [string]$Buttons = 'OK') {
    $Text = Tr $Text
    [System.Windows.MessageBox]::Show($Win, $Text, 'DeployBench', $Buttons, $Icon)
}
function Confirm-Msg([string]$Text) { (Show-Msg $Text 'Question' 'YesNo') -eq 'Yes' }
# Dialog con gli stessi stili della finestra principale (pulsanti, sezioni, caselle, tabelle, colori);
# $Primary = il pulsante dell'azione principale (OK), che prende lo stile pieno
function Set-StudioDialogStyle($Dialog, $Primary) {
    try { [void]$Dialog.Resources.MergedDictionaries.Add($Win.Resources) } catch {}
    if ($Primary) { $Primary.Style = $Win.FindResource('PrimaryButton') }
}
function Write-Activity([string]$Text) {
    $UI.JobLog.AppendText("[$(Get-Date -Format 'HH:mm:ss')] $(Tr $Text)`r`n"); $UI.JobLog.ScrollToEnd()
}
function Invoke-Safe([scriptblock]$Code) {
    try { & $Code } catch { Write-Activity "ERRORE: $($_.Exception.Message)"; Show-Msg $_.Exception.Message 'Error' | Out-Null }
}

# ---------------------------------------------------------------- Dialoghi file
function Select-File([string]$Filter = 'Tutti i file|*.*', [switch]$Multi, [string]$Title = 'Seleziona file') {
    $fp = $Filter -split '\|'; for ($i = 0; $i -lt $fp.Count; $i += 2) { $fp[$i] = Tr $fp[$i] }   # nomi tradotti, estensioni no
    $d = New-Object Microsoft.Win32.OpenFileDialog; $d.Filter = ($fp -join '|'); $d.Multiselect = [bool]$Multi; $d.Title = (Tr $Title)
    if ($d.ShowDialog($Win)) { if ($Multi) { return $d.FileNames } else { return $d.FileName } }
    return $null
}
function Select-Folder([string]$Desc = 'Seleziona una cartella', [string]$Start = '') {
    $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = (Tr $Desc); $d.ShowNewFolderButton = $true
    if ($Start -and (Test-Path $Start)) { $d.SelectedPath = $Start }
    if ($d.ShowDialog() -eq 'OK') { return $d.SelectedPath }
    return $null
}
function Get-StudioHardwareIdHelp([string]$Vendor) {
    $cmd = switch ($Vendor) {
        'HP' { "(Get-CimInstance Win32_BaseBoard).Product   " + (Tr '(Platform ID, es. 880D)') }
        'Lenovo' { "(Get-CimInstance Win32_ComputerSystem).Model   " + (Tr '-> le prime 4 lettere (machine type, es. 20W0)') }
        default { "(Get-CimInstance Win32_ComputerSystem).SystemSKUNumber   " + (Tr '(es. Dell 0A21)') }
    }
    "Codice hardware del modello ($Vendor).`nSul PC da cui vengono i driver, in PowerShell:`n$cmd`n`nPiu' semplice: avvia IdentificaPC.exe dalla radice della chiavetta (o da Strumenti > Identifica questo PC). Anche il wizard in WinPE mostra l'ID accanto al modello."
}function Read-Input([string]$Prompt, [string]$Default = '') { [Microsoft.VisualBasic.Interaction]::InputBox((Tr $Prompt), 'DeployBench', $Default) }

# ---------------------------------------------------------------- Binding generico (Tag = "tipo:Percorso")
function Get-TaggedControls($Root) {
    $out = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push($Root)
    while ($stack.Count) {
        $c = $stack.Pop()
        if ($c -is [System.Windows.FrameworkElement] -and $c.Tag -is [string] -and $c.Tag -match '^[sblicmt]:') { [void]$out.Add($c) }
        if ($c -is [System.Windows.DependencyObject]) {
            foreach ($ch in [System.Windows.LogicalTreeHelper]::GetChildren($c)) { if ($ch -is [System.Windows.DependencyObject]) { $stack.Push($ch) } }
        }
    }
    return $out
}
$script:Bound = Get-TaggedControls $UI.Pages

# ---------------------------------------------------------------- Campi dipendenti (Uid = "vis:Percorso=v1|v2" mostra, "ena:..." abilita; "!=" nega)
function Get-UidControls($Root) {
    $out = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack; $stack.Push($Root)
    while ($stack.Count) {
        $c = $stack.Pop()
        if ($c -is [System.Windows.UIElement] -and $c.Uid -match '^(vis|ena|sib):') { [void]$out.Add($c) }
        if ($c -is [System.Windows.DependencyObject]) { foreach ($ch in [System.Windows.LogicalTreeHelper]::GetChildren($c)) { if ($ch -is [System.Windows.DependencyObject]) { $stack.Push($ch) } } }
    }
    $out
}
$script:Dependent = Get-UidControls $UI.Pages
function Get-BoundCurrentValue([string]$Path) {
    $c = $script:Bound | Where-Object { $_.Tag -match "^[cbs]:$([regex]::Escape($Path))$" } | Select-Object -First 1
    if (-not $c) { return $null }
    if ($c -is [System.Windows.Controls.ComboBox]) { if ($c.SelectedItem -and $c.SelectedItem.Tag) { return [string]$c.SelectedItem.Tag }; return (Get-ComboCode $c) }
    if ($c -is [System.Windows.Controls.CheckBox]) { return [string][bool]$c.IsChecked }
    [string]$c.Text
}
function Update-Dependent {
    foreach ($e in $script:Dependent) {
        # sib: la casella abilita tutto cio' che la segue nello stesso contenitore
        if ($e.Uid -eq 'sib:') { $after = $false; foreach ($s in @($e.Parent.Children)) { if ($after) { $s.IsEnabled = [bool]$e.IsChecked }; if ($s -eq $e) { $after = $true } }; continue }
        if ($e.Uid -notmatch '^(vis|ena):([^!=]+)(!?=)(.*)$') { continue }
        $kind = $Matches[1]; $op = $Matches[3]; $vals = $Matches[4].Split('|')
        $ok = $vals -contains (Get-BoundCurrentValue $Matches[2])
        if ($op -eq '!=') { $ok = -not $ok }
        if ($kind -eq 'vis') { $e.Visibility = if ($ok) { 'Visible' } else { 'Collapsed' } } else { $e.IsEnabled = $ok }
    }
}
foreach ($c in $script:Bound) {
    if ($c -is [System.Windows.Controls.ComboBox] -and $c.Tag -like 'c:*') { $c.Add_SelectionChanged({ Update-Dependent }) }
    elseif ($c -is [System.Windows.Controls.CheckBox] -and $c.Tag -like 'b:*') { $c.Add_Checked({ Update-Dependent }); $c.Add_Unchecked({ Update-Dependent }) }
    elseif ($c -is [System.Windows.Controls.TextBox] -and $c.Tag -like 's:*' -and ($script:Dependent | Where-Object { $_.Uid -match "^(vis|ena):$([regex]::Escape($c.Tag.Substring(2)))!?=" })) { $c.Add_TextChanged({ Update-Dependent }) }
}

function Import-Bindings {
    $P = $script:Project
    foreach ($c in $script:Bound) {
        $kind = $c.Tag.Substring(0, 1); $path = $c.Tag.Substring(2)
        switch ($kind) {
            's' { $v = [string](Get-StudioValue $P $path); if ($c -is [System.Windows.Controls.ComboBox]) { Set-ComboCode $c $v } else { $c.Text = $v } }
            'i' { $c.Text = [string](Get-StudioValue $P $path) }
            'l' { $c.Text = (@(Get-StudioValue $P $path) | Where-Object { $_ }) -join "`r`n" }
            'b' { $c.IsChecked = [bool](Get-StudioValue $P $path) }
            't' { $v = Get-StudioValue $P $path; if ($null -eq $v) { $c.IsChecked = $null } else { $c.IsChecked = [bool]$v } }
            'c' { $v = [string](Get-StudioValue $P $path); $c.SelectedItem = $null; foreach ($it in $c.Items) { if ([string]$it.Tag -eq $v) { $c.SelectedItem = $it } } }
            'm' { $pp, $val = $path.Split(':', 2); $c.IsChecked = (@(Get-StudioValue $P $pp) -contains $val) }
        }
    }
    Update-Dependent
    if (Get-Command Update-ScriptGrids -ErrorAction SilentlyContinue) { Update-ScriptGrids }
}

function Export-Bindings {
    $P = $script:Project
    if (-not $P) { return }
    $multi = @{}
    foreach ($c in $script:Bound) {
        $kind = $c.Tag.Substring(0, 1); $path = $c.Tag.Substring(2)
        switch ($kind) {
            's' { if ($c -is [System.Windows.Controls.ComboBox]) { Set-StudioValue $P $path (Get-ComboCode $c) } else { Set-StudioValue $P $path ([string]$c.Text).Trim() } }
            'i' { $n = 0; if ([int]::TryParse(([string]$c.Text).Trim(), [ref]$n)) { Set-StudioValue $P $path $n } elseif (([string]$c.Text).Trim()) { Write-Activity ((Tr "Valore non valido (serve un numero intero): {0}") -f $c.Text) } }
            'l' { Set-StudioValue $P $path @(([string]$c.Text) -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
            'b' { Set-StudioValue $P $path ([bool]$c.IsChecked) }
            't' { if ($null -eq $c.IsChecked) { Set-StudioValue $P $path $null } else { Set-StudioValue $P $path ([bool]$c.IsChecked) } }
            'c' { if ($c.SelectedItem) { $v = [string]$c.SelectedItem.Tag; if ($path -eq 'Rules.OOBE.ProtectYourPC') { $v = [int]$v }; Set-StudioValue $P $path $v } }
            'm' { $pp, $val = $path.Split(':', 2); if (-not $multi.ContainsKey($pp)) { $multi[$pp] = New-Object System.Collections.ArrayList }; if ($c.IsChecked) { [void]$multi[$pp].Add($val) } }
        }
    }
    foreach ($k in $multi.Keys) { Set-StudioValue $P $k @($multi[$k]) }
    if ($P.VM.Generation -is [string]) { $P.VM.Generation = [int]$P.VM.Generation }
    if ($P.OS.ImageIndex -is [string]) { $n = 1; [void][int]::TryParse(($P.OS.ImageIndex -split '\s')[0], [ref]$n); $P.OS.ImageIndex = $n }
    Export-Tables
}

# ---------------------------------------------------------------- Tabelle (DataTable per le griglie modificabili)
$TableDefs = @{
    Apps    = @{ Grid = 'AppGrid'; Path = 'Apps'; Cols = [ordered]@{ Default = [bool]; Order = [int]; Id = [string]; Source = [string]; Name = [string]; Folder = [string]; Check = [string]; Type = [string]; Args = [string]; TimeoutMin = [int]; Soft = [bool]; Group = [string]; DestAsk = [bool]; DestPath = [string]; SizeGB = [string]; Verify = [string]; ShowWindow = [bool]; NeedsNet = [bool] } }
    Offline = @{ Grid = 'OsOffline'; Path = 'OS.Offline'; Cols = [ordered]@{ Name = [string]; Language = [string]; Activation = [string] } }
    Custom  = @{ Grid = 'DrvCustom'; Path = 'Drivers.Custom'; Cols = [ordered]@{ Vendor = [string]; Model = [string]; Inf = [string]; Source = [string] } }
    OperatingSystems  = @{ Grid = 'OsGrid'; Path = 'OperatingSystems'; Cols = [ordered]@{ Id = [string]; Name = [string]; File = [string]; Index = [int]; ImageName = [string]; Version = [string]; Server = [bool]; Active = [bool] } }
    TaskSequences     = @{ Grid = 'TsGrid'; Path = 'TaskSequences'; Cols = [ordered]@{ Enabled = [bool]; Id = [string]; Name = [string]; Type = [string]; OS = [string]; AppsProfile = [string]; DriversProfile = [string]; UserState = [bool]; DomainJoin = [bool]; Description = [string] } }
    TaskSteps         = @{ Grid = 'TsStepGrid'; Path = 'TaskSteps'; Cols = [ordered]@{ Ts = [string]; Enabled = [bool]; Name = [string]; Phase = [string]; Type = [string]; Value = [string]; Condition = [string]; ContinueOnError = [bool] } }
    SelectionProfiles = @{ Grid = 'ProfGrid'; Path = 'SelectionProfiles'; Cols = [ordered]@{ Name = [string]; Apps = [string]; Drivers = [string] } }
}
function Import-Tables {
    foreach ($k in $TableDefs.Keys) {
        $def = $TableDefs[$k]
        $t = New-Object System.Data.DataTable
        foreach ($c in $def.Cols.Keys) { [void]$t.Columns.Add($c, $def.Cols[$c]) }
        foreach ($row in @(Get-StudioValue $script:Project $def.Path)) {
            if (-not $row) { continue }
            $r = $t.NewRow()
            foreach ($c in $def.Cols.Keys) {
                $v = $row[$c]
                if ($null -eq $v) { $v = if ($c -eq 'Active') { $true } elseif ($def.Cols[$c] -eq [bool]) { $false } elseif ($def.Cols[$c] -eq [int]) { 0 } else { '' } }
                $r[$c] = $v
            }
            $t.Rows.Add($r)
        }
        $script:Tables[$k] = $t
        $UI[$def.Grid].ItemsSource = $t.DefaultView
    }
    # App: progetti con numeri scritti a mano (0.7.2) -> prima i numerati, poi gli altri nell'ordine della tabella
    $ta = $script:Tables.Apps
    if (@($ta.Rows | Where-Object { [int]$_['Order'] -gt 0 }).Count -gt 0) {
        $ix = 0; $sorted = @($ta.Rows | ForEach-Object { [pscustomobject]@{ V = $_.ItemArray; K = $(if ([int]$_['Order'] -gt 0) { [int]$_['Order'] } else { [int]::MaxValue }); I = $ix++ } } | Sort-Object K, I)
        $ta.Rows.Clear(); foreach ($x in $sorted) { $nr = $ta.NewRow(); $nr.ItemArray = $x.V; $ta.Rows.Add($nr) }
    }
    Update-AppOrder
    if (-not $ta.Columns.Contains('Summary')) { [void]$ta.Columns.Add('Summary', [string]) }
    Update-AppSummary
    $ta.Add_ColumnChanged({ param($s, $e) if ($e.Column.ColumnName -ne 'Summary' -and $e.Row.RowState -ne 'Detached') { Update-AppSummary $e.Row } })
    $ta.Add_RowChanged({ param($s, $e) if ($e.Action -eq 'Add') { Update-AppSummary $e.Row } })
    $ta.Add_RowChanged({ param($s, $e) if ($e.Action -eq 'Add' -and -not $script:AppOrderBusy) { $script:AppOrderBusy = $true; try { Update-AppOrder } finally { $script:AppOrderBusy = $false } } })
    $ta.Add_RowDeleted({ if (-not $script:AppOrderBusy) { $script:AppOrderBusy = $true; try { Update-AppOrder } finally { $script:AppOrderBusy = $false } } })
    $script:Tables.TaskSequences.Add_ColumnChanging({ param($s, $e)
        if ($e.Column.ColumnName -ne 'Id') { return }
        $old = [string]$e.Row['Id']; $new = [string]$e.ProposedValue
        if (-not $old -or $old -eq $new) { return }
        foreach ($r in @($script:Tables.TaskSteps.Select("Ts = '$($old.Replace("'", "''"))'"))) { $r['Ts'] = $new }
        $script:Tables.TaskSteps.DefaultView.RowFilter = "Ts = '$($new.Replace("'", "''"))'"
    })
    Update-TsColumns; Update-StepFilter
}
function Export-Tables {
    foreach ($k in $TableDefs.Keys) {
        $def = $TableDefs[$k]; $t = $script:Tables[$k]
        if (-not $t) { continue }
        $UI[$def.Grid].CommitEdit() | Out-Null; $UI[$def.Grid].CommitEdit() | Out-Null
        $list = @(foreach ($r in $t.Rows) {
            if ($r.RowState -eq 'Deleted') { continue }
            $h = [ordered]@{}
            foreach ($c in $def.Cols.Keys) { $v = $r[$c]; if ($v -is [System.DBNull]) { $v = $null }; $h[$c] = $v }
            $h
        })
        Set-StudioValue $script:Project $def.Path $list
    }
}
function Add-TableRow([string]$Table, $Values) {
    $t = $script:Tables[$Table]; $r = $t.NewRow()
    foreach ($c in $TableDefs[$Table].Cols.Keys) {
        $v = $Values[$c]
        if ($null -eq $v) { $v = if ($c -eq 'Active') { $true } elseif ($TableDefs[$Table].Cols[$c] -eq [bool]) { $false } elseif ($TableDefs[$Table].Cols[$c] -eq [int]) { 0 } else { '' } }
        $r[$c] = $v
    }
    $t.Rows.Add($r)
}
function Remove-SelectedRows($Grid) { foreach ($rv in @($Grid.SelectedItems)) { if ($rv -is [System.Data.DataRowView]) { $rv.Row.Delete() } }; $Grid.ItemsSource.Table.AcceptChanges() }

# ---------------------------------------------------------------- Progetto
function Update-Title {
    if ($script:Project) {
        $Win.Title = "DeployBench - $($script:Project.Name)"
        $UI.StatusProject.Text = Tr $("Progetto: $($script:Project.Name)  |  $($script:Project.Workspace)")
        $UI.NavShareName.Text = (Tr 'Progetto') + " ($($script:Project.Name))"
    } else { $Win.Title = 'DeployBench'; $UI.StatusProject.Text = Tr 'Nessun progetto aperto'; $UI.NavShareName.Text = Tr 'Progetto' }
}

function Open-Project($P) {
    $script:Project = $P
    # tabelle prima dei binding e senza eventi di selezione: altrimenti la scelta dell'origine del Windows
    # prende un Windows importato del progetto aperto prima e lo salva in questo
    $script:OsImpLoading = $true
    try { Import-Tables; Import-Bindings } finally { $script:OsImpLoading = $false }
    Add-StudioRecent $P.Workspace
    Update-Recent
    Update-Title
    $UI.Nav.IsEnabled = $true
    Write-Activity "Progetto aperto: $($P.Workspace)"
}

function Save-Project([switch]$Quiet) {
    if (-not $script:Project) { return $false }
    Export-Bindings
    Export-StudioProject $script:Project
    Update-Title
    if (-not $Quiet) { Write-Activity "Progetto salvato." }
    # Backup automatico (al massimo uno ogni 15 minuti): un errore qui non deve bloccare il salvataggio
    try { $b = Backup-StudioProject $script:Project; if ($b) { Write-Activity ((Tr 'Backup del progetto: {0}') -f $b.FullName) } } catch { Write-Activity ((Tr 'Backup del progetto non riuscito: {0}') -f $_.Exception.Message) }
    return $true
}

# Errore se il Windows da installare non esiste: dice quale percorso non va e dove correggerlo. Vero se c'e' un problema.
function Show-OsProblems([string]$Intro) {
    $bad = @(Get-StudioOsProblems $script:Project)
    if (-not $bad.Count) { return $false }
    foreach ($b in $bad) { Write-Activity ((Tr 'ERRORE: {0}') -f $b) }
    Show-Msg ((Tr $Intro) + "`n`n- " + ($bad -join "`n- ") + "`n`n" + (Tr "In Sistemi operativi usa Rimuovi mancanti/danneggiati (o reimporta i file) e controlla il Windows scelto nelle sequenze di attivita', poi premi Salva.")) 'Error' | Out-Null
    return $true
}

# Salva dell'utente (barra, menu, Ctrl+S): salva e porta subito le modifiche nel supporto (Config e Media\OSDCloud),
# cosi' non serve una sincronizzazione a parte. I salvataggi automatici (-Quiet) non copiano nulla.
function Save-ProjectAndSync {
    if (-not (Save-Project)) { return }
    [void](Show-OsProblems "Progetto salvato, ma con questi errori il wizard non potra' installare Windows:")
    # Durante una build o un import i file sono in uso: la copia la fa il prossimo Salva (o la build)
    if ($script:Job -and -not $script:Job.Process.HasExited) { Write-Activity ((Tr "Supporto non aggiornato, operazione in corso: {0}. Salva di nuovo quando e' finita.") -f $script:Job.Name); return }
    Write-Activity (Tr "Aggiornamento del supporto: con file grandi puo' richiedere qualche minuto...")
    [System.Windows.Input.Mouse]::OverrideCursor = [System.Windows.Input.Cursors]::Wait
    try {
        $Win.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Render)   # mostra il messaggio prima della copia; Render e non Background: clic e tasti in coda non devono far ripartire il salvataggio
        foreach ($l in (Sync-StudioWorkspace $script:Project)) { Write-Activity $l }
        Update-AfterSync
    } finally { [System.Windows.Input.Mouse]::OverrideCursor = $null }
}

# Prima di aprire o creare un altro progetto: salva quello aperto (le modifiche non salvate andrebbero perse).
# Da chiamare PRIMA di Import-StudioProject: se si riapre lo stesso progetto, si rilegge la versione appena salvata.
function Save-BeforeSwitch {
    if (-not $script:Project) { return $true }
    try { [void](Save-Project -Quiet); return $true }
    catch { return (Confirm-Msg "Salvataggio del progetto aperto non riuscito: $($_.Exception.Message)`nLe modifiche non salvate andranno perse. Continuare?") }
}

function New-ProjectInteractive {
    $text = Read-Input "Nome del progetto (es. Ufficio): verra' creato in $($script:ProjectsRoot)\<nome>.`nPer un'altra posizione scrivi il percorso completo (es. D:\DeployBench\Ufficio)." ''
    $dir = Resolve-StudioProjectDir $text
    if (-not $dir) { return $false }
    $name = if ($text.Trim() -match '^[A-Za-z]:\\|^\\\\') { Split-Path $dir -Leaf } else { $text.Trim() }
    if (Test-Path (Get-StudioProjectFile $dir)) {
        if (Confirm-Msg "Esiste gia' un progetto in $($dir). Aprirlo?") { if (-not (Save-BeforeSwitch)) { return $false }; Open-Project (Import-StudioProject $dir); return $true }
        return $false
    }
    if ((Test-Path $dir) -and (Get-ChildItem $dir -Force -ErrorAction SilentlyContinue | Select-Object -First 1) -and -not (Test-Path "$dir\Media\sources\boot.wim")) {
        if (-not (Confirm-Msg "La cartella $dir esiste e non e' vuota. Usarla comunque per il progetto?")) { return $false }
    }
    if (-not (Save-BeforeSwitch)) { return $false }
    New-Item -ItemType Directory -Force $dir | Out-Null
    $P = New-StudioProjectDefault
    $P.Name = $name
    $P.Workspace = $dir
    $P.Template.Name = 'Default'
    if (Test-Path "$dir\Media\sources\boot.wim") { Write-Activity "La cartella e' gia' un workspace OSDCloud: verra' usato cosi' com'e'." }
    Export-StudioProject $P
    Open-Project $P
    return $true
}

function Open-ProjectInteractive {
    $f = Select-File 'Progetto DeployBench|studio.json' -Title 'Apri studio.json'
    if ($f) { Invoke-Safe { if (-not (Save-BeforeSwitch)) { return }; Open-Project (Import-StudioProject $f); Show-Page 'PgOverview' } }
}

function Update-Recent {
    $UI.WelRecent.Items.Clear(); $UI.MnuRecent.Items.Clear()
    foreach ($r in @(Get-StudioRecent)) {
        [void]$UI.WelRecent.Items.Add($r)
        $mi = New-Object System.Windows.Controls.MenuItem; $mi.Header = $r; $mi.Tag = $r
        $mi.Add_Click({ param($s, $e) Invoke-Safe { if (-not (Save-BeforeSwitch)) { return }; Open-Project (Import-StudioProject $s.Tag); Show-Page 'PgOverview' } })
        [void]$UI.MnuRecent.Items.Add($mi)
    }
    $UI.MnuRecent.IsEnabled = ($UI.MnuRecent.Items.Count -gt 0)
}

# ---------------------------------------------------------------- Pagine
$PageTitles = @{ PgOverview = 'Panoramica'; PgTemplate = 'Template WinPE'; PgWorkspace = 'Workspace'; PgWinPE = 'Personalizzazione WinPE'
    PgOS = 'Sistemi operativi'; PgDrivers = 'Driver'; PgApps = 'Applicazioni'; PgRules = 'Regole e wizard'; PgGUI = 'OSDCloud GUI'; PgAutopilot = 'Autopilot e OOBE'
    PgScripts = 'Script'; PgMedia = "Crea l'ISO e prova"; PgTools = 'Strumenti avanzati'; PgUtility = 'Utility'; PgTS = "Sequenze di attivita'"; PgProfiles = 'Profili di selezione'
    PgDomain = 'Dominio e dati utente'; PgShare = 'Deployment share e rete' }
$script:CurrentPage = 'PgWelcome'

function Show-Page([string]$Name) {
    if ($script:Project -and $script:CurrentPage -ne 'PgWelcome') { Export-Bindings }
    foreach ($ch in $UI.Pages.Children) { $ch.Visibility = 'Collapsed' }
    $UI[$Name].Visibility = 'Visible'
    $script:CurrentPage = $Name
    if (-not $script:FromHistory -and $Name -ne 'PgWelcome' -and ($script:HistoryPos -lt 0 -or $script:History[$script:HistoryPos] -ne $Name)) {
        while ($script:History.Count -gt $script:HistoryPos + 1) { $script:History.RemoveAt($script:History.Count - 1) }
        [void]$script:History.Add($Name); $script:HistoryPos = $script:History.Count - 1
    }
    $UI.TbBack.IsEnabled = ($script:HistoryPos -gt 0); $UI.TbFwd.IsEnabled = ($script:HistoryPos -lt $script:History.Count - 1)
    if (-not $script:NavLock) { Select-NavNode $Name }
    if ($script:Project) { Invoke-Safe { Update-Page $Name } }
    Update-Actions $Name
}

function Update-Page([string]$Name) {
    $P = $script:Project
    switch ($Name) {
        'PgOverview'  { if (-not $script:PrereqDone) { Update-Prereq; $script:PrereqDone = $true }; Update-Overview }
        'PgTemplate'  { $UI.TplGrid.ItemsSource = @(Get-StudioTemplates) }
        'PgWorkspace' { Update-WorkspaceView }
        'PgWinPE'     { Update-WinPEPreview }
        'PgOS'        { Update-OSFiles }
        'PgDrivers'   { Update-DriverInf }
        'PgApps'      { Update-AppInfo }
        'PgRules'     { Update-PcPreview }
        'PgAutopilot' { Update-AutopilotLists }
        'PgMedia'     { Update-MediaView }
        'PgUtility'   { Update-ToolsList }
        'PgTools'     { Update-ToolsView }
        'PgTS'        { Update-TsColumns; Update-StepFilter }
        'PgProfiles'  { }
        'PgDomain'    { Update-DomainView }
    }
}

function Update-ToolsView {
    $odt = Join-Path $script:Project.Workspace 'ODT'
    $x = @(Get-ChildItem "$odt\*\*\*.xml" -File -ErrorAction SilentlyContinue)
    $UI.TlOdtInfo.Text = if (-not (Test-Path "$odt\setup.exe") -and -not (Get-ChildItem $odt -Filter *.exe -ErrorAction SilentlyContinue)) { "ODT non abilitato in questo workspace." }
        elseif ($x.Count) { "Configurazioni Office: " + (($x | ForEach-Object { $_.FullName.Substring($odt.Length + 1) }) -join '; ') }
        else { "ODT presente, nessun configuration.xml nelle cartelle dei canali." }
    $UI.TlOdtInfo.Text = Tr $UI.TlOdtInfo.Text
}

function Open-Guide {
    $g = Join-Path $script:StudioRoot $(if ($script:Lang -eq 'en') { 'docs\GUIDE.md' } else { 'docs\GUIDA.md' })
    $url = "https://github.com/rrods/DeployBench/blob/main/docs/" + $(if ($script:Lang -eq 'en') { 'GUIDE.md' } else { 'GUIDA.md' })
    try { Start-Process $url } catch { if (Test-Path $g) { Start-Process notepad.exe "`"$g`"" } }
}

# Collegamenti sul desktop e nel menu Start (per l'utente corrente): avvio come amministratore
function New-StudioShortcuts {
    $launcher = Join-Path $script:StudioRoot 'DeployBench.ps1'
    $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $out = @()
    foreach ($dir in @([Environment]::GetFolderPath('Desktop'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'DeployBench'))) {
        New-Item -ItemType Directory -Force $dir | Out-Null
        $lnk = Join-Path $dir 'DeployBench.lnk'
        $sh = New-Object -ComObject WScript.Shell
        $s = $sh.CreateShortcut($lnk)
        $exe = Join-Path $script:StudioRoot 'DeployBench.exe'
        if (Test-Path $exe) { $s.TargetPath = $exe; $s.Arguments = ''; $s.IconLocation = "$exe,0" }
        else { $s.TargetPath = $ps; $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$launcher`" -HideConsole"; $s.IconLocation = "$env:WINDIR\System32\imageres.dll,27" }
        $s.WorkingDirectory = $script:StudioRoot
        $s.Description = 'DeployBench - GUI per OSDCloud'
        $s.Save()
        # flag "Esegui come amministratore" (byte 0x15, bit 0x20 del file .lnk)
        $b = [IO.File]::ReadAllBytes($lnk); $b[0x15] = $b[0x15] -bor 0x20; [IO.File]::WriteAllBytes($lnk, $b)
        $out += $lnk
    }
    return $out
}

# Salva uno script da eseguire su un altro PC (come amministratore, con il modulo OSD)
function Save-ToolScript([string]$Name, [string]$Body) {
    $d = New-Object Microsoft.Win32.SaveFileDialog; $d.Filter = 'PowerShell|*.ps1'; $d.FileName = $Name
    if (-not $d.ShowDialog($Win)) { return }
    $text = "#Requires -RunAsAdministrator`r`n# Generato da DeployBench $script:StudioVersion - $(Get-Date -Format s)`r`n`$ErrorActionPreference = 'Stop'`r`nif (-not (Get-Module OSD -ListAvailable)) { Install-Module OSD -Force -Scope AllUsers }`r`nImport-Module OSD -Force`r`n$Body`r`n"
    [IO.File]::WriteAllText($d.FileName, $text, (New-Object Text.UTF8Encoding($true)))
    Write-Activity "Script salvato: $($d.FileName)"
}

function Format-Size([double]$b) { if ($b -ge 1GB) { "{0:N1} GB" -f ($b / 1GB) } elseif ($b -ge 1MB) { "{0:N0} MB" -f ($b / 1MB) } else { "{0:N0} KB" -f ($b / 1KB) } }

function Update-Overview {
    $P = $script:Project; $ws = $P.Workspace
    $UI.OvWorkspace.Text = $ws
    $UI.OvModified.Text = $P.Studio.Modified
    $tplPath = Get-StudioTemplatePath $P
    $rows = @()
    function Row($e, $ok, $d) { [pscustomobject]@{ Elemento = (Tr $e); Stato = (Tr $(if ($ok -eq $true) { 'OK' } elseif ($ok -eq $false) { 'Da fare' } else { '-' })); Dettagli = (Tr $d) } }
    $bw = Get-Item "$tplPath\Media\sources\boot.wim" -ErrorAction SilentlyContinue
    $rows += Row 'Template WinPE' ([bool]$bw) $(if ($bw) { "$tplPath ($(Format-Size $bw.Length), $($bw.LastWriteTime))" } else { "Non creato: $tplPath" })
    $wb = Get-Item "$ws\Media\sources\boot.wim" -ErrorAction SilentlyContinue
    $rows += Row 'Workspace' ([bool]$wb) $(if ($wb) { "boot.wim $(Format-Size $wb.Length), modificato $($wb.LastWriteTime)" } else { 'Media\sources\boot.wim assente' })
    $cfg = Test-Path "$ws\Config\Studio\Deploy.json"
    $rows += Row 'Configurazione deploy' $cfg $(if ($cfg) { "Config\Studio\Deploy.json del $((Get-Item "$ws\Config\Studio\Deploy.json").LastWriteTime)" } else { 'Non sincronizzata' })
    $os = $(if ($P.OS.Source -eq 'CustomWim') { "WIM personalizzato: $($P.OS.CustomWim) (indice $($P.OS.ImageIndex))" } else { "$($P.OS.Name) $($P.OS.Edition) $($P.OS.Language) $($P.OS.Activation)" })
    $rows += Row 'Sistema operativo' $null $os
    $osf = @(Get-ChildItem "$ws\OS" -Recurse -Include *.esd, *.wim -ErrorAction SilentlyContinue)
    $rows += Row 'Windows offline' $null "$($osf.Count) file in OS ($(Format-Size (($osf | Measure-Object Length -Sum).Sum)))"
    $dp = @(Get-ChildItem "$ws\DriverPacks" -Recurse -File -ErrorAction SilentlyContinue)
    $rows += Row 'Driver' $null "$(@($P.Drivers.Custom).Count) cartelle per modello, $($dp.Count) driver pack nel workspace"
    $rows += Row 'Applicazioni' $null "$(@($P.Apps).Count) applicazioni"
    $rows += Row 'Avvio WinPE' $null ([string]$P.WinPE.Startup.Mode)
    $iso = Get-ChildItem $ws -Filter *.iso -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $rows += Row 'ISO' ([bool]$iso) $(if ($iso) { "$($iso.Name) ($(Format-Size $iso.Length), $($iso.LastWriteTime))" } else { 'Non creato' })
    $UI.OvStatus.ItemsSource = $rows
}

function Update-Prereq {
    $Win.Cursor = 'Wait'
    try { $UI.PrGrid.ItemsSource = @(Get-StudioPrerequisites | ForEach-Object { $_.Stato = Tr $_.Stato; $_ }) } finally { $Win.Cursor = $null }
}

function Update-WorkspaceView {
    $ws = $script:Project.Workspace
    $UI.WsPath.Text = $ws
    $use = [ordered]@{ Media = 'File del supporto di avvio (boot.wim, EFI)'; Config = 'Configurazione copiata sulla chiavetta'; OS = 'Windows offline'; DriverPacks = 'Driver pack dei produttori'
        Drivers = 'Driver per modello (DeployBench)'; Apps = 'Installer delle applicazioni (DeployBench)'; PowerShell = 'Moduli PowerShell offline'; Automate = 'Automazione OSDCloud (GUI, provisioning)'; Logs = 'Log' }
    $UI.WsGrid.ItemsSource = @(foreach ($k in $use.Keys) {
        $f = @(Get-ChildItem (Join-Path $ws $k) -Recurse -File -ErrorAction SilentlyContinue)
        [pscustomobject]@{ Cartella = $k; File = $f.Count; Dimensione = $(if ($f.Count) { Format-Size (($f | Measure-Object Length -Sum).Sum) } else { '-' }); Uso = (Tr $use[$k]) }
    })
}

$StartHints = @{
    Studio = @('', "Avvia il wizard di DeployBench: nome PC, utente, driver, app, poi Start-OSDCloud con le regole del progetto.")
    OSDCloudGUI = @('', "Apre Start-OSDCloudGUI (valori predefiniti nella pagina OSDCloud GUI).")
    ZTI = @('', "Installazione senza domande con il sistema operativo e le opzioni del progetto. ATTENZIONE: cancella il disco senza chiedere.")
    OSDCloud = @('Parametri', "Parametri passati a Start-OSDCloud, es. -OSName 'Windows 11 25H2 x64' -OSLanguage it-it -OSEdition Pro -ZTI")
    OSDPad = @('Repository', "Repository GitHub per Start-OSDPad, es. OSDeploy/OSDPad")
    URL = @('URL', "URL di uno script PowerShell eseguito all'avvio (Invoke-WebPSScript).")
    Command = @('Comando', "Comando PowerShell eseguito dopo l'inizializzazione di OSDCloud.")
    Startnet = @('Riga', "Riga aggiunta a Startnet.cmd.")
    Default = @('', "Nessun comando: si apre il prompt con il modulo OSD caricato.")
    NewModule = @('', "Installa in WinPE il nuovo modulo OSDCloud (Recast) e avvia Deploy-OSDCloud: Windows 11 piu' recente, driver pack automatici, log in OSDCloudLogs. Il wizard e le regole di DeployBench non vengono usati.")
    Azure = @('', "Start-OSDCloudAzure: accesso con codice dispositivo e deploy da Azure Storage (vedi Strumenti avanzati).")
    Live = @('', "Scarica ed esegue deploy.osdcloud.live: serve internet in WinPE.")
    LiveTest = @('', "Esegue test.osdcloud.live: controlla rete, dischi e driver del PC senza installare nulla.")
    Sandbox = @('', "Carica le funzioni di sandbox.osdcloud.com (da usare in console).")
    RecastCLI = @('Parametri', "Start-RecastOSDCloudCLI (incluso nel modulo OSD, richiede una licenza Recast Core). Unico modo di OSD v1 per scegliere l'architettura: es. -OSArchitecture arm64 -OSEdition Pro -OSReleaseID 26H2 -WinPEPostAction Restart -Force. Senza -Force non installa nulla. Nota: il WinPE di OSD v1 e' solo amd64; per avviare un PC ARM64 serve un WinPE ARM64 (OSDCloud Boot).")
    CloudSecret = @('', "Accesso ad Azure con codice dispositivo, poi esegue lo script salvato in Key Vault (Strumenti avanzati > CloudSecret). Az.Accounts e Az.KeyVault vengono aggiunti a WinPE.")
}
function Update-StartHint {
    $mode = if ($UI.PeStartMode.SelectedItem) { [string]$UI.PeStartMode.SelectedItem.Tag } else { 'Studio' }
    $h = $StartHints[$mode]; if (-not $h) { $h = $StartHints['Studio'] }
    $UI.PeStartLbl.Text = Tr $(if ($h[0]) { $h[0] } else { 'Valore' })
    $UI.PeStartValue.IsEnabled = [bool]$h[0]
    $UI.PeStartHint.Text = Tr $h[1]
}
function Update-WinPEPreview {
    Update-StartHint
    if ($script:Project) { Export-Bindings; $UI.PeCommand.Text = Get-StudioWinPECommand $script:Project }
}

function Update-OSFiles {
    $f = @(Get-ChildItem (Join-Path $script:Project.Workspace 'OS') -Recurse -Include *.esd, *.wim, *.swm -ErrorAction SilentlyContinue)
    $UI.OsOffFiles.Text = Tr $(if ($f.Count) { "File nel workspace (OS): " + (($f | ForEach-Object { "$($_.Name) ($(Format-Size $_.Length))" }) -join '; ') } else { "Nessun file Windows nella cartella OS del workspace." })
    Update-OsState
    Update-OsImported
}

# Righe dell'elenco dei Windows importati e, fra queste, i file mancanti o danneggiati
function Get-OsGridEntries { @($script:Tables.OperatingSystems.Rows | Where-Object { $_.RowState -ne 'Deleted' -and $_['File'] } | ForEach-Object { [pscustomobject]@{ Name = [string]$_['Name']; File = [string]$_['File']; Index = [int]$(if ($_['Index'] -is [DBNull]) { 0 } else { $_['Index'] }) } }) }
function Update-OsState {
    if (-not $script:Tables.OperatingSystems) { return }
    $bad = @(Get-StudioBrokenOs $script:Project.Workspace (Get-OsGridEntries))
    $UI.OsGridState.Text = (@($bad | ForEach-Object { (Tr "Windows {0}: {1} ({2})") -f $_.Reason, $_.File, $_.Names }) -join "`n")
    $UI.OsGridState.Visibility = if ($bad.Count) { 'Visible' } else { 'Collapsed' }
}
# Toglie dall'elenco il blocco intero (tutte le edizioni) di ogni file; se il file esiste si puo' spostare nel Cestino
function Remove-OsFiles([string[]]$Files) {
    if (-not $Files.Count) { return }
    $rows = @($script:Tables.OperatingSystems.Rows | Where-Object { $_.RowState -ne 'Deleted' -and $Files -contains [string]$_['File'] })
    $ids = @($rows | ForEach-Object { [string]$_['Id'] })
    $used = @($script:Tables.TaskSequences.Rows | Where-Object { $_.RowState -ne 'Deleted' -and $ids -contains [string]$_['OS'] } | ForEach-Object { [string]$_['Name'] })
    $msg = (Tr "Togliere dall'elenco tutte le edizioni di questi file?`n`n{0}") -f (@($rows | ForEach-Object { "  $($_['File']) - $($_['Name'])" }) -join "`n")
    if ($used.Count) { $msg += "`n`n" + ((Tr "Sequenze che li usano (poi scegli un altro Windows): {0}") -f ($used -join ', ')) }
    $disk = @($Files | ForEach-Object { Join-Path $script:Project.Workspace $_ } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    if ($disk.Count) {
        $msg += "`n`n" + (Tr "Alcuni file esistono ancora: se restano nella cartella OS finiscono nell'ISO.`nSi' = togli e sposta i file nel Cestino.`nNo = togli solo dall'elenco.")
        $r = [string](Show-Msg $msg 'Question' 'YesNoCancel')
        if ($r -eq 'Cancel') { return }
        if ($r -eq 'Yes') {
            Add-Type -AssemblyName Microsoft.VisualBasic
            foreach ($f in $disk) {
                try { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f, 'OnlyErrorDialogs', 'SendToRecycleBin') }
                catch { Show-Msg ((Tr 'Impossibile spostare nel Cestino {0}: {1}') -f $f, $_.Exception.Message) 'Warning' | Out-Null; return }
            }
        }
    } elseif (-not (Confirm-Msg $msg)) { return }
    foreach ($row in $rows) { $row.Delete() }
    $script:Tables.OperatingSystems.AcceptChanges()
    Update-TsColumns
    Update-OSFiles
}

# Windows importati (pagina Sistemi operativi) come scelta diretta per l'immagine personalizzata:
# scegliendone uno si compilano file e indice, senza cercare di nuovo il file.
function Get-ImportedOsList {
    $rows = if ($script:Tables.OperatingSystems) { @($script:Tables.OperatingSystems.Rows | Where-Object { $_.RowState -ne 'Deleted' -and $_['File'] -and $_['Active'] } | ForEach-Object { [pscustomobject]@{ Name = [string]$_['Name']; File = [string]$_['File']; Index = [int]$_['Index']; ImageName = [string]$_['ImageName'] } }) }
            elseif ($script:Project) { @($script:Project.OperatingSystems | Where-Object { $_ -and $_.File -and ($null -eq $_.Active -or $_.Active) } | ForEach-Object { [pscustomobject]@{ Name = [string]$_.Name; File = [string]$_.File; Index = [int]$_.Index; ImageName = [string]$_.ImageName } }) }
            else { @() }
    $rows
}
function Update-OsImported {
    $script:OsImpLoading = $true
    try {
        $UI.OsImported.Items.Clear()
        $cur = [string](($script:Bound | Where-Object { $_.Tag -eq 's:OS.CustomWim' }).Text)
        $idx = 0; [void][int]::TryParse((([string]$UI.OsIndex.Text) -split '\s')[0], [ref]$idx)
        foreach ($o in (Get-ImportedOsList)) {
            $it = New-Object System.Windows.Controls.ComboBoxItem
            $it.Content = Tr $("$($o.Name) (indice $($o.Index))")
            $it.Tag = $o
            [void]$UI.OsImported.Items.Add($it)
            if ($cur -and $o.File -eq $cur -and $o.Index -eq $idx) { $UI.OsImported.SelectedItem = $it }
        }
        # File impostato ma non fra gli importati (o nessun importato): mostro i campi manuali
        $UI.OsManual.IsChecked = [bool](($cur -and -not $UI.OsImported.SelectedItem) -or -not $UI.OsImported.Items.Count)
    } finally { $script:OsImpLoading = $false }
    Update-OsManualView
}
# File e indice visibili solo per un file non importato (o per l'immagine da URL, che usa l'indice)
function Update-OsManualView {
    $src = [string](($script:Bound | Where-Object { $_.Tag -eq 'c:OS.Source' }).SelectedItem.Tag)
    $man = [bool]$UI.OsManual.IsChecked
    $vis = { param($b) if ($b) { 'Visible' } else { 'Collapsed' } }
    foreach ($c in $UI.OsFileRow, $UI.OsFileHint, $UI.OsReadRow) { $c.Visibility = & $vis ($src -eq 'CustomWim' -and $man) }
    $UI.OsIndexRow.Visibility = & $vis ($src -eq 'Url' -or ($src -eq 'CustomWim' -and $man))
    $UI.OsImpEmpty.Visibility = & $vis ($src -eq 'CustomWim' -and -not $UI.OsImported.Items.Count)
    $UI.OsImported.IsEnabled = -not $man
}
function Select-ImportedOs($Item) {
    if (-not $Item -or -not $Item.Tag) { return }
    $o = $Item.Tag
    ($script:Bound | Where-Object { $_.Tag -eq 's:OS.CustomWim' }).Text = $o.File
    $UI.OsIndex.Text = "$($o.Index)   $($o.ImageName)"
}

function Update-DriverInf {
    $ws = $script:Project.Workspace
    foreach ($r in $script:Tables.Custom.Rows) {
        $p = Join-Path $ws "Drivers\$($r.Vendor)\$($r.Model)"
        $r.Inf = [string]@(Get-ChildItem -LiteralPath $p -Recurse -File -Filter *.inf -ErrorAction SilentlyContinue).Count
    }
}

function Update-AppInfo {
    $ws = $script:Project.Workspace
    $miss = @(); $n = 0
    foreach ($r in $script:Tables.Apps.Rows) { if ($r.RowState -eq 'Deleted') { continue }; $n++; if (-not (Get-ChildItem (Join-Path $ws "Apps\$($r.Check)") -ErrorAction SilentlyContinue)) { $miss += $r.Name } }
    $size = (Get-ChildItem "$ws\Apps" -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    $UI.AppInfo.Text = (Tr "$n applicazioni, $(Format-Size ([double]$size)) in Apps.") + $(if ($miss.Count) { "  " + (Tr "File mancanti: {0}").Replace('{0}', ($miss -join ', ')) } else { '' })
    $UI.AppInfo.Foreground = if ($miss.Count) { $Win.FindResource('BrError') } else { $Win.FindResource('BrText') }
}

$script:LocalDevice = $null
function Update-PcPreview {
    if (-not $script:LocalDevice) { $script:LocalDevice = Get-StudioDevice }
    $pat = [string]$UI.RuPcPattern.Text
    $d = $script:LocalDevice
    $model = if ($d.Friendly -match ('^\s*' + [regex]::Escape((($d.Manufacturer -split '\s+')[0])))) { $d.Friendly } else { "$($d.Manufacturer) $($d.Friendly)" }
    $UI.DrvIdInfo.Text = Tr $("La cartella viene scelta in automatico solo dal codice hardware (prima di ' - '); la descrizione e' libera. Questo PC: $(Get-StudioVendorKey $d.Manufacturer) ID $(if ($d.HardwareId) { $d.HardwareId } else { Tr 'non disponibile' }).")
    $UI.RuPcPreview.Text = Tr $(if ($pat) { "$(Resolve-StudioComputerName $pat $d)   ($model)" } else { '(nome casuale di Windows)' })
}

function Update-AutopilotLists {
    $ws = $script:Project.Workspace
    $UI.ApList.Items.Clear(); $UI.PpList.Items.Clear()
    Get-ChildItem "$ws\Config\AutopilotJSON" -Filter *.json -ErrorAction SilentlyContinue | ForEach-Object { [void]$UI.ApList.Items.Add($_.Name) }
    Get-ChildItem "$ws\Automate\Provisioning" -Filter *.ppkg -ErrorAction SilentlyContinue | ForEach-Object { [void]$UI.PpList.Items.Add($_.Name) }
    $script:Project.Autopilot.Profiles = @($UI.ApList.Items)
    $script:Project.Autopilot.Provisioning = @($UI.PpList.Items)
}

function Update-ToolsList {
    $d = Join-Path $script:Project.Workspace 'Tools'
    $UI.ToolList.Items.Clear()
    Get-ChildItem $d -File -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { [void]$UI.ToolList.Items.Add($_.Name) }
}

function Update-MediaView {
    $ws = $script:Project.Workspace
    $UI.BuTemplate.IsChecked = -not (Test-Path -LiteralPath (Join-Path (Get-StudioTemplatePath $script:Project) 'Media\sources\boot.wim'))
    $UI.BuWorkspace.IsChecked = -not (Test-Path "$ws\Media\sources\boot.wim")
    $iso = @(Get-ChildItem $ws -Filter *.iso -ErrorAction SilentlyContinue)
    $UI.BuIsoInfo.Text = Tr $(if ($iso.Count) { "ISO: " + (($iso | ForEach-Object { "$($_.FullName) ($(Format-Size $_.Length))" }) -join '; ') } else { "Nessun ISO nel workspace." })
}

# ---------------------------------------------------------------- Job
function Start-Action([string]$Action, [string]$Title, $Opt = @{}, [switch]$NoOSD, [switch]$NoSync) { Invoke-Safe { Start-ActionCore $Action $Title $Opt -NoOSD:$NoOSD -NoSync:$NoSync } }
function Start-ActionCore([string]$Action, [string]$Title, $Opt = @{}, [switch]$NoOSD, [switch]$NoSync) {
    if ($script:Job -and -not $script:Job.Process.HasExited) { Show-Msg "C'e' gia' un'operazione in corso: $($script:Job.Name)" 'Warning' | Out-Null; return }
    if (-not $NoOSD -and -not (Get-Module OSD -ListAvailable)) {
        Show-Msg "Il modulo PowerShell OSD non e' installato: premi 'Installa prerequisiti'." 'Warning' | Out-Null
        Show-Page $(if ($script:Project) { 'PgOverview' } else { 'PgWelcome' }); return
    }
    if (-not (Test-StudioAdmin)) {
        if (-not (Confirm-Msg "DeployBench non e' in esecuzione come amministratore: l'operazione '$Title' probabilmente fallira'.`n`nContinuare comunque?")) { return }
    }
    if ($script:Project) {
        [void](Save-Project -Quiet)
        # Azioni che creano l'ISO: senza il Windows da installare sarebbe un'ISO inutilizzabile
        if ($Action -in 'Build', 'NewISO', 'EditWinPE' -and (Show-OsProblems "ISO non creata: il wizard non potrebbe installare Windows.")) { return }
        if (-not $NoSync -and $Action -notin 'InstallOSD', 'InstallADK', 'InstallPrereqs', 'EnableHyperV', 'InstallOSDCloud') {
            foreach ($l in (Sync-StudioWorkspace $script:Project)) { Write-Activity $l }; Update-AfterSync
        }
    }
    $body = Get-StudioJobBody $Action $script:Project $Opt
    $script:Job = Start-StudioJob $script:Project $Title $body -NeedsOSD:(-not $NoOSD)
    $script:JobOffset = 0
    $UI.JobTitle.Text = Tr $("$Title - in corso (console separata)")
    $UI.StatusJob.Text = Tr $("In corso: $Title")
    Write-Activity "Avviato: $Title  (script: $($script:Job.Script))"
    $script:Timer.Start()
}

$script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(800)
$script:Timer.Add_Tick({
    $j = $script:Job
    if (-not $j) { $script:Timer.Stop(); return }
    $off = $script:JobOffset
    $txt = Read-StudioLogTail $j.Log ([ref]$off)
    $script:JobOffset = $off
    if ($txt) {
        $clean = ($txt -split "`r?`n" | Where-Object { $_ -notmatch '^\*{10,}|^(Inizio|Fine) trascrizione|^Windows PowerShell transcript|^(Start|End) time|^Username|^RunAs User|^Configuration Name|^Machine|^Host Application|^Process ID|^PSVersion|^PSEdition|^PSCompatibleVersions|^BuildVersion|^CLRVersion|^WSManStackVersion|^PSRemotingProtocolVersion|^SerializationVersion|^Ora (di )?(inizio|fine)|^Nome utente|^Utente RunAs|^Nome configurazione|^Computer:|^Applicazione host|^ID processo|^Transcript started|^Trascrizione avviata' }) -join "`r`n"
        if ($clean.Trim()) { $UI.JobLog.AppendText($clean.TrimEnd() + "`r`n"); $UI.JobLog.ScrollToEnd() }
    }
    if (-not ((Test-Path -LiteralPath $j.ExitFile) -or $j.Process.HasExited)) {
        # Tempo trascorso: anche quando il job non scrive nulla (download, copie) si vede che sta lavorando
        $el = (Get-Date) - $j.Started
        $UI.StatusJob.Text = (Tr $("In corso: $($j.Name)")) + ('  {0:00}:{1:00}' -f [math]::Floor($el.TotalMinutes), $el.Seconds)
    }
    if ((Test-Path -LiteralPath $j.ExitFile) -or $j.Process.HasExited) {
        $code = if (Test-Path -LiteralPath $j.ExitFile) { ([string](Get-Content -LiteralPath $j.ExitFile -Raw -ErrorAction SilentlyContinue)).Trim() } else { '?' }
        if (-not $code -and -not $j.Process.HasExited) { return }    # file appena creato e ancora vuoto: si rilegge al giro dopo
        if (-not $code) { $code = '?' }
        $script:Timer.Stop()
        $ok = ($code -eq '0')
        $UI.JobTitle.Text = Tr $("$($j.Name) - $(if ($ok) { 'completato' } else { 'terminato con errori' })")
        $UI.StatusJob.Text = Tr $('')
        Write-Activity "$($j.Name): $(if ($ok) { 'completato.' } else { "terminato con errori (codice $code). Log: $($j.Log)" })"
        $script:Job = $null
        if ($ok -and $script:PendingOsScan -and $script:Project -and (Test-StudioAdmin)) { Invoke-Safe { Invoke-UIButton $UI.OsImpScan } }
        $script:PendingOsScan = $false
        if (-not $script:Project) { Invoke-Safe { Update-WelcomePrereq } }
        if ($script:Project) { Invoke-Safe { Update-Page $script:CurrentPage } }
    }
})

# ---------------------------------------------------------------- Procedura guidata
$WizardSteps = @('PgOverview', 'PgTemplate', 'PgWinPE', 'PgOS', 'PgDrivers', 'PgApps', 'PgRules', 'PgMedia')
function Start-Wizard {
    if (-not $script:Project) { if (-not (New-ProjectInteractive)) { return } }
    $script:Wizard = 0
    $UI.Nav.IsEnabled = $false
    $UI.WizardBar.Visibility = 'Visible'
    Show-WizardStep
}
function Show-WizardStep {
    $i = $script:Wizard
    Show-Page $WizardSteps[$i]
    $UI.WizardStep.Text = Tr $("Procedura guidata - passo $($i + 1) di $($WizardSteps.Count): $($PageTitles[$WizardSteps[$i]])")
    $UI.WizBack.IsEnabled = ($i -gt 0)
    $UI.WizNext.Content = Tr $(if ($i -eq $WizardSteps.Count - 1) { 'Fine' } else { 'Avanti' })
}
function Stop-Wizard {
    $script:Wizard = $null
    $UI.WizardBar.Visibility = 'Collapsed'
    $UI.Nav.IsEnabled = $true
    [void](Save-Project)
    Show-Page 'PgOverview'
}

# ---------------------------------------------------------------- Applicazioni
function Get-InstallerKind([string]$File) {
    $ext = [IO.Path]::GetExtension($File).ToLower()
    switch ($ext) {
        '.msi' { return @{ Type = 'msi'; Args = '' } }
        '.ps1' { return @{ Type = 'ps1'; Args = '' } }
    }
    if ((Split-Path $File -Leaf) -ieq 'setup.exe' -and (Test-Path (Join-Path (Split-Path $File) 'configuration.xml'))) { return @{ Type = 'office'; Args = '' } }
    $txt = ''
    try {
        $fs = [IO.File]::OpenRead($File); $buf = New-Object byte[] ([math]::Min(6MB, $fs.Length)); [void]$fs.Read($buf, 0, $buf.Length); $fs.Dispose()
        $txt = [Text.Encoding]::ASCII.GetString($buf)
    } catch {}
    # Installer noti che non seguono le regole del loro tipo
    $leaf = (Split-Path $File -Leaf).ToLower()
    if ($leaf -like 'rustdesk*.exe') { return @{ Type = 'exe'; Args = '--silent-install' } }   # con /S parte come portatile, non si installa
    if ($leaf -like '*bitwarden*installer*.exe' -or $leaf -like 'bitwarden-setup*.exe') { return @{ Type = 'exe'; Args = '/allusers /S' } }
    if ($txt -match 'Squirrel') { return @{ Type = 'exe'; Args = '--silent' } }   # installer Electron/Squirrel (per utente)
    if ($txt -match 'Inno Setup') { return @{ Type = 'exe'; Args = '/VERYSILENT /NORESTART /NOCANCEL /SP- /SUPPRESSMSGBOXES' } }
    if ($txt -match 'Nullsoft|NSIS') { return @{ Type = 'exe'; Args = '/S' } }
    if ($txt -match 'WiX Toolset|WixBundle|\.wixburn') { return @{ Type = 'exe'; Args = '/quiet /norestart' } }
    if ($txt -match 'InstallShield') { return @{ Type = 'exe'; Args = '/s /v"/qn /norestart"' } }
    return @{ Type = 'exe'; Args = '/S' }
}

function Add-AppsFromFiles {
    $files = Select-File 'Installer|*.exe;*.msi;*.ps1|Tutti i file|*.*' -Multi -Title 'Scegli gli installer'
    if (-not $files) { return }
    $ws = $script:Project.Workspace
    foreach ($f in $files) {
        $vi = (Get-Item $f).VersionInfo
        $name = if ($vi.ProductName -and $vi.ProductName.Trim()) { $vi.ProductName.Trim() } else { [IO.Path]::GetFileNameWithoutExtension($f) }
        if ([IO.Path]::GetExtension($f) -eq '.msi') { $name = [IO.Path]::GetFileNameWithoutExtension($f) -replace '[_\-\.]?(x64|x86|win64|setup|installer|\d[\d\.]*)', '' }
        $name = (Read-Input "Nome dell'applicazione:" $name)
        if (-not $name) { continue }
        $folder = ($name -replace '[^A-Za-z0-9]', '')
        if (-not $folder) { $folder = 'App' + (Get-Random -Maximum 9999) }
        $id = $folder.ToLower()
        $k = Get-InstallerKind $f
        $dest = Join-Path $ws "Apps\$folder"
        New-Item -ItemType Directory -Force $dest | Out-Null
        if ($k.Type -eq 'office') { Write-Activity "Copia cartella Office $(Split-Path $f)..."; Copy-Item (Join-Path (Split-Path $f) '*') $dest -Recurse -Force }
        else { Write-Activity "Copia $f -> Apps\$folder"; Copy-Item $f $dest -Force }
        $check = if ($k.Type -eq 'office') { "$folder\setup.exe" } else { "$folder\$(Split-Path $f -Leaf)" }
        Add-TableRow 'Apps' @{ Default = $true; Id = $id; Name = $name; Folder = $folder; Check = $check; Type = $k.Type; Args = $k.Args; TimeoutMin = $(if ($k.Type -eq 'office') { 60 } else { 20 }); Soft = $false }
        Write-Activity "Aggiunta app $name ($($k.Type) $($k.Args)). Verifica gli argomenti di installazione silenziosa."
    }
    Update-AppInfo
}

function Move-AppRow([int]$Delta) {
    $g = $UI.AppGrid; $rv = $g.SelectedItem
    if ($rv -isnot [System.Data.DataRowView]) { return }
    $t = $script:Tables.Apps
    $i = $t.Rows.IndexOf($rv.Row); $j = $i + $Delta
    if ($j -lt 0 -or $j -ge $t.Rows.Count) { return }
    $vals = $rv.Row.ItemArray
    $t.Rows.RemoveAt($i)
    $nr = $t.NewRow(); $nr.ItemArray = $vals; $t.Rows.InsertAt($nr, $j)
    Update-AppOrder
    $g.SelectedIndex = $j; $g.ScrollIntoView($g.SelectedItem)
}
# Colonna Ordine delle app = posizione nella tabella (1, 2, 3...)
function Update-AppOrder {
    $t = $script:Tables.Apps; if (-not $t) { return }
    $i = 0; foreach ($r in $t.Rows) { if ($r.RowState -ne 'Deleted') { $i++; if ([int]$r['Order'] -ne $i) { $r['Order'] = $i } } }
}

function Import-AppsJson([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { throw (Tr "File non trovato: $File") }
    $j = Get-Content -LiteralPath $File -Raw -Encoding UTF8 | ConvertFrom-Json
    $n = 0
    foreach ($a in @($j.Apps)) {
        Add-TableRow 'Apps' @{ Default = $(if ($null -ne $a.Default) { [bool]$a.Default } else { $true }); Order = [int]$a.Order; Id = $a.Id; Name = $a.Name; Folder = $a.Folder; Check = $a.Check; Type = $a.Type; Args = $a.Args; TimeoutMin = [int]$a.TimeoutMin; Soft = [bool]$a.Soft; Group = [string]$a.Group; DestAsk = [bool]$a.DestAsk; DestPath = [string]$a.DestPath; SizeGB = [string]$a.SizeGB; Verify = [string]$a.Verify; ShowWindow = [bool]$a.ShowWindow; NeedsNet = [bool]$a.NeedsNet }
        $n++
    }
    Write-Activity "Importate $n applicazioni da $File"
    return $n
}


# ---------------------------------------------------------------- Eventi: menu e benvenuto
$UI.MnuWizard.Add_Click({ Start-Wizard })
$UI.WelWizard.Add_Click({ Start-Wizard })
$UI.MnuNew.Add_Click({ if (New-ProjectInteractive) { Show-Page 'PgOverview' } })
$UI.WelNew.Add_Click({ if (New-ProjectInteractive) { Show-Page 'PgOverview' } })
$UI.MnuOpen.Add_Click({ Open-ProjectInteractive })
$UI.WelOpen.Add_Click({ Open-ProjectInteractive })
$UI.WelRecent.Add_MouseDoubleClick({ if ($UI.WelRecent.SelectedItem) { Invoke-Safe { if (-not (Save-BeforeSwitch)) { return }; Open-Project (Import-StudioProject $UI.WelRecent.SelectedItem); Show-Page 'PgOverview' } } })
$UI.MnuSave.Add_Click({ Invoke-Safe { Save-ProjectAndSync } })
$UI.MnuLangIt.IsChecked = ($script:Lang -eq 'it'); $UI.MnuLangEn.IsChecked = ($script:Lang -eq 'en')
foreach ($pair in @(@('MnuLangIt', 'it'), @('MnuLangEn', 'en'))) {
    $UI[$pair[0]].Tag = $pair[1]
    $UI[$pair[0]].Add_Click({
        $lang = [string]$this.Tag
        $UI.MnuLangIt.IsChecked = ($lang -eq 'it'); $UI.MnuLangEn.IsChecked = ($lang -eq 'en')
        if ($lang -eq $script:Lang) { return }
        Set-StudioSetting 'Language' $lang
        $q = if ($lang -eq 'en') { "The language will be applied the next time DeployBench starts. Restart now?" } else { "La lingua verra' applicata al prossimo avvio di DeployBench. Riavviare ora?" }
        if (([System.Windows.MessageBox]::Show($Win, $q, 'DeployBench', 'YesNo', 'Question')) -eq 'Yes') {
            if ($script:Project) { [void](Save-Project -Quiet) }
            $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$(Join-Path $script:StudioRoot 'DeployBench.ps1')`"", '-NoElevate')
            if ($script:Project) { $a += @('-Project', "`"$($script:Project.Workspace)`"") }
            $exe = Join-Path $script:StudioRoot 'DeployBench.exe'
            if (Test-Path $exe) { if ($script:Project) { Start-Process $exe -ArgumentList "`"$($script:Project.Workspace)`"" } else { Start-Process $exe } }
            else { Start-Process powershell.exe -ArgumentList $a -Verb $(if (Test-StudioAdmin) { 'RunAs' } else { 'Open' }) }
            $script:SkipClosePrompt = $true; $Win.Close()
        }
    })
}
$UI.MnuE2E.Add_Click({
    if (-not $script:Project) { Show-Msg 'Apri o crea prima un progetto.' | Out-Null; return }
    Invoke-Safe {
        [void](Save-Project -Quiet)
        $s = Join-Path $script:StudioRoot 'tools\Test-StudioE2E.ps1'
        if (-not (Test-Path $s)) { Show-Msg "Script di prova non trovato: $s" 'Warning' | Out-Null; return }
        $msg = if ($script:Lang -eq 'en') { "Runs as administrator in a separate console: prerequisites, validation, sync, full build with ISO, test VM. Then install Windows in the VM, shut it down and choose this menu again to collect the logs.`n`nYes = build and VM`nNo = collect logs from the VM (VM must be off)" } else { "Esegue come amministratore in una console separata: prerequisiti, verifica, sincronizzazione, build completa con ISO e VM di test. Poi installa Windows nella VM, spegnila e scegli di nuovo questo menu per raccogliere i log.`n`nSi' = build e VM`nNo = raccogli i log dalla VM (la VM deve essere spenta)" }
        $r = [System.Windows.MessageBox]::Show($Win, $msg, 'DeployBench', 'YesNoCancel', 'Question')
        if ($r -eq 'Cancel') { return }
        $args2 = "-NoProfile -ExecutionPolicy Bypass -NoExit -File `"$s`" -Workspace `"$($script:Project.Workspace)`"" + $(if ($r -eq 'No') { ' -Collect' } else { '' })
        Start-Process powershell.exe -ArgumentList $args2 -Verb RunAs
        Write-Activity "Avviato: $s"
    }
})
# ---------------------------------------------------------------- Export / import per un altro PC
function New-StudioDialog([string]$Title, [string]$Body) {
    $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="560" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize">
  <StackPanel Margin="16">$Body
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
      <Button x:Name="Ok" Content="OK" MinWidth="90" IsDefault="True" Margin="0,0,8,0"/><Button x:Name="Cancel" MinWidth="90" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
"@
    $d = [Windows.Markup.XamlReader]::Parse($x)
    $d.Owner = $Win; $d.Title = (Tr $Title); $d.FindName('Cancel').Content = (Tr 'Annulla')
    Set-StudioDialogStyle $d $d.FindName('Ok')
    $d
}
function Format-StudioSize([long]$Bytes) { if ($Bytes -ge 1GB) { '{0:N1} GB' -f ($Bytes / 1GB) } else { '{0:N1} MB' -f ($Bytes / 1MB) } }
# Ritorna @{ Exclude = percorsi tolti } oppure $null se annullato
function Show-ExportSelector($Project) {
    $d = New-StudioDialog 'Cosa includere nel pacchetto' '<TextBlock x:Name="Info" TextWrapping="Wrap" Margin="0,0,0,8"/><ScrollViewer MaxHeight="380" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List"/></ScrollViewer>'
    $d.FindName('Info').Text = (Tr 'Togli la spunta da cio'' che NON vuoi esportare. studio.json e'' sempre incluso.')
    $list = $d.FindName('List'); $boxes = New-Object System.Collections.ArrayList
    $add = {
        param($Rel, $Label, $Indent, $Path)
        $c = New-Object System.Windows.Controls.CheckBox
        $size = if ($Path) { '  (' + (Format-StudioSize ([long](Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum)) + ')' } else { '' }
        $c.Content = ("$Label$size" -replace '_', '__'); $c.Tag = $Rel; $c.IsChecked = $true; $c.Margin = New-Object System.Windows.Thickness($Indent, 2, 0, 2)
        [void]$list.Children.Add($c); [void]$boxes.Add($c); $c
    }
    $labels = @{ Config = "Configurazione e script"; Automate = "Automazioni"; Apps = "App"; Drivers = "Driver"; OS = "Sistemi operativi"; DriverPacks = "Pacchetti driver dei produttori"; PowerShell = "Moduli PowerShell"; Tools = "Strumenti (USMT)"; ODT = "Office Deployment Tool" }
    foreach ($n in $script:StudioPackageDirs) {
        $path = Join-Path $Project.Workspace $n
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $parent = & $add $n "$(Tr $labels[$n]) [$n]" 0 $path
        if ($n -notin 'Config', 'Apps', 'Drivers', 'OS', 'DriverPacks') { continue }
        $kids = @(Get-ChildItem -LiteralPath $path -Force | ForEach-Object { & $add "$n\$($_.Name)" $_.Name 22 $_.FullName })
        $parent.Tag = [string]$n; $parent.DataContext = $kids
        $parent.Add_Click({ param($s, $e) foreach ($k in $s.DataContext) { $k.IsChecked = $s.IsChecked; $k.IsEnabled = [bool]$s.IsChecked } })
    }
    [void](& $add 'Import' (Tr 'File esterni al workspace (wallpaper, script, ISO...)') 0 $null)
    $d.FindName('Ok').Add_Click({ $d.DialogResult = $true })
    if (-not $d.ShowDialog()) { return $null }
    @{ Exclude = @($boxes | Where-Object { -not $_.IsChecked } | ForEach-Object { [string]$_.Tag }) }
}
# Scelta di unita' e cartella di destinazione; ritorna il percorso o $null
function Show-ImportTarget([string]$ZipPath) {
    $d = New-StudioDialog 'Dove importare il progetto' '<TextBlock x:Name="Need" Margin="0,0,0,8"/><TextBlock x:Name="L1"/><ComboBox x:Name="Drive" Margin="0,2,0,8"/><TextBlock x:Name="L2"/><DockPanel Margin="0,2,0,0"><Button x:Name="Browse" Content="..." DockPanel.Dock="Right" Margin="6,0,0,0"/><TextBox x:Name="Dir"/></DockPanel>'
    $need = Get-StudioPackageSize $ZipPath
    $d.FindName('Need').Text = ((Tr 'Spazio richiesto: {0}') -f (Format-StudioSize $need))
    $d.FindName('L1').Text = (Tr "Unita'"); $d.FindName('L2').Text = (Tr 'Cartella del progetto')
    $combo = $d.FindName('Drive'); $box = $d.FindName('Dir')
    $name = [IO.Path]::GetFileNameWithoutExtension($ZipPath)
    $drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and "$($_.DriveType)" -in 'Fixed', 'Removable', 'Network' })
    foreach ($v in $drives) { [void]$combo.Items.Add(('{0}  {1}  -  {2} {3}' -f $v.Name, $v.VolumeLabel, (Format-StudioSize $v.AvailableFreeSpace), (Tr 'liberi'))) }
    $combo.Add_SelectionChanged({ if ($combo.SelectedIndex -ge 0) { $box.Text = Join-Path $drives[$combo.SelectedIndex].Name "DeployBench\$name" } })
    # preseleziona l'unita' con piu' spazio
    $best = $drives | Sort-Object AvailableFreeSpace -Descending | Select-Object -First 1
    $combo.SelectedIndex = [array]::IndexOf($drives, $best)
    $d.FindName('Browse').Add_Click({ $f = Select-Folder 'Cartella in cui creare il progetto'; if ($f) { $box.Text = Join-Path $f $name } })
    $d.FindName('Ok').Add_Click({ if ($box.Text.Trim() -match '^([A-Za-z]:\\|\\\\).+') { $d.DialogResult = $true } else { Show-Msg (Tr 'Scrivi un percorso completo, ad es. D:\DeployBench\Progetto.') 'Warning' | Out-Null } })
    if (-not $d.ShowDialog()) { return $null }
    $box.Text.Trim()
}
# Esegue $Work mostrando l'avanzamento; $Work riceve lo scriptblock da passare a -Progress
function Invoke-StudioWithProgress([string]$Title, [scriptblock]$Work) {
    $pgWin = New-StudioDialog $Title '<ProgressBar x:Name="Bar" Height="18" Maximum="100"/><TextBlock x:Name="Text" Margin="0,8,0,0"/>'
    $pgWin.FindName('Ok').Visibility = 'Collapsed'
    $pgState = @{ Cancel = $false; Busy = $true; Clock = [Diagnostics.Stopwatch]::StartNew(); Last = -1000 }
    $pgBar = $pgWin.FindName('Bar'); $pgText = $pgWin.FindName('Text')
    $pgWin.FindName('Cancel').Add_Click({ $pgState.Cancel = $true })
    $pgWin.Add_Closing({ param($s, $e) if ($pgState.Busy) { $pgState.Cancel = $true; $e.Cancel = $true } })
    $onClose = [System.ComponentModel.CancelEventHandler] { param($s, $e) if ($pgState.Busy) { $pgState.Cancel = $true; $e.Cancel = $true } }
    $report = {
        param([long]$Done, [long]$Total)
        if ($pgState.Clock.ElapsedMilliseconds - $pgState.Last -lt 200) { return }
        $pgState.Last = $pgState.Clock.ElapsedMilliseconds
        $pgBar.Value = if ($Total) { 100 * $Done / $Total } else { 0 }
        $speed = $Done / [Math]::Max($pgState.Clock.Elapsed.TotalSeconds, 1)
        $left = [TimeSpan]::FromSeconds(($Total - $Done) / [Math]::Max($speed, 1))
        $pgText.Text = '{0} / {1}  -  {2}/s  -  {3} {4}:{5:00}' -f (Format-StudioSize $Done), (Format-StudioSize $Total), (Format-StudioSize ([long]$speed)), (Tr 'restano circa'), [int][Math]::Floor($left.TotalHours), $left.Minutes
        # lascia ridisegnare la finestra e ricevere i clic
        $pgWin.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Background)
        if ($pgState.Cancel) { throw (Tr 'Operazione annullata.') }
    }
    $Win.IsEnabled = $false; $Win.Add_Closing($onClose); $pgWin.Show()
    try { & $Work $report }
    finally { $pgState.Busy = $false; $Win.Remove_Closing($onClose); $Win.IsEnabled = $true; $pgWin.Close() }
}
$UI.MnuExportPkg.Add_Click({
    if (-not $script:Project) { return }
    Invoke-Safe {
        Export-Bindings
        $sel = Show-ExportSelector $script:Project
        if (-not $sel) { return }
        $d = New-Object Microsoft.Win32.SaveFileDialog; $d.Filter = 'Progetto DeployBench|*.zip'; $d.FileName = "$($script:Project.Name -replace '[\\/:*?""<>|]', '_').zip"
        if (-not $d.ShowDialog($Win)) { return }
        $zipOut = $d.FileName
        $ext = @(Invoke-StudioWithProgress 'Esportazione in corso' { param($report) Export-StudioPackage $script:Project $zipOut -WithContent -Exclude $sel.Exclude -Progress $report })
        Write-Activity "Progetto esportato: $($d.FileName)"
        $msg = "Progetto esportato in $($d.FileName)."
        if ($ext.Count) { $msg += "`n`nFile esterni al workspace inclusi nel pacchetto (cartella Import):`n" + ($ext -join "`n") }
        Show-Msg $msg | Out-Null
    }
})
$UI.MnuImportPkg.Add_Click({
    Invoke-Safe {
        $zip = Select-File 'Progetto DeployBench|*.zip'
        if (-not $zip) { return }
        $dir = Show-ImportTarget $zip
        if (-not $dir) { return }
        if ((Test-Path $dir) -and (Get-ChildItem $dir -Force -ErrorAction SilentlyContinue | Select-Object -First 1)) { Show-Msg "La cartella $dir esiste gia' e non e' vuota: scegli un altro nome." 'Warning' | Out-Null; return }
        if (-not (Save-BeforeSwitch)) { return }
        $p = Invoke-StudioWithProgress 'Importazione in corso' { param($report) Import-StudioPackage $zip $dir -Progress $report }
        Open-Project $p; [void](Save-Project -Quiet); Show-Page 'PgOverview'
        $miss = @(Get-StudioMissingPaths $p)
        if ($miss.Count) { Show-Msg ("Progetto importato. Alcuni file indicati non esistono su questo PC:`n`n" + (($miss | ForEach-Object { "$($_.Campo): $($_.Percorso)" }) -join "`n") + "`n`nCorreggili nelle pagine relative (anche Panoramica > Verifica).") 'Warning' | Out-Null }
    }
})
$UI.MnuBackupNow.Add_Click({
    if (-not $script:Project) { return }
    Invoke-Safe { [void](Save-Project -Quiet); $b = Backup-StudioProject $script:Project -Force; Write-Activity ((Tr 'Backup del progetto: {0}') -f $b.FullName); Show-Msg ((Tr "Backup creato:`n{0}`n`nContiene la configurazione e gli script (non installer, driver e Windows).") -f $b.FullName) | Out-Null }
})
$UI.MnuBackupDir.Add_Click({
    if (-not $script:Project) { return }
    $d = Get-StudioBackupDir $script:Project; New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe "`"$d`""
})
$UI.MnuBackupRestore.Add_Click({
    if (-not $script:Project) { return }
    Invoke-Safe {
        $d = Get-StudioBackupDir $script:Project; New-Item -ItemType Directory -Force $d | Out-Null
        $o = New-Object Microsoft.Win32.OpenFileDialog; $o.Filter = 'Backup DeployBench|*.zip'; $o.InitialDirectory = $d
        if (-not $o.ShowDialog($Win)) { return }
        if (-not (Confirm-Msg ((Tr "Ripristinare il backup {0}?`n`nConfigurazione e script del progetto tornano come in quel momento. Prima viene fatto un backup dello stato attuale, cosi' puoi tornare indietro.") -f (Split-Path $o.FileName -Leaf)))) { return }
        [void](Save-Project -Quiet)
        $now = Backup-StudioProject $script:Project -Force
        $ws = $script:Project.Workspace
        Restore-StudioBackup $ws $o.FileName
        Open-Project (Import-StudioProject $ws); Update-ScriptGrids
        Write-Activity ((Tr 'Ripristinato il backup {0} (stato precedente salvato in {1}).') -f $o.FileName, $now.FullName)
        Show-Msg ((Tr "Backup ripristinato. Lo stato di prima e' in:`n{0}") -f $now.FullName) | Out-Null
    }
})
$UI.MnuExit.Add_Click({ $Win.Close() })
$UI.MnuValidate.Add_Click({ if ($script:Project) { Show-Page 'PgOverview'; $UI.OvValidate.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Button]::ClickEvent))) } })
$UI.MnuPcId.Add_Click({
    $exe = Get-StudioPcIdExe
    if ($exe) { if ($script:Lang -eq 'it') { Start-Process $exe '/it' } else { Start-Process $exe } } else { Show-Msg "Impossibile creare IdentificaPC.exe: csc.exe di .NET Framework 4 non trovato." 'Warning' }
})
$UI.MnuOpenWs.Add_Click({ if ($script:Project) { New-Item -ItemType Directory -Force $script:Project.Workspace | Out-Null; Start-Process explorer.exe $script:Project.Workspace } })
$UI.MnuOpenLogs.Add_Click({ if ($script:Project) { Start-Process explorer.exe (Get-StudioJobDir $script:Project) } })
$UI.MnuTemplates.Add_Click({ $p = Join-Path $env:ProgramData 'OSDCloud'; if (Test-Path $p) { Start-Process explorer.exe $p } else { Show-Msg "Nessun template: $p non esiste." | Out-Null } })
$UI.MnuDocs.Add_Click({ Start-Process 'https://www.osdcloud.com/' })
$UI.MnuAbout.Add_Click({ Show-Msg "DeployBench $script:StudioVersion`n`nInterfaccia grafica per il modulo PowerShell OSD (OSDCloud).`nOSDCloud e' un progetto di David Segura / Recast Software; DeployBench non e' un prodotto ufficiale." | Out-Null })

$ShowScript = {
    if (-not $script:Project) { return }
    Export-Bindings
    $w = New-Object System.Windows.Window
    $w.Title = (Tr 'Script PowerShell equivalente'); $w.Width = 900; $w.Height = 560; $w.Owner = $Win; $w.WindowStartupLocation = 'CenterOwner'; $w.FontFamily = 'Segoe UI'; $w.FontSize = 13; $w.ShowInTaskbar = $false; Set-StudioDialogStyle $w
    $dp = New-Object System.Windows.Controls.DockPanel
    $bar = New-Object System.Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.Margin = '8'
    [System.Windows.Controls.DockPanel]::SetDock($bar, 'Bottom')
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Text = Get-StudioFullScript $script:Project; $tb.FontFamily = 'Consolas'; $tb.IsReadOnly = $true; $tb.VerticalScrollBarVisibility = 'Auto'; $tb.HorizontalScrollBarVisibility = 'Auto'
    $b1 = New-Object System.Windows.Controls.Button; $b1.Content = (Tr 'Copia')
    $b1.Add_Click({ [System.Windows.Clipboard]::SetText($tb.Text) }.GetNewClosure())
    $b2 = New-Object System.Windows.Controls.Button; $b2.Content = (Tr 'Salva come .ps1...')
    $b2.Add_Click({ $d = New-Object Microsoft.Win32.SaveFileDialog; $d.Filter = 'PowerShell|*.ps1'; $d.FileName = 'Build-OSDCloud.ps1'; if ($d.ShowDialog()) { [IO.File]::WriteAllText($d.FileName, $tb.Text, (New-Object Text.UTF8Encoding($true))) } }.GetNewClosure())
    [void]$bar.Children.Add($b1); [void]$bar.Children.Add($b2)
    [void]$dp.Children.Add($bar); [void]$dp.Children.Add($tb)
    $w.Content = $dp
    [void]$w.ShowDialog()
}
$UI.MnuScript.Add_Click($ShowScript)
$UI.BuScript.Add_Click($ShowScript)

# Navigazione
$UI.Nav.Add_SelectedItemChanged({
    $it = $UI.Nav.SelectedItem
    if ($it -and $it.Tag) {
        if (-not $script:Project) { Show-Msg "Apri o crea prima un progetto." | Out-Null; Show-Page 'PgWelcome'; return }
        if (-not $script:NavLock) { Show-Page ([string]$it.Tag) }
    }
})
$UI.WizNext.Add_Click({
    if ($null -eq $script:Wizard) { return }
    if ($script:Wizard -ge $WizardSteps.Count - 1) { Stop-Wizard; return }
    $script:Wizard++; Show-WizardStep
})
$UI.WizBack.Add_Click({ if ($script:Wizard -gt 0) { $script:Wizard--; Show-WizardStep } })
$UI.WizCancel.Add_Click({ Stop-Wizard })

# Panoramica
$UI.OvValidate.Add_Click({ Invoke-Safe { Export-Bindings; $UI.OvChecks.ItemsSource = @(Test-StudioProject $script:Project | ForEach-Object { $_.Livello = Tr $_.Livello; $_ }) } })
$UI.OvRefresh.Add_Click({ Invoke-Safe { Update-Overview } })
$UI.OvBuild.Add_Click({ Show-Page 'PgMedia' })

# Prerequisiti
$UI.PrRefresh.Add_Click({ Invoke-Safe { Update-Prereq; $v = Get-StudioOsdLatestVersion; $UI.PrOsdLatest.Text = Tr $(if ($v) { "Ultima versione del modulo OSD su PowerShell Gallery: $v" } else { '' }) } })
$UI.PrInstall.Add_Click({ Start-Action 'InstallPrereqs' 'Installa prerequisiti' -NoOSD -NoSync })

# Template
$UI.TplCuBrowse.Add_Click({ $f = Select-File 'Aggiornamento|*.msu;*.cab'; if ($f) { ($script:Bound | Where-Object { $_.Tag -eq 's:Template.CumulativeUpdate' }).Text = $f } })
$UI.TplCreate.Add_Click({ Start-Action 'NewTemplate' 'Crea template WinPE' -NoSync })
$UI.TplRefresh.Add_Click({ $UI.TplGrid.ItemsSource = @(Get-StudioTemplates) })
$UI.TplUse.Add_Click({ $s = $UI.TplGrid.SelectedItem; if ($s) { ($script:Bound | Where-Object { $_.Tag -eq 's:Template.Name' }).Text = $(if ($s.Nome -eq 'default') { 'Default' } else { $s.Nome }) } })

# Workspace
$UI.WsIsoBrowse.Add_Click({ $f = Select-File 'ISO|*.iso'; if ($f) { ($script:Bound | Where-Object { $_.Tag -eq 's:WorkspaceSource.IsoFile' }).Text = $f } })
$UI.WsCreate.Add_Click({
    if (Test-Path "$($script:Project.Workspace)\Media") { if (-not (Confirm-Msg "Il workspace esiste gia'. New-OSDCloudWorkspace ricreera' la cartella Media (Config, OS, Apps restano).`nContinuare?")) { return } }
    Start-Action 'NewWorkspace' 'Crea workspace'
})
$UI.WsOpen.Add_Click({ New-Item -ItemType Directory -Force $script:Project.Workspace | Out-Null; Start-Process explorer.exe $script:Project.Workspace })
$UI.WsRefresh.Add_Click({ Update-WorkspaceView })

# WinPE
$UI.PeStartMode.Add_SelectionChanged({ Update-StartHint })
$UI.PePreview.Add_Click({ Invoke-Safe { Update-WinPEPreview } })
$UI.PeApply.Add_Click({
    if (-not (Test-Path "$($script:Project.Workspace)\Media\sources\boot.wim")) { Show-Msg "Il workspace non esiste ancora: crealo nella pagina Workspace oppure usa 'Build completa'." 'Warning' | Out-Null; return }
    Start-Action 'EditWinPE' 'Personalizza WinPE'
})
$UI.PeDrvAdd.Add_Click({ $d = Select-Folder 'Cartella con i driver WinPE (.inf)'; if ($d) { $tb = $script:Bound | Where-Object { $_.Tag -eq 'l:WinPE.DriverPaths' }; $tb.Text = (($tb.Text.Trim(), $d) | Where-Object { $_ }) -join "`r`n" } })
$UI.PeWallBrowse.Add_Click({ $f = Select-File 'Immagini|*.jpg;*.jpeg'; if ($f) { ($script:Bound | Where-Object { $_.Tag -eq 's:WinPE.Wallpaper' }).Text = $f } })
$UI.PeWifiBrowse.Add_Click({ $f = Select-File 'Profilo Wi-Fi|*.xml'; if ($f) { ($script:Bound | Where-Object { $_.Tag -eq 's:WinPE.WifiProfile' }).Text = $f } })
$UI.PeWifiExport.Add_Click({
    Invoke-Safe {
        $names = @(netsh wlan show profiles | Select-String ':\s(.+)$' | ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() } | Where-Object { $_ })
        if (-not $names.Count) { Show-Msg "Nessun profilo Wi-Fi su questo PC." | Out-Null; return }
        $n = Read-Input ("Nome della rete da esportare:`n" + ($names -join ', ')) $names[0]
        if (-not $n) { return }
        $dir = Join-Path $script:Project.Workspace 'Config\Scripts'
        New-Item -ItemType Directory -Force $dir | Out-Null
        $out = netsh wlan export profile name="$n" key=clear folder="$dir"
        $f = Get-ChildItem $dir -Filter "*$n*.xml" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if (-not $f) { throw "Esportazione non riuscita: $out" }
        $dest = Join-Path $dir 'WiFiProfile.xml'
        Move-Item $f.FullName $dest -Force
        ($script:Bound | Where-Object { $_.Tag -eq 's:WinPE.WifiProfile' }).Text = $dest
        Write-Activity "Profilo Wi-Fi '$n' esportato in $dest (contiene la password in chiaro)."
    }
})

# Sistema operativo
$UI.OsOffAdd.Add_Click({
    Export-Bindings
    $o = $script:Project.OS
    Add-TableRow 'Offline' @{ Name = ($o.Name -replace ' x64$', ''); Language = $o.Language; Activation = $o.Activation }
})
$UI.OsOffRemove.Add_Click({
    $n = @($UI.OsOffline.SelectedItems | Where-Object { $_ -is [System.Data.DataRowView] }).Count
    if ($n -and (Confirm-Msg ((Tr "Togliere {0} versioni dall'elenco da includere nell'ISO?`n`nI file gia' scaricati restano nel workspace (cartella OS).") -f $n))) { Remove-SelectedRows $UI.OsOffline }
})
$UI.OsOffDownload.Add_Click({
    Export-Bindings
    $items = @($script:Project.OS.Offline)
    if (-not $items.Count) { Show-Msg "Aggiungi almeno una versione all'elenco." | Out-Null; return }
    Start-Action 'DownloadOS' 'Scarica Windows nel workspace' @{ Items = $items } -NoSync
})
$UI.OsWimBrowse.Add_Click({
    $f = Select-File 'Immagini Windows|*.wim;*.esd'
    if (-not $f) { return }
    $ws = $script:Project.Workspace
    $rel = if ($f.StartsWith($ws, 'OrdinalIgnoreCase')) { $f.Substring($ws.Length).TrimStart('\') } else { 'OS\' + (Split-Path $f -Leaf) }
    if (-not $f.StartsWith($ws, 'OrdinalIgnoreCase')) {
        if (-not (Confirm-Msg "Copiare $(Split-Path $f -Leaf) ($(Format-Size (Get-Item $f).Length)) in $ws\OS ?")) { return }
        Start-Action 'Custom' 'Importa immagine Windows' @{ Body = "    New-Item -ItemType Directory -Force -Path $(ConvertTo-PSLiteral (Join-Path $ws 'OS')) | Out-Null`r`n    Copy-Item -LiteralPath $(ConvertTo-PSLiteral $f) -Destination $(ConvertTo-PSLiteral (Join-Path $ws 'OS')) -Force -Verbose" } -NoOSD -NoSync
    }
    ($script:Bound | Where-Object { $_.Tag -eq 's:OS.CustomWim' }).Text = $rel
    ($script:Bound | Where-Object { $_.Tag -eq 'c:OS.Source' }).SelectedIndex = 1
    $UI.OsManual.IsChecked = $true; Update-OsManualView
})
$UI.OsImported.Add_SelectionChanged({ if (-not $script:OsImpLoading) { Select-ImportedOs $UI.OsImported.SelectedItem } })
$UI.OsManual.Add_Click({
    # Tornando agli importati: se il file attuale non e' fra loro ne propongo uno
    if (-not $UI.OsManual.IsChecked -and -not $UI.OsImported.SelectedItem) {
        $pick = @(@($UI.OsImported.Items) | Where-Object { $_.Tag.Name -match ' Pro$' }) + @($UI.OsImported.Items) | Select-Object -First 1
        if ($pick) { $UI.OsImported.SelectedItem = $pick }
    }
    Update-OsManualView
})
$UI.OsImported.Add_DropDownOpened({ if (-not $UI.OsImported.Items.Count) { Update-OsImported } })
# Passando a "Windows importato" con il file vuoto propongo subito un Windows importato (Pro se c'e')
(($script:Bound | Where-Object { $_.Tag -eq 'c:OS.Source' })).Add_SelectionChanged({
    $s = $this.SelectedItem
    Update-OsManualView
    if ($script:OsImpLoading -or -not $s -or [string]$s.Tag -ne 'CustomWim') { return }
    if ([string](($script:Bound | Where-Object { $_.Tag -eq 's:OS.CustomWim' }).Text)) { return }
    Update-OsImported
    $items = @($UI.OsImported.Items)
    $pick = @($items | Where-Object { $_.Tag.Name -match ' Pro$' }) + @($items) | Select-Object -First 1
    if ($pick) { $UI.OsImported.SelectedItem = $pick }
})
$UI.OsReadIndex.Add_Click({
    Invoke-Safe {
        Export-Bindings
        $p = $script:Project.OS.CustomWim
        if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $script:Project.Workspace $p }
        if (-not (Test-Path $p)) { throw "File non trovato: $p" }
        $imgs = @(Get-WindowsImage -ImagePath $p -ErrorAction Stop)
        $UI.OsIndex.Items.Clear()
        foreach ($i in $imgs) { [void]$UI.OsIndex.Items.Add("$($i.ImageIndex)   $($i.ImageName)") }
        $UI.OsIndex.IsDropDownOpen = $true
    }
})

# Driver
function Update-DriverGrid {
    if (-not $script:DriverPacks) { return }
    $m = [string]$UI.DrvMfr.SelectedItem; $f = $UI.DrvFilter.Text.Trim()
    $list = $script:DriverPacks
    if ($m -and $m -ne (Tr 'Tutti')) { $list = $list | Where-Object { $_.Manufacturer -eq $m } }
    if ($f) { $list = $list | Where-Object { $_.Name -like "*$f*" -or $_.Model -like "*$f*" -or ($_.Product -join ' ') -like "*$f*" } }
    $list = @($list)
    $UI.DrvGrid.ItemsSource = $list
    $UI.DrvInfo.Text = Tr $("$($list.Count) di $(@($script:DriverPacks).Count) driver pack (catalogo $(@($script:DriverPacks)[0].CatalogVersion)).")
}
$UI.DrvLoad.Add_Click({
    Invoke-Safe {
        $Win.Cursor = 'Wait'
        try {
            if (-not (Get-Module OSD)) { Import-Module OSD -ErrorAction Stop -WarningAction SilentlyContinue }
            $script:DriverPacks = @(Get-OSDCloudDriverPacks | Sort-Object Manufacturer, Name)
        } finally { $Win.Cursor = $null }
        Update-DriverGrid
    }
})
$UI.DrvMfr.Add_SelectionChanged({ Update-DriverGrid })
$UI.DrvFilter.Add_TextChanged({ Update-DriverGrid })
$UI.DrvThisPC.Add_Click({
    Invoke-Safe {
        if (-not (Get-Module OSD)) { Import-Module OSD -ErrorAction Stop -WarningAction SilentlyContinue }
        if (-not $script:DriverPacks) { $script:DriverPacks = @(Get-OSDCloudDriverPacks | Sort-Object Manufacturer, Name) }
        $dp = Get-OSDCloudDriverPack
        if ($dp) { $UI.DrvMfr.SelectedIndex = 0; $UI.DrvFilter.Text = $dp.Name; $UI.DrvGrid.SelectAll() }
        else { $UI.DrvInfo.Text = Tr $("Nessun driver pack nel catalogo per questo PC ($($script:LocalDevice.Manufacturer) $(Get-MyComputerProduct)).") }
    }
})
$UI.DrvDownload.Add_Click({
    $sel = @($UI.DrvGrid.SelectedItems)
    if (-not $sel.Count) { Show-Msg "Seleziona uno o piu' driver pack." | Out-Null; return }
    Start-Action 'DownloadDriverPacks' "Scarica $($sel.Count) driver pack" @{ Items = $sel } -NoSync
})
$UI.DrvImport.Add_Click({
    $src = Select-Folder 'Cartella con i driver (.inf, anche in sottocartelle)'
    if (-not $src) { return }
    if (-not $script:LocalDevice) { $script:LocalDevice = Get-StudioDevice }
    $d = $script:LocalDevice
    $label = ((Split-Path $src -Leaf) -replace '[\\/:*?"<>|]', '').Trim()
    if ($d.HardwareId -and (Confirm-Msg "I driver sono di questo PC ($($d.Manufacturer) $($d.Friendly), ID $($d.HardwareId))?`n`nSi' = codice hardware inserito automaticamente.`nNo = lo inserisci tu (driver presi da un altro PC).")) {
        $v = Get-StudioVendorKey $d.Manufacturer
        $id = $d.HardwareId
        $label = ($d.Friendly -replace '[\\/:*?"<>|]', '').Trim()
    } else {
        $v = Read-Input 'Produttore (HP, Dell, Lenovo, Microsoft...):' ''
        if (-not $v) { return }
        $v = Get-StudioVendorKey $v
        $id = Read-Input (Get-StudioHardwareIdHelp $v) ''
        if (-not $id) { return }
        $id = ($id -replace '[\\/:*?"<>|]', '_').Trim()
    }
    $label = Read-Input "Descrizione del modello (solo per riconoscerlo, non usata per la scelta automatica):" $label
    if (-not $label) { return }
    $m = if ($label) { "$id - $label" } else { $id }
    $dest = Join-Path $script:Project.Workspace "Drivers\$v\$m"
    Add-TableRow 'Custom' @{ Vendor = $v; Model = $m; Inf = ''; Source = $src }
    Start-Action 'Custom' "Importa driver $v $m" @{ Body = "    robocopy $(ConvertTo-PSLiteral $src) $(ConvertTo-PSLiteral $dest) *.* /e /ndl /njh /np /r:1 /w:1 | Out-Host; if (`$LASTEXITCODE -ge 8) { throw 'Copia dei driver non riuscita' }" } -NoOSD -NoSync
})
# Finestra con le caselle di IdentificaPC.exe (/pick): numeri dei pacchetti oemN.inf scelti. '' = annullato, $null = exe non disponibile
function Select-StudioLocalDrivers {
    $exe = Get-StudioPcIdExe
    if (-not $exe) { return $null }
    $out = Join-Path $env:TEMP ('DeployBench-pick-' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        $p = Start-Process $exe -ArgumentList ('/pick "' + $out + '"' + $(if ($script:Lang -eq 'it') { ' /it' } else { '' })) -PassThru
        $Win.IsEnabled = $false
        # La finestra di DeployBench resta viva (si ridisegna) mentre si sceglie
        while (-not $p.HasExited) { $Win.Dispatcher.Invoke([Action] { }, [System.Windows.Threading.DispatcherPriority]::Background); Start-Sleep -Milliseconds 80 }
        if (Test-Path -LiteralPath $out) { ([IO.File]::ReadAllText($out)).Trim() } else { '' }
    } finally { $Win.IsEnabled = $true; [void]$Win.Activate(); Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue }
}
$UI.DrvExport.Add_Click({
    if (-not $script:LocalDevice) { $script:LocalDevice = Get-StudioDevice }
    $d = $script:LocalDevice
    $v = Get-StudioVendorKey $d.Manufacturer
    if (-not $d.HardwareId) { Show-Msg "Questo PC non espone un codice hardware utilizzabile: la cartella non verra' scelta in automatico, il tecnico la selezionera' dalla lista." 'Warning' | Out-Null }
    # " W10" / " W11" alla fine: cosi' i profili *W10 e *W11 trovano la cartella (si puo' togliere dal nome)
    $os = if ([Environment]::OSVersion.Version.Build -ge 22000) { ' W11' } else { ' W10' }
    $label = Read-Input "Esporta i driver di terze parti di questo PC (ID $($d.HardwareId)).`nDescrizione del modello (solo per riconoscerlo):" (($d.Friendly -replace '[\\/:*?"<>|]', '').Trim() + $os)
    if (-not $label) { return }
    $m = (@($d.HardwareId, $label.Trim()) | Where-Object { $_ }) -join ' - '
    $dest = Join-Path $script:Project.Workspace "Drivers\$v\$m"
    $pick = Select-StudioLocalDrivers
    if ($pick -is [string] -and -not $pick) { return }
    $nums = [int[]]@(([string]$pick) -split ',' | Where-Object { $_ })
    # Cartella gia' piena: senza svuotarla resterebbero anche i driver a cui si e' tolta la spunta
    if (Get-ChildItem -LiteralPath $dest -Force -ErrorAction SilentlyContinue | Select-Object -First 1) {
        $r = [string](Show-Msg ((Tr "La cartella {0} contiene gia' dei driver.`r`n`r`nSi' = sostituiscili (i vecchi vanno nel Cestino).`r`nNo = aggiungi quelli scelti ai vecchi.") -f "Drivers\$v\$m") 'Question' 'YesNoCancel')
        if ($r -eq 'Cancel') { return }
        if ($r -eq 'Yes') {
            Add-Type -AssemblyName Microsoft.VisualBasic
            try { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dest, 'OnlyErrorDialogs', 'SendToRecycleBin') }
            catch { Show-Msg ((Tr 'Impossibile spostare nel Cestino {0}: {1}') -f $dest, $_.Exception.Message) 'Warning' | Out-Null; return }
        }
    }
    Add-TableRow 'Custom' @{ Vendor = $v; Model = $m; Inf = ''; Source = 'Export-WindowsDriver (questo PC)' }
    Start-Action 'Custom' "Esporta driver di questo PC" @{ Body = (Get-StudioDriverExportBody $dest ($v -eq 'Microsoft') $nums) } -NoOSD -NoSync
})
# Rimuovi: la cartella dei driver va tolta anche dal progetto, altrimenti Salva e la build la copiano ancora
# nell'ISO (Media) e il wizard continua a usarla. Si chiede: Si' = riga + cartella nel Cestino, No = solo dall'elenco
$UI.DrvRemove.Add_Click({
    $sel = @($UI.DrvCustom.SelectedItems | Where-Object { $_ -is [System.Data.DataRowView] })
    if (-not $sel.Count -or -not $script:Project) { return }
    # Solo righe complete: senza produttore o cartella il percorso sarebbe tutta Drivers (o tutto il produttore)
    $dirs = @($sel | Where-Object { ([string]$_.Row['Vendor']).Trim(' .\/') -and ([string]$_.Row['Model']).Trim(' .\/') } | ForEach-Object { Join-Path $script:Project.Workspace ("Drivers\" + [string]$_.Row['Vendor'] + "\" + [string]$_.Row['Model']) } | Where-Object { [string]$_ -and (Test-Path -LiteralPath $_) })
    $del = $false
    if ($dirs.Count) {
        $size = (Get-ChildItem -LiteralPath $dirs -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $names = ($dirs | ForEach-Object { '  ' + $_.Substring($script:Project.Workspace.Length + 1) }) -join "`r`n"
        $msg = (Tr "Spostare nel Cestino anche le cartelle dei driver dal progetto ({0})?`r`n`r`n{1}`r`n`r`nSi' = spariscono dal progetto, e dall'ISO alla prossima creazione.`r`nNo = restano nel progetto: finiscono ancora nell'ISO e il wizard puo' usarle.") -f (Format-Size ([double]$size)), $names
        $r = Show-Msg $msg 'Question' 'YesNoCancel'
        if ([string]$r -eq 'Cancel') { return }
        $del = ([string]$r -eq 'Yes')
    }
    if ($del) {
        Add-Type -AssemblyName Microsoft.VisualBasic
        foreach ($d in $dirs) {
            try { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($d, 'OnlyErrorDialogs', 'SendToRecycleBin'); Write-Activity ((Tr 'Cartella driver nel Cestino: {0}') -f $d) }
            catch { Show-Msg ((Tr 'Impossibile spostare nel Cestino {0}: {1}') -f $d, $_.Exception.Message) 'Warning' | Out-Null }
        }
        # Cartella del produttore rimasta vuota: via anche quella
        foreach ($v in @($dirs | ForEach-Object { Split-Path $_ } | Sort-Object -Unique)) { if ((Test-Path -LiteralPath $v) -and -not (Get-ChildItem -LiteralPath $v -Force)) { Remove-Item -LiteralPath $v -Force -ErrorAction SilentlyContinue } }
    }
    Remove-SelectedRows $UI.DrvCustom
})
$UI.DrvScan.Add_Click({
    if (-not $script:Project) { return }
    $root = Join-Path $script:Project.Workspace 'Drivers'
    # Senza la cartella Drivers (disco scollegato) non si toglie niente dall'elenco
    if (-not (Test-Path -LiteralPath $root)) { Show-Msg ((Tr 'Cartella non trovata: {0}') -f $root) 'Warning' | Out-Null; return }
    $t = $script:Tables.Custom; $key = { param($r) "$($r['Vendor'])\$($r['Model'])" }
    $disk = @(foreach ($v in Get-ChildItem -LiteralPath $root -Directory) { foreach ($m in Get-ChildItem -LiteralPath $v.FullName -Directory) {
        [pscustomobject]@{ Vendor = $v.Name; Model = $m.Name; Path = $m.FullName; Id = "$($v.Name)\$(Get-StudioDriverFolderId $m.Name)" } } })
    # Righe senza piu' la cartella (le righe ancora da compilare restano)
    $gone = @($t.Rows | Where-Object { ([string]$_['Vendor']).Trim() -and ([string]$_['Model']).Trim() -and -not (Test-Path -LiteralPath (Join-Path $root (& $key $_))) })
    $ren = 0; $del = 0; $add = 0
    foreach ($r in $gone) {
        # Rinominata: stesso produttore e codice, una sola cartella possibile. Con piu' cartelle (es. W10 e W11) non si indovina
        $id = "$($r['Vendor'])\$(Get-StudioDriverFolderId ([string]$r['Model']))"
        $c = @($disk | Where-Object { $_.Id -eq $id })
        $twin = @($gone | Where-Object { "$($_['Vendor'])\$(Get-StudioDriverFolderId ([string]$_['Model']))" -eq $id })
        if ($c.Count -eq 1 -and $twin.Count -eq 1) {
            $row = @($t.Rows | Where-Object { (& $key $_) -eq "$($c[0].Vendor)\$($c[0].Model)" })[0]
            if (-not $row) { $r['Model'] = $c[0].Model; $ren++; continue }
            # Gia' nell'elenco con il nome nuovo: prende l'origine vera dalla riga vecchia
            if ([string]$r['Source'] -and [string]$row['Source'] -in '', $c[0].Path) { $row['Source'] = [string]$r['Source'] }
        }
        $del++
    }
    foreach ($r in $gone) { if (-not (Test-Path -LiteralPath (Join-Path $root (& $key $r)))) { $t.Rows.Remove($r) } }
    $have = @($t.Rows | ForEach-Object { & $key $_ })
    foreach ($d in $disk) { if ($have -notcontains "$($d.Vendor)\$($d.Model)") { Add-TableRow 'Custom' @{ Vendor = $d.Vendor; Model = $d.Model; Source = $d.Path }; $add++ } }
    Update-DriverInf
    Write-Activity ((Tr 'Cartella Drivers riletta: {0} aggiunte, {1} rinominate, {2} tolte dall''elenco.') -f $add, $ren, $del)
})

# Applicazioni
$UI.AppAdd.Add_Click({ Invoke-Safe { Add-AppsFromFiles } })
$UI.AppNew.Add_Click({ Add-TableRow 'Apps' @{ Default = $true; Type = 'exe'; TimeoutMin = 20 } })
$UI.AppScriptNew.Add_Click({
    if (-not $script:Project) { return }
    Invoke-Safe {
        $name = Read-Input "Nome dell'applicazione (script PowerShell):" 'MioScript'
        if (-not $name) { return }
        $folder = ($name -replace '[^A-Za-z0-9]', ''); if (-not $folder) { $folder = 'Script' + (Get-Random -Maximum 9999) }
        $dest = Join-Path $script:Project.Workspace "Apps\$folder"; New-Item -ItemType Directory -Force $dest | Out-Null
        $file = Join-Path $dest "$folder.ps1"
        if (-not (Test-Path -LiteralPath $file)) {
            $body = "# $name - app DeployBench (script PowerShell)`r`n" +
                "# Parte al primo accesso con le altre app, come amministratore, solo se l'app e' spuntata nel wizard.`r`n" +
                "# Uscita 0 = riuscito; qualsiasi altro codice = errore mostrato alla fine.`r`n" +
                "#`r`n" +
                "# VARIABILI`r`n" +
                "#   `$PSScriptRoot            questa cartella (Apps\$folder): metti qui setup, librerie e altri file`r`n" +
                "`$ErrorActionPreference = 'Stop'`r`n`r`n" +
                "# 1) Installer (su C:). Esempio:`r`n" +
                "# Start-Process `"`$PSScriptRoot\Setup\setup.exe`" -ArgumentList '/S' -Wait`r`n`r`n" +
                "# 2) Libreria dove il programma la cerca. Esempio:`r`n" +
                "# robocopy `"`$PSScriptRoot\Libreria`" 'C:\ProgramData\$folder\Libreria' /E /NFL /NDL /NJH /NJS | Out-Null`r`n`r`n" +
                "exit 0`r`n"
            [IO.File]::WriteAllText($file, $body, (New-Object Text.UTF8Encoding($true)))
        }
        if (-not @($script:Tables.Apps.Rows | Where-Object { [string]$_.Folder -eq $folder }).Count) {
            Add-TableRow 'Apps' @{ Default = $true; Id = $folder.ToLower(); Name = $name; Folder = $folder; Check = "$folder\$folder.ps1"; Type = 'ps1'; Args = ''; TimeoutMin = 20; Soft = $false }
        }
        Update-AppInfo
        Write-Activity "Script app: Apps\$folder\$folder.ps1"
        Start-Process notepad.exe "`"$file`""
    }
})
# Riquadro "Variabili disponibili": nome (selezionabile), a cosa serve e pulsante Copia
function New-StudioVarPanel($Vars) {
    $sp = New-Object System.Windows.Controls.StackPanel
    foreach ($v in $Vars) {
        $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,0,0,6'
        $b = New-Object System.Windows.Controls.Button; $b.Content = Tr 'Copia'; $b.Tag = [string]$v[0]; $b.Padding = '8,0,8,0'; $b.Margin = '8,0,0,0'; $b.VerticalAlignment = 'Top'
        $b.Add_Click({ param($s, $e) try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Content = Tr 'Copiato' } catch {} })
        [System.Windows.Controls.DockPanel]::SetDock($b, 'Right'); [void]$row.Children.Add($b)
        $st = New-Object System.Windows.Controls.StackPanel
        $t = New-Object System.Windows.Controls.TextBox; $t.Text = [string]$v[0]; $t.IsReadOnly = $true; $t.BorderThickness = '0'; $t.Background = [System.Windows.Media.Brushes]::Transparent
        $t.FontFamily = 'Consolas'; $t.FontWeight = 'SemiBold'; [void]$st.Children.Add($t)
        $d = New-Object System.Windows.Controls.TextBlock; $d.Text = [string]$v[1]; $d.TextWrapping = 'Wrap'; $d.Foreground = $Win.FindResource('BrMuted'); $d.Margin = '2,0,0,0'; [void]$st.Children.Add($d)
        [void]$row.Children.Add($st); [void]$sp.Children.Add($row)
    }
    $sp
}
function Get-StudioAppVars([string]$Type) {
    $l = @()
    if ($Type -eq 'ps1') { $l += , @('$PSScriptRoot', (Tr "Cartella dell'app sulla chiavetta (o copia locale): installer, ISO, zip e librerie messi in Apps\<Cartella>.")) }
    $l += , @('%ProgramFiles%', (Tr "Nella Verifica: variabili di Windows come %ProgramFiles%, %ProgramData%, %PUBLIC%; anche * (es. %ProgramFiles%\VideoLAN\VLC\vlc.exe)."))
    $l
}
# Testo della colonna Opzioni (riassunto di quello che sta in Dettagli)
function Get-AppSummaryText($r) {
    $p = @()
    if ([string]$r['SizeGB']) { $p += "$([string]$r['SizeGB']) GB" }
    if ([string]$r['Verify']) { $p += Tr 'verifica' }
    if ([string]$r['Type'] -eq 'ps1' -and [bool]($r['ShowWindow'] -as [bool])) { $p += Tr 'console' }
    $tm = 0; [void][int]::TryParse([string]$r['TimeoutMin'], [ref]$tm)
    if (($tm -gt 0 -and $tm -ne 20) -or [bool]($r['Soft'] -as [bool])) { $p += ((Tr 'timeout {0} min') -f $tm) + $(if ([bool]($r['Soft'] -as [bool])) { ' ' + (Tr 'morbido') } else { '' }) }
    if (-not [string]$r['Check']) { $p = @(Tr 'manca il file da eseguire') + $p }
    $p -join ' | '
}
function Update-AppSummary($Row) {
    $t = $script:Tables.Apps; if (-not $t -or -not $t.Columns.Contains('Summary')) { return }
    $rows = if ($Row) { @($Row) } else { @($t.Rows) }
    foreach ($r in $rows) { if ($r.RowState -eq 'Deleted' -or $r.RowState -eq 'Detached') { continue }; $s = Get-AppSummaryText $r; if ([string]$r['Summary'] -ne $s) { $r['Summary'] = $s } }
}
function Show-AppDetails($rv) {
    if ($rv -isnot [System.Data.DataRowView]) { return }
    $r = $rv.Row
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="DeployBench" Width="1000" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="CanResize" ShowInTaskbar="False" FontFamily="Segoe UI" FontSize="13">
 <DockPanel>
 <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="18,10,18,14">
   <Button x:Name="AdOk" Content="OK" MinWidth="90" IsDefault="True" Margin="0,0,8,0"/>
   <Button x:Name="AdCancel" Content="Annulla" MinWidth="90" IsCancel="True"/>
 </StackPanel>
 <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="18,14,18,0">
  <TextBlock x:Name="AdTitle" Style="{DynamicResource DialogTitle}" Margin="0,0,0,12"/>
  <Grid>
   <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
   <StackPanel Grid.Column="0" Margin="0,0,10,0">
    <GroupBox Header="Installazione" Margin="0,0,0,8"><StackPanel Margin="6,6,6,4">
     <DockPanel Margin="0,0,0,6"><TextBlock Text="Nome" Width="140" VerticalAlignment="Center"/><TextBox x:Name="AdName"/></DockPanel>
     <DockPanel Margin="0,0,0,6"><TextBlock Text="Gruppo" Width="140" VerticalAlignment="Center"/><TextBox x:Name="AdGroup"/></DockPanel>
     <DockPanel Margin="0,0,0,6"><TextBlock Text="Tipo" Width="140" VerticalAlignment="Center"/><ComboBox x:Name="AdType" Width="100" HorizontalAlignment="Left"/></DockPanel>
     <DockPanel Margin="0,0,0,2"><TextBlock Text="Cartella" Width="140" VerticalAlignment="Center"/><Button x:Name="AdOpenDir" DockPanel.Dock="Right" Content="Apri" Padding="8,0" Margin="6,0,0,0"/><TextBox x:Name="AdFolder"/></DockPanel>
     <TextBlock Margin="140,0,0,6" Style="{DynamicResource DialogHint}" Text="Sotto Apps\ nel progetto e sulla chiavetta."/>
     <DockPanel Margin="0,0,0,2"><TextBlock Text="File da eseguire" Width="140" VerticalAlignment="Center"/><TextBox x:Name="AdCheck"/></DockPanel>
     <TextBlock Margin="140,0,0,6" Style="{DynamicResource DialogHint}" Text="Relativo ad Apps (es. VLC\*.exe). Per ps1: lo script."/>
     <DockPanel Margin="0,0,0,6"><TextBlock Text="Argomenti" Width="140" VerticalAlignment="Center"/><TextBox x:Name="AdArgs" FontFamily="Consolas"/></DockPanel>
     <DockPanel Margin="0,0,0,6"><TextBlock Text="Id" Width="140" VerticalAlignment="Center"/><TextBox x:Name="AdId" Width="160" HorizontalAlignment="Left"/></DockPanel>
     <CheckBox x:Name="AdDefault" Content="Gia' spuntata nel wizard (Predefinita)" Margin="0,2,0,2"/>
     <CheckBox x:Name="AdNet" Content="Serve internet: saltala se il PC non e' connesso" Margin="0,4,0,2"/>
    </StackPanel></GroupBox>
    <GroupBox Header="Durata e finestra"><StackPanel Margin="6,6,6,4">
     <DockPanel Margin="0,0,0,4"><TextBlock Text="Timeout (min)" Width="140" VerticalAlignment="Center"/><TextBox x:Name="AdTimeout" Width="60" HorizontalAlignment="Left"/></DockPanel>
     <CheckBox x:Name="AdSoft" Content="Timeout morbido: allo scadere si prosegue senza errore" Margin="0,2,0,6"/>
     <CheckBox x:Name="AdConsole" Content="Mostra la finestra di PowerShell (solo ps1)"/>
     <TextBlock Margin="22,0,0,2" Style="{DynamicResource DialogHint}" Text="Utile per script che chiedono qualcosa; senza spunta lo script gira nascosto."/>
    </StackPanel></GroupBox>
   </StackPanel>
   <StackPanel Grid.Column="1" Margin="10,0,0,0">
    <GroupBox Header="Spazio" Margin="0,0,0,8"><StackPanel Margin="6,6,6,4">
     <DockPanel Margin="0,0,0,2"><TextBlock Text="Spazio (GB)" Width="120" VerticalAlignment="Center"/><TextBox x:Name="AdSize" Width="70" HorizontalAlignment="Left"/></DockPanel>
     <TextBlock x:Name="AdSizeTip" Margin="120,0,0,2" Style="{DynamicResource DialogHint}"/>
    </StackPanel></GroupBox>
    <GroupBox Header="Verifica dopo l'installazione" Margin="0,0,0,8"><StackPanel Margin="6,6,6,4">
     <TextBox x:Name="AdVerify" FontFamily="Consolas" AcceptsReturn="True" TextWrapping="Wrap" MinHeight="50"/>
     <TextBlock Margin="0,4,0,0" Style="{DynamicResource DialogHint}" Text="File che devono esistere alla fine, uno per riga: se ne manca uno l'app risulta non installata."/>
    </StackPanel></GroupBox>
    <GroupBox Header="Variabili disponibili"><StackPanel x:Name="AdVars" Margin="6,6,6,2"/></GroupBox>
   </StackPanel>
  </Grid>
 </StackPanel></ScrollViewer>
 </DockPanel>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $c = @{}; foreach ($n in 'AdTitle', 'AdName', 'AdGroup', 'AdType', 'AdOpenDir', 'AdFolder', 'AdCheck', 'AdArgs', 'AdId', 'AdDefault', 'AdNet', 'AdTimeout', 'AdSoft', 'AdConsole', 'AdSize', 'AdSizeTip', 'AdVerify', 'AdVars', 'AdOk') { $c[$n] = $w.FindName($n) }
    Set-StudioDialogStyle $w $c.AdOk
    $w.Owner = $Win; $w.MaxHeight = [System.Windows.SystemParameters]::WorkArea.Height - 20; $w.MaxWidth = [System.Windows.SystemParameters]::WorkArea.Width - 20
    foreach ($t in 'exe', 'msi', 'ps1', 'office') { [void]$c.AdType.Items.Add($t) }
    $c.AdTitle.Text = (Tr 'Dettagli app: {0}') -f $(if ([string]$r['Name']) { [string]$r['Name'] } else { [string]$r['Id'] })
    $c.AdName.Text = [string]$r['Name']; $c.AdGroup.Text = [string]$r['Group']; $c.AdType.SelectedItem = [string]$r['Type']
    $c.AdFolder.Text = [string]$r['Folder']; $c.AdCheck.Text = [string]$r['Check']; $c.AdArgs.Text = [string]$r['Args']; $c.AdId.Text = [string]$r['Id']
    $c.AdDefault.IsChecked = [bool]($r['Default'] -as [bool]); $c.AdNet.IsChecked = [bool]($r['NeedsNet'] -as [bool]); $c.AdTimeout.Text = [string]$r['TimeoutMin']; $c.AdSoft.IsChecked = [bool]($r['Soft'] -as [bool])
    $c.AdConsole.IsChecked = [bool]($r['ShowWindow'] -as [bool])
    $c.AdSize.Text = [string]$r['SizeGB']; $c.AdVerify.Text = (([string]$r['Verify']) -split '\s*;\s*' | Where-Object { $_ }) -join "`r`n"
    $ws = [string]$script:Project.Workspace
    $c.AdOpenDir.Add_Click({ if ($c.AdFolder.Text.Trim()) { $d = Join-Path $ws ('Apps\' + $c.AdFolder.Text.Trim()); New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe "`"$d`"" } }.GetNewClosure())
    $sizeTip = (Tr 'Vuoto = peso della cartella dell''app ({0}).') -f $(if ([string]$r['Folder'] -and $ws) { Format-Size ([double](Get-ChildItem (Join-Path $ws ('Apps\' + [string]$r['Folder'])) -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) } else { '-' })
    $c.AdSizeTip.Text = $sizeTip
    $refresh = {
        $isPs = [string]$c.AdType.SelectedItem -eq 'ps1'
        $c.AdConsole.IsEnabled = $isPs
        $c.AdVars.Children.Clear(); [void]$c.AdVars.Children.Add((New-StudioVarPanel (Get-StudioAppVars ([string]$c.AdType.SelectedItem))))
    }.GetNewClosure()
    $c.AdType.Add_SelectionChanged($refresh)
    Convert-StudioUiLanguage $w
    $res = @{ Ok = $false }
    $c.AdOk.Add_Click({
        $tm = 0
        if ($c.AdTimeout.Text.Trim() -and -not [int]::TryParse($c.AdTimeout.Text.Trim(), [ref]$tm)) { [void][System.Windows.MessageBox]::Show($w, ((Tr 'Valore non valido (serve un numero intero): {0}') -f $c.AdTimeout.Text), 'DeployBench'); return }
        $sz = $c.AdSize.Text.Trim().Replace(',', '.'); $d = 0.0
        if ($sz -and -not [double]::TryParse($sz, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { [void][System.Windows.MessageBox]::Show($w, ((Tr 'Spazio non valido: {0}') -f $c.AdSize.Text), 'DeployBench'); return }
        $res.Ok = $true; $w.DialogResult = $true
    }.GetNewClosure())
    & $refresh
    if (-not $w.ShowDialog() -or -not $res.Ok) { return }
    $r['Name'] = $c.AdName.Text.Trim(); $r['Group'] = $c.AdGroup.Text.Trim(); if ($c.AdType.SelectedItem) { $r['Type'] = [string]$c.AdType.SelectedItem }
    $r['Folder'] = $c.AdFolder.Text.Trim(); $r['Check'] = $c.AdCheck.Text.Trim(); $r['Args'] = $c.AdArgs.Text; $r['Id'] = $c.AdId.Text.Trim()
    $r['Default'] = [bool]$c.AdDefault.IsChecked; $r['NeedsNet'] = [bool]$c.AdNet.IsChecked; $tm = 0; [void][int]::TryParse($c.AdTimeout.Text.Trim(), [ref]$tm); $r['TimeoutMin'] = $tm
    $r['Soft'] = [bool]$c.AdSoft.IsChecked; $r['ShowWindow'] = [bool]$c.AdConsole.IsChecked
    $r['SizeGB'] = $c.AdSize.Text.Trim()
    $r['Verify'] = (($c.AdVerify.Text -split "`r?`n|;") | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join '; '
    Update-AppSummary $r; Update-AppSelButtons; Update-AppInfo
}
# Pulsanti "App selezionata": attivi solo se ha senso per la riga scelta
function Update-AppSelButtons {
    $rv = $UI.AppGrid.SelectedItem; $ok = $rv -is [System.Data.DataRowView]
    $UI.AppDetails.IsEnabled = $ok
    $UI.AppOpenDir.IsEnabled = $ok -and [string]$rv.Row.Folder
    $UI.AppSandbox.IsEnabled = $ok -and [string]$rv.Row.Check
    $UI.AppScriptEdit.IsEnabled = $ok -and [string]$rv.Row.Type -eq 'ps1'
    foreach ($b in 'AppUp', 'AppDown', 'AppRemove') { $UI[$b].IsEnabled = $ok }
}
$UI.AppGrid.Add_SelectionChanged({ Update-AppSelButtons })
$UI.AppDetails.Add_Click({ $UI.AppGrid.CommitEdit() | Out-Null; $UI.AppGrid.CommitEdit() | Out-Null; Show-AppDetails $UI.AppGrid.SelectedItem })
# Doppio clic sulla riga (non mentre si modifica una cella): Dettagli
$UI.AppGrid.Add_MouseDoubleClick({ param($s, $e)
    # Sale dall'elemento cliccato fino alla cella (o all'intestazione: allora niente). Run/testo non sono Visual: si usa il padre logico
    $d = $e.OriginalSource
    while ($d -and $d -isnot [System.Windows.Controls.DataGridCell] -and $d -isnot [System.Windows.Controls.Primitives.DataGridColumnHeader]) {
        if ($d -is [System.Windows.Media.Visual] -or $d -is [System.Windows.Media.Media3D.Visual3D]) { $d = [System.Windows.Media.VisualTreeHelper]::GetParent($d) }
        else { $d = [System.Windows.LogicalTreeHelper]::GetParent($d) }
    }
    if ($d -is [System.Windows.Controls.DataGridCell] -and ($d.IsReadOnly -or $d.Column.IsReadOnly) -and $UI.AppGrid.SelectedItem -is [System.Data.DataRowView]) { Show-AppDetails $UI.AppGrid.SelectedItem }
})
$UI.AppGrid.Add_CurrentCellChanged({ Update-AppSelButtons })
$UI.AppOpenDir.Add_Click({
    $rv = $UI.AppGrid.SelectedItem
    if (-not $script:Project -or $rv -isnot [System.Data.DataRowView] -or -not [string]$rv.Row.Folder) { return }
    $d = Join-Path $script:Project.Workspace ("Apps\" + [string]$rv.Row.Folder); New-Item -ItemType Directory -Force $d | Out-Null
    Start-Process explorer.exe "`"$d`""
})
# Prova in Windows Sandbox: un .wsb con le cartelle delle app (sola lettura), lo script e i suoi allegati, e
# tools\Sandbox-App.ps1, che installa le app come al primo accesso, esegue lo script come nel deploy, controlla la
# Verifica e mostra il risultato.
function Test-StudioSandboxReady {
    $wsb = Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe'
    if (-not (Test-Path $wsb)) {
        if (Confirm-Msg "Windows Sandbox non e' attiva su questo PC (serve Windows 10/11 Pro o Enterprise e la virtualizzazione attiva nel BIOS).`r`n`r`nAttivarla ora? Dopo serve un riavvio.") {
            Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -Command "Enable-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM -All -NoRestart; Write-Host; Write-Host ''Fatto: riavvia il PC per usare Windows Sandbox.''; pause"'
        }
        return $false
    }
    if (Get-Process -Name WindowsSandbox, WindowsSandboxClient, WindowsSandboxRemoteSession -ErrorAction SilentlyContinue) { Show-Msg "Windows Sandbox e' gia' aperta: chiudila prima di provare un'altra app (ne gira una alla volta)." 'Warning' | Out-Null; return $false }
    $true
}
function Get-StudioSandboxApp($r) {
    $folder = ([string]$r['Folder']).Trim('\', ' '); if (-not $folder) { $folder = ([string]$r['Check']).Split('\')[0] }
    [ordered]@{ Id = [string]$r['Id']; Name = [string]$r['Name']; Folder = $folder; Check = [string]$r['Check']; Type = [string]$r['Type']; Args = [string]$r['Args']
                DestAsk = [bool]($r['DestAsk'] -as [bool]); DestPath = [string]$r['DestPath']; Verify = [string]$r['Verify']
                ShowWindow = [bool]($r['ShowWindow'] -as [bool]); TimeoutMin = [int]($r['TimeoutMin'] -as [int]); Soft = [bool]($r['Soft'] -as [bool]) }
}
# $Rows = righe delle app da installare (in ordine); $Script = @{ Phase; Path; Condition; Order; Console; FilesDir } o $null
function Start-StudioSandbox($Rows, $Script) {
    $apps = @(); foreach ($r in @($Rows)) {
        $a = Get-StudioSandboxApp $r
        $d = Join-Path $script:Project.Workspace ('Apps\' + $a.Folder)
        if (-not $a.Folder -or -not (Test-Path -LiteralPath $d)) { Show-Msg ((Tr "Cartella dell'app non trovata: {0}") -f $d) 'Warning' | Out-Null; return }
        $a.HostDir = $d; $apps += $a
    }
    if ($Script -and -not (Test-Path -LiteralPath $Script.Path)) { Show-Msg ((Tr 'File non trovato: {0}') -f $Script.Path) 'Warning' | Out-Null; return }
    $label = if ($Script) { [IO.Path]::GetFileNameWithoutExtension($Script.Name) } else { $apps[0].Folder }
    $out = Join-Path $env:TEMP ("DeployBench-Sandbox\" + ($label -replace '[^A-Za-z0-9_-]', '') + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    New-Item -ItemType Directory -Force $out | Out-Null
    $e = { param($v) [System.Security.SecurityElement]::Escape($v) }
    $maps = New-Object System.Collections.ArrayList
    $seen = @{}; foreach ($a in $apps) { if (-not $seen[$a.Folder]) { $seen[$a.Folder] = 1; [void]$maps.Add(@($a.HostDir, "C:\DB\Apps\$($a.Folder)", 'true')) } }
    $job = [ordered]@{ Lang = [string]$script:Lang; Apps = @($apps | ForEach-Object { $x = [ordered]@{}; foreach ($k in $_.Keys) { if ($k -ne 'HostDir') { $x[$k] = $_[$k] } }; $x }); Script = $null }
    if ($Script) {
        # Lo script in una cartella sua (copia: si puo' modificare e riprovare), gli allegati in C:\DB\Files
        New-Item -ItemType Directory -Force "$out\script" | Out-Null
        Copy-Item -LiteralPath $Script.Path (Join-Path "$out\script" $Script.Name) -Force
        [void]$maps.Add(@("$out\script", 'C:\DB\Script', 'false'))
        if ($Script.FilesDir -and (Test-Path -LiteralPath $Script.FilesDir)) { [void]$maps.Add(@($Script.FilesDir, 'C:\DB\Files', 'true')) }
        $job.Script = [ordered]@{ Name = $Script.Name; File = $Script.Name; Phase = $Script.Phase
                                  Condition = [string]$Script.Condition; Order = [string]$Script.Order; Console = [bool]$Script.Console; NoWait = [bool]$Script.NoWait }
    }
    [IO.File]::WriteAllText("$out\job.json", ($job | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
    Copy-Item (Join-Path $script:StudioRoot 'payload\Studio\Studio.Common.ps1') $out
    Copy-Item (Join-Path $script:StudioRoot 'tools\Sandbox-App.ps1') "$out\run.ps1"
    [void]$maps.Add(@($out, 'C:\DB\Out', 'false'))
    $x = "<Configuration>`r`n  <MappedFolders>`r`n"
    foreach ($m in $maps) { $x += "    <MappedFolder><HostFolder>$(& $e $m[0])</HostFolder><SandboxFolder>$(& $e $m[1])</SandboxFolder><ReadOnly>$($m[2])</ReadOnly></MappedFolder>`r`n" }
    $x += "  </MappedFolders>`r`n  <LogonCommand><Command>powershell.exe -NoProfile -ExecutionPolicy Bypass -NoExit -File C:\DB\Out\run.ps1</Command></LogonCommand>`r`n</Configuration>`r`n"
    [IO.File]::WriteAllText("$out\prova.wsb", $x, (New-Object Text.UTF8Encoding($false)))
    Start-Process (Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe') -ArgumentList "`"$out\prova.wsb`""
    if ($Script) {
        $what = if ($apps.Count) { (Tr "{0}, dopo aver installato: {1}") -f $job.Script.Name, (($apps | ForEach-Object { $_.Name }) -join ', ') } else { $job.Script.Name }
        Show-Msg ((Tr "Windows Sandbox si sta aprendo con {0}. Parte tutto da solo e alla fine compare il risultato.`r`n`r`nRegistro e risultato: {1}") -f $what, $out) | Out-Null
    } else {
        Show-Msg ((Tr "Windows Sandbox si sta aprendo con {0}: l'installazione parte da sola e alla fine compare il risultato.`r`n`r`nRegistro e risultato: {1}") -f $apps[0].Name, $out) | Out-Null
    }
}
$UI.AppSandbox.Add_Click({
    $rv = $UI.AppGrid.SelectedItem
    if (-not $script:Project -or $rv -isnot [System.Data.DataRowView]) { return }
    if (-not (Test-StudioSandboxReady)) { return }
    Start-StudioSandbox @($rv.Row) $null
})
$UI.AppScriptEdit.Add_Click({
    if (-not $script:Project) { return }
    $rv = $UI.AppGrid.SelectedItem
    if ($rv -isnot [System.Data.DataRowView]) { Show-Msg "Seleziona prima un'app nella tabella." | Out-Null; return }
    $p = Join-Path $script:Project.Workspace ("Apps\" + [string]$rv.Row.Check)
    if ([string]$rv.Row.Type -ne 'ps1' -or -not (Test-Path -LiteralPath $p)) { Show-Msg ((Tr "L'app selezionata non e' uno script .ps1 o il file non c'e': {0}") -f $p) 'Warning' | Out-Null; return }
    Start-Process notepad.exe "`"$p`""
})
# Rimuovi: come per i driver, le cartelle delle app vanno tolte anche dal progetto, altrimenti Salva e la build le
# copiano ancora nell'ISO (Media). Si chiede: Si' = righe + cartelle nel Cestino, No = solo dall'elenco.
$UI.AppRemove.Add_Click({
    $sel = @($UI.AppGrid.SelectedItems | Where-Object { $_ -is [System.Data.DataRowView] })
    if (-not $sel.Count -or -not $script:Project) { return }
    $selRows = @($sel | ForEach-Object { $_.Row })
    # Cartelle ancora usate da app che NON vengono rimosse (es. due righe sulla stessa cartella): non si toccano
    $keep = @($script:Tables.Apps.Rows | Where-Object { $_.RowState -ne 'Deleted' -and $selRows -notcontains $_ } | ForEach-Object { ([string]$_['Folder']).Trim(' .\/').ToLower() } | Where-Object { $_ })
    $dirs = @($selRows | ForEach-Object { ([string]$_['Folder']).Trim(' .\/') } | Where-Object { $_ -and ($keep -notcontains $_.ToLower()) } | Sort-Object -Unique | ForEach-Object { Join-Path $script:Project.Workspace ('Apps\' + $_) } | Where-Object { Test-Path -LiteralPath $_ })
    $del = $false
    if ($dirs.Count) {
        $size = (Get-ChildItem -LiteralPath $dirs -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $names = ($dirs | ForEach-Object { '  ' + $_.Substring($script:Project.Workspace.Length + 1) }) -join "`r`n"
        $msg = (Tr "Spostare nel Cestino anche le cartelle in Apps dal progetto ({0})?`r`n`r`n{1}`r`n`r`nSi' = spariscono dal progetto, e dall'ISO alla prossima creazione.`r`nNo = restano nel progetto: finiscono ancora nell'ISO.") -f (Format-Size ([double]$size)), $names
        $r = Show-Msg $msg 'Question' 'YesNoCancel'
        if ([string]$r -eq 'Cancel') { return }
        $del = ([string]$r -eq 'Yes')
    } else {
        if (-not (Confirm-Msg ((Tr "Togliere dall'elenco {0} applicazioni?") -f $sel.Count))) { return }
    }
    if ($del) {
        Add-Type -AssemblyName Microsoft.VisualBasic
        foreach ($d in $dirs) {
            try { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($d, 'OnlyErrorDialogs', 'SendToRecycleBin'); Write-Activity ((Tr 'Cartella app nel Cestino: {0}') -f $d) }
            catch { Show-Msg ((Tr 'Impossibile spostare nel Cestino {0}: {1}') -f $d, $_.Exception.Message) 'Warning' | Out-Null }
        }
    }
    Remove-SelectedRows $UI.AppGrid; Update-AppInfo
})
foreach ($ph in 'SetupComplete', 'Desktop') {
    $UI["ScUp$ph"].Tag = $ph; $UI["ScDown$ph"].Tag = $ph
    $UI["ScUp$ph"].Add_Click({ Move-ScriptRow ([string]$this.Tag) -1 })
    $UI["ScDown$ph"].Add_Click({ Move-ScriptRow ([string]$this.Tag) 1 })
}
$UI.AppUp.Add_Click({ Move-AppRow -1 })
$UI.AppDown.Add_Click({ Move-AppRow 1 })
$UI.AppImport.Add_Click({ $f = Select-File 'Apps.json|*.json'; if ($f) { Invoke-Safe { [void](Import-AppsJson $f); Update-AppInfo } } })
$UI.AppCheck.Add_Click({ Update-AppInfo })

# Regole
$UI.RuPcPattern.AddHandler([System.Windows.Controls.Primitives.TextBoxBase]::TextChangedEvent, [System.Windows.RoutedEventHandler]{ Update-PcPreview })
$UI.RuPcPattern.Add_SelectionChanged({ $Win.Dispatcher.BeginInvoke([action]{ Update-PcPreview }) | Out-Null })
$UI.RuUnattend.Add_Click({
    Invoke-Safe {
        Export-Bindings
        if (-not $script:LocalDevice) { $script:LocalDevice = Get-StudioDevice }
        $r = ConvertTo-Json $script:Project.Rules -Depth 6 | ConvertFrom-Json
        $sel = [pscustomobject]@{ UserName = $(if ($r.Account.UserName) { $r.Account.UserName } else { 'Utente' }); ComputerName = (Resolve-StudioComputerName $r.ComputerName.Pattern $script:LocalDevice) }
        $UI.RuUnattendText.Text = New-StudioUnattend $r $sel
    }
})

# Autopilot
$UI.ApAdd.Add_Click({
    $f = Select-File 'Profilo Autopilot|*.json' -Multi
    if ($f) { $d = Join-Path $script:Project.Workspace 'Config\AutopilotJSON'; New-Item -ItemType Directory -Force $d | Out-Null; foreach ($x in $f) { Copy-Item $x $d -Force }; Update-AutopilotLists }
})
$UI.ApRemove.Add_Click({ if ($UI.ApList.SelectedItem -and (Confirm-Msg ((Tr "Eliminare definitivamente {0} dal workspace?`n`nIl file non va nel Cestino.") -f $UI.ApList.SelectedItem))) { Remove-Item (Join-Path $script:Project.Workspace "Config\AutopilotJSON\$($UI.ApList.SelectedItem)") -Force; Update-AutopilotLists } })
$UI.PpAdd.Add_Click({
    $f = Select-File 'Provisioning|*.ppkg' -Multi
    if ($f) { $d = Join-Path $script:Project.Workspace 'Automate\Provisioning'; New-Item -ItemType Directory -Force $d | Out-Null; foreach ($x in $f) { Copy-Item $x $d -Force }; Update-AutopilotLists }
})
$UI.PpRemove.Add_Click({ if ($UI.PpList.SelectedItem -and (Confirm-Msg ((Tr "Eliminare definitivamente {0} dal workspace?`n`nIl file non va nel Cestino.") -f $UI.PpList.SelectedItem))) { Remove-Item (Join-Path $script:Project.Workspace "Automate\Provisioning\$($UI.PpList.SelectedItem)") -Force; Update-AutopilotLists } })

$UI.ToolAdd.Add_Click({
    $f = Select-File -Multi
    if ($f) { $d = Join-Path $script:Project.Workspace 'Tools'; New-Item -ItemType Directory -Force $d | Out-Null; foreach ($x in $f) { Copy-Item $x $d -Force }; Update-ToolsList }
})
$UI.ToolRemove.Add_Click({ if ($UI.ToolList.SelectedItem -and (Confirm-Msg ((Tr "Eliminare definitivamente {0} dal workspace?`n`nIl file non va nel Cestino.") -f $UI.ToolList.SelectedItem))) { Remove-Item (Join-Path $script:Project.Workspace "Tools\$($UI.ToolList.SelectedItem)") -Force; Update-ToolsList } })
$UI.ToolOpen.Add_Click({ if ($script:Project) { $d = Join-Path $script:Project.Workspace 'Tools'; New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe "`"$d`"" } })
$UI.ToolNew.Add_Click({
    if (-not $script:Project) { return }
    Invoke-Safe {
        $n = Read-Input 'Nome del nuovo script (per gli strumenti sul supporto):' 'Strumento.ps1'
        if (-not $n) { return }
        if ($n -notmatch '\.(ps1|cmd|bat)$') { $n += '.ps1' }
        $dir = Join-Path $script:Project.Workspace 'Tools'; New-Item -ItemType Directory -Force $dir | Out-Null
        $file = Join-Path $dir $n
        if (-not (Test-Path $file)) {
            $body = if ($n -like '*.ps1') { "# $n`r`n`$ErrorActionPreference = 'Stop'`r`n`r`n" } else { "@echo off`r`nrem $n`r`n`r`n" }
            [IO.File]::WriteAllText($file, $body, (New-Object Text.UTF8Encoding($true)))
        }
        Update-ToolsList
        Start-Process notepad.exe "`"$file`""
    }
})
# Script
$ScriptPhaseInfo = @{
    StartNet      = 'WinPE, all''avvio, prima del deploy. Unita'' X:, rete forse non ancora pronta.'
    Shutdown      = 'WinPE, a fine deploy prima del riavvio. Il nuovo Windows e'' in C:\ (offline).'
    SetupComplete = 'Primo avvio di Windows, come SYSTEM, prima dell''accesso. Nessuna interfaccia utente.'
    Desktop       = 'Desktop dell''utente, dopo le app, con privilegi di amministratore. Exit 0 = riuscito.'
    Startup       = 'OSDCloud Startup (solo avvio standard di OSDCloud).'
}
# Elenco degli script di ogni fase: tabella con Attivo / Script / Quando / Percorso. I percorsi stanno in
# Project.Scripts.<fase>; spenti, condizioni e momento in ScriptDisabled / ScriptConditions / ScriptOrder ("fase/nome").
function Get-ScriptDir([string]$Key) { Join-Path $script:Project.Workspace ('Config\' + (Get-StudioScriptDirs)[$Key]) }
function Get-ScriptKey([string]$Ph, [string]$Path) { "$Ph/" + (Split-Path $Path -Leaf) }
# Allegati di uno script: <cartella della fase>\Allegati\<nome senza estensione> (mai eseguiti, solo copiati)
function Get-ScriptFilesDir([string]$Ph, [string]$Path) { Join-Path (Get-ScriptDir $Ph) ('Allegati\' + [IO.Path]::GetFileNameWithoutExtension((Split-Path $Path -Leaf))) }
function Update-ScriptGrid([string]$Ph) {
    $t = New-Object System.Data.DataTable $Ph
    foreach ($cn in 'Seq', 'Name', 'When', 'Path', 'Shown') { [void]$t.Columns.Add($cn) }; [void]$t.Columns.Add('Enabled', [bool])
    if ($script:Project) {
        # Righe nell'ordine in cui girano (Ordine = posizione)
        $list = @(Get-StudioScriptList $script:Project $Ph); $pos = 0
        foreach ($p in $list) {
            $pos++
            $k = Get-ScriptKey $Ph $p; $full = Resolve-StudioPath $script:Project $p; $leaf = Split-Path $p -Leaf
            $miss = -not (Test-Path -LiteralPath $full) -and -not (Test-Path -LiteralPath (Join-Path (Get-ScriptDir $Ph) "$leaf.off"))
            $when = Get-StudioConditionText (Get-ScriptCondition $k); $o = Get-ScriptCondition $k 'ScriptOrder'; if ($o) { $when += ', ' + (Get-StudioOrderText $o) }; if ($Ph -eq 'Desktop' -and (Get-ScriptCondition $k 'ScriptNoConsole')) { $when += ', ' + (Tr 'senza finestra di PowerShell') }; if ($Ph -eq 'Desktop' -and (Get-ScriptCondition $k 'ScriptNoWait')) { $when += ', ' + (Tr 'resta attivo durante le app') }
            if ($Ph -in 'SetupComplete', 'Desktop') { $na = @(Get-ChildItem -LiteralPath (Get-ScriptFilesDir $Ph $p) -File -ErrorAction SilentlyContinue).Count; if ($na) { $when += ', ' + ((Tr '{0} file allegati') -f $na) } }
            $row = $t.NewRow(); $row['Name'] = $leaf + $(if ($miss) { '   ' + (Tr '(file mancante)') } else { '' }); $row['Path'] = [string]$p; $row['Shown'] = $(if ($full.StartsWith($script:Project.Workspace.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { '.' + $full.Substring($script:Project.Workspace.TrimEnd('\').Length) } else { $full }); $row['When'] = $when
            $row['Enabled'] = -not (Get-ScriptCondition $k 'ScriptDisabled'); $row['Seq'] = $(if ($Ph -in 'SetupComplete', 'Desktop') { [string]$pos } else { '' }); $t.Rows.Add($row)
        }
    }
    $t.add_ColumnChanged({ param($s, $e)
        $k = Get-ScriptKey $s.TableName ([string]$e.Row['Path'])
        if ($e.Column.ColumnName -eq 'Enabled') { Set-ScriptCondition $k $(if ($e.Row['Enabled']) { '' } else { '1' }) 'ScriptDisabled' }
    })
    $UI["ScGrid$Ph"].ItemsSource = $t.DefaultView
}
# Su/Giu': sposta lo script selezionato nell'elenco; l'elenco diventa l'ordine (i vecchi numeri della fase si azzerano)
function Move-ScriptRow([string]$Ph, [int]$Delta) {
    $rv = $UI["ScGrid$Ph"].SelectedItem
    if ($rv -isnot [System.Data.DataRowView]) { return }
    $list = [System.Collections.ArrayList]@(Get-StudioScriptList $script:Project $Ph)
    $i = $list.IndexOf([string]$rv.Row['Path']); $j = $i + $Delta
    if ($i -lt 0 -or $j -lt 0 -or $j -ge $list.Count) { return }
    $x = $list[$i]; $list.RemoveAt($i); $list.Insert($j, $x)
    $script:Project.Scripts[$Ph] = @($list)
    foreach ($p in $list) { Set-ScriptCondition (Get-ScriptKey $Ph $p) '' 'ScriptSeq' }
    Update-ScriptGrid $Ph; Select-ScriptRow $Ph $x
}
# Sync copia nel workspace gli script presi da fuori e aggiorna i percorsi: salvo e ridisegno le tabelle
function Update-AfterSync { if ($script:Project) { [void](Save-Project -Quiet); Update-ScriptGrids } }
function Update-ScriptGrids { foreach ($k in @((Get-StudioScriptDirs).Keys)) { if ($UI["ScGrid$k"]) { Update-ScriptGrid $k } } }
function Get-ScriptSelected([string]$Ph) { $rv = $UI["ScGrid$Ph"].SelectedItem; if ($rv -is [System.Data.DataRowView]) { [string]$rv.Row['Path'] } else { '' } }
function Select-ScriptRow([string]$Ph, [string]$Path) { $g = $UI["ScGrid$Ph"]; foreach ($it in $g.Items) { if ([string]$it.Row['Path'] -eq $Path) { $g.SelectedItem = $it; $g.ScrollIntoView($it) } } }
function Add-ScriptLines([string]$Key, $Lines) {
    # Due script con lo stesso nome nella stessa fase finirebbero sullo stesso file in Config: il secondo si rifiuta
    $have = @(@($script:Project.Scripts[$Key]) | Where-Object { $_ } | ForEach-Object { (Split-Path $_ -Leaf).ToLower() })
    $ok = @(); foreach ($l in @($Lines | Where-Object { $_ })) {
        $lf = (Split-Path $l -Leaf).ToLower()
        if (@($script:Project.Scripts[$Key]) -contains $l) { continue }
        if ($have -contains $lf) { Show-Msg ((Tr "In questa fase c'e' gia' uno script chiamato {0}: rinominalo prima di aggiungerlo.") -f (Split-Path $l -Leaf)) 'Warning' | Out-Null; continue }
        $have += $lf; $ok += $l
    }
    if (-not $ok.Count) { return }
    $Lines = $ok
    $script:Project.Scripts[$Key] = @(@($script:Project.Scripts[$Key]) + @($Lines) | Where-Object { $_ } | Select-Object -Unique)
    Update-ScriptGrid $Key; Select-ScriptRow $Key (@($Lines)[-1])
}
function Open-ScriptFile([string]$Ph) {
    $p = Get-ScriptSelected $Ph
    if (-not $p) { Show-Msg 'Seleziona prima uno script nella tabella.' | Out-Null; return }
    $f = Resolve-StudioPath $script:Project $p
    if (-not (Test-Path -LiteralPath $f)) { $off = Join-Path (Get-ScriptDir $Ph) ((Split-Path $p -Leaf) + '.off'); if (Test-Path -LiteralPath $off) { $f = $off } }
    if (Test-Path -LiteralPath $f) { Start-Process notepad.exe "`"$f`"" } else { Show-Msg "File non trovato: $f" 'Warning' | Out-Null }
}
foreach ($key in @((Get-StudioScriptDirs).Keys)) {
    $UI["ScAdd$key"].Tag = $key; $UI["ScNew$key"].Tag = $key; $UI["ScEdit$key"].Tag = $key; $UI["ScDir$key"].Tag = $key; $UI["ScDel$key"].Tag = $key; $UI["ScGrid$key"].Tag = $key
    $UI["ScAdd$key"].Add_Click({ $key = [string]$this.Tag
        if (-not $script:Project) { return }
        $f = Select-File 'Script|*.ps1;*.cmd;*.bat|Tutti i file|*.*' -Multi
        if ($f) { Add-ScriptLines $key $f }
    })
    $UI["ScNew$key"].Add_Click({ $key = [string]$this.Tag;
        if (-not $script:Project) { return }
        Invoke-Safe {
            $n = Read-Input "Nome del nuovo script ($key):" 'Script.ps1'
            if (-not $n) { return }
            if ($n -notmatch '\.(ps1|cmd|bat)$') { $n += '.ps1' }
            $dir = Get-ScriptDir $key; New-Item -ItemType Directory -Force $dir | Out-Null
            $file = Join-Path $dir $n
            if (-not (Test-Path $file)) {
                $body = if ($n -like '*.ps1') { "# $n - $($ScriptPhaseInfo[$key])`r`n`$ErrorActionPreference = 'Stop'`r`n`r`n" } else { "@echo off`r`nrem $n - $($ScriptPhaseInfo[$key])`r`n`r`n" }
                [IO.File]::WriteAllText($file, $body, (New-Object Text.UTF8Encoding($true)))
            }
            Add-ScriptLines $key $file
            Start-Process notepad.exe "`"$file`""
        }
    })
    $UI["ScEdit$key"].Add_Click({ if ($script:Project) { Open-ScriptFile ([string]$this.Tag) } })
    $UI["ScGrid$key"].Add_MouseDoubleClick({ if ($script:Project -and $this.SelectedItem) { Open-ScriptFile ([string]$this.Tag) } })
    $UI["ScDel$key"].Add_Click({ $key = [string]$this.Tag
        if (-not $script:Project) { return }
        $p = Get-ScriptSelected $key
        if (-not $p) { Show-Msg 'Seleziona prima uno script nella tabella.' | Out-Null; return }
        if (-not (Confirm-Msg ((Tr "Togliere {0} dall'elenco di questa fase?`n`nIl file resta nella cartella degli script.") -f (Split-Path $p -Leaf)))) { return }
        $script:Project.Scripts[$key] = @(@($script:Project.Scripts[$key]) | Where-Object { $_ -and $_ -ne $p })
        $k = Get-ScriptKey $key $p; foreach ($m in 'ScriptConditions', 'ScriptOrder', 'ScriptDisabled', 'ScriptSeq', 'ScriptNoConsole', 'ScriptNoWait') { Set-ScriptCondition $k '' $m }
        Update-ScriptGrid $key
    })
    $UI["ScDir$key"].Add_Click({ $key = [string]$this.Tag; if ($script:Project) { $d = Get-ScriptDir $key; New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe "`"$d`"" } })
}# ---------------------------------------------------------------- Condizioni (script e passi)
# Finestra con caselle al posto dell'espressione PowerShell scritta a mano. Il risultato resta un'espressione
# ($Apps, $Manufacturer, $Model, $ComputerName) valutata sul PC da Test-StudioCondition.
# Divide un'espressione sugli operatori -and / -or di primo livello (fuori da parentesi e apici).
# Restituisce @{ Parts; Ops } (Ops = operatori trovati, minuscoli, senza trattino)
function Split-StudioCondition([string]$Expr) {
    $parts = New-Object System.Collections.Generic.List[string]; $ops = New-Object System.Collections.Generic.List[string]
    $depth = 0; $inQ = $false; $start = 0; $i = 0
    while ($i -lt $Expr.Length) {
        $ch = $Expr[$i]
        if ($ch -eq "'") { $inQ = -not $inQ }
        elseif (-not $inQ -and $ch -eq '(') { $depth++ }
        elseif (-not $inQ -and $ch -eq ')') { $depth-- }
        elseif (-not $inQ -and $depth -eq 0 -and [char]::IsWhiteSpace($ch)) {
            $m = [regex]::Match($Expr.Substring($i), '^\s+-(and|or)\s+', 'IgnoreCase')
            if ($m.Success) { $parts.Add($Expr.Substring($start, $i - $start)); $ops.Add($m.Groups[1].Value.ToLower()); $i += $m.Length; $start = $i; continue }
        }
        $i++
    }
    $parts.Add($Expr.Substring($start))
    @{ Parts = @($parts); Ops = @($ops) }
}
# Join: 'and' (devono valere tutte) | 'or' (basta una). AppsAll: tra le app 'tutte' invece di 'almeno una'
function ConvertFrom-StudioCondition([string]$Expr) {
    $o = [ordered]@{ Apps = @(); AppsAll = $false; Manufacturer = ''; Model = ''; Name = ''; Join = 'and'; Simple = $true }
    if (-not $Expr -or -not $Expr.Trim()) { return $o }
    $q = "'((?:[^']|'')*)'"
    $sp = Split-StudioCondition $Expr.Trim()
    $u = @($sp.Ops | Select-Object -Unique)
    if ($u.Count -gt 1) { $o.Simple = $false; return $o }   # E e O mescolati senza parentesi: solo avanzato
    if ($u.Count -eq 1) { $o.Join = $u[0] }
    foreach ($part in $sp.Parts) {
        $p = $part.Trim()
        if (-not $o.Apps.Count -and $p -match ('^\(?\s*\$Apps -contains ' + $q + '(\s+-(or|and)\s+\$Apps -contains ' + $q + ')*\s*\)?$')) {
            $in = @([regex]::Matches($p, '\s+-(or|and)\s+\$Apps') | ForEach-Object { $_.Groups[1].Value.ToLower() } | Select-Object -Unique)
            if ($in.Count -gt 1) { $o.Simple = $false; continue }
            $o.AppsAll = ($in.Count -eq 1 -and $in[0] -eq 'and')
            $o.Apps = @([regex]::Matches($p, '\$Apps -contains ' + $q) | ForEach-Object { $_.Groups[1].Value.Replace("''", "'") })
        }
        elseif (-not $o.Manufacturer -and $p -match "^\`$Manufacturer -like '\*((?:[^']|'')*)\*'$") { $o.Manufacturer = $Matches[1].Replace("''", "'") }
        elseif (-not $o.Model -and $p -match "^\`$Model -like '\*((?:[^']|'')*)\*'$") { $o.Model = $Matches[1].Replace("''", "'") }
        elseif (-not $o.Name -and $p -match "^\`$ComputerName -like '((?:[^']|'')*)\*'$") { $o.Name = $Matches[1].Replace("''", "'") }
        else { $o.Simple = $false }
    }
    $o
}
function ConvertTo-StudioCondition($o) {
    $q = { param($s) "'" + ([string]$s).Replace("'", "''") + "'" }
    $parts = @()
    $apps = @($o.Apps | Where-Object { $_ })
    if ($apps.Count -eq 1) { $parts += '$Apps -contains ' + (& $q $apps[0]) }
    elseif ($apps.Count -gt 1) { $parts += '(' + (@($apps | ForEach-Object { '$Apps -contains ' + (& $q $_) }) -join $(if ($o.AppsAll) { ' -and ' } else { ' -or ' })) + ')' }
    if ($o.Manufacturer) { $parts += '$Manufacturer -like ' + (& $q ('*' + $o.Manufacturer + '*')) }
    if ($o.Model) { $parts += '$Model -like ' + (& $q ('*' + $o.Model + '*')) }
    if ($o.Name) { $parts += '$ComputerName -like ' + (& $q ($o.Name + '*')) }
    $parts -join $(if ($o.Join -eq 'or') { ' -or ' } else { ' -and ' })
}
function Get-StudioConditionText([string]$Expr) {
    if (-not $Expr -or -not $Expr.Trim()) { return (Tr 'sempre (nessuna condizione)') }
    $o = ConvertFrom-StudioCondition $Expr
    if (-not $o.Simple) { return ((Tr 'solo se: {0}') -f $Expr.Trim()) }
    $t = @()
    if ($o.Apps.Count -eq 1) { $t += (Tr "e' scelta l'app {0}") -f $o.Apps[0] }
    elseif ($o.Apps.Count -and $o.AppsAll) { $t += (Tr 'sono scelte tutte queste app: {0}') -f ($o.Apps -join ', ') }
    elseif ($o.Apps.Count) { $t += (Tr "e' scelta una di queste app: {0}") -f ($o.Apps -join ', ') }
    if ($o.Manufacturer) { $t += (Tr 'il produttore contiene "{0}"') -f $o.Manufacturer }
    if ($o.Model) { $t += (Tr 'il modello contiene "{0}"') -f $o.Model }
    if ($o.Name) { $t += (Tr 'il nome del PC inizia con "{0}"') -f $o.Name }
    (Tr 'solo se {0}') -f ($t -join $(if ($o.Join -eq 'or') { Tr ' oppure ' } else { Tr ' e ' }))
}
# Momento di uno script del desktop rispetto alle app: '' (dopo tutte) | before:all | before:<Id> | after:<Id>
function Get-StudioOrderText([string]$Order) {
    if (-not $Order) { return (Tr 'dopo tutte le app') }
    if ($Order -eq 'before:all') { return (Tr 'prima delle app') }
    $id = $Order.Substring($Order.IndexOf(':') + 1)
    $row = @($script:Tables.Apps.Rows | Where-Object { [string]$_.Id -eq $id }) | Select-Object -First 1
    $n = if ($row -and [string]$row.Name) { [string]$row.Name } else { $id }
    if ($Order -like 'before:*') { (Tr 'subito prima di {0}') -f $n } else { (Tr 'subito dopo {0}') -f $n }
}
# Restituisce @{ Condition ('' = sempre); Order; Console; NoWait } o $null se annullato. -WithOrder: mostra anche il momento e la
# scelta della finestra di PowerShell (script del desktop)
# -FilesDir: cartella degli allegati dello script (<fase>\Allegati\<nome script>): si aggiungono e tolgono qui, si copiano all'OK
function Show-ConditionDialog([string]$What, [string]$Current, [string]$Order, [switch]$WithOrder, [bool]$Console = $true, [string]$FilesDir = '', [bool]$NoWait = $false) {
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="DeployBench" Width="1060" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="CanResize" ShowInTaskbar="False" FontFamily="Segoe UI" FontSize="13">
 <DockPanel>
 <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="18,10,18,14">
   <Button x:Name="CdOk" Content="OK" MinWidth="90" IsDefault="True" Margin="0,0,8,0"/>
   <Button x:Name="CdCancel" Content="Annulla" MinWidth="90" IsCancel="True"/>
 </StackPanel>
 <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="18,14,18,0">
  <TextBlock x:Name="CdTitle" Style="{DynamicResource DialogTitle}" Margin="0,0,0,12"/>
  <Grid>
   <Grid.ColumnDefinitions><ColumnDefinition Width="540"/><ColumnDefinition x:Name="CdRightCol" Width="440"/></Grid.ColumnDefinitions>
   <StackPanel Grid.Column="0">

  <RadioButton x:Name="CdAlways" GroupName="cd" Content="Sempre" Margin="0,0,0,8"/>
  <RadioButton x:Name="CdIf" GroupName="cd" Content="Solo se:" Margin="0,0,0,6"/>
  <StackPanel x:Name="CdIfPanel" Margin="22,0,0,10">
   <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
    <TextBlock Text="Le condizioni spuntate devono valere:" VerticalAlignment="Center" Margin="0,0,10,0"/>
    <RadioButton x:Name="CdJoinAnd" GroupName="join" Content="tutte (E)" Margin="0,0,14,0"/>
    <RadioButton x:Name="CdJoinOr" GroupName="join" Content="almeno una (O)"/>
   </StackPanel>
   <CheckBox x:Name="CdAppsOn" Content="nel wizard sono state scelte:"/>
   <StackPanel Orientation="Horizontal" Margin="20,4,0,0">
    <RadioButton x:Name="CdAppsAny" GroupName="apps" Content="almeno una di queste app (O)" Margin="0,0,14,0"/>
    <RadioButton x:Name="CdAppsAll" GroupName="apps" Content="tutte queste app (E)"/>
   </StackPanel>
   <ListBox x:Name="CdApps" Height="100" Margin="20,4,0,8"/>
   <DockPanel Margin="0,0,0,6"><CheckBox x:Name="CdManOn" Content="il produttore contiene:" Width="200" VerticalAlignment="Center"/><ComboBox x:Name="CdMan" IsEditable="True"/></DockPanel>
   <DockPanel Margin="0,0,0,6"><CheckBox x:Name="CdModOn" Content="il modello contiene:" Width="200" VerticalAlignment="Center"/><TextBox x:Name="CdMod"/></DockPanel>
   <DockPanel><CheckBox x:Name="CdNameOn" Content="il nome del PC inizia con:" Width="200" VerticalAlignment="Center"/><TextBox x:Name="CdName"/></DockPanel>
  </StackPanel>
  <RadioButton x:Name="CdAdv" GroupName="cd" Content="Espressione PowerShell (avanzato):" Margin="0,0,0,4"/>
  <TextBox x:Name="CdExpr" FontFamily="Consolas" Margin="22,0,0,4" TextWrapping="Wrap"/>
  <TextBlock Margin="22,0,0,8" Style="{DynamicResource DialogHint}" Text="Variabili: $Apps, $Manufacturer, $Model, $Serial, $ComputerName. Esempio: $Apps -contains 'MobaXterm' -and $Manufacturer -like '*HP*'"/>
  <CheckBox x:Name="CdConsole" Content="Mostra la finestra di PowerShell mentre lo script gira" Margin="0,12,0,2"/>
  <TextBlock x:Name="CdConsoleTip" Margin="22,0,0,8" Style="{DynamicResource DialogHint}" Text="Senza spunta lo script gira senza console: le sue finestre si vedono lo stesso e l'output va in Apps.log."/>
  <CheckBox x:Name="CdNoWait" Content="Non aspettare che lo script finisca" Margin="0,2,0,2"/>
  <TextBlock x:Name="CdNoWaitTip" Margin="22,0,0,8" Style="{DynamicResource DialogHint}" Text="Per gli script che devono restare attivi durante l'installazione (es. tenere sveglio il PC): scegli anche Prima di tutte le app. Viene chiuso quando le app sono finite."/>
   </StackPanel>
   <StackPanel x:Name="CdRight" Grid.Column="1" Margin="20,0,0,0">
  <GroupBox x:Name="CdOrderBox" Header="Momento, rispetto alle app" Margin="0,0,0,8">
   <StackPanel Margin="6,6,6,4">
    <RadioButton x:Name="CdOrdEnd" GroupName="ord" Content="Dopo tutte le app (predefinito)" Margin="0,0,0,6"/>
    <RadioButton x:Name="CdOrdStart" GroupName="ord" Content="Prima di tutte le app" Margin="0,0,0,6"/>
    <DockPanel Margin="0,0,0,6"><RadioButton x:Name="CdOrdBefore" GroupName="ord" Content="Subito prima di:" Width="200" VerticalAlignment="Center"/><ComboBox x:Name="CdOrdBeforeApp"/></DockPanel>
    <DockPanel Margin="0,0,0,6"><RadioButton x:Name="CdOrdAfter" GroupName="ord" Content="Subito dopo:" Width="200" VerticalAlignment="Center"/><ComboBox x:Name="CdOrdAfterApp"/></DockPanel>
    <TextBlock Style="{DynamicResource DialogHint}" Text="Se quell'app non viene installata (non scelta nel wizard), lo script parte dopo tutte le app."/>
   </StackPanel>
  </GroupBox>
  <GroupBox x:Name="CdFilesBox" Header="File allegati allo script" Margin="0,4,0,8">
   <StackPanel Margin="6,6,6,4">
    <DockPanel>
     <StackPanel DockPanel.Dock="Right" Margin="8,0,0,0">
      <Button x:Name="CdFileAdd" Content="Aggiungi file..." Margin="0,0,0,3" Padding="8,1"/>
      <Button x:Name="CdFileDel" Content="Rimuovi" Margin="0,0,0,3" Padding="8,1"/>
      <Button x:Name="CdFileDir" Content="Apri cartella" Padding="8,1"/>
     </StackPanel>
     <ListBox x:Name="CdFiles" Height="96" SelectionMode="Extended"/>
    </DockPanel>
    <TextBlock Style="{DynamicResource DialogHint}" Margin="0,4,0,0" Text="Vengono copiati nel progetto e sulla chiavetta. Lo script li trova nella cartella $env:DEPLOYBENCH_FILES, per esempio: Expand-Archive &quot;$env:DEPLOYBENCH_FILES\pacchetto.zip&quot; C:\Strumenti"/>
    <StackPanel x:Name="CdVars" Margin="0,8,0,0"/>
   </StackPanel>
  </GroupBox>
   </StackPanel>
  </Grid>
  <Border Background="{DynamicResource BrAccentLight}" CornerRadius="4" Padding="10,8" Margin="0,4,0,0"><TextBlock x:Name="CdPreview" TextWrapping="Wrap"/></Border>
 </StackPanel></ScrollViewer>
 </DockPanel>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $c = @{}; foreach ($n in 'CdTitle', 'CdAlways', 'CdIf', 'CdIfPanel', 'CdJoinAnd', 'CdJoinOr', 'CdAppsAny', 'CdAppsAll', 'CdAppsOn', 'CdApps', 'CdManOn', 'CdMan', 'CdModOn', 'CdMod', 'CdNameOn', 'CdName', 'CdAdv', 'CdExpr', 'CdPreview', 'CdOk', 'CdVars', 'CdOrderBox', 'CdOrdEnd', 'CdOrdStart', 'CdOrdBefore', 'CdOrdAfter', 'CdOrdBeforeApp', 'CdOrdAfterApp', 'CdConsole', 'CdConsoleTip', 'CdNoWait', 'CdNoWaitTip', 'CdFilesBox', 'CdFiles', 'CdFileAdd', 'CdFileDel', 'CdFileDir', 'CdRight', 'CdRightCol') { $c[$n] = $w.FindName($n) }
    Set-StudioDialogStyle $w $c.CdOk
    $w.Owner = $Win; $w.MaxHeight = [System.Windows.SystemParameters]::WorkArea.Height - 20; $w.MaxWidth = [System.Windows.SystemParameters]::WorkArea.Width - 20
    $c.CdTitle.Text = (Tr 'Quando eseguire: {0}') -f $What
    # Allegati: elenco con i file gia' presenti (Src vuoto) e quelli da copiare (Src = file scelto)
    $att = New-Object System.Collections.ArrayList
    if ($FilesDir) {
        foreach ($f in @(Get-ChildItem -LiteralPath $FilesDir -File -ErrorAction SilentlyContinue)) { [void]$att.Add([pscustomobject]@{ Name = $f.Name; Src = ''; Size = $f.Length }) }
        $showAtt = { $c.CdFiles.Items.Clear(); foreach ($a in $att) { [void]$c.CdFiles.Items.Add(("{0}   ({1})" -f $a.Name, (Format-Size ([double]$a.Size)))) } }.GetNewClosure()
        & $showAtt
        $c.CdFileAdd.Add_Click({
            $d = New-Object Microsoft.Win32.OpenFileDialog; $d.Multiselect = $true; $d.Title = (Tr 'File da allegare allo script')
            if ($d.ShowDialog($w)) { foreach ($p in $d.FileNames) { $nm = Split-Path $p -Leaf; foreach ($x in @($att | Where-Object { $_.Name -eq $nm })) { $att.Remove($x) }; [void]$att.Add([pscustomobject]@{ Name = $nm; Src = $p; Size = (Get-Item -LiteralPath $p).Length }) }; & $showAtt }
        }.GetNewClosure())
        $c.CdFileDel.Add_Click({ $ix = @($c.CdFiles.SelectedItems | ForEach-Object { $c.CdFiles.Items.IndexOf($_) } | Sort-Object -Descending); foreach ($i in $ix) { $att.RemoveAt($i) }; & $showAtt }.GetNewClosure())
        $c.CdFileDir.Add_Click({ New-Item -ItemType Directory -Force $FilesDir | Out-Null; Start-Process explorer.exe "`"$FilesDir`"" }.GetNewClosure())
        [void]$c.CdVars.Children.Add((New-StudioVarPanel @(, @('$env:DEPLOYBENCH_FILES', (Tr 'Cartella con i file allegati qui sopra, sul PC durante il deploy.')))))
    } else { $c.CdFilesBox.Visibility = 'Collapsed' }
    foreach ($m in 'HP', 'Dell', 'Lenovo', 'Microsoft', 'VMware', 'Fujitsu', 'Acer', 'ASUS') { [void]$c.CdMan.Items.Add($m) }
    $o = ConvertFrom-StudioCondition $Current
    $names = @(@($o.Apps) + @($script:Tables.Apps.Rows | ForEach-Object { if ([string]$_.Name) { [string]$_.Name } else { [string]$_.Id } }) | Where-Object { $_ } | Select-Object -Unique)   # le gia' scelte in cima
    foreach ($n in $names) { $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $n; $cb.Margin = '2,2,2,2'; $cb.IsChecked = (@($o.Apps) -contains $n); [void]$c.CdApps.Items.Add($cb) }
    if (-not $names.Count) { [void]$c.CdApps.Items.Add((Tr 'Nessuna app nel progetto (pagina Applicazioni).')) }
    if ($o.Join -eq 'or') { $c.CdJoinOr.IsChecked = $true } else { $c.CdJoinAnd.IsChecked = $true }
    if ($o.AppsAll) { $c.CdAppsAll.IsChecked = $true } else { $c.CdAppsAny.IsChecked = $true }
    $c.CdAppsOn.IsChecked = [bool]$o.Apps.Count; $c.CdManOn.IsChecked = [bool]$o.Manufacturer; $c.CdMan.Text = $o.Manufacturer
    $c.CdModOn.IsChecked = [bool]$o.Model; $c.CdMod.Text = $o.Model; $c.CdNameOn.IsChecked = [bool]$o.Name; $c.CdName.Text = $o.Name
    $c.CdExpr.Text = $Current
    if (-not $Current -or -not $Current.Trim()) { $c.CdAlways.IsChecked = $true } elseif ($o.Simple) { $c.CdIf.IsChecked = $true } else { $c.CdAdv.IsChecked = $true }
    # Momento (solo script del desktop)
    if (-not $WithOrder) { $c.CdOrderBox.Visibility = 'Collapsed'; $c.CdConsole.Visibility = 'Collapsed'; $c.CdConsoleTip.Visibility = 'Collapsed'; $c.CdNoWait.Visibility = 'Collapsed'; $c.CdNoWaitTip.Visibility = 'Collapsed' }
    if (-not $WithOrder -and -not $FilesDir) { $c.CdRight.Visibility = 'Collapsed'; $c.CdRightCol.Width = [System.Windows.GridLength]::new(0); $w.Width = 600 }
    $c.CdConsole.IsChecked = $Console; $c.CdNoWait.IsChecked = $NoWait
    foreach ($row in @($script:Tables.Apps.Rows | Where-Object { [string]$_.Id })) {
        foreach ($cbx in $c.CdOrdBeforeApp, $c.CdOrdAfterApp) { $it = New-Object System.Windows.Controls.ComboBoxItem; $it.Content = $(if ([string]$row.Name) { [string]$row.Name } else { [string]$row.Id }); $it.Tag = [string]$row.Id; [void]$cbx.Items.Add($it) }
    }
    $selApp = { param($cbx, $id) foreach ($it in $cbx.Items) { if ($it.Tag -eq $id) { $cbx.SelectedItem = $it } } }
    if ($Order -like 'before:*' -and $Order -ne 'before:all') { $c.CdOrdBefore.IsChecked = $true; & $selApp $c.CdOrdBeforeApp $Order.Substring(7) }
    elseif ($Order -like 'after:*') { $c.CdOrdAfter.IsChecked = $true; & $selApp $c.CdOrdAfterApp $Order.Substring(6) }
    elseif ($Order -eq 'before:all') { $c.CdOrdStart.IsChecked = $true }
    else { $c.CdOrdEnd.IsChecked = $true }
    if (-not $c.CdOrdBeforeApp.Items.Count) { $c.CdOrdBefore.IsEnabled = $false; $c.CdOrdAfter.IsEnabled = $false }
    $getOrder = {
        if (-not $WithOrder) { return '' }
        if ($c.CdOrdStart.IsChecked) { return 'before:all' }
        if ($c.CdOrdBefore.IsChecked -and $c.CdOrdBeforeApp.SelectedItem) { return 'before:' + $c.CdOrdBeforeApp.SelectedItem.Tag }
        if ($c.CdOrdAfter.IsChecked -and $c.CdOrdAfterApp.SelectedItem) { return 'after:' + $c.CdOrdAfterApp.SelectedItem.Tag }
        ''
    }.GetNewClosure()
    Convert-StudioUiLanguage $w
    $build = {
        if ($c.CdAlways.IsChecked) { return '' }
        if ($c.CdAdv.IsChecked) { return $c.CdExpr.Text.Trim() }
        ConvertTo-StudioCondition @{
            Join = $(if ($c.CdJoinOr.IsChecked) { 'or' } else { 'and' }); AppsAll = [bool]$c.CdAppsAll.IsChecked
            Apps =$(if ($c.CdAppsOn.IsChecked) { @($c.CdApps.Items | Where-Object { $_ -is [System.Windows.Controls.CheckBox] -and $_.IsChecked } | ForEach-Object { [string]$_.Content }) } else { @() })
            Manufacturer = $(if ($c.CdManOn.IsChecked) { $c.CdMan.Text.Trim() } else { '' })
            Model = $(if ($c.CdModOn.IsChecked) { $c.CdMod.Text.Trim() } else { '' })
            Name = $(if ($c.CdNameOn.IsChecked) { $c.CdName.Text.Trim() } else { '' })
        }
    }.GetNewClosure()
    $refresh = {
        # Senza "Solo se" la parte sotto e' bloccata (e sbiadita): non si puo' spuntare nulla per sbaglio
        $on = [bool]$c.CdIf.IsChecked; $c.CdIfPanel.IsEnabled = $on; $c.CdIfPanel.Opacity = $(if ($on) { 1 } else { 0.45 })
        foreach ($it in $c.CdApps.Items) { if ($it -is [System.Windows.Controls.CheckBox]) { $it.IsEnabled = $on } }
        $c.CdExpr.IsEnabled = [bool]$c.CdAdv.IsChecked
        $nApps = @($c.CdApps.Items | Where-Object { $_ -is [System.Windows.Controls.CheckBox] -and $_.IsChecked }).Count
        $c.CdAppsAny.IsEnabled = $on -and $nApps -gt 1; $c.CdAppsAll.IsEnabled = $on -and $nApps -gt 1
        $e = & $build
        if ($c.CdIf.IsChecked -and -not $e) { $c.CdPreview.Text = Tr 'Spunta almeno una condizione (o scegli Sempre).' }
        else { $c.CdPreview.Text = (Tr 'Verra'' eseguito: {0}') -f (Get-StudioConditionText $e) + $(if ($WithOrder) { ', ' + (Get-StudioOrderText (& $getOrder)) } else { '' }) }
    }.GetNewClosure()
    foreach ($rb in 'CdAlways', 'CdIf', 'CdAdv', 'CdJoinAnd', 'CdJoinOr', 'CdAppsAny', 'CdAppsAll') { $c[$rb].Add_Checked($refresh) }
    foreach ($cb in 'CdAppsOn', 'CdManOn', 'CdModOn', 'CdNameOn') { $c[$cb].Add_Checked($refresh); $c[$cb].Add_Unchecked($refresh) }
    foreach ($cb in @($c.CdApps.Items | Where-Object { $_ -is [System.Windows.Controls.CheckBox] })) { $cb.Add_Checked($refresh); $cb.Add_Unchecked($refresh) }
    # scrivere nei campi spunta la loro casella
    $c.CdMan.AddHandler([System.Windows.Controls.Primitives.TextBoxBase]::TextChangedEvent, [System.Windows.RoutedEventHandler]{ if ($c.CdMan.Text) { $c.CdManOn.IsChecked = $true }; & $refresh }.GetNewClosure())
    $c.CdMod.Add_TextChanged({ if ($c.CdMod.Text) { $c.CdModOn.IsChecked = $true }; & $refresh }.GetNewClosure())
    $c.CdName.Add_TextChanged({ if ($c.CdName.Text) { $c.CdNameOn.IsChecked = $true }; & $refresh }.GetNewClosure())
    $c.CdExpr.Add_TextChanged($refresh)
    foreach ($rb in 'CdOrdEnd', 'CdOrdStart', 'CdOrdBefore', 'CdOrdAfter') { $c[$rb].Add_Checked($refresh) }
    $c.CdOrdBeforeApp.Add_SelectionChanged({ $c.CdOrdBefore.IsChecked = $true; & $refresh }.GetNewClosure())
    $c.CdOrdAfterApp.Add_SelectionChanged({ $c.CdOrdAfter.IsChecked = $true; & $refresh }.GetNewClosure())
    $c.CdApps.Add_PreviewMouseLeftButtonUp({ if (@($c.CdApps.Items | Where-Object { $_ -is [System.Windows.Controls.CheckBox] -and $_.IsChecked }).Count) { $c.CdAppsOn.IsChecked = $true } }.GetNewClosure())
    $res = @{ Value = $null }
    $c.CdOk.Add_Click({
        $e = & $build
        if ($c.CdIf.IsChecked -and -not $e) { [void][System.Windows.MessageBox]::Show($w, (Tr 'Spunta almeno una condizione (o scegli Sempre).'), 'DeployBench'); return }
        if ($e) { try { [void][scriptblock]::Create($e) } catch { [void][System.Windows.MessageBox]::Show($w, ((Tr 'Espressione non valida: {0}') -f $_.Exception.Message), 'DeployBench'); return } }
        if (($c.CdOrdBefore.IsChecked -and -not $c.CdOrdBeforeApp.SelectedItem) -or ($c.CdOrdAfter.IsChecked -and -not $c.CdOrdAfterApp.SelectedItem)) { [void][System.Windows.MessageBox]::Show($w, (Tr "Scegli l'app nel menu accanto."), 'DeployBench'); return }
        if ($FilesDir -and ($att.Count -or (Test-Path -LiteralPath $FilesDir))) {
            try {
                New-Item -ItemType Directory -Force $FilesDir | Out-Null
                foreach ($f in @(Get-ChildItem -LiteralPath $FilesDir -File -ErrorAction SilentlyContinue)) { if (-not @($att | Where-Object { $_.Name -eq $f.Name -and -not $_.Src }).Count) { Remove-Item -LiteralPath $f.FullName -Force } }
                foreach ($a in @($att | Where-Object { $_.Src })) { Copy-Item -LiteralPath $a.Src (Join-Path $FilesDir $a.Name) -Force }
                if (-not @(Get-ChildItem -LiteralPath $FilesDir -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $FilesDir -Force }
                $pa = Split-Path $FilesDir -Parent; if ((Test-Path -LiteralPath $pa) -and -not @(Get-ChildItem -LiteralPath $pa -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $pa -Force }
            } catch { [void][System.Windows.MessageBox]::Show($w, ((Tr 'Allegati non copiati: {0}') -f $_.Exception.Message), 'DeployBench'); return }
        }
        $res.Value = [pscustomobject]@{ Condition = $e; Order = (& $getOrder); Console = [bool]$c.CdConsole.IsChecked; NoWait = [bool]$c.CdNoWait.IsChecked }; $w.DialogResult = $true
    }.GetNewClosure())
    & $refresh
    if ($w.ShowDialog()) { return $res.Value }
    $null
}

# Condizioni degli script della pagina Script (solo fasi dopo il wizard: SetupComplete e Desktop)
function Get-ScriptCondition([string]$Key, [string]$Map = 'ScriptConditions') {
    $h = $script:Project[$Map]
    if ($h -is [System.Collections.IDictionary] -and $h.Contains($Key)) { return [string]$h[$Key] }
    ''
}
function Set-ScriptCondition([string]$Key, [string]$Value, [string]$Map = 'ScriptConditions') {
    if ($script:Project[$Map] -isnot [System.Collections.IDictionary]) { $script:Project[$Map] = [ordered]@{} }
    if ($Value) { $script:Project[$Map][$Key] = $Value } elseif ($script:Project[$Map].Contains($Key)) { $script:Project[$Map].Remove($Key) }
}
foreach ($ph in 'SetupComplete', 'Desktop') {
    $UI["ScCond$ph"].Tag = $ph
    $UI["ScCond$ph"].Add_Click({ $ph = [string]$this.Tag
        if (-not $script:Project) { return }
        $p = Get-ScriptSelected $ph
        if (-not $p) { Show-Msg 'Seleziona prima uno script nella tabella, poi premi Condizione...' | Out-Null; return }
        $k = Get-ScriptKey $ph $p
        $v = Show-ConditionDialog (Split-Path $p -Leaf) (Get-ScriptCondition $k) (Get-ScriptCondition $k 'ScriptOrder') -WithOrder:($ph -eq 'Desktop') -Console:(-not (Get-ScriptCondition $k 'ScriptNoConsole')) -FilesDir $(if ($ph -in 'SetupComplete', 'Desktop') { Get-ScriptFilesDir $ph $p } else { '' }) -NoWait:([bool](Get-ScriptCondition $k 'ScriptNoWait'))
        if ($null -ne $v) { Set-ScriptCondition $k $v.Condition; if ($ph -eq 'Desktop') { Set-ScriptCondition $k $v.Order 'ScriptOrder'; Set-ScriptCondition $k $(if ($v.Console) { '' } else { '1' }) 'ScriptNoConsole'; Set-ScriptCondition $k $(if ($v.NoWait) { '1' } else { '' }) 'ScriptNoWait' }; Update-ScriptGrid $ph; Select-ScriptRow $ph $p }
    })
}
# Prova in Sandbox di uno script SetupComplete/Desktop: prima si scelgono le app da installare (spuntate quelle che la
# condizione o il momento "subito dopo..." citano), poi tutto gira come nel deploy
function Select-StudioSandboxApps([string]$What, [string]$Condition, [string]$Order, [string]$Phase) {
    $rows = @($script:Tables.Apps.Rows | Where-Object { $_.RowState -ne 'Deleted' -and [string]$_['Name'] })
    $w = [Windows.Markup.XamlReader]::Parse(@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DeployBench" Width="520" Height="520" WindowStartupLocation="CenterOwner" ResizeMode="CanResizeWithGrip" ShowInTaskbar="False" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="14">
    <TextBlock x:Name="SaTitle" DockPanel.Dock="Top" Style="{DynamicResource DialogTitle}"/>
    <TextBlock x:Name="SaHelp" DockPanel.Dock="Top" Margin="0,6,0,8" Style="{DynamicResource DialogHint}"/>
    <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
      <Button x:Name="SaOk" MinWidth="150" Padding="10,3" Margin="0,0,8,0"/>
      <Button x:Name="SaCancel" MinWidth="90" Padding="10,3" IsCancel="True"/>
    </StackPanel>
    <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,6,0,0">
      <Button x:Name="SaNone" Padding="10,2"/>
    </StackPanel>
    <Border BorderBrush="{DynamicResource BrBorder}" BorderThickness="1" CornerRadius="4"><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="SaList" Margin="6"/></ScrollViewer></Border>
  </DockPanel>
</Window>
'@)
    try { $w.Owner = $Win } catch {}
    $c = @{}; foreach ($n in 'SaTitle', 'SaHelp', 'SaOk', 'SaCancel', 'SaNone', 'SaList') { $c[$n] = $w.FindName($n) }
    Set-StudioDialogStyle $w $c.SaOk
    $c.SaTitle.Text = (Tr 'Prova in Sandbox: {0}') -f $What
    $c.SaHelp.Text = if ($Phase -eq 'SetupComplete') { Tr "Quali app installare nella Sandbox? Come nel deploy lo script gira prima, come SYSTEM, poi si installano le app; per la condizione valgono come scelte nel wizard. Gia' spuntate: quelle che la condizione cita." }
                     else { Tr "Quali app installare prima dello script? Si installano nell'ordine della pagina Applicazioni, poi lo script gira come nel deploy. Gia' spuntate: quelle che la condizione o il momento dello script citano." }
    $c.SaOk.Content = Tr 'Avvia la Sandbox'; $c.SaCancel.Content = Tr 'Annulla'; $c.SaNone.Content = Tr 'Nessuna'
    $cond = [string]$Condition; $after = if ($Order -like 'after:*') { $Order.Substring(6) } else { '' }
    $boxes = @(); foreach ($r in $rows) {
        $id = [string]$r['Id']; $nm = [string]$r['Name']
        $hit = ($id -and ($after -eq $id -or $cond -match ("['""]" + [regex]::Escape($id) + "['""]"))) -or ($nm -and $cond -match ("['""]" + [regex]::Escape($nm) + "['""]"))
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = $(if ([string]$r['Group']) { "$nm  ($([string]$r['Group']))" } else { $nm }); $cb.Tag = $r; $cb.IsChecked = [bool]$hit; $cb.Margin = '0,2,0,2'
        [void]$c.SaList.Children.Add($cb); $boxes += $cb
    }
    if (-not $boxes.Count) { $t = New-Object System.Windows.Controls.TextBlock; $t.Text = Tr 'Il progetto non ha app: si prova solo lo script.'; $t.Foreground = $Win.FindResource('BrMuted'); [void]$c.SaList.Children.Add($t) }
    $c.SaNone.Add_Click({ foreach ($b in $boxes) { $b.IsChecked = $false } }.GetNewClosure())
    $res = @{ Ok = $false }
    $c.SaOk.Add_Click({ $res.Ok = $true; $w.DialogResult = $true }.GetNewClosure())
    [void]$w.ShowDialog()
    if (-not $res.Ok) { return $null }
    , @($boxes | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
}
foreach ($ph in 'SetupComplete', 'Desktop') {
    $UI["ScTest$ph"].Tag = $ph
    $UI["ScTest$ph"].Add_Click({ $ph = [string]$this.Tag
        if (-not $script:Project) { return }
        $p = Get-ScriptSelected $ph
        if (-not $p) { Show-Msg 'Seleziona prima uno script nella tabella, poi premi Prova in Sandbox.' | Out-Null; return }
        $name = Split-Path $p -Leaf
        $f = Resolve-StudioPath $script:Project $p
        if (-not (Test-Path -LiteralPath $f)) { $off = Join-Path (Get-ScriptDir $ph) ($name + '.off'); if (Test-Path -LiteralPath $off) { $f = $off } }
        if (-not (Test-Path -LiteralPath $f)) { Show-Msg ((Tr 'File non trovato: {0}') -f $f) 'Warning' | Out-Null; return }
        if (-not (Test-StudioSandboxReady)) { return }
        $k = Get-ScriptKey $ph $p
        $order = if ($ph -eq 'Desktop') { Get-ScriptCondition $k 'ScriptOrder' } else { '' }
        $rows = Select-StudioSandboxApps $name (Get-ScriptCondition $k) $order $ph
        if ($null -eq $rows) { return }
        Start-StudioSandbox $rows @{ Phase = $ph; Path = $f; Name = $name; Condition = (Get-ScriptCondition $k); Order = $order
                                     Console = -not (Get-ScriptCondition $k 'ScriptNoConsole'); NoWait = ($ph -eq 'Desktop' -and [bool](Get-ScriptCondition $k 'ScriptNoWait')); FilesDir = (Get-ScriptFilesDir $ph $p) }
    })
}
# Supporti
$UI.BuBuild.Add_Click({ Start-Action 'Build' 'Build completa' @{ Template = [bool]$UI.BuTemplate.IsChecked; Workspace = [bool]$UI.BuWorkspace.IsChecked; ISO = [bool]$UI.BuIso.IsChecked } })
$UI.BuIsoOnly.Add_Click({ if (-not (Test-Path "$($script:Project.Workspace)\Media\sources\boot.wim")) { Show-Msg "Il workspace non ha ancora l'immagine di avvio: esegui prima la build." 'Warning' | Out-Null; return }; Start-Action 'NewISO' 'Crea ISO' })
$UI.BuOpenIso.Add_Click({ $iso = Get-ChildItem "$($script:Project.Workspace)\*.iso" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($iso) { Start-Process explorer.exe "/select,`"$($iso.FullName)`"" } else { Show-Msg "Nessuna ISO nel workspace: crea prima l'ISO." 'Warning' | Out-Null } })
$UI.BuRufus.Add_Click({ Start-Process 'https://rufus.ie' })
$UI.VmNew.Add_Click({ if (-not (Get-ChildItem "$($script:Project.Workspace)\*.iso" -ErrorAction SilentlyContinue)) { Show-Msg "Nessuna ISO nel workspace: crea prima l'ISO (Build con 'Crea anche l'ISO' o Crea solo ISO)." 'Warning' | Out-Null; return }; if (-not (Get-Command New-VM -ErrorAction SilentlyContinue)) { Show-Msg "Hyper-V non e' installato su questo PC (Prerequisiti)." 'Warning' | Out-Null; return }; if (-not $script:Project.Media.NoPromptIso) { Show-Msg "La VM di test usa la ISO _NoPrompt: attiva 'Crea anche la seconda ISO _NoPrompt' e ricrea l'ISO." 'Warning' | Out-Null; return }; Start-Action 'NewVM' 'Crea VM di test' })

# Strumenti avanzati
$UI.TlIpuRun.Add_Click({ if (Confirm-Msg "Avviare l'aggiornamento sul posto di QUESTO PC a $($UI.TlIpuName.Text)?") { Start-Action 'IPU' 'Aggiornamento sul posto' -NoSync } })
$UI.TlIpuSave.Add_Click({ Invoke-Safe { Export-Bindings; Save-ToolScript 'Invoke-OSDCloudIPU.ps1' (Get-StudioJobBody 'IPU' $script:Project @{}) } })
$UI.TlWimRun.Add_Click({ Start-Action 'OSWim' 'Crea supporto Windows' -NoSync })
$UI.TlReRun.Add_Click({ if (Confirm-Msg "OSDCloudRE riduce la partizione di Windows di QUESTO PC e aggiunge una voce al menu di avvio.`n`nContinuare?") { Start-Action 'OSDCloudRE' 'Installa OSDCloudRE' -NoSync } })
$UI.TlReSave.Add_Click({ Invoke-Safe {
    Export-Bindings
    Show-Msg "Lo script cerca l'ISO nel percorso del workspace. Sull'altro PC copia l'ISO nello stesso percorso oppure modifica la variabile `$iso in cima allo script." | Out-Null
    Save-ToolScript 'Install-OSDCloudRE.ps1' (Get-StudioREScript $script:Project)
} })
$UI.TlReAzRun.Add_Click({ if (Confirm-Msg "OSDCloudRE da Azure: accesso ad Azure, poi la partizione di Windows di QUESTO PC viene ridotta e viene aggiunta una voce al menu di avvio.`n`nContinuare?") { Start-Action 'OSDCloudREAzure' 'Installa OSDCloudRE da Azure' -NoSync } })
$UI.TlReAzSave.Add_Click({ Invoke-Safe { Export-Bindings; Save-ToolScript 'Start-OSDCloudREAzure.ps1' (Get-StudioJobBody 'OSDCloudREAzure' $script:Project @{}) } })
$UI.TlOdtEnable.Add_Click({ Start-Action 'EnableODT' 'Abilita ODT' -NoSync })
$UI.TlOdtOpen.Add_Click({ $d = Join-Path $script:Project.Workspace 'ODT'; New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe $d })
$UI.TlOdtAdd.Add_Click({ Invoke-Safe {
    $f = Select-File 'Configurazione ODT|*.xml'; if (-not $f) { return }
    $odt = Join-Path $script:Project.Workspace 'ODT'
    $ch = @(Get-ChildItem "$odt\*\*" -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($odt.Length + 1) })
    $def = if ($ch.Count) { $ch[0] } else { 'O365ProPlusRetail\Current' }
    $sub = Read-Input "Cartella prodotto\canale in ODT (esistenti: $($ch -join ', '))" $def
    if (-not $sub) { return }
    New-Item -ItemType Directory -Force (Join-Path $odt $sub) | Out-Null
    Copy-Item $f (Join-Path $odt $sub) -Force
    Write-Activity "Configurazione Office copiata in ODT\$sub"; Update-ToolsView
} })
$UI.TlMdtRun.Add_Click({ Start-Action 'MDTDrivers' 'Importa driver WinPE in MDT' -NoSync })
$UI.TlAzTools.Add_Click({ Start-Action 'AzureTools' 'Installa strumenti Azure' -NoSync })
$UI.TlAzConfig.Add_Click({ Start-Action 'AzureConfig' 'Crea infrastruttura Azure' -NoSync })
$UI.TlAzTech.Add_Click({ if (-not $script:Project.Tools.Azure.TechUser -and -not ($script:Bound | Where-Object { $_.Tag -eq 's:Tools.Azure.TechUser' }).Text) { Show-Msg 'Indica prima l''utente tecnico.' | Out-Null; return }; Start-Action 'AzureTech' 'ID tecnico Azure' -NoSync })
$UI.TlAdkUse.Add_Click({ if (Confirm-Msg "Sostituire il winpe.wim dell'ADK (amd64) con il boot.wim del workspace?`n`nViene fatto un backup e si puo' ripristinare.") { Start-Action 'ADKBootWim' "Usa boot.wim di OSDCloud nell'ADK" -NoOSD -NoSync } })
$UI.TlAdkRestore.Add_Click({ if (Confirm-Msg "Ripristinare il WinPE originale dell'ADK dal backup?") { Start-Action 'ADKRestore' "Ripristina WinPE dell'ADK" -NoOSD -NoSync } })
$UI.TlCsBrowse.Add_Click({ $f = Select-File 'Script PowerShell|*.ps1'; if ($f) { ($script:Bound | Where-Object { $_.Tag -eq 's:Tools.CloudSecret.File' }).Text = $f } })
$UI.TlCsSet.Add_Click({ Invoke-Safe {
    Export-Bindings; $cs = $script:Project.Tools.CloudSecret
    if (-not $cs.VaultName -or -not $cs.Name -or -not (Test-Path ([string]$cs.File))) { Show-Msg 'Indica Key Vault, nome del segreto e uno script esistente.' 'Warning' | Out-Null; return }
    Start-Action 'SetCloudSecret' 'Carica script in Key Vault' -NoSync
} })
$UI.MnuShortcut.Add_Click({ Invoke-Safe { $r = New-StudioShortcuts; Write-Activity "Collegamenti creati: $($r -join '; ')"; Show-Msg "Collegamenti creati:`n$($r -join "`n")" | Out-Null } })
$UI.MnuGuide.Add_Click({ Open-Guide })
foreach ($pair in @(@('TlTsCopy', 'TlTsCmd'), @('TlLiveCopy', 'TlLiveCmd'))) {
    $UI[$pair[0]].Add_Click({ $t = [string]$UI[$this.Tag].Text; if ($t) { [System.Windows.Clipboard]::SetText($t); Write-Activity "Copiato: $t" } })
    $UI[$pair[0]].Tag = $pair[1]
}

# ---------------------------------------------------------------- Stile Deployment Workbench: azioni, cronologia, barra strumenti
# Azioni della pagina (riquadro a destra e menu Azione): pulsanti esistenti della pagina, nell'ordine
$PageActions = @{
    PgOverview  = @('PrInstall', 'PrRefresh', 'OvValidate', 'OvRefresh', 'OvBuild')
    PgTemplate  = @('TplCreate', 'TplUse', 'TplRefresh')
    PgWorkspace = @('WsCreate', 'WsOpen', 'WsRefresh')
    PgWinPE     = @('PeApply', 'PePreview')
    PgOS        = @('OsImpIso', 'OsImpWim', 'OsImpScan', 'OsRemoveBroken', 'OsOffDownload')
    PgDrivers   = @('DrvLoad', 'DrvThisPC', 'DrvDownload', 'DrvImport', 'DrvExport', 'DrvScan')
    PgApps      = @('AppAdd', 'AppNew', 'AppScriptNew', 'AppRemove', 'AppImport', 'AppCheck')
    PgTS        = @('TsNew', 'TsCopy', 'TsRemove', 'TsStepAdd', 'TsStepScript')
    PgProfiles  = @('ProfNew', 'ProfPickApps', 'ProfPickDrivers', 'ProfRemove')
    PgRules     = @('RuUnattend')
    PgAutopilot = @('ApAdd', 'PpAdd')
    PgDomain    = @('DjProvision', 'DjOpen', 'UsCopy')
    PgShare     = @('ShPublish', 'ShOpen', 'ShWds')
    PgMedia     = @('BuBuild', 'BuIsoOnly', 'BuOpenIso', 'VmNew', 'BuScript')
    PgUtility   = @('ToolNew', 'ToolAdd', 'ToolOpen')
}
$GlobalActions = [ordered]@{ 'Salva' = 'TbSave'; 'Verifica progetto' = 'TbValidate'; 'Build completa' = 'TbBuild'; 'Aggiorna' = 'TbRefresh'; 'Guida' = 'TbHelp' }

function Invoke-UIButton($b) { if ($b -and $b.IsEnabled) { $b.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) } }
function Get-ButtonText($b) { $c = $b.Content; if ($c -is [string]) { return ($c -replace '_', '') }; if ($b.ToolTip -is [string]) { return $b.ToolTip }; '' }

function Update-Actions([string]$Page) {
    $UI.ActPanel.Children.Clear(); $UI.MnuAction.Items.Clear()
    $add = {
        param([string]$Header, $Items)
        $h = New-Object System.Windows.Controls.TextBlock; $h.Text = $Header; $h.FontWeight = 'SemiBold'; $h.Margin = '8,8,4,2'; $h.TextWrapping = 'Wrap'
        [void]$UI.ActPanel.Children.Add($h)
        foreach ($it in $Items) {
            $lnk = New-Object System.Windows.Controls.Button; $lnk.Style = $Win.FindResource('ActLink'); $lnk.Tag = $it.Name
            $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = $it.Text; $tb.TextWrapping = 'Wrap'; $lnk.Content = $tb
            $lnk.Add_Click({ Invoke-UIButton $UI[[string]$this.Tag] })
            [void]$UI.ActPanel.Children.Add($lnk)
            $mi = New-Object System.Windows.Controls.MenuItem; $mi.Header = $it.Text; $mi.Tag = $it.Name
            $mi.Add_Click({ Invoke-UIButton $UI[[string]$this.Tag] })
            [void]$UI.MnuAction.Items.Add($mi)
        }
    }
    $items = @(foreach ($n in @($PageActions[$Page] | Where-Object { $_ })) { $b = $UI[$n]; if ($b -and $b.Visibility -eq 'Visible') { [pscustomobject]@{ Name = $n; Text = (Get-ButtonText $b) } } })
    if ($items.Count) {
        $title = if ($PageTitles[$Page]) { Tr $PageTitles[$Page] } else { 'DeployBench' }
        & $add $title $items
        [void]$UI.MnuAction.Items.Add((New-Object System.Windows.Controls.Separator))
    }
    if ($script:Project) { & $add (Tr 'Progetto') @(foreach ($k in $GlobalActions.Keys) { [pscustomobject]@{ Name = $GlobalActions[$k]; Text = (Tr $k) } }) }
    $UI.MnuAction.IsEnabled = ($UI.MnuAction.Items.Count -gt 0)
}

# Cronologia di navigazione (Indietro/Avanti) e selezione del nodo nell'albero
$script:History = New-Object System.Collections.ArrayList; $script:HistoryPos = -1; $script:NavLock = $false
function Select-NavNode([string]$Page) {
    $stack = New-Object System.Collections.Stack; foreach ($i in $UI.Nav.Items) { $stack.Push($i) }
    while ($stack.Count) { $i = $stack.Pop(); if ([string]$i.Tag -eq $Page) { $script:NavLock = $true; try { $i.IsSelected = $true; $i.BringIntoView() } finally { $script:NavLock = $false }; return }; foreach ($c in $i.Items) { $stack.Push($c) } }
}
function Move-History([int]$Delta) {
    if ($script:Wizard) { return }   # durante la procedura guidata si va avanti e indietro con i suoi pulsanti
    $n = $script:HistoryPos + $Delta
    if ($n -lt 0 -or $n -ge $script:History.Count) { return }
    $script:HistoryPos = $n; $script:FromHistory = $true
    try { Show-Page $script:History[$n] } finally { $script:FromHistory = $false }
}
$UI.TbBack.Add_Click({ Move-History -1 })
$UI.TbFwd.Add_Click({ Move-History 1 })
$UI.TbRefresh.Add_Click({ if ($script:Project) { Invoke-Safe { Export-Bindings; Update-Page $script:CurrentPage; Update-Actions $script:CurrentPage } } })
$UI.TbSave.Add_Click({ Invoke-Safe { Save-ProjectAndSync } })
$UI.TbValidate.Add_Click({ $UI.MnuValidate.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.MenuItem]::ClickEvent))) })
$UI.TbBuild.Add_Click({ if ($script:Project) { Show-Page 'PgMedia'; Invoke-UIButton $UI.BuBuild } })
$UI.TbHelp.Add_Click({ Open-Guide })
$UI.MnuViewRefresh.Add_Click({ Invoke-UIButton $UI.TbRefresh })
$UI.MnuViewActions.Add_Click({ $UI.ActCol.Width = New-Object System.Windows.GridLength $(if ($UI.MnuViewActions.IsChecked) { 210 } else { 0 }) })
$UI.MnuViewActivity.Add_Click({ if ([bool]$UI.MnuViewActivity.IsChecked -ne ($UI.LogRow.Height.Value -gt 30)) { Invoke-UIButton $UI.JobToggle } })

# ---------------------------------------------------------------- Sistemi operativi importati
function Get-NextId([string]$Table, [string]$Prefix) {
    $ids = @($script:Tables[$Table].Rows | Where-Object { $_.RowState -ne 'Deleted' } | ForEach-Object { [string]$_['Id'] })
    # Id di un Windows rimosso ma ancora scritto in una sequenza: non si riusa, la sequenza installerebbe un altro Windows
    if ($Table -eq 'OperatingSystems') { $ids += @($script:Tables.TaskSequences.Rows | Where-Object { $_.RowState -ne 'Deleted' } | ForEach-Object { [string]$_['OS'] }) }
    $n = 1; while ($ids -contains "$Prefix$n") { $n++ }; "$Prefix$n"
}
function Get-WsRelative([string]$Path) {
    $ws = $script:Project.Workspace.TrimEnd('\') + '\'
    if ($Path.StartsWith($ws, [StringComparison]::OrdinalIgnoreCase)) { return $Path.Substring($ws.Length) }
    $null
}
function Add-OSImages([string[]]$Files) {
    $added = 0
    foreach ($f in $Files) {
        $rel = Get-WsRelative $f; if (-not $rel) { continue }
        try { $imgs = @(Get-WindowsImage -ImagePath $f -ErrorAction Stop) }
        catch { Write-Activity ((Tr 'File Windows illeggibile, saltato: {0}') -f $f); continue }
        foreach ($i in $imgs) {
            if ($script:Tables.OperatingSystems.Select("File = '$($rel.Replace("'", "''"))' AND Index = $($i.ImageIndex)").Count) { continue }
            $ver = ''; try { $ver = [string](Get-WindowsImage -ImagePath $f -Index $i.ImageIndex -ErrorAction Stop).Version } catch {}
            Add-TableRow 'OperatingSystems' @{ Id = (Get-NextId 'OperatingSystems' 'OS'); Name = $i.ImageName; File = $rel; Index = [int]$i.ImageIndex; ImageName = $i.ImageName; Version = $ver; Server = ($i.ImageName -match 'Server'); Active = $true }
            $added++
        }
    }
    Write-Activity "Sistemi operativi aggiunti: $added"
    Update-TsColumns
    Update-OsState
}
function Get-SafeName([string]$s) { ($s -replace '[^A-Za-z0-9 ._-]', '' -replace '\s+', ' ').Trim() }
$UI.OsImpIso.Add_Click({ Invoke-Safe {
    $iso = Select-File 'Immagine ISO|*.iso' -Title 'ISO di Windows o Windows Server'
    if (-not $iso) { return }
    $name = Get-SafeName (Read-Input 'Nome della cartella in OS (es. Server 2025):' ([IO.Path]::GetFileNameWithoutExtension($iso)))
    if (-not $name) { return }
    $script:PendingOsScan = $true
    Start-Action 'ImportOS' "Importa sistema operativo $name" @{ Iso = $iso; Folder = "OS\$name" } -NoOSD -NoSync
} })
$UI.OsImpWim.Add_Click({ Invoke-Safe {
    $f = Select-File 'Immagine Windows|*.wim;*.esd' -Title 'install.wim, install.esd o WIM catturato'
    if (-not $f) { return }
    if (Get-WsRelative $f) { Add-OSImages @($f); return }
    $name = Get-SafeName (Read-Input 'Nome della cartella in OS:' ([IO.Path]::GetFileNameWithoutExtension($f)))
    if (-not $name) { return }
    $script:PendingOsScan = $true
    Start-Action 'ImportOS' "Importa sistema operativo $name" @{ Source = $f; Folder = "OS\$name" } -NoOSD -NoSync
} })
$UI.OsRemove.Add_Click({ Invoke-Safe {
    Remove-OsFiles @($UI.OsGrid.SelectedItems | Where-Object { $_ -is [System.Data.DataRowView] } | ForEach-Object { [string]$_['File'] } | Select-Object -Unique)
} })
$UI.OsRemoveBroken.Add_Click({ Invoke-Safe {
    $bad = @(Get-StudioBrokenOs $script:Project.Workspace (Get-OsGridEntries))
    if (-not $bad.Count) { Show-Msg "Nessun Windows mancante o danneggiato nell'elenco." | Out-Null; return }
    Remove-OsFiles @($bad | ForEach-Object { $_.File })
} })
$UI.OsImpScan.Add_Click({ Invoke-Safe {
    $files = @(Get-ChildItem (Join-Path $script:Project.Workspace 'OS') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Get-ChildItem $_.FullName -Include *.wim, *.esd -Recurse -File -ErrorAction SilentlyContinue } | ForEach-Object FullName)
    if (-not $files.Count) { Show-Msg "Nessun file .wim/.esd nelle sottocartelle di OS del workspace." | Out-Null; return }
    if (-not (Test-StudioAdmin)) { Show-Msg "Per leggere le edizioni serve eseguire DeployBench come amministratore." 'Warning' | Out-Null; return }
    Add-OSImages $files
} })

# ---------------------------------------------------------------- Sequenze di attivita' e profili
$UI.TsTypeCol.ItemsSource = @('Client', 'Server', 'Capture')
$UI.TsPhaseCol.ItemsSource = @('PreInstall', 'PostInstall', 'FirstBoot', 'Desktop')
$UI.TsStepTypeCol.ItemsSource = @('Script', 'Command')
function Update-TsColumns {
    if (-not $script:Tables.OperatingSystems) { return }
    $UI.TsOsCol.ItemsSource = @('project') + @($script:Tables.OperatingSystems.Rows | Where-Object { $_.RowState -ne 'Deleted' -and $_['Id'] } | ForEach-Object { [string]$_['Id'] })
    $prof = @($script:Tables.SelectionProfiles.Rows | Where-Object { $_.RowState -ne 'Deleted' -and $_['Name'] } | ForEach-Object { [string]$_['Name'] })
    $UI.TsAppsCol.ItemsSource = $prof; $UI.TsDrvCol.ItemsSource = $prof
}
function Get-SelectedTs { $rv = $UI.TsGrid.SelectedItem; if ($rv -is [System.Data.DataRowView]) { $rv } else { $null } }
function Update-StepFilter {
    $ts = Get-SelectedTs
    $id = if ($ts) { [string]$ts['Id'] } else { '\0' }
    $script:Tables.TaskSteps.DefaultView.RowFilter = "Ts = '$($id.Replace("'", "''"))'"
    $UI.TsStepsTitle.Text = if ($ts) { (Tr "Passi della sequenza selezionata") + ": $($ts['Name'])" } else { Tr "Passi della sequenza selezionata" }
    foreach ($b in 'TsStepAdd', 'TsStepScript') { $UI[$b].IsEnabled = [bool]$ts }
    # azioni sul passo e sulla sequenza: solo con una riga selezionata
    Update-StepButtons
    foreach ($b in 'TsCopy', 'TsRemove') { $UI[$b].IsEnabled = [bool]$ts }
}
function Update-StepButtons {
    $on = ($null -ne (Get-SelectedTs)) -and ($UI.TsStepGrid.SelectedItem -is [System.Data.DataRowView])
    foreach ($b in 'TsStepRemove', 'TsStepUp', 'TsStepDown', 'TsStepCond') { $UI[$b].IsEnabled = $on }
}
$UI.TsGrid.Add_SelectionChanged({ Invoke-Safe { Update-StepFilter } })
$UI.TsStepGrid.Add_SelectionChanged({ Update-StepButtons })
$UI.TsNew.Add_Click({ Invoke-Safe {
    $id = Get-NextId 'TaskSequences' 'TS'
    $pf = @($script:Project.SelectionProfiles | ForEach-Object { [string]$_.Name } | Where-Object { $_ })[0]; if (-not $pf) { $pf = Tr 'Tutto' }
    Add-TableRow 'TaskSequences' @{ Enabled = $true; Id = $id; Name = (Tr "Nuova sequenza $id"); Type = 'Client'; OS = 'project'; AppsProfile = $pf; DriversProfile = $pf }
    $UI.TsGrid.SelectedIndex = $UI.TsGrid.Items.Count - 1
} })
$UI.TsCopy.Add_Click({ Invoke-Safe {
    $ts = Get-SelectedTs; if (-not $ts) { return }
    $old = [string]$ts['Id']; $id = Get-NextId 'TaskSequences' 'TS'
    $h = @{}; foreach ($c in $TableDefs.TaskSequences.Cols.Keys) { $h[$c] = $ts[$c] }; $h.Id = $id; $h.Name = "$($ts['Name']) " + (Tr '(copia)')
    Add-TableRow 'TaskSequences' $h
    foreach ($r in @($script:Tables.TaskSteps.Select("Ts = '$($old.Replace("'", "''"))'"))) { $s = @{}; foreach ($c in $TableDefs.TaskSteps.Cols.Keys) { $s[$c] = $r[$c] }; $s.Ts = $id; Add-TableRow 'TaskSteps' $s }
    $UI.TsGrid.SelectedIndex = $UI.TsGrid.Items.Count - 1
} })
$UI.TsRemove.Add_Click({ Invoke-Safe {
    $ts = Get-SelectedTs; if (-not $ts) { return }
    if (-not (Confirm-Msg "Rimuovere la sequenza '$($ts['Name'])' e i suoi passi?")) { return }
    $id = [string]$ts['Id']
    foreach ($r in @($script:Tables.TaskSteps.Select("Ts = '$($id.Replace("'", "''"))'"))) { $r.Delete() }
    $script:Tables.TaskSteps.AcceptChanges()
    Remove-SelectedRows $UI.TsGrid
} })
$UI.TsStepAdd.Add_Click({ Invoke-Safe {
    $ts = Get-SelectedTs; if (-not $ts) { return }
    Add-TableRow 'TaskSteps' @{ Ts = [string]$ts['Id']; Enabled = $true; Name = (Tr 'Nuovo passo'); Phase = 'PostInstall'; Type = 'Command'; Value = '' }
} })
$UI.TsStepScript.Add_Click({ Invoke-Safe {
    $ts = Get-SelectedTs; if (-not $ts) { return }
    $files = Select-File 'Script|*.ps1;*.cmd;*.bat;*.exe' -Multi -Title 'Script da eseguire nella sequenza'
    if (-not $files) { return }
    $dir = Join-Path $script:Project.Workspace 'Config\Scripts\Steps'; New-Item -ItemType Directory -Force $dir | Out-Null
    foreach ($f in @($files)) {
        $leaf = Split-Path $f -Leaf
        if (-not (Get-WsRelative $f)) { Copy-Item $f (Join-Path $dir $leaf) -Force; $rel = "Config\Scripts\Steps\$leaf" } else { $rel = Get-WsRelative $f }
        Add-TableRow 'TaskSteps' @{ Ts = [string]$ts['Id']; Enabled = $true; Name = [IO.Path]::GetFileNameWithoutExtension($leaf); Phase = 'PostInstall'; Type = 'Script'; Value = $rel }
    }
} })
$UI.TsStepRemove.Add_Click({
    $n = @($UI.TsStepGrid.SelectedItems | Where-Object { $_ -is [System.Data.DataRowView] }).Count
    if ($n -and (Confirm-Msg ((Tr 'Rimuovere {0} passi dalla sequenza?') -f $n))) { Remove-SelectedRows $UI.TsStepGrid }
})
$UI.TsStepCond.Add_Click({
    $UI.TsStepGrid.CommitEdit() | Out-Null
    $rv = $UI.TsStepGrid.SelectedItem
    if ($rv -isnot [System.Data.DataRowView]) { Show-Msg 'Seleziona prima un passo nella tabella.' | Out-Null; return }
    $n = if ([string]$rv.Row.Name) { [string]$rv.Row.Name } else { [string]$rv.Row.Value }
    $v = Show-ConditionDialog $n ([string]$rv.Row.Condition)
    if ($null -ne $v) { $rv.Row.Condition = $v.Condition }
})
function Move-StepRow([int]$Delta) {
    $UI.TsStepGrid.CommitEdit() | Out-Null
    $v = $script:Tables.TaskSteps.DefaultView; $i = $UI.TsStepGrid.SelectedIndex; $j = $i + $Delta
    if ($i -lt 0 -or $j -lt 0 -or $j -ge $v.Count) { return }
    $a = $v[$i].Row.ItemArray; $v[$i].Row.ItemArray = $v[$j].Row.ItemArray; $v[$j].Row.ItemArray = $a
    $UI.TsStepGrid.SelectedIndex = $j
}
$UI.TsStepUp.Add_Click({ Invoke-Safe { Move-StepRow -1 } })
$UI.TsStepDown.Add_Click({ Invoke-Safe { Move-StepRow 1 } })

# Finestra di scelta multipla (profili di selezione)
function Select-FromList([string]$Title, [string[]]$Items, [string[]]$Checked) {
    $w = New-Object System.Windows.Window; $w.Title = Tr $Title; $w.Width = 420; $w.Height = 480; $w.Owner = $Win; $w.WindowStartupLocation = 'CenterOwner'; $w.FontFamily = 'Segoe UI'; $w.ShowInTaskbar = $false
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '14'
    $bar = New-Object System.Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = '0,8,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($bar, 'Bottom')
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'OK'; $ok.IsDefault = $true; $ok.MinWidth = 80; $ok.Margin = '0,0,6,0'; $ok.Add_Click({ $w.DialogResult = $true })
    $all = New-Object System.Windows.Controls.CheckBox; $all.Content = Tr 'Tutto (*)'; $all.Margin = '0,0,0,6'; [System.Windows.Controls.DockPanel]::SetDock($all, 'Top')
    $cancel = New-Object System.Windows.Controls.Button; $cancel.Content = Tr 'Annulla'; $cancel.IsCancel = $true; $cancel.MinWidth = 80
    [void]$bar.Children.Add($ok); [void]$bar.Children.Add($cancel)
    $lb = New-Object System.Windows.Controls.ListBox
    foreach ($i in $Items) { $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $i; $cb.IsChecked = (@($Checked) -contains $i); [void]$lb.Items.Add($cb) }
    $all.IsChecked = (@($Checked) -contains '*')
    [void]$dp.Children.Add($bar); [void]$dp.Children.Add($all); [void]$dp.Children.Add($lb); $w.Content = $dp
    $w.FontSize = 13; Set-StudioDialogStyle $w $ok
    if (-not $w.ShowDialog()) { return $null }
    if ($all.IsChecked) { return '*' }
    (@($lb.Items | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Content }) -join ';')
}
# Cartelle dei driver di un profilo: tutte, oppure quelle spuntate piu' quelle il cui nome segue una regola (*W10).
# Stesso formato di sempre (valori separati da ;) e stesso confronto del wizard (Test-StudioMatch).
# Restituisce il testo per la colonna Driver o $null se annullato
function Show-DriverProfileDialog([string]$Name, [string]$Current) {
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="DeployBench" Width="640" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="CanResize" ShowInTaskbar="False" FontFamily="Segoe UI" FontSize="13">
 <DockPanel>
 <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="18,10,18,14">
   <Button x:Name="DpOk" Content="OK" MinWidth="90" IsDefault="True" Margin="0,0,8,0"/>
   <Button x:Name="DpCancel" Content="Annulla" MinWidth="90" IsCancel="True"/>
 </StackPanel>
 <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="18,14,18,0">
  <TextBlock x:Name="DpTitle" Style="{DynamicResource DialogTitle}" Margin="0,0,0,12"/>
  <RadioButton x:Name="DpAll" GroupName="dp" Content="Tutte le cartelle" Margin="0,0,0,8"/>
  <RadioButton x:Name="DpSome" GroupName="dp" Content="Solo queste:" Margin="0,0,0,8"/>
  <StackPanel x:Name="DpPanel" Margin="22,0,0,10">
   <TextBlock Text="Spunta le cartelle una per una" FontWeight="SemiBold" Margin="0,0,0,4"/>
   <ListBox x:Name="DpList" Height="150"/>
   <TextBlock Text="e/o scrivi una regola sul nome" FontWeight="SemiBold" Margin="0,12,0,4"/>
   <TextBox x:Name="DpRule" FontFamily="Consolas"/>
   <TextBlock Style="{DynamicResource DialogHint}" Margin="0,6,0,6" Text="L'asterisco sta per qualsiasi testo. Piu' regole si separano con ; (punto e virgola). Esempi:"/>
   <Grid Margin="0,0,0,4">
    <Grid.ColumnDefinitions><ColumnDefinition Width="110"/><ColumnDefinition/></Grid.ColumnDefinitions>
    <Grid.RowDefinitions><RowDefinition/><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
    <TextBlock Text="*W10" FontFamily="Consolas"/><TextBlock Grid.Column="1" Style="{DynamicResource DialogHint}" Text="le cartelle con il nome che finisce con W10"/>
    <TextBlock Grid.Row="1" Text="*Latitude*" FontFamily="Consolas"/><TextBlock Grid.Row="1" Grid.Column="1" Style="{DynamicResource DialogHint}" Text="le cartelle che contengono Latitude"/>
    <TextBlock Grid.Row="2" Text="HP" FontFamily="Consolas"/><TextBlock Grid.Row="2" Grid.Column="1" Style="{DynamicResource DialogHint}" Text="tutte le cartelle di quel produttore"/>
   </Grid>
   <TextBlock Style="{DynamicResource DialogHint}" Margin="0,4,0,0" Text="Una cartella aggiunta in futuro entra da sola nel profilo se segue la regola; altrimenti va spuntata qui."/>
  </StackPanel>
  <Border Background="{DynamicResource BrAccentLight}" CornerRadius="4" Padding="10,8" Margin="0,4,0,0"><TextBlock x:Name="DpPreview" TextWrapping="Wrap"/></Border>
  <TextBlock Style="{DynamicResource DialogHint}" Margin="0,8,0,0" Text="Il profilo vale per le sequenze che lo usano: sceglilo in Sequenze di attivita', colonna Profilo driver."/>
 </StackPanel></ScrollViewer>
 </DockPanel>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $c = @{}; foreach ($n in 'DpTitle', 'DpAll', 'DpSome', 'DpPanel', 'DpList', 'DpRule', 'DpPreview', 'DpOk') { $c[$n] = $w.FindName($n) }
    Set-StudioDialogStyle $w $c.DpOk
    $w.Owner = $Win; $w.MaxHeight = [System.Windows.SystemParameters]::WorkArea.Height - 20
    Convert-StudioUiLanguage $w
    $c.DpTitle.Text = (Tr 'Driver del profilo: {0}') -f $Name
    $dirs = @(Get-StudioDriverFolders $script:Project.Workspace)
    $cur = @($Current -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    foreach ($d in $dirs) { $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $d; $cb.Tag = $d; $cb.IsChecked = ($cur -contains $d); [void]$c.DpList.Items.Add($cb) }
    if (-not $dirs.Count) { [void]$c.DpList.Items.Add((Tr 'Nessuna cartella nel progetto (pagina Driver).')) }
    # Quello che non e' una cartella presente (regole, produttori, cartelle tolte) resta visibile nella regola
    $c.DpRule.Text = @($cur | Where-Object { $_ -ne '*' -and $dirs -notcontains $_ }) -join '; '
    if (-not $cur.Count -or $cur -contains '*') { $c.DpAll.IsChecked = $true; $c.DpRule.Text = '' } else { $c.DpSome.IsChecked = $true }
    $build = {
        if ($c.DpAll.IsChecked) { return '*' }
        # ; separa i valori: in un nome di cartella diventa ? (un carattere qualsiasi)
        $l = @($c.DpList.Items | Where-Object { $_ -is [System.Windows.Controls.CheckBox] -and $_.IsChecked } | ForEach-Object { ([string]$_.Tag).Replace(';', '?') })
        $l += @($c.DpRule.Text -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        ($l | Select-Object -Unique) -join ';'
    }.GetNewClosure()
    $refresh = {
        $on = [bool]$c.DpSome.IsChecked; $c.DpPanel.IsEnabled = $on; $c.DpPanel.Opacity = $(if ($on) { 1 } else { 0.45 })
        $e = & $build
        $hit = @(if ($e) { $dirs | Where-Object { Test-StudioMatch $_ $e } })
        $c.DpPreview.Text = if (-not $e) { Tr 'Spunta almeno una cartella o scrivi una regola.' }
            elseif (-not $hit.Count) { Tr 'Nessuna cartella corrisponde: il wizard non proporra'' driver.' }
            else { ((Tr 'Il wizard vedra'' {0} cartelle su {1}:') -f $hit.Count, $dirs.Count) + "`n" + ((@($hit | Select-Object -First 8) | ForEach-Object { "  $_" }) -join "`n") + $(if ($hit.Count -gt 8) { "`n  ..." } else { '' }) }
    }.GetNewClosure()
    foreach ($rb in 'DpAll', 'DpSome') { $c[$rb].Add_Checked($refresh) }
    foreach ($cb in @($c.DpList.Items | Where-Object { $_ -is [System.Windows.Controls.CheckBox] })) { $cb.Add_Checked($refresh); $cb.Add_Unchecked($refresh) }
    $c.DpRule.Add_TextChanged($refresh)
    $c.DpOk.Add_Click({
        if (-not (& $build)) { [void][System.Windows.MessageBox]::Show($w, (Tr 'Spunta almeno una cartella o scrivi una regola.'), 'DeployBench'); return }
        $w.DialogResult = $true
    }.GetNewClosure())
    & $refresh
    if ($w.ShowDialog()) { return (& $build) }
    $null
}
function Get-SelectedProfile { $rv = $UI.ProfGrid.SelectedItem; if ($rv -is [System.Data.DataRowView]) { $rv } else { Show-Msg 'Seleziona prima un profilo.' | Out-Null; $null } }
$UI.ProfNew.Add_Click({ Invoke-Safe { Add-TableRow 'SelectionProfiles' @{ Name = (Tr "Profilo $($script:Tables.SelectionProfiles.Rows.Count + 1)"); Apps = '*'; Drivers = '*' }; Update-TsColumns } })
$UI.ProfRemove.Add_Click({
    $n = @($UI.ProfGrid.SelectedItems | Where-Object { $_ -is [System.Data.DataRowView] }).Count
    if ($n -and (Confirm-Msg ((Tr "Rimuovere {0} profili di selezione?`n`nLe sequenze di attivita' che li usano vanno aggiornate.") -f $n))) { Remove-SelectedRows $UI.ProfGrid; Update-TsColumns }
})
$UI.ProfPickApps.Add_Click({ Invoke-Safe {
    $p = Get-SelectedProfile; if (-not $p) { return }
    Export-Tables
    $ids = @($script:Project.Apps | Where-Object { $_ -and $_.Id } | ForEach-Object { [string]$_.Id })
    $r = Select-FromList "Applicazioni del profilo $($p['Name'])" $ids (([string]$p['Apps']) -split ';')
    if ($null -ne $r) { $p['Apps'] = $r }
} })
$UI.ProfPickDrivers.Add_Click({ Invoke-Safe {
    $p = Get-SelectedProfile; if (-not $p) { return }
    $UI.ProfGrid.CommitEdit() | Out-Null
    $r = Show-DriverProfileDialog ([string]$p['Name']) ([string]$p['Drivers'])
    if ($null -ne $r) { $p['Drivers'] = $r }
} })

# ---------------------------------------------------------------- Dominio, USMT, share
function Update-DomainView {
    $dir = Join-Path $script:Project.Workspace 'Config\DomainJoin'
    $f = @(Get-ChildItem $dir -Filter *.txt -ErrorAction SilentlyContinue | ForEach-Object BaseName)
    $UI.DjList.Text = if ($f.Count) { (Tr 'File di provisioning') + " ($($f.Count)): " + ($f -join ', ') } else { Tr 'Nessun file di provisioning in Config\DomainJoin.' }
    $ws = Join-Path $script:Project.Workspace 'Tools\USMT\amd64\scanstate.exe'
    $UI.UsState.Text = if (Test-Path $ws) { Tr "USMT presente nel workspace (Tools\USMT)." } elseif (Get-StudioUsmtSource) { Tr "USMT non ancora copiato: usa il pulsante (ADK trovato)." } else { Tr "USMT non trovato: installa il Windows ADK con 'User State Migration Tool'." }
}
$UI.DjProvision.Add_Click({ Invoke-Safe {
    Export-Bindings
    if (-not $script:Project.DomainJoin.Domain) { Show-Msg 'Indica il dominio.' 'Warning' | Out-Null; return }
    $names = @(([string]$UI.DjNames.Text) -split '[,;\s]+' | Where-Object { $_ -match '^[A-Za-z0-9-]{1,15}$' })
    if (-not $names.Count) { Show-Msg 'Indica uno o piu'' nomi PC validi (max 15 caratteri, lettere, numeri e trattino).' 'Warning' | Out-Null; return }
    Start-Action 'DomainProvision' "djoin /provision ($($names.Count) PC)" @{ Names = $names } -NoOSD -NoSync
} })
$UI.DjOpen.Add_Click({ $d = Join-Path $script:Project.Workspace 'Config\DomainJoin'; New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe $d })
$UI.UsCopy.Add_Click({ Invoke-Safe {
    if (-not (Get-StudioUsmtSource)) { Show-Msg "USMT non trovato. Installa il Windows ADK selezionando 'User State Migration Tool'." 'Warning' | Out-Null; return }
    Start-Action 'CopyUsmt' 'Copia USMT nel workspace' -NoOSD -NoSync
} })
$UI.ShPublish.Add_Click({ Invoke-Safe {
    Export-Bindings; $s = $script:Project.Share
    if (-not $s.Enabled -or -not ($s.Unc -or $s.LocalPath)) { Show-Msg 'Attiva la deployment share e indica il percorso.' 'Warning' | Out-Null; return }
    Start-Action 'PublishShare' 'Pubblica deployment share' -NoOSD
} })
$UI.ShOpen.Add_Click({ $s = $script:Project.Share; $p = if ($s.LocalPath) { $s.LocalPath } else { $s.Unc }; if ($p) { Start-Process explorer.exe $p } })
$UI.ShWds.Add_Click({ Invoke-Safe {
    if (-not (Test-Path (Join-Path $script:Project.Workspace 'Media\sources\boot.wim'))) { Show-Msg "boot.wim non trovato: esegui prima una Build completa." 'Warning' | Out-Null; return }
    if (-not $script:Project.Share.Enabled) { if (-not (Confirm-Msg "La deployment share non e' attiva: avviato da rete, WinPE cerchera' solo una chiavetta. Continuare?")) { return } }
    Start-Action 'WdsImport' 'Aggiungi boot.wim a WDS' -NoOSD -NoSync
} })
# Pannello attivita'
$UI.JobClear.Add_Click({ $UI.JobLog.Clear() })
$UI.JobOpenLog.Add_Click({ if ($script:Project) { $l = Get-ChildItem (Get-StudioJobDir $script:Project) -Filter *.log | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($l) { Start-Process notepad.exe $l.FullName } } })
$script:LogHeight = 170
$UI.JobToggle.Add_Click({
    if ($UI.LogRow.Height.Value -gt 30) { $script:LogHeight = $UI.LogRow.Height.Value; $UI.LogRow.Height = New-Object System.Windows.GridLength 28; $UI.JobToggle.Content = (Tr 'Mostra') }
    else { $UI.LogRow.Height = New-Object System.Windows.GridLength $script:LogHeight; $UI.JobToggle.Content = (Tr 'Nascondi') }
})

# Scorciatoie e chiusura
$Win.Add_KeyDown({ param($s, $e)
    if ($e.Key -eq 'S' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control') { Invoke-Safe { Save-ProjectAndSync }; $e.Handled = $true }
    elseif ($e.Key -eq 'F1') { Open-Guide; $e.Handled = $true }
    elseif ($e.Key -eq 'F5') { Invoke-UIButton $UI.TbRefresh; $e.Handled = $true }
    elseif ($e.Key -eq 'Back' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Alt') { Move-History -1; $e.Handled = $true }
})
$Win.Add_Closing({
    param($s, $e)
    if ($script:Project) {
        try { Save-Project -Quiet | Out-Null } catch {
            if (-not (Confirm-Msg "Salvataggio non riuscito: $($_.Exception.Message)`nChiudere comunque?")) { $e.Cancel = $true }
        }
    }
})

# ---------------------------------------------------------------- Pulsanti legati alla selezione
# In tutte le tabelle le azioni sulla riga selezionata restano spente finche' non si seleziona una riga
# (Applicazioni e passi delle sequenze hanno la loro funzione: Update-AppSelButtons, Update-StepButtons)
$SelectionButtons = [ordered]@{
    OsGrid = @('OsRemove'); OsOffline = @('OsOffRemove'); DrvCustom = @('DrvRemove')
    ProfGrid = @('ProfPickApps', 'ProfPickDrivers', 'ProfRemove'); ApList = @('ApRemove'); PpList = @('PpRemove'); ToolList = @('ToolRemove')
}
foreach ($k in @((Get-StudioScriptDirs).Keys)) { $SelectionButtons["ScGrid$k"] = @(foreach ($a in 'Edit', 'Up', 'Down', 'Del', 'Cond', 'Test') { if ($UI["Sc$a$k"]) { "Sc$a$k" } }) }
function Update-SelectionButtons([string]$Grid) {
    $on = $null -ne $UI[$Grid].SelectedItem
    foreach ($b in $SelectionButtons[$Grid]) { $UI[$b].IsEnabled = $on }
}
foreach ($g in @($SelectionButtons.Keys)) { if ($UI[$g]) { $UI[$g].Add_SelectionChanged({ Update-SelectionButtons ([string]$this.Name) }) } }

# ---------------------------------------------------------------- Avvio
$UI.StatusAdmin.Text = Tr $(if (Test-StudioAdmin) { 'Amministratore' } else { 'NON amministratore: le build falliranno' })
if (-not (Test-StudioAdmin)) { $UI.StatusAdmin.Foreground = $Win.FindResource('BrError') }
$osd = Get-Module OSD -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1
$UI.StatusOSD.Text = Tr $(if ($osd) { "OSD $($osd.Version)" } else { 'Modulo OSD non installato' })
Update-Recent
$UI.Nav.IsEnabled = $false
$UI.WelPrereq.Add_Click({ Start-Action 'InstallPrereqs' 'Installa prerequisiti' -NoOSD -NoSync })
function Update-WelcomePrereq {
    $osd = Get-Module OSD -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1
    $miss = @()
    if (-not (Test-StudioAdmin)) { $miss += Tr 'privilegi di amministratore' }
    $as = Get-StudioAdkStatus
    if (-not $as.AdkBuild) { $miss += 'Windows ADK' } elseif (-not $as.Compatible) { $miss += Tr 'Windows ADK compatibile con questo Windows' }
    if (-not $as.PeBuild) { $miss += Tr 'add-on WinPE' }
    if (-not $osd) { $miss += Tr 'modulo PowerShell OSD' }
    if ($miss.Count) {
        $UI.WelPrereqInfo.Text = Tr $("Prima di creare la prima ISO mancano: " + ($miss -join ', ') + ". Premi 'Installa prerequisiti': installa tutto con un clic (serve Internet).")
        $UI.WelPrereqInfo.Foreground = $Win.FindResource('BrError')
    } else {
        $UI.WelPrereqInfo.Text = Tr $("Tutto pronto: Windows ADK $($as.AdkVersion), add-on WinPE e modulo OSD $($osd.Version).")
        $UI.WelPrereqInfo.Foreground = $Win.FindResource('BrOk')
    }
}
try { Update-WelcomePrereq } catch { $UI.WelPrereqInfo.Text = $_.Exception.Message }
# Ultima difesa: un errore non gestito in un pulsante non deve chiudere DeployBench senza dire nulla
$Win.Dispatcher.Add_UnhandledException({
    param($s, $e)
    $e.Handled = $true
    $ex = $e.Exception
    while ($ex.InnerException -and ($ex -is [System.Management.Automation.MethodInvocationException] -or $ex -is [System.Reflection.TargetInvocationException])) { $ex = $ex.InnerException }
    try { Add-Content -LiteralPath (Join-Path $env:TEMP 'DeployBench-errori.log') -Value "$(Get-Date -Format s) $($ex.GetType().FullName): $($ex.Message)`r`n$($ex.StackTrace)" } catch {}
    try { Write-Activity "ERRORE: $($ex.Message)"; Show-Msg $ex.Message 'Error' | Out-Null } catch {}
})
Write-Activity "DeployBench $script:StudioVersion pronto."

function Show-StudioWindow([string]$OpenPath, [string]$Page) {
    if ($OpenPath) { try { Open-Project (Import-StudioProject $OpenPath); Show-Page $(if ($Page) { $Page } else { 'PgOverview' }) } catch { Write-Activity "Impossibile aprire $OpenPath`: $($_.Exception.Message)" } }
    # Mai piu' grande dello schermo (portatili con scala 125-150%)
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($Win.Width -gt $wa.Width - 10) { $Win.Width = $wa.Width - 10 }
    if ($Win.Height -gt $wa.Height - 10) { $Win.Height = $wa.Height - 10 }
    if ($Win.MinHeight -gt $wa.Height - 10) { $Win.MinHeight = $wa.Height - 10 }
    if ($Win.MinWidth -gt $wa.Width - 10) { $Win.MinWidth = $wa.Width - 10 }
    [void]$Win.ShowDialog()
}
