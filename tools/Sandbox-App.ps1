# DeployBench - prova in Windows Sandbox di un'app, o di uno script con le app che gli servono.
# Gira DENTRO la Sandbox (LogonCommand del file .wsb creato da "Prova in Sandbox"). In C:\DB\Out ci sono job.json
# (oppure app.json, una sola app), Studio.Common.ps1 e il risultato. C:\DB\Apps\<Cartella> = la cartella di ogni app
# (sola lettura), C:\DB\Script = lo script da provare, C:\DB\Files = i suoi file allegati (sola lettura).
# Le app si installano come farebbe Install-Apps al primo accesso (stesse variabili, stesso tempo massimo, Verifica);
# lo script gira come nel deploy: SetupComplete come SYSTEM, Desktop come l'utente, nel momento scelto rispetto alle app.
$ErrorActionPreference = 'Continue'
$Out = 'C:\DB\Out'
. "$Out\Studio.Common.ps1"
if (Test-Path "$Out\job.json") { $job = Get-Content "$Out\job.json" -Raw -Encoding UTF8 | ConvertFrom-Json }
else { $a1 = Get-Content "$Out\app.json" -Raw -Encoding UTF8 | ConvertFrom-Json; $job = [pscustomobject]@{ Lang = $a1.Lang; Apps = @($a1); Script = $null } }
$En = ([string]$job.Lang -eq 'en')
function L([string]$It, [string]$EnText) { if ($En) { $EnText } else { $It } }
$Apps = @($job.Apps | Where-Object { $_ }); $Sc = $job.Script
$Host.UI.RawUI.WindowTitle = (L "DeployBench - prova di {0}" "DeployBench - test of {0}") -f $(if ($Sc) { $Sc.Name } else { $Apps[0].Name })
Start-Transcript "$Out\sandbox.log" -Force | Out-Null

