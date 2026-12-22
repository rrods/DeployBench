# DeployBench - primo avvio (SYSTEM). Lanciato da SetupComplete.cmd: registra un'attivita' e termina subito,
# il lavoro vero gira in background (script personalizzati, driver, nome PC, attivita' delle app al logon).
param([switch]$Background)
$ErrorActionPreference = "Continue"
$Base = "C:\OSDCloud"
$Logs = "$Base\Logs"
$St   = "$Base\Studio"
New-Item -ItemType Directory -Force $Logs | Out-Null

# Attivita' al logon (finestra di avanzamento, internet, app, script desktop). Registrata gia' dal launcher, prima
# dell'OOBE: con accesso automatico o OOBE senza pagine l'utente puo' entrare prima che Finish finisca, e un
# trigger AtLogOn registrato dopo l'accesso non scatta. Install-Apps aspetta comunque Finish.done.
function Register-InstallAppsTask {
    $Deploy = $null; $Sel = $null
    try { $Deploy = Get-Content "$St\Deploy.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
    try { $Sel = Get-Content "$St\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
    $D = if ($Deploy) { $Deploy.Rules.Desktop } else { $null }
    # Anche solo script o passi della fase Desktop richiedono la finestra (e' lei che li esegue)
    $deskWork = [bool](Get-ChildItem "$St\Desktop" -Include *.ps1, *.cmd, *.bat -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1)
    if (-not $deskWork -and $Deploy) { $deskWork = [bool](@($Deploy.TaskSteps | Where-Object { $_ -and $_.Enabled -and $_.Phase -eq 'Desktop' }).Count) }
    # DemoteUser: e' Install-Apps che a fine giro toglie l'utente standard dagli amministratori
    $wantUi = (-not $D) -or $D.ProgressWindow -or $D.AskInternet -or ($Sel -and @($Sel.Apps).Count -gt 0) -or $deskWork -or ($Sel -and $Sel.DemoteUser)
    if ($wantUi -and (Test-Path "$St\Install-Apps.ps1")) {
        if (Get-ScheduledTask -TaskName "OSDCloud-InstallApps" -ErrorAction SilentlyContinue) { return }
        $A = New-ScheduledTaskAction -Execute "powershell.exe" -Argument '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "C:\OSDCloud\Studio\Install-Apps.ps1"'
        $T = New-ScheduledTaskTrigger -AtLogOn
        $P = New-ScheduledTaskPrincipal -GroupId "S-1-5-32-544" -RunLevel Highest
        $S = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 8) -Priority 4   # 4 = normale (predefinita 7, lenta al primo accesso)
        Register-ScheduledTask -TaskName "OSDCloud-InstallApps" -Action $A -Trigger $T -Principal $P -Settings $S -Force | Out-Null
        Write-Host "Task OSDCloud-InstallApps registered."
    }
}

if (-not $Background) {
    Start-Transcript -Path "$Logs\SetupComplete-launcher.log" -Append | Out-Null
    try {
        Copy-Item $PSCommandPath "$Base\Finish.ps1" -Force
        $Action    = New-ScheduledTaskAction -Execute "powershell.exe" -Argument '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\OSDCloud\Finish.ps1" -Background'
        $Trigger   = New-ScheduledTaskTrigger -AtStartup
        $Principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
        $Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 4) -Priority 4
        Register-ScheduledTask -TaskName "OSDCloud-Finish" -Action $Action -Trigger $Trigger -Principal $Principal -Settings $Settings -Force | Out-Null
        # Lo SetupComplete di OSDCloud chiama questo script e poi spesso riavvia o spegne: Finish verrebbe interrotto
        # a meta' (e rifarebbe i passi al riavvio). In quel caso parte al prossimo avvio con il trigger AtStartup.
        $osdSc = "$env:SystemRoot\Setup\Scripts\SetupComplete.ps1"
        $restartAfter = (Test-Path $osdSc) -and ((Get-Content $osdSc -Raw -ErrorAction SilentlyContinue) -match 'Restart-Computer|Stop-Computer|shutdown(\.exe)?\s+/[rs]')
        if ($restartAfter) { Write-Host "OSDCloud restarts after SetupComplete: OSDCloud-Finish will run at the next boot." }
        else { Start-ScheduledTask -TaskName "OSDCloud-Finish"; Write-Host "Task OSDCloud-Finish started." }
    } catch { Write-Host "ERROR launcher: $($_.Exception.Message)" }
    try { Register-InstallAppsTask } catch { Write-Host "ERROR apps task: $($_.Exception.Message)" }
    Stop-Transcript | Out-Null
    exit 0
}

