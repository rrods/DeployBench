<#
.SYNOPSIS
    Crea una copia del repository pronta per la pubblicazione: un solo commit, senza la cronologia e senza
    l'identita' git usata in sviluppo (nome ed e-mail dei commit).
.DESCRIPTION
    Esporta i file tracciati di HEAD (git archive) in una cartella nuova, inizializza un repository vuoto e crea un
    unico commit con l'autore indicato. Non aggiunge remote e non fa push: controlla il risultato e pubblicalo a mano.
.EXAMPLE
    .\tools\Export-PublicRepo.ps1 -Destination C:\Temp\DeployBench-public -AuthorName 'DeployBench' -AuthorEmail 'deploybench@users.noreply.github.com'
#>
param(
    [Parameter(Mandatory)][string]$Destination,
    [string]$AuthorName = 'DeployBench contributors',
    [string]$AuthorEmail = 'deploybench@users.noreply.github.com',
    [string]$Message = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$git = (Get-Command git.exe -ErrorAction SilentlyContinue).Source
if (-not $git) { $git = "$env:ProgramFiles\Git\cmd\git.exe" }
if (-not (Test-Path $git)) { throw "git.exe non trovato." }
if ((Test-Path $Destination) -and @(Get-ChildItem $Destination -Force).Count) { throw "$Destination esiste e non e' vuota." }

$dirty = & $git -C $root status --porcelain
if ($dirty) { Write-Warning "Ci sono modifiche non salvate in un commit: vengono esportati solo i file di HEAD." }

New-Item -ItemType Directory -Force $Destination | Out-Null
$zip = Join-Path $env:TEMP "deploybench-export-$(Get-Random).zip"
& $git -C $root archive --format=zip -o $zip HEAD
if ($LASTEXITCODE) { throw "git archive non riuscito." }
Expand-Archive $zip $Destination; Remove-Item $zip

# Controllo: nessun riferimento all'identita' di sviluppo o all'host privato nei file esportati
$me = (& $git -C $root config user.email), (& $git -C $root config user.name) | Where-Object { $_ }
$remote = & $git -C $root remote get-url origin 2>$null
$hosts = @($remote | ForEach-Object { ([uri]$_).Host }) | Where-Object { $_ }
$needles = @($me) + @($hosts)
$hits = @(Get-ChildItem $Destination -Recurse -File | Where-Object { $_.Length -lt 5MB } | Select-String -SimpleMatch -Pattern $needles -List -ErrorAction SilentlyContinue)
if ($hits.Count) { $hits | ForEach-Object { Write-Warning "Dato di sviluppo trovato: $($_.Path):$($_.LineNumber)" }; throw "Rimuovi i riferimenti sopra prima di pubblicare." }

$ver = ([regex]::Match((Get-Content "$Destination\src\Studio.Core.ps1" -Raw), "StudioVersion\s*=\s*'([^']+)'")).Groups[1].Value
if (-not $Message) { $Message = "DeployBench $ver" }
& $git -C $Destination init -q -b main
& $git -C $Destination -c user.name="$AuthorName" -c user.email="$AuthorEmail" add -A
& $git -C $Destination -c user.name="$AuthorName" -c user.email="$AuthorEmail" commit -q -m $Message
Write-Host "Repository pubblico pronto in $Destination (1 commit, autore $AuthorName <$AuthorEmail>)." -ForegroundColor Green
Write-Host "Controlla il contenuto, poi: git -C `"$Destination`" remote add origin <url> ; git -C `"$Destination`" push -u origin main"
