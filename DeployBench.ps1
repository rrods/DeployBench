<#
.SYNOPSIS
    DeployBench - interfaccia grafica per creare chiavette e immagini di avvio OSDCloud.
.PARAMETER Project
    Cartella del workspace (o studio.json) da aprire all'avvio.
.PARAMETER Page
    Pagina da mostrare all'avvio (es. PgApps).
.PARAMETER HideConsole
    Nasconde la finestra della console (usato dai collegamenti).
.PARAMETER NoElevate
    Non chiedere di riavviare come amministratore.
#>
param([string]$Project, [string]$Page, [switch]$NoElevate, [switch]$HideConsole)

$ErrorActionPreference = 'Stop'
$script:StudioRoot = $PSScriptRoot

# WPF richiede un thread STA
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$PSCommandPath`"")
    if ($Project) { $a += @('-Project', "`"$Project`"") }
    if ($Page) { $a += @('-Page', $Page) }
    if ($NoElevate) { $a += '-NoElevate' }
    if ($HideConsole) { $a += '-HideConsole' }
    Start-Process powershell.exe -ArgumentList $a
    return
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $NoElevate) {
    Add-Type -AssemblyName PresentationFramework
    # Migrazione dalle versioni con il vecchio nome (impostazioni e progetti recenti)
    $oldCfg = Join-Path $env:APPDATA 'OSDCloudStudio'; $newCfg = Join-Path $env:APPDATA 'DeployBench'
    if ((Test-Path $oldCfg) -and -not (Test-Path $newCfg)) { try { Copy-Item $oldCfg $newCfg -Recurse -ErrorAction Stop } catch {} }
    $lang = if ((Get-UICulture).TwoLetterISOLanguageName -eq 'it') { 'it' } else { 'en' }; $sf = Join-Path $env:APPDATA 'DeployBench\settings.json'
    if (Test-Path $sf) { try { $sl = (Get-Content $sf -Raw | ConvertFrom-Json).Language; if ($sl) { $lang = $sl } } catch {} }
    $q = if ($lang -eq 'en') { "Administrator rights are required to create templates, workspaces, ISOs and USB sticks.`n`nRestart DeployBench as administrator?" } else { "Per creare template, workspace, ISO e chiavette servono i privilegi di amministratore.`n`nRiavviare DeployBench come amministratore?" }
    $r = [System.Windows.MessageBox]::Show($q, 'DeployBench', 'YesNoCancel', 'Question')
    if ($r -eq 'Cancel') { return }
    if ($r -eq 'Yes') {
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$PSCommandPath`"")
        if ($Project) { $a += @('-Project', "`"$Project`"") }
        if ($HideConsole) { $a += '-HideConsole' }
        try { Start-Process powershell.exe -Verb RunAs -ArgumentList $a; return } catch { }
    }
}

# Studio.UI usa $script:Project per il progetto aperto: salvo prima i parametri
$StartProject = $Project; $StartPage = $Page
Remove-Variable -Name Project, Page   # i parametri sono [string]: $script:Project verrebbe convertito in testo
try {
    . "$PSScriptRoot\src\Studio.Core.ps1"
    $script:StudioRoot = $PSScriptRoot
    . "$PSScriptRoot\src\Studio.Engine.ps1"
    . "$PSScriptRoot\src\Studio.UI.ps1"
    # Console nascosta solo dopo la comparsa della finestra (nasconderla prima impedisce la visualizzazione)
    if ($HideConsole) {
        $Win.Add_ContentRendered({
            try {
                Add-Type -Namespace Studio -Name Con -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);'
                [void][Studio.Con]::ShowWindow([Studio.Con]::GetConsoleWindow(), 0)
            } catch {}
        })
    }
    Show-StudioWindow -OpenPath $StartProject -Page $StartPage
} catch {
    # Senza console visibile un errore all'avvio farebbe sparire DeployBench senza spiegazioni
    $msg = "$($_.Exception.Message)`r`n`r`n$($_.InvocationInfo.PositionMessage)"
    $log = Join-Path $env:TEMP 'DeployBench-avvio.log'
    try { Set-Content -LiteralPath $log -Value "$(Get-Date -Format s)`r`n$msg`r`n$($_.ScriptStackTrace)" -Encoding UTF8 } catch {}
    try { Add-Type -AssemblyName PresentationFramework; [void][System.Windows.MessageBox]::Show("DeployBench non e' riuscito ad avviarsi / failed to start:`r`n`r`n$msg`r`n`r`nLog: $log", 'DeployBench', 'OK', 'Error') } catch {}
    exit 1
}
