<#
.SYNOPSIS
    Crea il pacchetto di installazione dist\DeployBench-<versione>.zip. In cima solo Install.cmd (doppio clic per
    installare), README.md e LICENSE; il programma (DeployBench.exe, script, IdentificaPC.exe) e' nella cartella app.
#>
param([string]$OutDir)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $root 'dist' }
$ver = ([regex]::Match((Get-Content (Join-Path $root 'src\Studio.Core.ps1') -Raw), "StudioVersion\s*=\s*'([\d\.]+)'")).Groups[1].Value
$name = "DeployBench-$ver"
$stage = Join-Path $env:TEMP $name
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
$app = Join-Path $stage 'app'
New-Item -ItemType Directory -Force $stage, $app, $OutDir | Out-Null
try {
    foreach ($d in 'src', 'payload', 'lang', 'docs', 'tools', 'assets') { if (Test-Path "$root\$d") { Copy-Item "$root\$d" $app -Recurse } }
    # Strumenti per chi sviluppa DeployBench: non servono a chi lo usa
    foreach ($f in 'Export-PublicRepo.ps1', 'New-StudioIcon.ps1', 'Build-Release.ps1') { Remove-Item (Join-Path $app "tools\$f") -Force -ErrorAction SilentlyContinue }
    foreach ($f in 'DeployBench.ps1', 'Install-Studio.ps1', 'Uninstall-Studio.ps1', 'LICENSE') { if (Test-Path "$root\$f") { Copy-Item "$root\$f" $app } }
    foreach ($f in 'README.md', 'LICENSE') { if (Test-Path "$root\$f") { Copy-Item "$root\$f" $stage } }
    & (Join-Path $PSScriptRoot 'Build-Exe.ps1') -OutFile (Join-Path $app 'DeployBench.exe') | Out-Null
    # IdentificaPC.exe (ID del modello per i driver), pronto da copiare su una chiavetta qualsiasi
    $script:StudioRoot = $root; . (Join-Path $root 'src\Studio.Core.ps1'); $script:StudioRoot = $root; . (Join-Path $root 'src\Studio.Engine.ps1')
    $pcId = Get-StudioPcIdExe
    if ($pcId) { Copy-Item $pcId (Join-Path $app 'IdentificaPC.exe'); Copy-Item $pcId (Join-Path $OutDir 'IdentificaPC.exe') -Force } else { Write-Warning 'IdentificaPC.exe non creato (csc.exe non trovato)' }
    Set-Content (Join-Path $stage 'Install.cmd') -Encoding ASCII -Value @(
        '@echo off'
        'rem Installa DeployBench in Programmi (chiede i privilegi di amministratore)'
        'echo Installing DeployBench...'
        'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\Install-Studio.ps1" %*'
    )
    $zip = Join-Path $OutDir "$name.zip"
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, 'Optimal', $true)
    Write-Host "Pacchetto creato: $zip"
    Get-Item $zip
} finally { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
