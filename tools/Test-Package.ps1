# Prova export/import del pacchetto in una cartella temporanea: non tocca i progetti veri
$ErrorActionPreference = 'Stop'
if (-not $env:APPDATA) { $env:APPDATA = [IO.Path]::GetTempPath() }
. (Join-Path $PSScriptRoot '../src/Studio.Core.ps1')
$t = Join-Path ([IO.Path]::GetTempPath()) ('pkgtest-' + [guid]::NewGuid().ToString('N'))
try {
    $p = New-StudioProjectDefault; $p.Workspace = Join-Path $t 'src'
    foreach ($f in 'Config/a.txt', 'Apps/Keep/k.txt', 'Apps/Skip/s.txt', 'OS/big.wim') {
        $x = Join-Path $p.Workspace $f; New-Item -ItemType Directory -Force (Split-Path $x) | Out-Null; Set-Content -LiteralPath $x 'x'
    }
    $zip = Join-Path $t 'p.zip'
    Export-StudioPackage $p $zip -WithContent -Exclude 'OS', 'Apps\Skip' | Out-Null
    $dst = Join-Path $t 'dst'
    Import-StudioPackage $zip $dst | Out-Null
    foreach ($c in @(@('studio.json', $true), @('Config/a.txt', $true), @('Apps/Keep/k.txt', $true), @('Apps/Skip', $false), @('OS', $false))) {
        if ((Test-Path (Join-Path $dst $c[0])) -ne $c[1]) { throw "FALLITO: $($c[0])" }
        Write-Host "OK  $($c[0]) presente=$($c[1])"
    }
    Write-Host 'Tutti i test superati.' -ForegroundColor Green
} finally { Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue }
