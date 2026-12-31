# DeployBench - installazione applicazioni al primo accesso (finestra in basso a destra).
param([switch]$Demo)   # -Demo: mostra solo l'interfaccia, senza installare nulla
$ErrorActionPreference = "Stop"
if ($env:USERNAME -eq "defaultuser0") { exit 0 }

$Base = "C:\OSDCloud"
$Log  = "$Base\Logs\Apps.log"
$StudioDir = "$Base\Studio"
$CommonPs = @("$StudioDir\Studio.Common.ps1", "$PSScriptRoot\Studio.Common.ps1") | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($CommonPs) { . $CommonPs }
if (-not (Get-Command Find-StudioRoot -ErrorAction SilentlyContinue)) { function Find-StudioRoot { $null } }
# Testi in inglese se il progetto e' stato creato con DeployBench in inglese (T in Studio.Common.ps1); senza, italiano
if (-not (Get-Command T -CommandType Function -ErrorAction SilentlyContinue)) { function T([string]$Text) { $Text } }
$Desk = $null
try { $Desk = (Get-Content "$StudioDir\Deploy.json" -Raw -Encoding UTF8 | ConvertFrom-Json).Rules.Desktop } catch {}
function Test-Desk([string]$Name) { if (-not $Desk -or $null -eq $Desk.$Name) { return $true }; return [bool]$Desk.$Name }
if (-not $Demo) {
    New-Item -ItemType Directory -Force "$Base\Logs" | Out-Null
    Start-Transcript -Path $Log -Append | Out-Null
}
# Tempi di avvio (per capire i ritardi al primo accesso): secondi dall'avvio di Explorer, cioe' dall'arrivo al desktop
function Write-StartTime([string]$What) { try { $ex = @(Get-Process explorer -ErrorAction Stop | Sort-Object StartTime)[0].StartTime; Write-Host ("{0}: {1:0} s after reaching the desktop ({2:HH:mm:ss})" -f $What, ((Get-Date) - $ex).TotalSeconds, (Get-Date)) } catch {} }
if (-not $Demo) { Write-StartTime 'Script start' }

$Mutex = New-Object System.Threading.Mutex($false, "Global\OSDCloudInstallApps")
$own = try { $Mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $true }
if (-not $own) { if (-not $Demo) { Stop-Transcript | Out-Null }; exit 0 }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class OsdNative {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("gdi32.dll")]  public static extern IntPtr CreateRoundRectRgn(int l, int t, int r, int b, int w, int h);
}
"@
[void][OsdNative]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

$g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $Dpi = $g.DpiX / 96.0; $g.Dispose()
function S([double]$v) { [int][math]::Round($v * $Dpi) }
function RGB($r, $gg, $b) { [System.Drawing.Color]::FromArgb($r, $gg, $b) }
function Pump { [System.Windows.Forms.Application]::DoEvents() }

$C = @{
    Bg = (RGB 24 27 34); Card = (RGB 32 36 45); Text = [System.Drawing.Color]::White; Sub = (RGB 160 168 184)
    Track = (RGB 52 58 70); Accent = (RGB 76 141 255); Ok = (RGB 52 199 89); Warn = (RGB 255 179 64); Err = (RGB 255 99 99)
}
$IconFont = "Segoe Fluent Icons"
if (-not ((New-Object System.Drawing.Text.InstalledFontCollection).Families.Name -contains $IconFont)) { $IconFont = "Segoe MDL2 Assets" }
$G = @{ Gear = [string][char]0xE713; Wifi = [string][char]0xE701; Check = [string][char]0xE73E; Warn = [string][char]0xE7BA; Driver = [string][char]0xE964; App = [string][char]0xE7B8 }

function New-Ctl($Type, $Parent, $x, $y, $w, $h, $text) {
    $c = New-Object $Type
    $c.Location = New-Object System.Drawing.Point((S $x), (S $y))
    $c.Size = New-Object System.Drawing.Size((S $w), (S $h))
    if ($null -ne $text) { $c.Text = $text }
    if ($Parent) { $Parent.Controls.Add($c) }
    return $c
}
function New-Label($Parent, $x, $y, $w, $h, $text, $size, $color, [switch]$Bold, [string]$Family = "Segoe UI") {
    $l = New-Ctl 'System.Windows.Forms.Label' $Parent $x $y $w $h $text
    $style = if ($Bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font($Family, $size, $style)
    $l.ForeColor = $color
    $l.BackColor = [System.Drawing.Color]::Transparent
    return $l
}
function New-Btn($Parent, $x, $y, $w, $h, $text, [switch]$Primary) {
    $b = New-Ctl 'System.Windows.Forms.Button' $Parent $x $y $w $h $text
    $b.FlatStyle = "Flat"; $b.FlatAppearance.BorderSize = 0
    $b.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
    $b.Cursor = "Hand"
    Set-BtnStyle $b $(if ($Primary) { 'primary' } else { 'normal' })
    Set-Round $b 8
    return $b
}
# primary = azione consigliata, normal = secondaria, link = solo testo rosso (rinuncia), danger = conferma di cancellazione
function Set-BtnStyle($b, [string]$Style) {
    $c1, $c2, $c3 = switch ($Style) {
        'primary' { $C.Accent, (RGB 104 160 255), $C.Text }
        'danger'  { (RGB 214 69 69), (RGB 232 92 92), $C.Text }
        'link'    { $C.Bg, (RGB 52 36 42), $C.Err }
        default   { (RGB 46 52 64), (RGB 60 67 82), $C.Text }
    }
    $b.BackColor = $c1; $b.FlatAppearance.MouseOverBackColor = $c2; $b.FlatAppearance.MouseDownBackColor = $c1; $b.ForeColor = $c3
}
function Set-Round($f, $r) {
    $f.Region = [System.Drawing.Region]::FromHrgn([OsdNative]::CreateRoundRectRgn(0, 0, $f.Width + 1, $f.Height + 1, (S $r), (S $r)))
}

# Riquadro con una riga per voce: simbolo, nome e motivo a destra. $Rows = @{ Kind = 'fail' | 'wait' | 'note'; Text; Why }
function New-Card($Parent, $x, $y, $w, $Rows) {
    $max = 7; $all = @($Rows); $show = @($all | Select-Object -First $max)
    if ($all.Count -gt $max) { $show += @{ Kind = 'more'; Text = (T "e altri {0}") -f ($all.Count - $max) } }
    $p = New-Ctl 'System.Windows.Forms.Panel' $Parent $x $y $w 10 $null
    $p.BackColor = $C.Card
    $cy = 8
    foreach ($r in $show) {
        $gl, $col = switch ($r.Kind) { 'fail' { [string][char]0xE711, $C.Err } 'wait' { [string][char]0xE777, $C.Accent } 'note' { $G.Warn, $C.Warn } default { '', $C.Sub } }
        $ic = New-Label $p 12 ($cy + 1) 22 22 $gl 9 $col -Family $IconFont; $ic.TextAlign = 'MiddleCenter'
        $why = [string]$r.Why
        $ww = if ($why) { [int][math]::Min($w * 0.55, [System.Windows.Forms.TextRenderer]::MeasureText($why, (New-Object System.Drawing.Font('Segoe UI', 8.5))).Width / $Dpi + 10) } else { 0 }
        $tw = $w - 52 - $ww
        $l = New-Label $p 40 $cy $tw 24 ([string]$r.Text) 9.5 $(if ($r.Kind -eq 'more') { $C.Sub } else { $C.Text }); $l.TextAlign = 'MiddleLeft'; $l.AutoEllipsis = $true
        # Testi lunghi (es. spazio insufficiente sul disco): su piu' righe, mai tagliati
        $h = [math]::Max(24, [int]([System.Windows.Forms.TextRenderer]::MeasureText($l.Text, $l.Font, (New-Object System.Drawing.Size(($l.Width - (S 6)), 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak).Height / $Dpi) + 6)
        $h = [math]::Min($h, 80); $l.Height = S $h
        if ($why) { $e = New-Label $p (40 + $tw) $cy $ww 24 $why 8.5 $C.Sub; $e.TextAlign = 'MiddleRight'; $e.AutoEllipsis = $true }
        $cy += $h + 2
    }
    $p.Height = S ($cy + 6)
    Set-Round $p 10
    return $p
}
function Get-TextHeight($l) { [System.Windows.Forms.TextRenderer]::MeasureText($l.Text, $l.Font, (New-Object System.Drawing.Size(($l.Width - (S 6)), 0)), ([System.Windows.Forms.TextFormatFlags]::WordBreak -bor [System.Windows.Forms.TextFormatFlags]::TextBoxControl)).Height + (S 6) }
# Riga colorata in alto e cerchio dietro l'icona, nel colore dello stato
function Add-Chrome($f, $ic) {
    $ic.TextAlign = 'MiddleCenter'
    $f.Add_Paint({ param($s, $e)
        $e.Graphics.SmoothingMode = 'AntiAlias'
        $b1 = New-Object System.Drawing.SolidBrush $ic.ForeColor; $b2 = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(38, $ic.ForeColor))
        $e.Graphics.FillRectangle($b1, 0, 0, $s.Width, (S 3)); $e.Graphics.FillEllipse($b2, $ic.Left, $ic.Top, $ic.Width - 1, $ic.Height - 1)
        $b1.Dispose(); $b2.Dispose() }.GetNewClosure())
}
$RemoveText = "Gli installer copiati e i file del deploy vengono cancellati subito e quello che manca non verra' piu' ritentato. I programmi gia' installati restano."

# ===================== Finestra di avanzamento (in basso a destra) =====================
$W = 420; $H = 200
$Form = New-Object System.Windows.Forms.Form
$Form.Text = T "Configurazione del PC"
$Form.FormBorderStyle = "None"
$Form.StartPosition = "Manual"
$Form.ShowInTaskbar = $true
$Form.TopMost = $true
$Form.BackColor = $C.Bg
$Form.Size = New-Object System.Drawing.Size((S $W), (S $H))
function Set-Corner {
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $Form.Location = New-Object System.Drawing.Point(($wa.Right - $Form.Width - (S 16)), ($wa.Bottom - $Form.Height - (S 16)))
}
Set-Corner
Set-Round $Form 18

$Icon     = New-Label $Form 20 18 40 40 $G.Gear 14 $C.Accent -Family $IconFont
Add-Chrome $Form $Icon
$Title    = New-Label $Form 70 16 330 24 (T "Configurazione del PC") 11.5 $C.Text -Bold
$Sub      = New-Label $Form 71 40 330 20 ($env:COMPUTERNAME) 8.5 $C.Sub
$Step     = New-Label $Form 20 76 255 24 (T "Preparazione...") 10.5 $C.Text
$Pct      = New-Label $Form 275 76 125 24 "" 10.5 $C.Sub
$Pct.TextAlign = "TopRight"
$Track    = New-Ctl 'System.Windows.Forms.Panel' $Form 20 106 ($W - 40) 6 $null
$Track.BackColor = $C.Track
$Fill     = New-Ctl 'System.Windows.Forms.Panel' $Track 0 0 0 6 $null
$Fill.BackColor = $C.Accent
$Detail   = New-Label $Form 20 122 ($W - 40) 40 "" 9 $C.Sub
$Footer   = New-Label $Form 20 ($H - 30) ($W - 40) 20 (T "Non spegnere il computer e non togliere la chiavetta.") 8 $C.Sub
# Pulsanti del riepilogo: li dispone Set-View
$BtnMain  = New-Btn $Form 20 ($H - 48) 100 34 ''
$BtnClose = New-Btn $Form 20 ($H - 48) 100 34 ''
$BtnClean = New-Btn $Form 20 ($H - 48) 100 34 ''
foreach ($b in $BtnMain, $BtnClose, $BtnClean) { $b.Visible = $false; $b.Add_Click({ $script:Choice = [string]$this.Tag }) }
$LogLink  = New-Label $Form 20 0 200 20 (T "Apri il log") 9 $C.Accent
$LogLink.Cursor = 'Hand'; $LogLink.Visible = $false
$LogLink.Add_Click({ try { Start-Process notepad.exe ('"' + $script:LogShown + '"') } catch {} })

# Barra: valore 0..1, oppure indeterminata (segmento che scorre)
$script:Indet = $false; $script:AnimX = 0
$Anim = New-Object System.Windows.Forms.Timer
$Anim.Interval = 25
$Anim.Add_Tick({
    if (-not $script:Indet) { return }
    $seg = [int]($Track.Width * 0.28)
    $script:AnimX += [math]::Max(2, [int]($Track.Width / 90))
    if ($script:AnimX -gt $Track.Width) { $script:AnimX = -$seg }
    $Fill.Width = $seg; $Fill.Left = $script:AnimX
})
$Anim.Start()
function Set-Progress($v) {
    if ($v -lt 0) { $script:Indet = $true; $Pct.Text = ""; return }
    $script:Indet = $false
    $v = [math]::Max([double]0, [math]::Min([double]1, [double]$v))   # [double]: con interi PowerShell 5 arrotonda (0,53 -> 1)
    $Fill.Left = 0; $Fill.Width = [int]($Track.Width * $v)
    $Pct.Text = (T "{0:0}% complessivo") -f ($v * 100)
    Pump
}
function Set-Status([string]$StepText, [string]$DetailText, [string]$Glyph = $null, $GlyphColor = $null) {
    $Step.Text = $StepText
    if ($null -ne $DetailText) { $Detail.Text = $DetailText }
    if ($Glyph) { $Icon.Text = $Glyph }
    if ($GlyphColor -and $Icon.ForeColor -ne $GlyphColor) { $Icon.ForeColor = $GlyphColor; $Form.Invalidate() }
    Pump
}
function Wait-Ms([int]$ms) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $ms) { Pump; Start-Sleep -Milliseconds 25 }
}

# ===================== Domanda: connessione a internet =====================
function Test-Internet {
    try { [bool](Get-NetConnectionProfile -ErrorAction Stop | Where-Object { $_.IPv4Connectivity -eq 'Internet' -or $_.IPv6Connectivity -eq 'Internet' }) }
    catch { $false }
}
# Controllo piu' sicuro ma lento (fino a 5 s): dietro certi proxy e firewall Windows si crede senza internet anche se c'e'
function Test-InternetNow {
    if (Test-Internet) { return $true }
    try { ([string](Invoke-WebRequest 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 5).Content) -match 'Microsoft Connect Test' } catch { $false }
}
# Secondi di attesa della domanda (Regole > Al desktop); 0 = aspetta sempre, manca (progetti vecchi) = 60
function Get-InternetTimeout {
    $v = 0; if (-not $Desk -or -not [int]::TryParse([string]$Desk.InternetTimeout, [ref]$v)) { $v = 60 }
    [math]::Max(0, [math]::Min(3600, $v))
}
# $SkipApps = nomi delle app scelte che senza internet verranno saltate
function Show-InternetPrompt([string[]]$SkipApps) {
    $SkipApps = @($SkipApps | Where-Object { $_ })
    $DW = 500
    $D = New-Object System.Windows.Forms.Form
    $D.Text = T "Connessione a internet"
    $D.FormBorderStyle = "None"
    $D.StartPosition = "Manual"
    $D.ShowInTaskbar = $true
    $D.TopMost = $true
    $D.BackColor = $C.Bg

    $ic = New-Label $D 24 24 44 44 $G.Wifi 16 $C.Accent -Family $IconFont
    Add-Chrome $D $ic
    $tt = New-Label $D 82 22 394 28 (T "Vuoi connetterti a internet?") 14 $C.Text -Bold
    [void](New-Label $D 84 50 390 20 $env:COMPUTERNAME 9 $C.Sub)
    $tx = New-Label $D 24 88 ($DW - 48) 40 '' 9.5 $C.Sub
    $card = $null
    if ($SkipApps.Count) { $card = New-Card $D 24 0 ($DW - 48) @($SkipApps | ForEach-Object { @{ Kind = 'note'; Text = $_; Why = T "saltata senza internet" } }) }
    $cd = New-Label $D 24 0 ($DW - 48) 22 '' 9.5 $C.Warn
    $b1 = New-Btn $D ($DW - 174) 0 150 38 (T "Connetti") -Primary
    $b2 = New-Btn $D ($DW - 334) 0 150 38 (T "Continua senza")
    $D.AcceptButton = $b1

    $limit = Get-InternetTimeout
    $st = @{ Waiting = $false; Card = [bool]$card; Count = ($limit -gt 0); Sw = [Diagnostics.Stopwatch]::StartNew(); Result = 'closed' }
    # Altezza della finestra secondo il testo, l'elenco delle app e il conto alla rovescia
    $lay = {
        $tx.Height = Get-TextHeight $tx; $y = $tx.Bottom + (S 12)
        if ($st.Card) { $card.Top = $y; $y = $card.Bottom + (S 12) }
        $cd.Visible = $st.Count
        if ($st.Count) { $cd.Top = $y; $y = $cd.Bottom + (S 8) }
        $b1.Top = $y; $b2.Top = $y
        $D.Size = New-Object System.Drawing.Size((S $DW), $(if ($st.Result -eq 'connected') { $tx.Bottom + (S 24) } else { $b1.Bottom + (S 20) }))
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $D.Location = New-Object System.Drawing.Point(($wa.Left + ($wa.Width - $D.Width) / 2), ($wa.Top + ($wa.Height - $D.Height) / 2))
        Set-Round $D 18; $D.Invalidate()
    }
    $tick = { $cd.Text = (T "Nessuna risposta: continuo senza internet tra {0} s") -f [int][math]::Max(0, [math]::Ceiling($limit - $st.Sw.Elapsed.TotalSeconds)) }
    $tx.Text = if ($card) { T "I driver sono installati. Queste app hanno bisogno di internet; le altre si installano comunque dalla chiavetta." }
               else { T ("I driver sono installati. Connettendoti adesso Windows potra' scaricare aggiornamenti e attivarsi; " +
                         "le applicazioni vengono installate comunque dalla chiavetta.") }
    & $tick

    # Connessione arrivata da sola (cavo collegato, Wi-Fi lento) o dopo Connetti
    $poll = New-Object System.Windows.Forms.Timer
    $poll.Interval = 1500
    $poll.Add_Tick({
        if (Test-Internet) {
            $poll.Stop(); $count.Stop(); $st.Count = $false; $st.Result = 'connected'
            $ic.Text = $G.Check; $ic.ForeColor = $C.Ok
            $tt.Text = T "Connesso a internet"
            $tx.Text = T "Proseguo con l'installazione delle applicazioni..."
            $b1.Visible = $false; $b2.Visible = $false; if ($card) { $card.Visible = $false; $st.Card = $false }
            & $lay
            $close = New-Object System.Windows.Forms.Timer
            $close.Interval = 1500
            $close.Add_Tick({ $this.Stop(); $D.DialogResult = "OK"; $D.Close() })
            $close.Start()
        }
    })
    $count = New-Object System.Windows.Forms.Timer
    $count.Interval = 250
    $count.Add_Tick({
        if (-not $st.Count) { $count.Stop(); return }
        & $tick
        if ($st.Sw.Elapsed.TotalSeconds -ge $limit) { $count.Stop(); $poll.Stop(); $st.Result = 'timeout'; $D.DialogResult = "Cancel"; $D.Close() }
    })
    $b1.Add_Click({
        if (-not $st.Waiting) {
            # Qualcuno c'e': niente piu' conto alla rovescia, serve il tempo di scrivere la password
            $st.Waiting = $true; $st.Count = $false; $count.Stop()
            $tt.Text = T "In attesa della connessione..."
            $tx.Text = T "Scegli la rete Wi-Fi nel pannello in basso a destra e inserisci la password. Se usi il cavo, collegalo ora: proseguo da solo appena sei connesso."
            $b1.Text = T "Impostazioni Wi-Fi"
            $b2.Text = T "Salta"
            & $lay
            $D.TopMost = $false
            try { Start-Process "ms-availablenetworks:" } catch { try { Start-Process "ms-settings:network-wifi" } catch {} }
        }
        else { try { Start-Process "ms-settings:network-wifi" } catch {} }
    })
    $b2.Add_Click({ $st.Result = 'skipped'; $D.DialogResult = "Cancel"; $D.Close() })
    & $lay
    $poll.Start(); if ($st.Count) { $count.Start() }
    [void]$D.ShowDialog()
    $poll.Stop(); $poll.Dispose(); $count.Stop(); $count.Dispose(); $D.Dispose()
    Write-Host $(switch ($st.Result) { 'timeout' { "Internet prompt: no answer in $limit s, going on without internet." } 'skipped' { 'Internet prompt: the user chose to go on without internet.' } 'connected' { 'Internet prompt: connected.' } default { 'Internet prompt: closed.' } })
}

