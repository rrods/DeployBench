# DeployBench - prova di un'app in Windows Sandbox.
# Gira DENTRO la Sandbox (LogonCommand del file .wsb creato da "Prova in Sandbox"): installa l'app come farebbe
# Install-Apps al primo accesso, con le stesse variabili e lo stesso tempo massimo, poi controlla la colonna Verifica
# e mostra il risultato. C:\DB\Apps\<Cartella> = la cartella dell'app (sola lettura), C:\DB\Out = app.json,
# Studio.Common.ps1 e il risultato.
$ErrorActionPreference = 'Continue'
$Out = 'C:\DB\Out'
$a = Get-Content "$Out\app.json" -Raw -Encoding UTF8 | ConvertFrom-Json
. "$Out\Studio.Common.ps1"
$En = ([string]$a.Lang -eq 'en')
function L([string]$It, [string]$EnText) { if ($En) { $EnText } else { $It } }
$Host.UI.RawUI.WindowTitle = (L "DeployBench - prova di {0}" "DeployBench - test of {0}") -f $a.Name
Start-Transcript "$Out\sandbox.log" -Force | Out-Null
$res = [ordered]@{ App = $a.Name; Start = (Get-Date -Format s); ExitCode = $null; Seconds = 0; TimedOut = $false; Dest = ''; Missing = @(); Ok = $false; Error = '' }
$sw = [Diagnostics.Stopwatch]::StartNew()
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
$res.Seconds = [int]$sw.Elapsed.TotalSeconds
$res | ConvertTo-Json | Set-Content "$Out\result.json" -Encoding UTF8
Stop-Transcript | Out-Null

$msg = if ($res.Ok) { (L "{0}: installata." "{0}: installed.") -f $a.Name } else { (L "{0}: NON riuscita." "{0}: FAILED.") -f $a.Name }
$msg += "`r`n`r`n" + ((L "Codice di uscita: {0}" "Exit code: {0}") -f $(if ($res.TimedOut) { L 'tempo massimo superato' 'time limit reached' } else { $res.ExitCode }))
$msg += "`r`n" + ((L "Tempo: {0} s" "Time: {0} s") -f $res.Seconds)
if ($res.Dest) { $msg += "`r`n" + ((L "Disco scelto (simulato): {0}" "Chosen disk (simulated): {0}") -f $res.Dest) }
if ([string]$a.Verify) { $msg += "`r`n" + $(if ($res.Missing.Count) { (L "Verifica, mancano:" "Verify, missing:") + "`r`n  " + ($res.Missing -join "`r`n  ") } else { L "Verifica: ok" "Verify: ok" }) }
else { $msg += "`r`n" + (L "Verifica: colonna vuota, nessun controllo" "Verify: column empty, nothing checked") }
if ($res.Error) { $msg += "`r`n" + (L "Errore: " "Error: ") + $res.Error }
$msg += "`r`n`r`n" + (L "La Sandbox resta aperta per controllare; chiudendola si cancella tutto." "The Sandbox stays open so you can check; closing it wipes everything.")
Add-Type -AssemblyName System.Windows.Forms
[void][System.Windows.Forms.MessageBox]::Show($msg, (L 'DeployBench - prova in Sandbox' 'DeployBench - Sandbox test'), 'OK', $(if ($res.Ok) { 'Information' } else { 'Warning' }))
