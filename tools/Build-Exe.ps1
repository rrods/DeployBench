<#
.SYNOPSIS
    Crea DeployBench.exe (avvio senza console, richiede amministratore) con il compilatore C# di .NET Framework
    gia' presente in Windows. Non scarica nulla.
.PARAMETER OutFile
    Percorso dell'exe (predefinito: DeployBench.exe nella cartella del progetto).
#>
param([string]$OutFile, [switch]$AsInvoker)  # -AsInvoker: solo per prove, senza richiesta UAC
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutFile) { $OutFile = Join-Path $root 'DeployBench.exe' }
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (-not (Test-Path $csc)) { throw "csc.exe di .NET Framework 4 non trovato." }

# Versione da Studio.Core.ps1
$ver = ([regex]::Match((Get-Content (Join-Path $root 'src\Studio.Core.ps1') -Raw), "StudioVersion\s*=\s*'([\d\.]+)'")).Groups[1].Value
$v4 = (($ver.Split('.') + @('0', '0', '0', '0'))[0..3]) -join '.'

$assets = Join-Path $root 'assets'
$ico = Join-Path $assets 'DeployBench.ico'
if (-not (Test-Path $ico)) { & (Join-Path $PSScriptRoot 'New-StudioIcon.ps1') -Path $ico }

$tmp = Join-Path $env:TEMP ("DeployBench-build-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
$OutFile = [IO.Path]::GetFullPath($OutFile); New-Item -ItemType Directory -Force (Split-Path $OutFile) | Out-Null
try {
    $cs = (Get-Content (Join-Path $PSScriptRoot 'Launcher.cs') -Raw).Replace('%VERSION%', $v4)
    Set-Content (Join-Path $tmp 'Launcher.cs') $cs -Encoding UTF8
    @"
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="$v4" name="DeployBench" type="win32"/>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security><requestedPrivileges><requestedExecutionLevel level="$(if ($AsInvoker) { 'asInvoker' } else { 'requireAdministrator' })" uiAccess="false"/></requestedPrivileges></security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application><supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/></application>
  </compatibility>
</assembly>
"@ | Set-Content (Join-Path $tmp 'app.manifest') -Encoding UTF8
    $out = & $csc /nologo /target:winexe /optimize+ /platform:anycpu "/out:$OutFile" "/win32icon:$ico" "/win32manifest:$(Join-Path $tmp 'app.manifest')" /reference:System.Windows.Forms.dll (Join-Path $tmp 'Launcher.cs')
    if ($LASTEXITCODE -ne 0) { $out | Write-Host; throw "Compilazione non riuscita (codice $LASTEXITCODE)." }
    Write-Host "Creato: $OutFile (versione $v4)"
    Get-Item $OutFile
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