function Install-SbApp($a) {
    $res = [ordered]@{ App = $a.Name; ExitCode = $null; Seconds = 0; TimedOut = $false; Dest = ''; Missing = @(); Ok = $false; Error = '' }
    $sw = [Diagnostics.Stopwatch]::StartNew(); $env:DEPLOYBENCH_DEST = $null
    try {
        Write-Host "== $($a.Name) ($($a.Type)) ==" -ForegroundColor Cyan
        $File = Get-Item -LiteralPath (Join-Path 'C:\DB\Apps' $a.Check) -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $File) { $File = Get-ChildItem (Join-Path 'C:\DB\Apps' $a.Check) -ErrorAction SilentlyContinue | Select-Object -First 1 }
        if (-not $File) { throw ((L "File non trovato: Apps\{0} (nella Sandbox c'e' solo la cartella {1})" "File not found: Apps\{0} (only the folder {1} is in the Sandbox)") -f $a.Check, $a.Folder) }
        $AppArgs = [string]$a.Args
        # Disco scelto: nella Sandbox c'e' solo C:, quindi lo simula la cartella C:\DiscoScelto
        if ($a.DestAsk -or $AppArgs.Contains('{Dest}')) {
            $dir = Get-StudioAppDestPath 'C:\DiscoScelto' $a
            New-Item -ItemType Directory -Force $dir | Out-Null
            $dt = if ($dir -match '^[A-Za-z]:\\$') { $dir } else { $dir.TrimEnd('\') }
            $env:DEPLOYBENCH_DEST = $dir; $AppArgs = $AppArgs.Replace('{Dest}', $dt); $res.Dest = $dir
            Write-Host ((L "Disco scelto (simulato): {0}" "Chosen disk (simulated): {0}") -f $dir) -ForegroundColor Yellow
        }
        Write-Host "> $($File.FullName) $AppArgs"
        $wd = $File.DirectoryName
        # Stessi comandi di Install-Apps
        $p = switch ($a.Type) {
            'msi'    { Start-Process msiexec.exe -ArgumentList (('/i "' + $File.FullName + '" /qn /norestart ' + $AppArgs).Trim()) -PassThru }
            'ps1'    { $ni = if ($a.ShowWindow) { '' } else { '-NonInteractive ' }
                       Start-Process powershell.exe -ArgumentList (("-NoProfile $ni-ExecutionPolicy Bypass -File `"" + $File.FullName + '" ' + $AppArgs).Trim()) -WorkingDirectory $wd -PassThru }
            'office' { Start-Process $File.FullName -ArgumentList ('/configure "' + (Join-Path (Join-Path 'C:\DB\Apps' $a.Folder) 'configuration.xml') + '"') -WorkingDirectory $wd -PassThru }
            default  { if ($AppArgs) { Start-Process $File.FullName -ArgumentList $AppArgs -WorkingDirectory $wd -PassThru } else { Start-Process $File.FullName -WorkingDirectory $wd -PassThru } }
        }
        # Attesa del solo processo avviato (non dei figli, come Install-Apps), fino al tempo massimo dell'app
        $min = if ([int]$a.TimeoutMin -gt 0) { [int]$a.TimeoutMin } else { 30 }
        if (-not $p.WaitForExit($min * 60000)) {
            $res.TimedOut = $true
            & taskkill.exe /PID $p.Id /T /F | Out-Null
            Write-Host ((L "Tempo massimo ({0} min) superato: installazione interrotta" "Time limit ({0} min) reached: installation stopped") -f $min) -ForegroundColor Red
        } else { $res.ExitCode = $p.ExitCode }
        Write-Host ((L "Codice di uscita: {0}  ({1} s)" "Exit code: {0}  ({1} s)") -f $res.ExitCode, [int]$sw.Elapsed.TotalSeconds)
        if ([string]$a.Verify) {
            $vsw = [Diagnostics.Stopwatch]::StartNew()
            do { $miss = @(Get-StudioVerifyMissing ([string]$a.Verify) ([string]$env:DEPLOYBENCH_DEST)); if (-not $miss.Count) { break }; Start-Sleep 3 } while ($vsw.Elapsed.TotalSeconds -lt 60)
            $res.Missing = $miss
        }
        $okCode = (@(0, 3010, 1641) -contains $res.ExitCode) -or ($res.TimedOut -and $a.Soft)
        $res.Ok = $okCode -and -not $res.Missing.Count
    } catch { $res.Error = $_.Exception.Message; Write-Host $res.Error -ForegroundColor Red }
    $env:DEPLOYBENCH_DEST = $null
    $res.Seconds = [int]$sw.Elapsed.TotalSeconds
    $res
}

function Invoke-SbScript($s) {
    $res = [ordered]@{ Script = $s.Name; ExitCode = $null; Seconds = 0; TimedOut = $false; Condition = $null; Output = ''; Ok = $false; Error = '' }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        Write-Host "== Script $($s.Name) ($($s.Phase)) ==" -ForegroundColor Cyan
        # Condizione con i valori di questa Sandbox e le app provate: se e' falsa lo script si prova lo stesso
        if ([string]$s.Condition) {
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
            $sel = [pscustomobject]@{ Model = [string]$cs.Model; Manufacturer = [string]$cs.Manufacturer; Serial = [string](Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue).SerialNumber
                                      ComputerName = $env:COMPUTERNAME; Apps = @($Apps | ForEach-Object { $_.Id }); AppNames = @($Apps | ForEach-Object { $_.Name }) }
            $res.Condition = [bool](Test-StudioCondition ([string]$s.Condition) $sel $s.Name)
            Write-Host ((L "Condizione: {0} -> {1}" "Condition: {0} -> {1}") -f $s.Condition, $res.Condition) -ForegroundColor $(if ($res.Condition) { 'Green' } else { 'Yellow' })
        }
        $file = Join-Path 'C:\DB\Script' $s.File
        $files = 'C:\DB\Files'
        $isPs = $file -like '*.ps1'
        # Output prima in una cartella locale (SYSTEM non scrive nelle cartelle condivise con il PC), poi in C:\DB\Out
        $loc = 'C:\ProgramData\DeployBench-Prova'; New-Item -ItemType Directory -Force $loc | Out-Null
        & icacls.exe $loc /grant '*S-1-1-0:(OI)(CI)M' | Out-Null
        $log = "$loc\script-output.txt"; Remove-Item $log -Force -ErrorAction SilentlyContinue
        $min = 60
        if ($s.Phase -eq 'SetupComplete') {
            # Come nel deploy: utente SYSTEM, senza finestra (operazione pianificata che parte subito)
            Write-Host (L "Avvio come SYSTEM (come al primo avvio)..." "Starting as SYSTEM (as at first boot)...")
            $inner = if ($isPs) { "`"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$file`"" } else { "`"$file`"" }
            $arg = "/d /c `"set `"DEPLOYBENCH_FILES=$files`" & $inner > `"$log`" 2>&1 < nul`""
            $act = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\cmd.exe" -Argument $arg -WorkingDirectory 'C:\DB\Script'
            $pr = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
            $st = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes $min) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
            Register-ScheduledTask -TaskName 'DeployBench-Prova' -Action $act -Principal $pr -Settings $st -Force | Out-Null
            $t0 = Get-Date
            Start-ScheduledTask -TaskName 'DeployBench-Prova'
            # Aspetta che parta davvero (LastRunTime aggiornato), poi che finisca
            do { Start-Sleep 1; $ti = Get-ScheduledTaskInfo -TaskName 'DeployBench-Prova' } while ($ti.LastRunTime -lt $t0.AddSeconds(-2) -and $sw.Elapsed.TotalSeconds -lt 60)
            while ((Get-ScheduledTask -TaskName 'DeployBench-Prova').State -eq 'Running') {
                if ($sw.Elapsed.TotalMinutes -gt $min) { Stop-ScheduledTask -TaskName 'DeployBench-Prova'; $res.TimedOut = $true; break }
                Start-Sleep 2
            }
            $ti = Get-ScheduledTaskInfo -TaskName 'DeployBench-Prova'
            Write-Host "  [task] $arg | avvio $($ti.LastRunTime) risultato $($ti.LastTaskResult) | $(@(Get-ChildItem $loc -Name) -join ', ')" -ForegroundColor DarkGray
            if (-not $res.TimedOut) { $res.ExitCode = [int]$ti.LastTaskResult }
            Unregister-ScheduledTask -TaskName 'DeployBench-Prova' -Confirm:$false -ErrorAction SilentlyContinue
        } else {
            # Desktop: come l'utente; finestra di PowerShell visibile salvo "senza console" in Condizione...
            $env:DEPLOYBENCH_FILES = $files
            if ($s.Console) {
                $p = if ($isPs) { Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$file`"" -WorkingDirectory 'C:\DB\Script' -PassThru }
                     else { Start-Process cmd.exe "/c `"`"$file`"`"" -WorkingDirectory 'C:\DB\Script' -PassThru }
            } else {
                $inner = if ($isPs) { "`"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$file`"" } else { "`"$file`"" }
                $psi = New-Object System.Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\cmd.exe", "/d /c `"$inner > `"$log`" 2>&1 < nul`""
                $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = 'C:\DB\Script'
                $p = [System.Diagnostics.Process]::Start($psi)
            }
            # "Non aspettare che lo script finisca": dopo 5 secondi si prosegue con le app, si chiude alla fine
            if ($s.NoWait -and -not $p.WaitForExit(5000)) { $script:SbBg = $p; $res.ExitCode = 0; Write-Host (L "Lo script resta attivo durante le app." "The script stays running during the apps.") }
            elseif (-not $p.WaitForExit($min * 60000)) { $res.TimedOut = $true; & taskkill.exe /PID $p.Id /T /F | Out-Null } else { $res.ExitCode = $p.ExitCode }
            $env:DEPLOYBENCH_FILES = $null
        }
        if (Test-Path $log) { Copy-Item $log "$Out\script-output.txt" -Force -ErrorAction SilentlyContinue }
        if (Test-Path $log) {
            $txt = Get-Content $log -Raw -Encoding Oem -ErrorAction SilentlyContinue
            if ($txt -and $txt.Trim()) { $res.Output = (($txt.Trim() -split "`r?`n") | Select-Object -Last 15) -join "`r`n"; Write-Host ($txt.Trim()) }
        }
        Write-Host ((L "Codice di uscita: {0}  ({1} s)" "Exit code: {0}  ({1} s)") -f $res.ExitCode, [int]$sw.Elapsed.TotalSeconds)
        $res.Ok = (-not $res.TimedOut) -and $res.ExitCode -eq 0
    } catch { $res.Error = $_.Exception.Message; Write-Host $res.Error -ForegroundColor Red }
    $res.Seconds = [int]$sw.Elapsed.TotalSeconds
    $res
}

# Ordine come nel deploy: SetupComplete gira prima delle app; uno script del desktop nel momento scelto rispetto
# alle app (prima di tutte, subito prima o dopo una), altrimenti alla fine.
$results = New-Object System.Collections.ArrayList; $sres = $null
$order = if ($Sc) { if ($Sc.Phase -eq 'SetupComplete') { 'before:all' } else { [string]$Sc.Order } } else { '' }
if ($Sc -and $order -eq 'before:all') { $sres = Invoke-SbScript $Sc }
foreach ($a in $Apps) {
    if ($Sc -and -not $sres -and $order -eq "before:$($a.Id)") { $sres = Invoke-SbScript $Sc }
    [void]$results.Add((Install-SbApp $a))
    if ($Sc -and -not $sres -and $order -eq "after:$($a.Id)") { $sres = Invoke-SbScript $Sc }
}
if ($Sc -and -not $sres) { $sres = Invoke-SbScript $Sc }
if ($script:SbBg -and -not $script:SbBg.HasExited) { & taskkill.exe /PID $script:SbBg.Id /T /F | Out-Null }
@{ Apps = @($results); Script = $sres } | ConvertTo-Json -Depth 4 | Set-Content "$Out\result.json" -Encoding UTF8
Stop-Transcript | Out-Null

# Riepilogo
$allOk = (-not @($results | Where-Object { -not $_.Ok }).Count) -and (-not $sres -or $sres.Ok)
$msg = ''
foreach ($res in $results) {
    $msg += $(if ($res.Ok) { (L "{0}: installata." "{0}: installed.") -f $res.App } else { (L "{0}: NON riuscita." "{0}: FAILED.") -f $res.App })
    $msg += "`r`n  " + ((L "Codice di uscita: {0}" "Exit code: {0}") -f $(if ($res.TimedOut) { L 'tempo massimo superato' 'time limit reached' } else { $res.ExitCode })) + "   " + ((L "Tempo: {0} s" "Time: {0} s") -f $res.Seconds)
    if ($res.Dest) { $msg += "`r`n  " + ((L "Disco scelto (simulato): {0}" "Chosen disk (simulated): {0}") -f $res.Dest) }
    $ap = @($Apps | Where-Object { $_.Name -eq $res.App })[0]
    if ($ap -and [string]$ap.Verify) { $msg += "`r`n  " + $(if ($res.Missing.Count) { (L "Verifica, mancano:" "Verify, missing:") + " " + ($res.Missing -join ', ') } else { L "Verifica: ok" "Verify: ok" }) }
    elseif (-not $Sc) { $msg += "`r`n  " + (L "Verifica: vuota, nessun controllo" "Verify: empty, nothing checked") }
    if ($res.Error) { $msg += "`r`n  " + (L "Errore: " "Error: ") + $res.Error }
    $msg += "`r`n"
}
if ($sres) {
    if ($msg) { $msg += "`r`n" }
    $msg += $(if ($sres.Ok) { (L "Script {0}: riuscito." "Script {0}: OK.") -f $sres.Script } else { (L "Script {0}: NON riuscito." "Script {0}: FAILED.") -f $sres.Script })
    $msg += "`r`n  " + ((L "Codice di uscita: {0}" "Exit code: {0}") -f $(if ($sres.TimedOut) { L 'tempo massimo superato' 'time limit reached' } else { $sres.ExitCode })) + "   " + ((L "Tempo: {0} s" "Time: {0} s") -f $sres.Seconds)
    if ($null -ne $sres.Condition -and -not $sres.Condition) { $msg += "`r`n  " + (L "La condizione qui e' falsa: nel deploy lo script verrebbe saltato (provato lo stesso)." "The condition is false here: in a deploy the script would be skipped (tested anyway).") }
    if ($Sc.Phase -eq 'SetupComplete') { $msg += "`r`n  " + (L "Eseguito come SYSTEM, come al primo avvio." "Run as SYSTEM, as at first boot.") }
    if ($sres.Output) { $msg += "`r`n  " + (L "Ultime righe:" "Last lines:") + "`r`n    " + (($sres.Output -split "`r?`n") -join "`r`n    ") }
    if ($sres.Error) { $msg += "`r`n  " + (L "Errore: " "Error: ") + $sres.Error }
}
$msg += "`r`n`r`n" + (L "La Sandbox resta aperta per controllare; chiudendola si cancella tutto." "The Sandbox stays open so you can check; closing it wipes everything.")
Add-Type -AssemblyName System.Windows.Forms
[void][System.Windows.Forms.MessageBox]::Show($msg.Trim(), (L 'DeployBench - prova in Sandbox' 'DeployBench - Sandbox test'), 'OK', $(if ($allOk) { 'Information' } else { 'Warning' }))