Start-Transcript -Path "$Logs\Finish.log" -Append | Out-Null
$Mutex = New-Object System.Threading.Mutex($false, "Global\OSDCloudFinish")
$own = try { $Mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $true }
if (-not $own) { Stop-Transcript | Out-Null; exit 0 }
$Done = "$Base\Finish.done"
if (Test-Path $Done) { Unregister-ScheduledTask -TaskName "OSDCloud-Finish" -Confirm:$false -ErrorAction SilentlyContinue; Stop-Transcript | Out-Null; exit 0 }

if (Test-Path "$St\Studio.Common.ps1") { . "$St\Studio.Common.ps1" } else { function Find-StudioRoot { $null } }
# Errori mostrati dalla finestra delle app: in inglese se il progetto e' in inglese (T in Studio.Common.ps1)
if (-not (Get-Command T -CommandType Function -ErrorAction SilentlyContinue)) { function T([string]$Text) { $Text } }
$Deploy = $null; $Sel = $null
try { $Deploy = Get-Content "$St\Deploy.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
try { $Sel = Get-Content "$St\Selection.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
$Root = $null
$FinishErrors = New-Object System.Collections.ArrayList   # scritti in Finish.done: la finestra delle app li mostra
function Add-FinishError([string]$Msg) { Write-Host "ERROR: $Msg"; [void]$script:FinishErrors.Add($Msg) }
function Copy-LogsToUsb { if ($script:Root -and (Get-Command Test-StudioRootWriteAllowed -ErrorAction SilentlyContinue) -and (Test-StudioRootWriteAllowed $script:Root $script:Deploy) -and ((-not (Get-Command Test-StudioWritable -ErrorAction SilentlyContinue)) -or (Test-StudioWritable $script:Root))) { try { $d = Join-Path $script:Root ("OSDCloud\Logs\" + $env:COMPUTERNAME); New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item "$Logs\*.log" $d -Force -ErrorAction SilentlyContinue } catch {} } }

try {
    # Script personalizzati (Config\Scripts\SetupComplete\Custom)
    # Ordine: colonna Ordine della pagina Script (numerati prima), poi per nome
    $custom = @(Get-ChildItem "$PSScriptRoot\Custom", "C:\OSDCloud\Scripts\SetupComplete\Custom" -Filter *.ps1 -ErrorAction SilentlyContinue | Sort-Object Name -Unique)
    if (Get-Command Get-StudioScriptSeq -ErrorAction SilentlyContinue) { $custom = @($custom | Sort-Object @{ Expression = { $n = Get-StudioScriptSeq $Deploy 'SetupComplete' $_.Name; if ($n -gt 0) { $n } else { [int]::MaxValue } } }, Name) }
    foreach ($s in $custom) {
        $mark = "$Base\Custom.done\$($s.Name).ok"
        if (Test-Path $mark) { Write-Host "Custom script already run: $($s.Name)"; continue }
        if ((Get-Command Test-StudioCondition -ErrorAction SilentlyContinue) -and -not (Test-StudioCondition (Get-StudioScriptCondition $Deploy 'SetupComplete' $s.Name) $Sel $s.Name)) { Write-Host "Custom script skipped (condition is false): $($s.Name)"; continue }
        Write-Host "Custom script: $($s.Name)"
        $env:DEPLOYBENCH_FILES = Join-Path $s.DirectoryName ("Allegati\" + $s.BaseName)   # file allegati (finestra Condizione)
        # In un processo a parte: un 'exit' nello script non chiude Finish, e c'e' un tempo massimo
        try { $p = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$($s.FullName)`"") -PassThru -NoNewWindow -WorkingDirectory $s.DirectoryName
              $c = if (Get-Command Wait-StudioProc -ErrorAction SilentlyContinue) { Wait-StudioProc $p 60 } else { $p.WaitForExit(); $p.ExitCode }
              Write-Host "  exit code: $c"
              if ($c -eq 0) { New-Item -ItemType Directory -Force "$Base\Custom.done" | Out-Null; Set-Content $mark (Get-Date -Format s) }
              else { Add-FinishError ((T "Script {0}: codice di uscita {1}") -f $s.Name, $c) } } catch { Add-FinishError "Script $($s.Name): $($_.Exception.Message)" }
        $env:DEPLOYBENCH_FILES = $null
    }

    # Chiavetta (serve per driver non integrati e installer delle app)
    $Hash = if ($Deploy -and $Deploy.Autopilot) { $Deploy.Autopilot.Hash } else { $null }
    $needUsb = ($Sel -and $Sel.DriverFolder -and -not (Test-Path "$Base\DriversInjected.txt")) -or ($Sel -and @($Sel.Apps).Count -gt 0) -or ($Hash -and $Hash.Export) -or (Test-Path "$St\UserState.txt")
    if ($needUsb) {
        # La finestra sul desktop legge WaitUsb.json e chiede di inserire la chiavetta (con il tempo che resta)
        $WaitUsb = "$St\WaitUsb.json"; $sw = [Diagnostics.Stopwatch]::StartNew()
        $Root = Find-StudioRoot
        if (-not $Root) {
            Write-Host "USB stick not found: looking for it for 10 minutes"
            $why = @(); if ($Sel.DriverFolder -and -not (Test-Path "$Base\DriversInjected.txt")) { $why += 'Drivers' }; if (Test-Path "$St\UserState.txt") { $why += 'UserState' }; if ($Hash -and $Hash.Export) { $why += 'Autopilot' }; if (@($Sel.Apps).Count) { $why += 'Apps' }
            try { [ordered]@{ Since = (Get-Date).ToString('o'); Until = (Get-Date).AddMinutes(10).ToString('o'); Why = $why } | ConvertTo-Json | Set-Content $WaitUsb -Encoding UTF8 } catch {}
            while (-not $Root -and $sw.Elapsed.TotalMinutes -lt 10) { Start-Sleep 5; $Root = Find-StudioRoot }
            Remove-Item $WaitUsb -Force -ErrorAction SilentlyContinue
        }
        if ($Root) { Write-Host "USB stick: $Root" } else { Add-FinishError (T "Chiavetta non trovata dopo 10 minuti (driver/dati utente dalla chiavetta non installati)") }
    }


    # Credenziali (dominio o password dell'account): l'unattend con la password non deve restare sul disco.
    # Qui solo la copia di Studio: quelli in Panther servono ancora all'OOBE (account, accesso automatico),
    # si cancellano in fondo, a OOBE finito (e comunque al primo accesso da Install-Apps).
    $HasSecrets = $Sel -and ($Sel.Domain -or $Sel.HasSecrets)
    if ($HasSecrets) { Remove-Item "$St\Unattend.xml" -Force -ErrorAction SilentlyContinue }
    if ($Sel -and $Sel.Domain) {
        $cs = Get-CimInstance Win32_ComputerSystem
        if ($cs.PartOfDomain) { Write-Host "Domain: joined to $($cs.Domain)" } else { Add-FinishError ((T "PC NON unito al dominio {0} (vedi C:\Windows\debug\NetSetup.log)") -f $Sel.Domain) }
    }

    # Dati utente (USMT): ripristino prima del primo accesso
    if (Test-Path "$St\UserState.txt") {
        try {
            $rel = (Get-Content "$St\UserState.txt" -Raw).Trim()
            $bases = @('C:\DeployBenchCache\OSDCloud'); if ($Root) { $bases += Join-Path $Root 'OSDCloud' }
            $base = $bases | Where-Object { (Test-Path (Join-Path $_ $rel)) -and (Test-Path (Join-Path $_ 'Tools\USMT\amd64\loadstate.exe')) } | Select-Object -First 1
            if (-not $base) { throw ((T "archivio USMT o loadstate.exe non trovati ({0})") -f $rel) }
            $usmt = Join-Path $base 'Tools\USMT\amd64'
            $a = @("`"$(Join-Path $base $rel)`"", '/c', '/lac', '/v:5', "/l:`"$Logs\loadstate.log`"", "/progress:`"$Logs\loadstate-progress.log`"")
            if (-not $Deploy.UserState -or $Deploy.UserState.Docs) { $a += "/i:`"$usmt\MigDocs.xml`"" }
            if (-not $Deploy.UserState -or $Deploy.UserState.Apps) { $a += "/i:`"$usmt\MigApp.xml`"" }
            $p = Start-Process "$usmt\loadstate.exe" -ArgumentList $a -Wait -PassThru -NoNewWindow -WorkingDirectory $usmt
            Write-Host "loadstate exit code: $($p.ExitCode)"
            # USMT: 0 = ok, 3 = ok con errori saltati (/c). Gli account locali migrati restano DISATTIVATI (senza /lae):
            # verrebbero creati senza password; vanno attivati a mano impostando una password.
            if ($p.ExitCode -in 0, 3) { Rename-Item "$St\UserState.txt" 'UserState.done' -Force }
            else { Add-FinishError ((T "Ripristino dati utente (loadstate) non riuscito: codice {0}, vedi {1}") -f $p.ExitCode, "$Logs\loadstate.log") }
        } catch { Add-FinishError ((T "Ripristino dati utente: {0}") -f $_.Exception.Message) }
    }

    # Passi personalizzati della sequenza (primo avvio, SYSTEM)
    if (Get-Command Invoke-StudioSteps -ErrorAction SilentlyContinue) {
        try { $e = Invoke-StudioSteps $Deploy $Sel 'FirstBoot' $Root; if ($e) { Add-FinishError ((T "Passi con errori: {0}") -f ($e -join '; ')) } } catch { Add-FinishError ((T "Passi: {0}") -f $_.Exception.Message) }
    }

    # Attivita' al logon: finestra di avanzamento, internet, applicazioni
    # Di solito gia' registrata dal launcher; qui solo se mancasse
    try { Register-InstallAppsTask } catch { Write-Host "ERROR apps task: $($_.Exception.Message)" }
    # Autopilot: CSV dell'hash sulla chiavetta; caricamento online al primo accesso (serve l'utente)
    if ($Hash -and $Hash.Export -and (Test-Path "$St\Autopilot-Hash.ps1")) { & "$St\Autopilot-Hash.ps1" -Export -Root $Root }
    $Audit = $Deploy -and $Deploy.Rules.Deploy.AuditMode -and $Deploy.Rules.Deploy.AuditAutopilot
    if ($Hash -and $Hash.Upload -and -not $Audit -and (Test-Path "$St\Autopilot-Hash.ps1")) {
        # Copia fuori da C:\OSDCloud\Studio: la pulizia finale delle app cancella quella cartella, il caricamento puo' venire dopo
        New-Item -ItemType Directory -Force 'C:\OSDCloud\Autopilot' | Out-Null
        Copy-Item "$St\Autopilot-Hash.ps1", "$St\Deploy.json", "$St\Studio.Common.ps1", "$St\Lang-en.json" 'C:\OSDCloud\Autopilot\' -Force -ErrorAction SilentlyContinue
        $A = New-ScheduledTaskAction -Execute "powershell.exe" -Argument '-NoProfile -ExecutionPolicy Bypass -Command "& ''C:\OSDCloud\Autopilot\Autopilot-Hash.ps1'' -Upload; if ($LASTEXITCODE -eq 0) { Unregister-ScheduledTask -TaskName OSDCloud-AutopilotUpload -Confirm:$false; Set-Location C:\; Remove-Item C:\OSDCloud\Autopilot -Recurse -Force -ErrorAction SilentlyContinue; if (-not (Get-ChildItem C:\OSDCloud -Force -ErrorAction SilentlyContinue)) { Remove-Item C:\OSDCloud -Force -ErrorAction SilentlyContinue } }"'
        $T = New-ScheduledTaskTrigger -AtLogOn
        $P = New-ScheduledTaskPrincipal -GroupId "S-1-5-32-544" -RunLevel Highest
        $S = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName "OSDCloud-AutopilotUpload" -Action $A -Trigger $T -Principal $P -Settings $S -Force | Out-Null
        Write-Host "Task OSDCloud-AutopilotUpload registered."
    }
    Copy-LogsToUsb

    # Driver: pnputil solo se l'integrazione in WinPE non e' avvenuta
    try {
        if (Test-Path "$Base\DriversInjected.txt") { Write-Host "Drivers already added in WinPE: $((Get-Content "$Base\DriversInjected.txt" -Raw).Trim())" }
        elseif ($Sel -and $Sel.DriverFolder -and $Root) {
            $DriverSrc = Join-Path "$Root\OSDCloud\Drivers" $Sel.DriverFolder
            if (-not (Test-Path $DriverSrc)) { throw ((T "cartella driver mancante: {0}") -f $DriverSrc) }
            Write-Host "Installing drivers: $($Sel.DriverFolder)"
            pnputil.exe /add-driver "$DriverSrc\*.inf" /subdirs /install
            Write-Host "pnputil exit code: $LASTEXITCODE"
        } else { Write-Host "No model drivers to install." }
    } catch { Add-FinishError ((T "Driver: {0}") -f $_.Exception.Message) }

    # Nome computer: se l'unattend non l'ha applicato rinomino (effettivo al riavvio)
    try {
        $Want = if ($Sel) { [string]$Sel.ComputerName } else { '' }
        if ($Want -and $Want -ne $env:COMPUTERNAME) { Rename-Computer -NewName $Want -Force -ErrorAction Stop; Write-Host "Computer renamed to $Want (after the restart)." }
        elseif ($Want) { Write-Host "Computer name: $Want" }
    } catch { Add-FinishError ((T "Rinomina in {0} non riuscita: {1}") -f $Want, $_.Exception.Message) }

    # Password Wi-Fi salvata in chiaro da OSDCloud in WinPE: non deve restare sul PC
    Remove-Item "$Base\Configs\WiFi.JSON", "$Base\configs\WiFi.json" -Force -ErrorAction SilentlyContinue
    Set-Content $Done (ConvertTo-Json -Compress -InputObject ([ordered]@{ Done = (Get-Date -Format s); Errors = @($FinishErrors) }))
    Unregister-ScheduledTask -TaskName "OSDCloud-Finish" -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "Finish completed$(if ($FinishErrors.Count) { " with $($FinishErrors.Count) errors" })."
    Copy-LogsToUsb
    # A OOBE concluso: (1) l'unattend con credenziali in Panther si cancella solo ora (serviva per account e accesso
    # automatico); (2) l'account del wizard deve essere amministratore: nell'unattend il gruppo e' scritto per nome
    # ("Administrators"), qui lo garantisco per SID, che vale in ogni lingua di Windows.
    $Acc = if ($Deploy -and $Deploy.Rules) { $Deploy.Rules.Account } else { $null }
    $WantAdmin = $Acc -and $Acc.Create -and $Sel -and $Sel.UserName -and ($Acc.Administrator -or $Sel.DemoteUser)
    if ($HasSecrets -or $WantAdmin) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalMinutes -lt 90) {
            $s = Get-ItemProperty 'HKLM:\SYSTEM\Setup' -ErrorAction SilentlyContinue
            if ($s -and [int]$s.OOBEInProgress -eq 0 -and [int]$s.SystemSetupInProgress -eq 0) { break }
            Start-Sleep 20
        }
        if ($HasSecrets) {
            foreach ($u in "$env:SystemRoot\Panther\Unattend\Unattend.xml", "$env:SystemRoot\Panther\unattend.xml") { Remove-Item $u -Force -ErrorAction SilentlyContinue }
            Write-Host "Unattend with credentials removed from Panther (after $([int]$sw.Elapsed.TotalMinutes) min)."
        }
        if ($WantAdmin) {
            try {
                $sam = if (Get-Command Get-StudioSamName -ErrorAction SilentlyContinue) { Get-StudioSamName ([string]$Sel.UserName) } else { [string]$Sel.UserName }
                $lu = Get-LocalUser -Name $sam -ErrorAction Stop
                $isAdmin = @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction SilentlyContinue | Where-Object { $_.SID -eq $lu.SID }).Count -gt 0
                if (-not $isAdmin) { Add-LocalGroupMember -SID 'S-1-5-32-544' -Member $lu -ErrorAction Stop; Write-Host "$sam added to the administrators (by SID)." }
            } catch { Write-Host "Account $($Sel.UserName): administrators check failed: $($_.Exception.Message)" }
        }
    }

    # Windows Update scelto nel progetto: qui, in background DOPO l'OOBE, e non nel SetupComplete di OSDCloud.
    # La' teneva il PC su "Solo un momento" 30-60 minuti e poi riavviava con gli aggiornamenti a meta': l'OOBE
    # falliva il suo controllo aggiornamenti (0x8007045B). Le app al primo accesso non aspettano (Finish.done e' gia' scritto).
    $Mo = if ($Deploy -and $Deploy.Rules) { $Deploy.Rules.MyOSDCloud } else { $null }
    $WuSw = $Mo -and ($Mo.WindowsUpdate -or $Mo.WindowsDefenderUpdate); $WuDrv = $Mo -and $Mo.WindowsUpdateDrivers
    if ($WuSw -or $WuDrv) {
        $WuMark = "$Base\WindowsUpdate.running"; Set-Content $WuMark (Get-Date -Format s)
        try {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            while ($sw.Elapsed.TotalMinutes -lt 90) {
                $s = Get-ItemProperty 'HKLM:\SYSTEM\Setup' -ErrorAction SilentlyContinue
                if ($s -and [int]$s.OOBEInProgress -eq 0 -and [int]$s.SystemSetupInProgress -eq 0) { break }
                Start-Sleep 20
            }
            for ($i = 0; $i -lt 30; $i++) { try { $null = Invoke-WebRequest 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 10; break } catch { Start-Sleep 20 } }   # HTTP, non ping: il ping puo' essere bloccato
            $types = @(); if ($WuSw) { $types += 'Software' }; if ($WuDrv) { $types += 'Driver' }
            $ses = New-Object -ComObject Microsoft.Update.Session; $ses.ClientApplicationID = 'DeployBench'
            $col = New-Object -ComObject Microsoft.Update.UpdateColl
            foreach ($ty in $types) {
                $res = $ses.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='$ty'")
                foreach ($u in $res.Updates) {
                    if ($u.InstallationBehavior.CanRequestUserInput) { continue }
                    # solo Defender se e' scelto "Aggiorna Defender" ma non Windows Update
                    if ($ty -eq 'Software' -and -not $Mo.WindowsUpdate -and $u.Title -notmatch 'Defender') { continue }
                    if (-not $u.EulaAccepted) { $u.AcceptEula() }
                    [void]$col.Add($u); Write-Host "Windows Update: $($u.Title)"
                }
            }
            if ($col.Count -eq 0) { Write-Host "Windows Update: no updates to install." }
            else {
                Write-Host "Windows Update: downloading $($col.Count) updates..."
                $dl = $ses.CreateUpdateDownloader(); $dl.Updates = $col; [void]$dl.Download()
                for ($n = 1; $n -le 2 -and $col.Count; $n++) {
                    # Secondo giro solo per quelli falliti: durante il primo accesso si installano anche le app e
                    # Windows Installer accetta un'installazione alla volta
                    if ($n -eq 2) { Write-Host "Windows Update: retrying $($col.Count) in 5 minutes..."; Start-Sleep 300 }
                    Write-Host "Windows Update: installing..."
                    $ins = $ses.CreateUpdateInstaller(); $ins.Updates = $col; $ir = $ins.Install()
                    $bad = New-Object -ComObject Microsoft.Update.UpdateColl
                    for ($k = 0; $k -lt $col.Count; $k++) {
                        $r = $ir.GetUpdateResult($k)
                        if ($r.ResultCode -notin 2, 3) { Write-Host ("Windows Update: FAILED 0x{0:X8} {1}" -f $r.HResult, $col.Item($k).Title); [void]$bad.Add($col.Item($k)) }
                    }
                    Write-Host "Windows Update: $($col.Count - $bad.Count) of $($col.Count) installed, restart needed: $($ir.RebootRequired) ($([int]$sw.Elapsed.TotalMinutes) min)"
                    $col = $bad
                }
            }
        } catch { Write-Host "Windows Update: $($_.Exception.Message)" }
        finally { Remove-Item $WuMark -Force -ErrorAction SilentlyContinue }
    }
}
catch { Write-Host "ERROR: $($_.Exception.Message)" }
finally { Copy-LogsToUsb; Stop-Transcript | Out-Null; $Mutex.ReleaseMutex() }