# ===================== Domanda: lavoro rimasto incompleto =====================
function Show-IncompletePrompt([string[]]$Items, $Why) {
    $DW = 500
    $D = New-Object System.Windows.Forms.Form
    $D.Text = T "Configurazione incompleta"
    $D.FormBorderStyle = "None"
    $D.StartPosition = "Manual"
    $D.ShowInTaskbar = $true
    $D.TopMost = $true
    $D.BackColor = $C.Bg
    $ic = New-Label $D 24 24 44 44 $G.Warn 16 $C.Warn -Family $IconFont
    Add-Chrome $D $ic
    $tt = New-Label $D 82 22 394 28 (T "Configurazione incompleta") 14 $C.Text -Bold
    [void](New-Label $D 84 50 390 20 $env:COMPUTERNAME 9 $C.Sub)
    $rows = @($Items | ForEach-Object { @{ Kind = 'fail'; Text = $_; Why = $(if ($Why) { $Why.PSObject.Properties[[string]$_].Value }) } })
    $card = New-Card $D 24 88 ($DW - 48) $rows
    $tx = New-Label $D 24 0 ($DW - 48) 20 '' 9.5 $C.Sub
    $b1 = New-Btn $D ($DW - 174) 0 150 38 '' -Primary
    $b2 = New-Btn $D 24 0 150 38 ''
    $script:PromptStep = ''
    $show = {
        param([string]$Step)
        $script:PromptStep = $Step; $ask = $Step -eq 'confirm'
        $tt.Text = if ($ask) { T "Rimuovere tutto?" } else { T "Configurazione incompleta" }
        $card.Visible = -not $ask
        $tx.Text = if ($ask) { T $RemoveText } else { T "Vuoi riprovare adesso? Le cose gia' fatte non si ripetono." }
        $tx.Top = if ($ask) { S 92 } else { $card.Bottom + (S 14) }; $tx.Height = Get-TextHeight $tx
        $b1.Text = if ($ask) { T "Annulla" } else { T "Riprova" }; Set-BtnStyle $b1 $(if ($ask) { 'normal' } else { 'primary' })
        $b2.Text = if ($ask) { T "Si', rimuovi" } else { T "Rimuovi tutto" }; Set-BtnStyle $b2 $(if ($ask) { 'danger' } else { 'link' })
        $b1.Top = $tx.Bottom + (S 16); $b2.Top = $b1.Top
        $b2.Width = [System.Windows.Forms.TextRenderer]::MeasureText($b2.Text, $b2.Font).Width + (S 30); $b2.Left = if ($ask) { S 24 } else { S 9 }; Set-Round $b2 8
        $ic.ForeColor = if ($ask) { $C.Err } else { $C.Warn }
        $D.Size = New-Object System.Drawing.Size((S $DW), ($b1.Bottom + (S 20)))
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $D.Location = New-Object System.Drawing.Point(($wa.Left + ($wa.Width - $D.Width) / 2), ($wa.Top + ($wa.Height - $D.Height) / 2))
        Set-Round $D 18; $D.Invalidate(); $D.ActiveControl = $null
    }
    & $show 'ask'
    $b1.Add_Click({ if ($script:PromptStep -eq 'confirm') { & $show 'ask' } else { $D.DialogResult = "OK"; $D.Close() } })
    $b2.Add_Click({ if ($script:PromptStep -eq 'confirm') { $D.DialogResult = "Cancel"; $D.Close() } else { & $show 'confirm' } })
    $r = $D.ShowDialog()
    $D.Dispose()
    return ($r -ne "Cancel" -or $script:PromptStep -ne 'confirm')   # chiusa in altro modo (Alt+F4): non si cancella niente
}

# Utente standard: e' stato creato amministratore solo per il primo accesso (app e script). A fine giro (riuscito o
# abbandonato) torna utente standard; vale dal prossimo accesso.
function Invoke-StudioDemote {
    if ($Demo) { return }
    try {
        $s = Get-Content "$StudioDir\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $s.DemoteUser -or -not $s.UserName) { return }
        $sam = if (Get-Command Get-StudioSamName -ErrorAction SilentlyContinue) { Get-StudioSamName ([string]$s.UserName) } else { [string]$s.UserName }
        $u = Get-LocalUser -Name $sam -ErrorAction Stop
        # Mai lasciare il PC senza amministratori: serve un altro admin attivo, oppure dominio / Entra ID
        $joined = [bool](Get-CimInstance Win32_ComputerSystem).PartOfDomain -or ((dsregcmd.exe /status 2>$null) -match 'AzureAdJoined\s*:\s*YES')
        $otherAdmin = $false
        try {
            foreach ($m in @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop)) {
                if ($m.SID -eq $u.SID) { continue }
                if ($m.PrincipalSource -ne 'Local') { $otherAdmin = $true; break }
                $lu = Get-LocalUser -SID $m.SID -ErrorAction SilentlyContinue
                if ($lu -and $lu.Enabled) { $otherAdmin = $true; break }
            }
        } catch { $otherAdmin = $false }   # elenco illeggibile (SID orfani): meglio lasciarlo amministratore
        if (-not $joined -and -not $otherAdmin) { Write-Host "Standard user: $sam stays administrator, it is the only active administrator of this PC."; $script:Notes += (T "{0} resta amministratore: nessun altro amministratore attivo sul PC") -f $sam; return }
        try { Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $u -ErrorAction Stop } catch {}
        Remove-LocalGroupMember -SID 'S-1-5-32-544' -Member $u -ErrorAction Stop
        Write-Host "$sam removed from the administrators (standard user from the next sign-in)."
    } catch { Write-Host "Standard user: removal from the administrators failed: $($_.Exception.Message)" }
}

