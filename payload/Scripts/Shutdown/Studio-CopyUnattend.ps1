# DeployBench - eseguito da OSDCloud in WinPE prima del riavvio: garantisce che l'unattend generato sia sul disco.
try {
    $Src = 'X:\DeployBench\Unattend.xml'
    # Il segnaposto C:\DeployBench-old-windows.txt indica che C: e' ancora il Windows di prima (installazione non avvenuta):
    # li' l'unattend con le credenziali non va scritto.
    if ((Test-Path $Src) -and (Test-Path 'C:\Windows\System32\ntoskrnl.exe') -and -not (Test-Path 'C:\DeployBench-old-windows.txt')) {
        New-Item -ItemType Directory -Force 'C:\Windows\Panther\Unattend' | Out-Null
        Copy-Item $Src 'C:\Windows\Panther\Unattend\Unattend.xml' -Force
    }
} catch {}