# Log del deploy: sempre in C:\Windows\Logs\DeployBench; sulla chiavetta (OSDCloud\Logs\<PC>) solo se il progetto lo chiede
# (la pulizia finale cancella C:\OSDCloud, log compresi)
function Save-DeployLogs {
    try {
        $Usb = Find-StudioRoot
        $dl = $null; try { $dl = Get-Content "$StudioDir\Deploy.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
        if ($Usb -and (Test-StudioRootWriteAllowed $Usb $dl) -and (Test-StudioWritable $Usb)) {
            $d = Join-Path $Usb ("OSDCloud\Logs\" + $env:COMPUTERNAME)
            New-Item -ItemType Directory -Force $d | Out-Null
            Copy-Item "$Base\Logs\*.log" $d -Force -ErrorAction SilentlyContinue
        }
    } catch {}
    try { $w = "$env:SystemRoot\Logs\DeployBench"; New-Item -ItemType Directory -Force $w | Out-Null; Copy-Item "$Base\Logs\*.log" $w -Force -ErrorAction SilentlyContinue } catch {}
}

# Pulizia completa: installer copiati, file del deploy, attivita' al logon
function Remove-DeployLeftovers {
    Remove-Item "$Base\Apps", "$Base\Selection", $StudioDir, 'C:\DeployBenchCache' -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "$Base\Finish.ps1", "$Base\Finish.done", "$Base\InternetAsked", $StateFile -Force -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName "OSDCloud-InstallApps" -Confirm:$false -ErrorAction SilentlyContinue
    # Il resto di C:\OSDCloud (log compresi, script, Windows scaricato) si toglie alla fine, a trascrizione chiusa
    $script:WipeBase = $true
}
# Fine giro con pulizia: via tutta C:\OSDCloud, log compresi (restano solo quelli copiati sulla chiavetta). Resta solo
# Autopilot se il caricamento dell'hash e' ancora in attesa (la sua attivita' usa C:\OSDCloud\Autopilot).
function Remove-DeployBase {
    try {
        $keep = [bool](Get-ScheduledTask -TaskName "OSDCloud-AutopilotUpload" -ErrorAction SilentlyContinue)
        Unregister-ScheduledTask -TaskName "OSDCloud-Finish" -Confirm:$false -ErrorAction SilentlyContinue
        foreach ($i in @(Get-ChildItem $Base -Force -ErrorAction SilentlyContinue)) {
            if ($keep -and $i.Name -eq 'Autopilot') { continue }
            Remove-Item -LiteralPath $i.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (-not $keep) { Remove-Item -LiteralPath $Base -Recurse -Force -ErrorAction SilentlyContinue }
        # Script del primo avvio (SetupComplete di OSDCloud e DeployBench): servono una volta sola
        Remove-Item "$env:SystemRoot\Setup\Scripts" -Recurse -Force -ErrorAction SilentlyContinue
        if (-not $keep -and (Test-Path -LiteralPath $Base)) { Register-BootCleanup }   # file ancora in uso
    } catch {}
}
# Quello che adesso e' in uso (Windows Update in corso, log aperti) lo toglie un'attivita' al prossimo avvio, che poi
# cancella se stessa. Il comando e' dentro l'attivita': non resta nessun file.
function Register-BootCleanup {
    try {
        $c = @'
$b = 'C:\OSDCloud'; $keep = [bool](Get-ScheduledTask -TaskName 'OSDCloud-AutopilotUpload' -ErrorAction SilentlyContinue)
'OSDCloud-Finish', 'OSDCloud-InstallApps' | ForEach-Object { Unregister-ScheduledTask -TaskName $_ -Confirm:$false -ErrorAction SilentlyContinue }
Get-ChildItem $b -Force -ErrorAction SilentlyContinue | Where-Object { -not ($keep -and $_.Name -eq 'Autopilot') } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (-not $keep) { Remove-Item $b -Recurse -Force -ErrorAction SilentlyContinue }
Remove-Item "$env:SystemRoot\Setup\Scripts" -Recurse -Force -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'OSDCloud-Cleanup' -Confirm:$false
'@
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument (Get-PsArgs $c)
        Register-ScheduledTask -TaskName 'OSDCloud-Cleanup' -Action $act -Trigger (New-ScheduledTaskTrigger -AtStartup) -User 'SYSTEM' -RunLevel Highest -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries) -Force | Out-Null
    } catch { Write-Host "Cleanup at the next start not registered: $($_.Exception.Message)" }
}
# Windows Update in background (attivita' OSDCloud-Finish). Segno rimasto da un'attivita' gia' chiusa = non conta
function Test-WuRunning {
    if (-not (Test-Path "$Base\WindowsUpdate.running")) { return $false }
    $k = Get-ScheduledTask -TaskName 'OSDCloud-Finish' -ErrorAction SilentlyContinue
    return (-not $k -or $k.State -eq 'Running')
}
# Pulsante "Rimuovi tutto" del riepilogo: pulizia subito, senza riprovare e senza aspettare il prossimo accesso
function Invoke-CleanNow {
    Write-Host 'The user chose to remove everything now: full cleanup.'
    Invoke-StudioDemote
    Remove-DeployLeftovers
    try { Stop-Transcript | Out-Null } catch {}
    Save-DeployLogs
    if (Test-WuRunning) { Register-BootCleanup } else { Remove-DeployBase }
    $script:WipeBase = $false; $script:Cleaned = $true
}

# ===================== Installazione =====================
$Apps   = "$Base\Apps"
$Cache  = "$Base\Selection"
$Failed = @()
$script:FailWhy = @{}   # nome -> motivo, mostrato accanto
$script:NoNet = @()   # app saltate perche' manca internet
$script:Notes = @()   # avvisi da mostrare nel riepilogo che non richiedono un nuovo tentativo
$script:Total = 1
# Stato fra un accesso e l'altro: cosa e' fallito e cosa e' gia' fatto (non si rifa')
$StateFile = "$Base\Incomplete.json"
$script:DoneKeys = @()
$script:Abandoned = $false
$PrevState = $null
if (-not $Demo -and (Test-Path $StateFile)) { try { $PrevState = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json; $script:DoneKeys = @($PrevState.Done | Where-Object { $_ }) } catch {} }

function Wait-Proc($P, [int]$TimeoutMin) {
    $null = $P.Handle   # senza, un processo velocissimo perde il codice di uscita
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $P.HasExited) {
        Pump
        Start-Sleep -Milliseconds 40
        if ($sw.Elapsed.TotalMinutes -gt $TimeoutMin) {
            # tutto l'albero: un installer figlio rimasto vivo blocca i successivi (msiexec 1618)
            & "$env:SystemRoot\System32\taskkill.exe" /PID $P.Id /T /F 2>$null | Out-Null
            Stop-Process -Id $P.Id -Force -ErrorAction SilentlyContinue
            return $true
        }
    }
    $P.WaitForExit()
    return $false
}

# Ultime righe dell'output di uno script nel log. Via le barre di avanzamento.
function Write-ProcOutput([string[]]$Files) {
    foreach ($f in $Files) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        $txt = [string](Get-Content -LiteralPath $f -Raw -Encoding Oem -ErrorAction SilentlyContinue)
        $lines = @($txt -split "[`r`n]+" | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ -match '[A-Za-z0-9]' -and $_ -notmatch '^\s*[^\sA-Za-z0-9\[(]{3,}\s+[\d.,]+\s*([KMG]?B\b|%)' } | Select-Object -Last 40)
        if ($lines.Count) { Write-Host (($lines | ForEach-Object { "  | $_" }) -join "`r`n") }
        Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    }
}
function Get-PsArgs([string]$Script) { '-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Script)) }

# Script del desktop che restano attivi mentre si installano le app (Condizione: "Non aspettare che finisca"):
# si chiudono quando app, script e passi sono finiti. Usciti prima con un errore = non riusciti.
$script:BgScripts = @()
function Stop-BgScripts {
    foreach ($b in $script:BgScripts) {
        try {
            if ($b.Proc.HasExited) {
                Write-Host "Script $($b.Name): already finished, exit code: $($b.Proc.ExitCode)"
                if ($b.Proc.ExitCode -ne 0) { $script:Failed += (T "Script {0} (codice {1})") -f $b.Name, $b.Proc.ExitCode }
                else { $script:DoneKeys += "Script:$($b.Name)" }   # finito senza errori: al retry non si rifa
            } else {
                & "$env:SystemRoot\System32\taskkill.exe" /PID $b.Proc.Id /T /F 2>$null | Out-Null
                [void]$b.Proc.WaitForExit(5000)
                Write-Host "Script $($b.Name): closed at the end of the installation"
                $script:DoneKeys += "Script:$($b.Name)"   # chiuso a fine installazione: e' la fine prevista, si considera fatto
            }
            if (Test-Path $b.Out) { $txt = (Get-Content $b.Out -Raw -Encoding Oem -ErrorAction SilentlyContinue); if ($txt -and $txt.Trim()) { Write-Host (($txt.Trim() -split "`r?`n" | Select-Object -Last 40 | ForEach-Object { "  | $_" }) -join "`r`n") }; Remove-Item $b.Out -Force -ErrorAction SilentlyContinue }
        } catch { Write-Host "Script $($b.Name): $_" }
    }
    $script:BgScripts = @()
}

# Stato salvato durante il giro: se si interrompe (riavvio, spegnimento, limite dell'attivita') al prossimo
# accesso compare la richiesta di riprovare e quello gia' fatto non si rifa'. A fine giro viene sostituito o tolto.
function Save-Progress {
    if ($Demo) { return }
    try { @{ Date = (Get-Date -Format s); Failed = @(@($script:Failed) + (T "Installazione interrotta prima della fine")); Done = @($script:DoneKeys | Select-Object -Unique) } | ConvertTo-Json | Set-Content $StateFile -Encoding UTF8 } catch {}
}

function Invoke-Step {
    param(
        [string]$Name, [string]$Check, [string]$Exec, [string]$Arguments = "",
        [int[]]$OkCodes = @(0,3010,1641), [string]$WorkDir = "",
        [int]$TimeoutMin = 30, [switch]$SoftTimeout, [switch]$Capture   # -Capture: output dello script nel log
    )
    Write-Host "== $Name =="
    try {
        if (-not $Check -or -not (Test-Path $Check)) { throw ((T "File mancante: {0}") -f $Check) }
        $Params = @{ FilePath = $Exec; PassThru = $true }
        if ($Arguments) { $Params.ArgumentList = $Arguments }
        if ($WorkDir)   { $Params.WorkingDirectory = $WorkDir }
        if ($Capture)   { $o = Join-Path $env:TEMP ('app-' + [guid]::NewGuid().ToString('N')); $Params.RedirectStandardOutput = "$o.txt"; $Params.RedirectStandardError = "$o.err"; $Params.WindowStyle = 'Hidden' }
        # 1618 = un'altra installazione in corso (Windows Update, Office...): si riprova fino a 10 volte
        for ($try = 1; $try -le 10; $try++) {
            $P = Start-Process @Params
            $TimedOut = Wait-Proc $P $TimeoutMin
            if ($Capture) { Write-ProcOutput "$o.txt", "$o.err" }
            if ($TimedOut -or $P.ExitCode -ne 1618 -or $try -eq 10) { break }
            Write-Host "$Name : another installation is running (1618), retry $($try + 1) in 30 s"
            Wait-Ms 30000
        }
        if ($TimedOut) {
            if ($SoftTimeout) { Write-Host "$Name : time limit reached, going on." }
            else { throw ((T "Timeout dopo {0} minuti") -f $TimeoutMin) }
        }
        else {
            if ($P.ExitCode -notin $OkCodes) { throw "Exit code $($P.ExitCode)" }
            Write-Host "$Name completed (exit code $($P.ExitCode))"
            # 3010 / 1641 = riuscito, ma serve un riavvio per finire: lo dice il riepilogo finale
            if ($P.ExitCode -in 3010, 1641) { $script:RebootFor += $Name }
        }
    }
    catch {
        Write-Host "ERROR $Name : $($_.Exception.Message)"
        $script:FailWhy[$Name] = $_.Exception.Message
        $script:Failed += $Name
    }
}

$script:DoReboot = $false
$script:RebootFor = @()   # app che hanno chiesto un riavvio (codice 3010/1641)
if (-not (Test-Desk 'ProgressWindow')) { $Form.Opacity = 0; $Form.ShowInTaskbar = $false }
$Form.Show()
Pump
if (-not $Demo) { Write-StartTime 'Finestra visibile' }

try {
    if ($Demo) {
        Set-Status (T "Completamento della configurazione") (T "Attendo la fine del primo avvio (driver, script, nome del PC)...") $G.Driver $C.Accent; Set-Progress 0; Wait-Ms 3000
        $Form.Hide(); Show-InternetPrompt @("Microsoft 365 Apps"); Set-Corner; $Form.Show()
        $names = "Brave", "Bitwarden", "FileZilla Client", "MobaXterm", "VLC"
        for ($i = 0; $i -lt $names.Count; $i++) {
            Set-Status ((T "Installazione di {0}") -f $names[$i]) ((T "Applicazione {0} di {1}   |   poi: {2}") -f ($i + 1), $names.Count, $(if ($i + 1 -lt $names.Count) { $names[$i + 1] } else { T "fine" })) $G.App $C.Accent
            Set-Progress ($i / $names.Count); Wait-Ms 1200
        }
        Set-Progress 1
        $Failed = @("Claude")
        throw [System.OperationCanceledException]::new("demo")
    }

    # ---- 0. Accesso dopo un giro non riuscito: riprovare o rinunciare ----
    if ($PrevState) {
        $prev = @($PrevState.Failed | Where-Object { $_ })
        if (-not $prev.Count) { $prev = @(T "operazioni non completate") }
        Write-Host ("Previous run incomplete: " + ($prev -join "; "))
        $Form.Hide()
        $retry = Show-IncompletePrompt $prev $PrevState.Why
        if (-not $retry) {
            Write-Host "The user chose not to retry: full cleanup."
            Invoke-StudioDemote
            Remove-DeployLeftovers
            $script:Abandoned = $true
            throw [System.OperationCanceledException]::new("rinunciato")
        }
        Write-Host "Retry (already done: $($script:DoneKeys -join ', '))"
        if (Test-Desk 'ProgressWindow') { Set-Corner; $Form.Show() }
    }

    Save-Progress

    # ---- Barra unica per tutto il giro: unita' = primo avvio 1, copia 1, app 1 (Office 3), script 1, passi finali 1 ----
    function Get-AppWeight($a) { if ($a -and $a.Type -eq 'office') { 3 } else { 1 } }
    $selIds0 = @(); $cat0 = @()
    try { $selIds0 = @((Get-Content "$StudioDir\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json).Apps | Where-Object { $_ -and $script:DoneKeys -notcontains "App:$_" }) } catch {}
    try { $cat0 = @((Get-Content "$StudioDir\Apps.json" -Raw -Encoding UTF8 | ConvertFrom-Json).Apps) } catch {}
    $appUnits0 = 0; foreach ($id in $selIds0) { $appUnits0 += Get-AppWeight ($cat0 | Where-Object { $_.Id -eq $id } | Select-Object -First 1) }
    $deskUnits0 = @(Get-ChildItem "$StudioDir\Desktop" -Include *.ps1, *.cmd, *.bat -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "*\Allegati\*" } | Where-Object { $script:DoneKeys -notcontains "Script:$($_.Name)" }).Count
    $script:PDone = 0
    $script:PTotal = 1 + $(if ($appUnits0) { 1 + $appUnits0 } else { 0 }) + $deskUnits0 + 1
    function Show-Overall([double]$Extra = 0) { Set-Progress (($script:PDone + $Extra) / [math]::Max(1, $script:PTotal)) }
    function Add-Overall([double]$Units = 1) { $script:PDone += $Units; Show-Overall }

    # ---- 1. Driver: attendo che SetupComplete (OSDCloud-Finish) abbia finito ----
    $Done = "$Base\Finish.done"
    Show-Overall
    if (-not (Test-Path $Done)) {
        Set-Status (T "Completamento della configurazione") (T "Attendo la fine del primo avvio (driver, script, nome del PC)...") $G.Driver $C.Accent
        $sw = [Diagnostics.Stopwatch]::StartNew()
        # Finish ha fino a 2 ore (attesa chiavetta, dati utente, driver): stesso limite qui
        $wasUsb = $false
        while (-not (Test-Path $Done) -and $sw.Elapsed.TotalMinutes -lt 120) {
            $wu = $null; if (Test-Path "$StudioDir\WaitUsb.json") { try { $wu = Get-Content "$StudioDir\WaitUsb.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {} }
            if ($wu) {
                $left = [math]::Max(0, [math]::Ceiling(([datetime]$wu.Until - (Get-Date)).TotalMinutes))
                Set-Status (T "Inserisci la chiavetta DeployBench") ((T "Serve per driver e programmi: la cerco ancora {0} min, poi si prosegue senza.") -f $left) $G.Driver $C.Warn
                $wasUsb = $true
            } elseif ($wasUsb) {
                Set-Status (T "Completamento della configurazione") (T "Attendo la fine del primo avvio (driver, script, nome del PC)...") $G.Driver $C.Accent
                $wasUsb = $false
            }
            $t = Get-ScheduledTask -TaskName "OSDCloud-Finish" -ErrorAction SilentlyContinue
            if ((-not $t -or $t.State -ne 'Running') -and $sw.Elapsed.TotalSeconds -gt 90) { break }
            Wait-Ms 1000
        }
        Write-Host ("Waited for drivers: {0:0} s (Finish.done present: {1})" -f $sw.Elapsed.TotalSeconds, (Test-Path $Done))
    }
    if (-not $Demo) {
        if (Test-Path $Done) {
            # Errori del primo avvio (driver, dominio, dati utente, script): finiscono nel riepilogo
            # Solo al primo giro: rimetterli a ogni nuovo tentativo renderebbe il deploy impossibile da concludere
            if ($script:DoneKeys -notcontains 'FinishErrors') {
                try { $fd = Get-Content $Done -Raw | ConvertFrom-Json; foreach ($x in @($fd.Errors | Where-Object { $_ })) { $script:Notes += (T "Primo avvio: {0}") -f $x } } catch {}
                $script:DoneKeys += 'FinishErrors'
            }
        } elseif (Get-ScheduledTask -TaskName "OSDCloud-Finish" -ErrorAction SilentlyContinue) {
            # Finish non ha finito: niente pulizia (cancellerebbe file che sta ancora usando), si riprova al prossimo accesso
            $Failed += T "Primo avvio non ancora concluso (driver, nome PC, dati utente): riprova al prossimo accesso"
        }
        # Unattend con password/dominio: dopo l'accesso l'OOBE e' concluso, non deve restare sul disco
        try {
            $s0 = Get-Content "$StudioDir\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($s0.Domain -or $s0.HasSecrets) { foreach ($u in "$env:SystemRoot\Panther\Unattend\Unattend.xml", "$env:SystemRoot\Panther\unattend.xml") { Remove-Item $u -Force -ErrorAction SilentlyContinue } }
        } catch {}
    }
    Add-Overall 1

    # ---- 2. Internet: chiedo solo se non c'e' gia' connessione ----
    if ((Test-Desk 'AskInternet') -and -not (Test-Path "$Base\InternetAsked")) {
        Set-Status (T "Connessione a internet") (T "Verifica della connessione...") $G.Wifi $C.Accent
        if (Test-InternetNow) { Write-Host "Already connected to the internet." }
        else {
            $Form.Hide()
            Show-InternetPrompt @($cat0 | Where-Object { $_.NeedsNet -and $selIds0 -contains $_.Id } | ForEach-Object { [string]$_.Name })
            Set-Corner
            $Form.Show()
        }
        # Segnato solo con la connessione attiva: a un nuovo tentativo senza rete la domanda ricompare
        $online = Test-InternetNow
        if ($online) { Set-Content "$Base\InternetAsked" (Get-Date -Format s) }
        Write-Host ("Internet: " + $(if ($online) { "connected" } else { "not connected" }))
    }

    # ---- 3. Applicazioni ----
    Set-Status (T "Ricerca della chiavetta") "" $G.App $C.Accent
    $Src = $null
    for ($i = 1; $i -le 6 -and -not $Src; $i++) {
        $Src = Find-StudioRoot
        if (-not $Src) { Wait-Ms 5000 }
    }
    New-Item -ItemType Directory -Force $Cache | Out-Null
    if ($Src) {
        if (-not (Test-Path "$StudioDir\Apps.json") -and (Test-Path "$Src\OSDCloud\Config\Apps.json")) { Copy-Item "$Src\OSDCloud\Config\Apps.json" "$Cache\Apps.json" -Force }
    }
    if (Test-Path "$StudioDir\Selection.json") { Copy-Item "$StudioDir\Selection.json" "$Cache\DeploymentSelection.json" -Force }
    if (Test-Path "$StudioDir\Apps.json") { Copy-Item "$StudioDir\Apps.json" "$Cache\Apps.json" -Force }

    $Catalog = @()
    if (Test-Path "$Cache\Apps.json") { $Catalog = @((Get-Content "$Cache\Apps.json" -Raw -Encoding UTF8 | ConvertFrom-Json).Apps) }
    else { Write-Host "Application catalog not found."; $Failed += T "Catalogo applicazioni non trovato" }

    $SelIds = $null
    if (Test-Path "$Cache\DeploymentSelection.json") {
        $sj = Get-Content "$Cache\DeploymentSelection.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($sj.PSObject.Properties.Name -contains 'Apps') { $SelIds = @($sj.Apps) }
    }
    # Senza la selezione del wizard non si installa nulla (non tutto il catalogo)
    if ($null -eq $SelIds) { $SelIds = @(); if (-not $Demo) { Write-Host "App selection not found."; $Failed += T "Selezione delle app non trovata (Selection.json)" } }
    $Selected = @($Catalog | Where-Object { $SelIds -contains $_.Id })
    # Ordine di installazione: prima le app con Ordine (1, 2, 3...), poi le altre nell'ordine del catalogo
    $ix = 0; $Selected = @($Selected | ForEach-Object { [pscustomobject]@{ A = $_; K = $(if ([int]$_.Order -gt 0) { [int]$_.Order } else { 1000000 }); I = $ix++ } } | Sort-Object K, I | ForEach-Object { $_.A })
    $Skip = @($Selected | Where-Object { $script:DoneKeys -contains "App:$($_.Id)" })
    if ($Skip.Count) { Write-Host ("Already installed in the previous run: " + (($Skip | ForEach-Object { $_.Name }) -join ", ")) }
    $Selected = @($Selected | Where-Object { $script:DoneKeys -notcontains "App:$($_.Id)" })
    Write-Host ("Selected applications: " + (($Selected | ForEach-Object { $_.Name }) -join ", "))

    # Totale ricalcolato con il catalogo vero (prima poteva mancare Apps.json)
    $appUnits = 0; foreach ($a in $Selected) { $appUnits += Get-AppWeight $a }
    $script:PTotal = $script:PDone + $(if ($Selected.Count) { 1 + $appUnits } else { 0 }) + $deskUnits0 + 1

    # ---- Script personalizzati sul desktop (Config\Scripts\Desktop): in ordine alfabetico, come l'utente che ha
    # fatto l'accesso, elevato. Condizione (salta se falsa) e momento (Deploy.json ScriptOrder): before:all,
    # before:<Id app>, after:<Id app>; senza momento o se l'app non c'e' = dopo tutte le app.
    $DeskScripts = @(Get-ChildItem "$StudioDir\Desktop" -Include *.ps1, *.cmd, *.bat -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "*\Allegati\*" } | Sort-Object Name |
        Where-Object { $script:DoneKeys -notcontains "Script:$($_.Name)" })
    $DjC = $null
    try {
        $DjC = Get-Content "$StudioDir\Deploy.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        # Ordine (colonna Ordine della pagina Script): prima i numerati, poi gli altri per nome
        if (Get-Command Get-StudioScriptSeq -ErrorAction SilentlyContinue) { $DeskScripts = @($DeskScripts | Sort-Object @{ Expression = { $n = Get-StudioScriptSeq $DjC 'Desktop' $_.Name; if ($n -gt 0) { $n } else { [int]::MaxValue } } }, Name) }
        $SjC = Get-Content "$StudioDir\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        if ((Get-Command Test-StudioCondition -ErrorAction SilentlyContinue) -and $DjC.ScriptConditions) {
            $DeskScripts = @($DeskScripts | Where-Object { $ok = Test-StudioCondition (Get-StudioScriptCondition $DjC 'Desktop' $_.Name) $SjC $_.Name; if (-not $ok) { Write-Host "Desktop script skipped (condition is false): $($_.Name)" }; $ok })
        }
    } catch {}
    if ($Demo) { $DeskScripts = @() }
    $script:DeskQueue = New-Object System.Collections.ArrayList
    foreach ($s in $DeskScripts) {
        $when = ''; if ($DjC -and $DjC.ScriptOrder) { $p = $DjC.ScriptOrder.PSObject.Properties["Desktop/$($s.Name)"]; if ($p) { $when = [string]$p.Value } }
        [void]$script:DeskQueue.Add([pscustomobject]@{ File = $s; When = $when })
    }
    $script:DeskTotal = $script:DeskQueue.Count; $script:DeskK = 0
    # Script in piu' o in meno rispetto alla stima iniziale: il totale segue quelli veri
    $script:PTotal += $script:DeskQueue.Count - $deskUnits0
    function Invoke-DeskScripts([string]$When) {
        $run = @($script:DeskQueue | Where-Object { $When -eq 'end' -or $_.When -eq $When })
        foreach ($q in $run) {
            [void]$script:DeskQueue.Remove($q); $s = $q.File; $script:DeskK++
            Set-Status ("Script: " + $s.BaseName) ((T "Script {0} di {1}") -f $script:DeskK, $script:DeskTotal) $G.App $C.Accent
            Show-Overall
            Write-Host "Desktop script: $($s.FullName)$(if ($q.When) { " ($($q.When))" })"
            try {
                # Senza console (CreateNoWindow) ma NON con -WindowStyle Hidden: quello nasconde anche la prima finestra
                # dello script (moduli WinForms/WPF, richieste password) e lo script resta li' invisibile.
                # -NonInteractive e stdin vuoto fanno fallire subito un Read-Host/pause invece di bloccare per sempre.
                # L'output (errori compresi) finisce nel log, per capire perche' uno script esce con un codice diverso da 0.
                $out = Join-Path $env:TEMP ("desk-" + [guid]::NewGuid().ToString('N') + ".txt")
                # File allegati allo script (finestra Condizione): cartella Allegati\<nome script>
                $env:DEPLOYBENCH_FILES = Join-Path $s.DirectoryName ("Allegati\" + $s.BaseName)
                # Predefinito: finestra di PowerShell visibile (si vede cosa fa e si puo' rispondere). Spento in Condizione...:
                # nessuna console, output nel log
                $noCon = $false; if ($DjC -and $DjC.ScriptNoConsole) { $pc = $DjC.ScriptNoConsole.PSObject.Properties["Desktop/$($s.Name)"]; $noCon = [bool]($pc -and [string]$pc.Value) }
                if (-not $noCon) {
                    $p = if ($s.Extension -eq '.ps1') { Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" "-NoProfile -ExecutionPolicy Bypass -File `"$($s.FullName)`"" -WorkingDirectory $s.DirectoryName -PassThru }
                         else { Start-Process "$env:SystemRoot\System32\cmd.exe" "/c `"`"$($s.FullName)`"`"" -WorkingDirectory $s.DirectoryName -PassThru }
                } else {
                $inner = if ($s.Extension -eq '.ps1') { "`"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$($s.FullName)`"" } else { "`"$($s.FullName)`"" }
                $psi = New-Object System.Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\cmd.exe", "/d /c `"$inner > `"$out`" 2>&1 < nul`""
                $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $s.DirectoryName
                $p = [System.Diagnostics.Process]::Start($psi)
                }
                # Non aspettare che finisca: resta attivo durante le app (es. tiene sveglio il PC). Se esce entro 3 secondi
                # e' uno script normale o un errore: si prosegue sotto. I background si segnano "fatti" in Stop-BgScripts
                # quando finiscono bene (codice 0 o chiusi a fine installazione): al retry non ripartono se sono già riusciti.
                $noWait = $false; if ($DjC -and $DjC.ScriptNoWait) { $pw = $DjC.ScriptNoWait.PSObject.Properties["Desktop/$($s.Name)"]; $noWait = [bool]($pw -and [string]$pw.Value) }
                if ($noWait) {
                    $null = $p.Handle
                    $sw = [Diagnostics.Stopwatch]::StartNew()
                    while (-not $p.HasExited -and $sw.Elapsed.TotalSeconds -lt 3) { Pump; Start-Sleep -Milliseconds 40 }
                    if (-not $p.HasExited) {
                        Write-Host "  stays running during the installation"
                        $script:BgScripts += [pscustomobject]@{ Name = $s.Name; Proc = $p; Out = $out }
                        $env:DEPLOYBENCH_FILES = $null
                        Add-Overall 1
                        continue
                    }
                }
                $late = Wait-Proc $p 60
                $env:DEPLOYBENCH_FILES = $null
                # Output dello script nel log (anche se interrotto). Redirezione di cmd = codifica della console (OEM)
                if (Test-Path $out) { $txt = (Get-Content $out -Raw -Encoding Oem -ErrorAction SilentlyContinue); if ($txt -and $txt.Trim()) { Write-Host (($txt.Trim() -split "`r?`n" | Select-Object -Last 40 | ForEach-Object { "  | $_" }) -join "`r`n") }; Remove-Item $out -Force -ErrorAction SilentlyContinue }
                if ($late) { Write-Host "  tempo massimo (60 min) superato: script interrotto"; $script:Failed += (T "Script {0} (oltre 60 minuti)") -f $s.Name }
                else {
                    Write-Host "  exit code: $($p.ExitCode)"
                    if ($p.ExitCode -ne 0) { $script:Failed += (T "Script {0} (codice {1})") -f $s.Name, $p.ExitCode } else { $script:DoneKeys += "Script:$($s.Name)" }
                }
            } catch { Write-Host "  error: $_"; $script:Failed += "Script $($s.Name)" }
            Save-Progress
            Add-Overall 1
        }
    }

    if ($Selected.Count -gt 0) {
        # Gli installer si copiano dalla chiavetta un'app alla volta, subito prima di installarla, e la copia si cancella
        # dopo: sul disco di Windows serve lo spazio di un'app sola (librerie di decine di GB comprese).
        function Copy-AppFiles($a) {
            $dst = Join-Path $Apps $a.Folder
            if (-not $Src) {
                if (-not (Test-Path $dst)) { Write-Host "USB stick not found and $($a.Name) is not on this PC."; $script:Failed += (T "Copia {0}") -f $a.Name }
                return $false
            }
            $from = Join-Path $Src ("OSDCloud\Apps\" + $a.Folder)
            if (-not (Test-Path $from)) {
                if (-not (Test-Path $dst)) { Write-Host "Folder not found on the USB stick: $from"; $script:Failed += (T "Copia {0}") -f $a.Name }
                return $false
            }
            $needMB = [double]$a.SizeMB
            try { $freeMB = [IO.DriveInfo]::new($env:SystemDrive).AvailableFreeSpace / 1MB } catch { $freeMB = 0 }
            if ($needMB -gt 0 -and $freeMB -gt 0 -and $needMB + 2048 -gt $freeMB) {
                Write-Host ("ERROR copying {0}: {1:0} MB needed, {2:0} MB free" -f $a.Name, $needMB, $freeMB)
                $script:Failed += (T "Copia {0}: spazio insufficiente sul disco di Windows") -f $a.Name; return $false
            }
            $Detail.Text = (T "Copia di {0} dalla chiavetta...") -f $a.Name
            New-Item -ItemType Directory -Force $dst | Out-Null
            $P = Start-Process "$env:SystemRoot\System32\robocopy.exe" `
                -ArgumentList ('"' + $from + '" "' + $dst + '" /E /R:2 /W:3 /NFL /NDL /NP') -PassThru -WindowStyle Hidden
            $to = Wait-Proc $P ([int](60 + $needMB / 1024 * 4))   # 60 minuti + 4 per GB (chiavette lente)
            if ($to -or $P.ExitCode -ge 8) { Write-Host "ERROR copying $($a.Name)"; $script:Failed += (T "Copia {0}") -f $a.Name }
            return $true
        }
        Add-Overall 1

        for ($k = 0; $k -lt $Selected.Count; $k++) {
            $a = $Selected[$k]
            if ($k -eq 0) { Invoke-DeskScripts 'before:all' } else { Invoke-DeskScripts ('after:' + $Selected[$k - 1].Id) }
            Invoke-DeskScripts ('before:' + $a.Id)
            $next = if ($k + 1 -lt $Selected.Count) { $Selected[$k + 1].Name } else { T "fine" }
            Set-Status ((T "Installazione di {0}") -f $a.Name) ((T "Applicazione {0} di {1}   |   poi: {2}") -f ($k + 1), $Selected.Count, $next) $G.App $C.Accent
            Show-Overall
            # Colonna "Internet": senza connessione l'app si salta (non e' un errore). Si controlla adesso, non all'inizio:
            # la connessione puo' essere arrivata nel frattempo
            if ($a.NeedsNet -and -not (Test-InternetNow)) {
                Write-Host "== $($a.Name) ==`r`n$($a.Name) skipped: it needs internet and this PC is not connected."
                $script:NoNet += [string]$a.Name; Add-Overall (Get-AppWeight $a); continue
            }
            $copied = Copy-AppFiles $a
            if ($Failed -like (((T "Copia {0}") -f $a.Name) + '*')) { if ($copied) { Remove-Item (Join-Path $Apps $a.Folder) -Recurse -Force -ErrorAction SilentlyContinue }; Add-Overall (Get-AppWeight $a); continue }
            # Installer da eseguire: campo Check (percorso relativo ad Apps, es. 'Bcu\bcu-setup.exe').
            # Check vuoto o senza file corrispondente: cerca un installer nella cartella dell'app (Apps\<Folder>),
            # altrimenti Start-Process apre la cartella in Explorer e l'app risulta installata senza installare nulla
            $chk = ([string]$a.Check).Trim(); if (-not $chk) { $chk = [string]$a.Folder }
            $File = Get-Item -LiteralPath (Join-Path $Apps $chk) -ErrorAction SilentlyContinue | Where-Object { $_ -isnot [System.IO.DirectoryInfo] } | Select-Object -First 1
            if (-not $File) { $File = Get-ChildItem (Join-Path $Apps $chk) -ErrorAction SilentlyContinue | Where-Object { $_ -isnot [System.IO.DirectoryInfo] -and $_.Extension -in '.exe', '.msi', '.ps1' } | Select-Object -First 1 }
            if (-not $File) { $File = Get-ChildItem (Join-Path $Apps ([string]$a.Folder)) -Recurse -ErrorAction SilentlyContinue | Where-Object { $_ -isnot [System.IO.DirectoryInfo] -and $_.Extension -in '.exe', '.msi', '.ps1' } | Sort-Object @{ Expression = { if ($_.BaseName -match 'setup|install') { 0 } else { 1 } } }, @{ Expression = 'Length'; Descending = $true } | Select-Object -First 1 }
            $FP   = if ($File) { $File.FullName } else { "" }
            $WD   = if ($File) { $File.DirectoryName } else { "" }
            $T    = if ($a.TimeoutMin) { [int]$a.TimeoutMin } elseif ($a.Type -eq 'office') { 90 } else { 30 }
            $FailBefore = $Failed.Count
            # Vecchi progetti con la cartella di destinazione: {Dest} e $env:DEPLOYBENCH_DEST, sul disco di Windows
            $AppArgs = [string]$a.Args; $env:DEPLOYBENCH_DEST = $null; $env:DEPLOYBENCH_FILES = $null
            if (($a.DestAsk -or $AppArgs.Contains('{Dest}')) -and (Get-Command Get-StudioAppDestPath -ErrorAction SilentlyContinue)) {
                $dir = Get-StudioAppDestPath "$env:SystemDrive" $a
                try { New-Item -ItemType Directory -Force $dir -ErrorAction Stop | Out-Null } catch { Write-Host "  folder not created: $_" }
                $env:DEPLOYBENCH_DEST = $dir; $AppArgs = $AppArgs.Replace('{Dest}', $(if ($dir -match '^[A-Za-z]:\\$') { $dir } else { $dir.TrimEnd('\') }))
                Write-Host "  destination: $dir"
                # Elenco per gli script del desktop (collegamenti, librerie...): C:\OSDCloud\Studio\AppDest.json, Id = cartella
                try { $ad = @{}; if (Test-Path "$StudioDir\AppDest.json") { (Get-Content "$StudioDir\AppDest.json" -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $ad[$_.Name] = $_.Value } }
                      $ad[[string]$a.Id] = $dir; $ad | ConvertTo-Json | Set-Content "$StudioDir\AppDest.json" -Encoding UTF8 } catch {}
            }
            switch ($a.Type) {
                'msi' {
                    Invoke-Step $a.Name $FP "msiexec.exe" (('/i "' + $FP + '" /qn /norestart ' + $AppArgs).Trim()) -WorkDir $WD -TimeoutMin $T -SoftTimeout:([bool]$a.Soft)
                }
                'ps1' {
                    $ws = if ($a.ShowWindow) { 'Normal' } else { 'Hidden' }   # colonna "Console": finestra di PowerShell visibile
                    Invoke-Step $a.Name $FP "powershell.exe" -Capture:(-not $a.ShowWindow) ("-NoProfile $(if (-not $a.ShowWindow) { '-NonInteractive ' })-ExecutionPolicy Bypass -WindowStyle $ws -File `"" + $FP + '" ' + $AppArgs).Trim() -WorkDir $WD -TimeoutMin $T -SoftTimeout:([bool]$a.Soft)
                }
                'office' {
                    $Cfg = Join-Path $Apps ($a.Folder + "\configuration.xml")
                    Invoke-Step $a.Name $Cfg $FP ('/configure "' + $Cfg + '"') -WorkDir $WD -TimeoutMin $T
                    if ($Failed -notcontains $a.Name) {
                        $Word = @("$env:ProgramFiles\Microsoft Office\root\Office16\WINWORD.EXE",
                                  "${env:ProgramFiles(x86)}\Microsoft Office\root\Office16\WINWORD.EXE")
                        $Detail.Text = T "Verifica installazione di Office..."
                        # Prodotti Click-to-Run installati (vale anche se configuration.xml esclude Word)
                        $C2R = { try { [string](Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration" -ErrorAction Stop).ProductReleaseIds } catch { "" } }
                        # setup.exe dell'ODT spesso si aggiorna da solo: rilancia una copia nuova ed esce subito con 0
                        # mentre l'installazione continua. Finche' setup.exe o il client Click-to-Run lavorano si aspetta
                        # (fino al tempo massimo dell'app), poi al massimo 2 minuti ancora.
                        $OfficeBusy = { [bool](Get-Process -Name setup, OfficeC2RClient -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'setup' -or ($_.Path -and $_.Path -like "$WD*") -or ($_.Path -and $_.Path -match 'Office|ClickToRun') }) }
                        $osw = [Diagnostics.Stopwatch]::StartNew(); $idle = [Diagnostics.Stopwatch]::StartNew()
                        while (-not ($Word | Where-Object { Test-Path $_ }) -and -not (& $C2R) -and $osw.Elapsed.TotalMinutes -lt $T -and $idle.Elapsed.TotalMinutes -lt 2) {
                            if (& $OfficeBusy) { $idle.Restart() }
                            Wait-Ms 2000
                        }
                        Write-Host ("Office: checked after {0:0} s" -f $osw.Elapsed.TotalSeconds)
                        if (-not ($Word | Where-Object { Test-Path $_ }) -and -not (& $C2R)) {
                            Write-Host "Office: no Click-to-Run product installed (installer ended or time limit reached)."
                            $Failed += (T "{0} (Office non risulta installato)") -f $a.Name
                        }
                    }
                }
                default {
                    Invoke-Step $a.Name $FP $FP $AppArgs -WorkDir $WD -TimeoutMin $T -SoftTimeout:([bool]$a.Soft)
                }
            }
            # Verifica (colonna "Verifica"): i file indicati devono esistere. Alcuni installer finiscono il lavoro in un
            # processo figlio: si riprova per un minuto prima di dichiarare l'app non riuscita.
            if ($Failed.Count -eq $FailBefore -and ([string]$a.Verify).Trim() -and (Get-Command Get-StudioVerifyMissing -ErrorAction SilentlyContinue)) {
                $vsw = [Diagnostics.Stopwatch]::StartNew()
                do { $miss = @(Get-StudioVerifyMissing ([string]$a.Verify) ([string]$env:DEPLOYBENCH_DEST)); if (-not $miss.Count) { break }; Wait-Ms 3000 } while ($vsw.Elapsed.TotalSeconds -lt 60)
                if ($miss.Count) { Write-Host "  verify failed, missing: $($miss -join '; ')"; $script:Failed += (T "{0}: installazione non verificata, manca {1}") -f $a.Name, ($miss -join '; ') }
                else { Write-Host "  verify: ok" }
            }
            $env:DEPLOYBENCH_DEST = $null
            if ($copied) { Remove-Item (Join-Path $Apps $a.Folder) -Recurse -Force -ErrorAction SilentlyContinue }   # copia dell'installer: non serve piu'
            if ($Failed.Count -eq $FailBefore) { $script:DoneKeys += "App:$($a.Id)" }
            Save-Progress
            Add-Overall (Get-AppWeight $a)
        }
        Invoke-DeskScripts ('after:' + $Selected[$Selected.Count - 1].Id)
    }
    else {
        Write-Host "No applications to install."
    }

    # Script personalizzati sul desktop rimasti (predefinito: dopo tutte le app)
    Invoke-DeskScripts 'end'
    $env:DEPLOYBENCH_FILES = $null

    # Passi personalizzati della sequenza di attivita' (fase Desktop)
    $DeployAll = $null; $SelAll = $null
    try { $DeployAll = Get-Content "$StudioDir\Deploy.json" -Raw -Encoding UTF8 | ConvertFrom-Json; $SelAll = Get-Content "$StudioDir\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
    if ($DeployAll -and $SelAll -and -not $Demo -and (Get-Command Invoke-StudioSteps -ErrorAction SilentlyContinue)) {
        $deskSteps = @($DeployAll.TaskSteps | Where-Object { $_ -and $_.Enabled -and $_.Phase -eq 'Desktop' -and (-not $_.Ts -or $_.Ts -eq $SelAll.TaskSequence) })
        if ($deskSteps.Count) {
            Set-Status (T "Passi della sequenza") ((T "{0} passi") -f $deskSteps.Count) $G.App $C.Accent
            # Riusciti tutti una volta: a un nuovo tentativo (per altre app fallite) non si rifanno
            if ($script:DoneKeys -contains 'Steps:Desktop') { Write-Host "Task sequence steps already run." }
            else {
                $f0 = $Failed.Count
                try { foreach ($e in @(Invoke-StudioSteps $DeployAll $SelAll 'Desktop' (Find-StudioRoot))) { if ($e) { $Failed += (T "Passo {0}") -f $e } } } catch { $Failed += $_.Exception.Message }
                if ($Failed.Count -eq $f0) { $script:DoneKeys += 'Steps:Desktop' }
            }
        }
    }

    Stop-BgScripts

    if (Test-Desk 'RemoveDefaultUser0') { try {
        $SA = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList"
        New-Item $SA -Force | Out-Null
        New-ItemProperty $SA -Name "defaultuser0" -Value 0 -PropertyType DWord -Force | Out-Null
        Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^defaultuser\d+$' } | Remove-LocalUser -ErrorAction SilentlyContinue
        Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue |
            Where-Object { $_.LocalPath -match '\\defaultuser\d+$' } | Remove-CimInstance -ErrorAction SilentlyContinue
    } catch {} }

    if ($Failed.Count -eq 0 -and -not $Demo) {
        Invoke-StudioDemote
        if (Test-Desk 'CleanupWhenDone') { Remove-DeployLeftovers }
        else {
            # Senza pulizia restano i file, ma la finestra non deve ripartire a ogni accesso
            Remove-Item $StateFile -Force -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName "OSDCloud-InstallApps" -Confirm:$false -ErrorAction SilentlyContinue
        }
    }
}
catch [System.OperationCanceledException] { }
catch {
    Write-Host "UNEXPECTED ERROR: $($_.Exception.Message)"
    $Failed += (T "Errore imprevisto: {0}") -f $_.Exception.Message
}

Stop-BgScripts   # anche dopo un errore imprevisto o se la finestra e' stata chiusa

# Qualcosa e' fallito: al prossimo accesso si chiede se riprovare (solo quello che manca) o rinunciare
if ($Failed.Count -gt 0 -and -not $Demo -and -not $script:Abandoned) {
    try { @{ Date = (Get-Date -Format s); Failed = @($Failed); Why = $script:FailWhy; Done = @($script:DoneKeys | Select-Object -Unique) } | ConvertTo-Json | Set-Content $StateFile -Encoding UTF8 } catch { Write-Host "State not saved: $_" }
}
# ===================== Riepilogo finale (nella stessa finestra) =====================
try {
    if ($script:Abandoned) { return }
    $PendingName = $false
    try {
        $a1 = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName").ComputerName
        $a2 = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName").ComputerName
        if ($a1 -and $a1 -ne $a2) { $PendingName = $true; $Sub.Text = "$a2  ->  $a1 " + (T "(dopo il riavvio)") }
    } catch {}

    $Footer.Visible = $false
    # Contenuto della finestra nel riepilogo: titolo, righe, testo, log e pulsanti (testo, scelta, stile); l'altezza segue
    $script:Card = $null
    function Set-View($Glyph, $Color, [string]$TitleText, $Rows, [string]$Text, [string]$LogFile, $Left, $Right) {
        $script:Indet = $false
        $Track.Visible = $false; $Pct.Visible = $false; $Step.Visible = $false
        if ($script:Card) { $Form.Controls.Remove($script:Card); $script:Card.Dispose(); $script:Card = $null }
        $Title.Text = $TitleText; $Icon.Text = $Glyph; $Icon.ForeColor = $Color
        $y = S 74
        $Rows = @($Rows | Where-Object { $_ })   # @($null) conta una voce
        if ($Rows.Count) { $script:Card = New-Card $Form 20 74 ($W - 40) $Rows; $y = $script:Card.Bottom + (S 12) }
        $Detail.Text = $Text; $Detail.Top = $y; $Detail.Height = [math]::Min([int]([System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height * 0.5), (Get-TextHeight $Detail)); $y = $Detail.Bottom
        $script:LogShown = $LogFile; $LogLink.Visible = [bool]$LogFile
        if ($LogFile) { $LogLink.Top = $y + (S 2); $y = $LogLink.Bottom }
        $y += S 14
        foreach ($b in $BtnMain, $BtnClose, $BtnClean) { $b.Visible = $false }
        $place = { param($b, $d) $b.Text = $d[0]; $b.Tag = $d[1]; Set-BtnStyle $b $d[2]; $b.Top = $y
            $b.Width = [math]::Max((S 96), [System.Windows.Forms.TextRenderer]::MeasureText($b.Text, $b.Font).Width + (S 30)); Set-Round $b 8; $b.Visible = $true }
        $x = S ($W - 20); $k = 0
        foreach ($d in @($Right | Where-Object { $_ })) { $b = @($BtnMain, $BtnClose)[$k++]; & $place $b $d; $x -= $b.Width; $b.Left = $x; $x -= S 10 }
        if ($Left) { & $place $BtnClean $Left; $BtnClean.Left = if ($Left[2] -eq 'link') { S 5 } else { S 20 } }   # il testo rosso resta allineato al resto
        $Form.Height = $y + $BtnMain.Height + (S 18)
        $Form.ActiveControl = $null   # niente bordo bianco, e un Invio premuto per caso non riavvia
        Set-Round $Form 18; Set-Corner; $Form.Invalidate()
        $script:Choice = $null; Pump
    }
    function Wait-Choice { while (-not $script:Choice -and $Form.Visible) { Pump; Start-Sleep -Milliseconds 40 } }

    $restart = @((T "Riavvia ora"), 'reboot', 'primary'); $close = @((T "Chiudi"), 'close', 'normal')
    $rows = @($Failed | ForEach-Object { @{ Kind = 'fail'; Text = $_; Why = $script:FailWhy[[string]$_] } })
    $rows += @($script:RebootFor | ForEach-Object { @{ Kind = 'wait'; Text = $_; Why = T "si completa al riavvio" } })
    $rows += @($script:NoNet | ForEach-Object { @{ Kind = 'note'; Text = $_; Why = T "saltata: manca internet" } })
    $rows += @($script:Notes | ForEach-Object { @{ Kind = 'note'; Text = $_ } })
    $showSummary = {
        if ($Failed.Count -gt 0) {
            Set-View $G.Warn $C.Warn (T "Configurazione incompleta") $rows (T "Al prossimo accesso potrai riprovare quello che manca.") $Log @((T "Rimuovi tutto"), 'clean', 'link') @($restart, $close)
        } else {
            $msg = if ($PendingName) { T "Applicazioni installate. Riavvia per applicare il nome del computer." }
                   elseif ($script:RebootFor.Count) { T "Applicazioni installate. Riavvia per completare." }
                   elseif ($script:NoNet.Count) { T "Installazione finita. Le app saltate vanno installate a mano quando c'e' internet. Puoi togliere la chiavetta." }
                   else { T "Tutte le applicazioni sono installate. Puoi togliere la chiavetta." }
            Set-View $G.Check $C.Ok (T "PC pronto") $rows $msg $(if ($script:Notes.Count -or $script:NoNet.Count) { $Log }) $null @($restart, $close)
        }
    }
    if (-not $Demo) { Save-DeployLogs }   # subito: se il PC viene riavviato dal menu Start i log non si perdono
    & $showSummary
    if (-not (Test-Desk 'ProgressWindow')) { $script:Choice = 'close' } else { [System.Media.SystemSounds]::Asterisk.Play() }
    Wait-Choice
    while ($script:Choice -eq 'clean') {
        Set-View $G.Warn $C.Err (T "Rimuovere tutto?") $null (T $RemoveText) $null @((T "Si', rimuovi"), 'confirm', 'danger') @(, @((T "Annulla"), 'back', 'normal'))
        Wait-Choice
        if ($script:Choice -eq 'back') { & $showSummary; Wait-Choice }
    }
    if ($script:Choice -eq 'confirm') {
        Set-View $G.Gear $C.Accent (T "Pulizia in corso...") $null (T "Cancello gli installer copiati e i file del deploy.") $null $null $null
        Wait-Ms 300
        if (-not $Demo) { Invoke-CleanNow }
        Set-View $G.Check $C.Ok (T "Pulizia completata") @($rows | Where-Object { $_.Kind -eq 'wait' }) (T "Non verra' chiesto piu' nulla. Riavvia per finire la pulizia.") "$env:SystemRoot\Logs\DeployBench\Apps.log" $null @($restart, $close)
        Wait-Choice
    }
    if ($script:Choice -eq 'reboot') {
        $script:DoReboot = $true
        # Windows Update in background: si aspetta (max 60 minuti) dicendolo, invece di sparire e riavviare molto dopo
        if (-not $Demo -and (Test-WuRunning)) {
            Set-View $G.Gear $C.Accent (T "Windows Update sta finendo") $null (T "Il PC si riavvia da solo appena ha finito.") $null $null @(, @((T "Riavvia subito"), 'force', 'normal'))
            $sw = [Diagnostics.Stopwatch]::StartNew()
            while (-not $script:Choice -and $Form.Visible -and $sw.Elapsed.TotalMinutes -lt 60 -and (Test-WuRunning)) { Wait-Ms 1000 }
        }
    }
}
finally {
    $Anim.Stop()
    $Form.Close()
    if (-not $Demo) {
        if (-not $script:Cleaned) { Stop-Transcript | Out-Null; Save-DeployLogs }
        if ($script:WipeBase) {
            # Windows Update in background (Finish) usa C:\OSDCloud: si pulisce quando ha finito (max 60 minuti), oppure
            # al prossimo avvio se il riavvio e' gia' stato scelto
            if (-not $script:DoReboot) { for ($i = 0; $i -lt 180 -and (Test-WuRunning); $i++) { Start-Sleep 20 } }
            if (Test-WuRunning) { Register-BootCleanup } else { Remove-DeployBase }
        }
    }
    $Mutex.ReleaseMutex()
}
if ($script:DoReboot -and -not $Demo) {
    shutdown.exe /r /t 3 /c (T "Riavvio per completare la configurazione")
}
