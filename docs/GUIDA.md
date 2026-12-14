# DeployBench - Guida

DeployBench è un'interfaccia grafica per il modulo PowerShell **OSD** (OSDCloud). Serve a preparare,
come il Deployment Wizard di MDT, tutto quello che va su una chiavetta o un'ISO di installazione Windows:
immagine di avvio WinPE, sistema operativo, driver, applicazioni e regole di installazione.

Ogni progetto è una cartella (il **workspace** di OSDCloud) con dentro `studio.json`.

---

## 1. Primo avvio

1. **Installazione** (consigliata): estrai il pacchetto `DeployBench-<versione>.zip` e fai doppio clic su `Install.cmd`.
   DeployBench viene installato in `C:\Program Files\DeployBench` con `DeployBench.exe` (si apre senza console e già come amministratore),
   collegamenti nel menu Start e sul desktop e la voce in **Impostazioni > App installate** per disinstallarlo.
   Il pacchetto si crea con `tools\Build-Release.ps1`; dal codice sorgente basta `Install-Studio.ps1` (compila l'exe con il .NET di Windows, senza scaricare nulla).
   Senza installare: avvia `DeployBench.ps1` (tasto destro > Esegui con PowerShell) e accetta il riavvio come amministratore;
   **Strumenti > Crea collegamenti** mette DeployBench sul desktop e nel menu Start.
2. **Lingua**: menu **? > Lingua / Language** (Italiano o English). L'interfaccia di DeployBench cambia al riavvio; il wizard in WinPE e la finestra delle app sulla chiavetta restano in italiano.
3. Pagina **Prerequisiti**: installa quello che manca.
   - Windows ADK e WinPE add-on: obbligatori.
   - Modulo OSD: obbligatorio.
   - Hyper-V: facoltativo, per i test in VM.
   - PowerShell 7, modulo OSDCloud nuovo, MDT/DaRT: facoltativi.

## 2. Creare un progetto

- **File > Nuovo progetto (procedura guidata)**: crea il progetto e percorre le pagine principali con Avanti/Indietro (come il wizard di MDT); l'ultimo passo è la pagina Supporti, dove si crea l'ISO.
- **File > Nuovo progetto (vuoto)**: crea il progetto e lascia libera la navigazione fra le pagine.

Il risultato è lo stesso: il **progetto** (la cartella del workspace) contiene tutto il deploy, come la deployment share di MDT; l'**ISO** si genera dal progetto ogni volta che serve.

Basta scrivere il nome: il progetto viene creato in `C:\DeployBench\<nome>` (es. `C:\DeployBench\Ufficio`), come `C:\DeploymentShare` di MDT. Per un'altra posizione si scrive il percorso completo (es. `D:\DeployBench\Ufficio`).

Il progetto si salva con **Ctrl+S** e alla chiusura.

### Portare un progetto su un altro PC

Il progetto è il file `studio.json` nella cartella del workspace; i percorsi dentro il workspace sono salvati relativi (`.\Config\...`).
- Copia l'intera cartella del workspace e aprila con **File > Apri progetto**; oppure
- **File > Esporta progetto per un altro PC (.zip)**: solo configurazione e script (piccolo) o anche Apps/Drivers/OS. I file citati dal progetto ma fuori dal workspace (sfondo, script, ISO...) vengono inclusi nella cartella `Import`.
- **File > Importa progetto da .zip** sull'altro PC: chiede la cartella del nuovo workspace e segnala i file che mancano (anche in Panoramica > Verifica).

### Backup del progetto

A ogni salvataggio (al massimo uno ogni 15 minuti) DeployBench copia configurazione e script del progetto in
`%APPDATA%\DeployBench\Backups`, fuori dal workspace; restano gli ultimi 30. **File > Backup del progetto ora** ne fa uno
subito, **File > Ripristina da un backup...** rimette configurazione e script come allora (prima salva lo stato attuale).
Installer, driver e Windows non sono nel backup. Gli script che stanno fuori dal workspace vengono copiati nel backup e,
dopo un ripristino, si trovano nella cartella `Esterni\<fase>` del workspace.

Gli script del desktop girano senza console: usano normalmente finestre e messaggi, ma comandi come
`[Console]::WindowWidth` o `$Host.UI.RawUI` danno errore. Il loro output finisce in `C:\OSDCloud\Logs\Apps.log`.

### Riutilizzare una chiavetta OSDCloud già esistente

Copia i contenuti che ti servono nel nuovo progetto: **Applicazioni > Importa Apps.json** per il catalogo app, la cartella
`Drivers` nel workspace (pagina Driver > Rileggi cartella Drivers) e il tuo WIM con **Sistemi operativi > Importa WIM/ESD**.
Gli script della vecchia chiavetta non servono: DeployBench usa i propri (wizard, unattend, installazione app); eventuali
script tuoi aggiungili nella pagina Script o come passi di una sequenza.

## 3. Le pagine

| Pagina | A cosa serve |
|---|---|
| Panoramica | stato di template, workspace, configurazione, ISO; **Verifica progetto** segnala errori e incongruenze |
| Template WinPE | il WinPE di base creato dall'ADK: lingue, tastiera, WinRE (per il Wi-Fi), aggiornamento cumulativo, template pubblico senza DaRT |
| Workspace | cartella del progetto: da template o da ISO |
| Personalizzazione WinPE | driver in WinPE, moduli PowerShell, sfondo, Wi-Fi, **cosa parte all'avvio** |
| Sistema operativo | Windows dal catalogo Microsoft, WIM personalizzato sulla chiavetta o WIM da URL; Windows offline |
| Driver | driver pack dei produttori (catalogo OSDCloud) e cartelle di driver per modello, riconosciute dal codice hardware |
| Applicazioni | installer eseguiti al primo accesso (exe, msi, ps1, Office); argomenti silenziosi rilevati da soli; colonna **Ordine** per l'ordine di installazione |
| Regole e wizard | domande del wizard in WinPE, nome PC, account, lingua, OOBE, modalità Audit, opzioni avanzate di OSDCloud |
| OSDCloud GUI | valori predefiniti se all'avvio usi Start-OSDCloudGUI; interfaccia v2; produttore/prodotto forzati |
| Autopilot e OOBE | profili Autopilot, pacchetti .ppkg, OOBEDeploy, AutopilotOOBE, hash hardware |
| Script | script per fase: WinPE all'avvio (StartNet), fine deploy (Shutdown), primo avvio come SYSTEM (SetupComplete), **desktop dell'utente dopo le app** (Desktop), OSDCloud Startup; Nuovo/Modifica/Apri cartella; **Condizione...** e colonna **Ordine** (fasi 3 e 4) |
| Crea, aggiorna e prova | build, ISO, chiavetta nuova o aggiornata, VM Hyper-V |
| Strumenti avanzati | aggiornamento sul posto, supporto Windows, OSDCloudRE, Office, MDT, Azure, CloudSecret, Live |

Ogni operazione lunga apre una **console separata** con l'output di OSDCloud (alcuni comandi chiedono conferme,
per esempio il disco USB). Il log resta in `Logs\Studio` nel workspace; il pannello **Attività** in basso lo segue.

### Condizioni e ordine di esecuzione

Uno script (pagina Script, fasi 3 e 4) o un passo di una sequenza può partire solo in certi casi. Selezionalo e premi
**Condizione...**:

- **Sempre** (predefinito).
- **Solo se**: spunta cosa deve valere: un'app scelta nel wizard, il produttore, il modello, l'inizio del nome del PC.
  Scegli se le condizioni spuntate devono valere **tutte (E)** o **almeno una (O)**. Con più app spuntate scegli
  **almeno una di queste app (O)** (per esempio Ubuntu o Debian) oppure **tutte queste app (E)**.
  Finché non scegli **Solo se** questa parte resta bloccata: non si spunta nulla per sbaglio.
- **Espressione PowerShell** per tutto il resto (`$Apps`, `$Manufacturer`, `$Model`, `$Serial`, `$ComputerName`).

Per gli script del desktop (fase 4) scegli anche il **momento** rispetto alle app: dopo tutte (predefinito), prima di
tutte, subito prima o subito dopo una certa app. Il riquadro in basso e la colonna **Quando** dicono a parole quando parte.

**Ordine.** Gli script delle fasi 3 e 4 girano in ordine alfabetico; un numero nella colonna **Ordine** (1, 2, 3...)
li mette prima degli altri, e la tabella li mostra nell'ordine in cui partiranno. Nella pagina Applicazioni la colonna
**Ordine** decide l'ordine di installazione: prima le app numerate, poi le altre nell'ordine della tabella.
Uno script del desktop con Ordine 3 parte subito prima della prima app con Ordine più alto di 3; le app senza numero
non lo spostano (resta dopo le app). Il momento scelto in **Condizione...** vale più del numero.

### Driver per modello: il codice hardware

Le cartelle si chiamano `Drivers\<Produttore>\<ID> - <descrizione>`, es. `Drivers\HP\880D - EliteBook 840 G8`.
Il wizard sceglie la cartella in automatico **solo dal codice hardware** (la parte prima di ` - `), non dal nome
commerciale, che può essere scritto in modi diversi. La descrizione serve solo a te.

| Produttore | Codice usato | Esempio | Come leggerlo sul PC |
|---|---|---|---|
| HP | Platform ID della scheda madre | `880D` | `(Get-CimInstance Win32_BaseBoard).Product` |
| Dell | System SKU | `0A21` | `(Get-CimInstance Win32_ComputerSystem).SystemSKUNumber` |
| Lenovo | machine type (prime 4 lettere del modello) | `20W0` | `(Get-CimInstance Win32_ComputerSystem).Model` |
| Microsoft e altri | System SKU | `Surface_Laptop_4_1952` | `(Get-CimInstance Win32_ComputerSystem).SystemSKUNumber` |

- **Esporta i driver di questo PC** scrive l'ID da solo.
- **Importa cartella...** (es. un backup di DoubleDriver) chiede se i driver sono di questo PC: se sì l'ID viene inserito
  da solo, altrimenti lo scrivi tu (il messaggio mostra il comando da lanciare sul PC di origine).
- Avviando la chiavetta su un modello nuovo, il wizard mostra l'ID accanto al modello: se nessuna cartella corrisponde,
  il tecnico sceglie dalla lista e l'ID resta nel log, così sai come chiamare la cartella.
- Verifica progetto avvisa per le cartelle che non iniziano con un codice valido (es. cartelle vecchie chiamate col nome del modello).

## 4. Cosa parte in WinPE

| Modalità | Cosa succede | Usa le regole DeployBench |
|---|---|---|
| Wizard di DeployBench | nome PC, utente, driver, app, poi Start-OSDCloud | sì |
| OSDCloud GUI | Start-OSDCloudGUI con i default della pagina OSDCloud GUI | no |
| Installazione automatica (ZTI) | nessuna domanda, **cancella il disco** | solo sistema operativo |
| Start-OSDCloud / OSDPad / URL / Comando / Startnet | quello che scrivi nel campo Valore | no |
| Nuovo modulo OSDCloud | `Deploy-OSDCloud` (Recast), anche per ARM64 | no |
| OSDCloud Azure | immagini e driver da Azure Storage | no |
| OSDCloud Live / test | script da deploy.osdcloud.live / test.osdcloud.live (serve internet) | no |
| Sandbox | funzioni di sandbox.osdcloud.com | no |
| Script da Key Vault | Invoke-CloudSecret dopo l'accesso ad Azure | no |

## 5. Flusso del deploy con il wizard DeployBench

1. Il PC si avvia dalla chiavetta; WinPE esegue `OSDCloud\Config\Studio\Start-Deploy.ps1`.
2. Il wizard propone il nome (dalla regola, es. `%MODEL%`), l'utente, il pacchetto driver del modello, le app, l'azione finale.
3. Start-OSDCloud installa Windows con le opzioni del progetto (`$Global:MyOSDCloud` compreso).
4. DeployBench scrive `unattend.xml`, integra i driver con DISM, copia lo stato in `C:\OSDCloud\Studio`.
5. Al primo avvio SetupComplete esegue gli script personalizzati, salva l'hash Autopilot se richiesto
   e registra l'attività che al primo accesso mostra la finestra di avanzamento e installa le app.
    Se qualcosa non riesce (un'app, uno script Desktop, un passo), all'accesso successivo una finestra elenca cosa manca e chiede: **Riprova** rifà solo quello che non è riuscito (le app già installate e gli script già eseguiti non si ripetono); **No, rimuovi tutto** cancella installer copiati, file del deploy e attività, e non chiede più nulla. I log in `C:\OSDCloud\Logs` restano.
6. I log finiscono in `C:\OSDCloud\Logs`, sulla chiavetta in `OSDCloud\Logs\<PC>` e in `OSDCloudLogs\<seriale>`.

**Lascia la chiavetta inserita** fino alla fine dell'installazione delle app.

## 6. Dall'ISO alla chiavetta (Rufus)

Come con MDT, DeployBench crea solo l'ISO (Supporti > Build completa o Crea solo ISO); la chiavetta si scrive con
[Rufus](https://rufus.ie) o un programma simile:

1. Rufus: scegli la chiavetta e l'ISO del workspace (pulsante *Apri cartella dell'ISO*).
2. Schema partizione **GPT** (UEFI); file system **NTFS** se l'ISO contiene file oltre 4 GB (es. un install.wim grande), altrimenti va bene FAT32.
3. Avvia: la chiavetta contiene WinPE e la cartella `OSDCloud` con configurazione, app, driver e Windows.

DeployBench trova la chiavetta dal contenuto (`OSDCloud\Config\Studio\Deploy.json`), non dall'etichetta. La chiavetta
resta scrivibile: log, monitoraggio, dati utente (USMT) e catture vengono salvati lì. Dopo ogni modifica al progetto
crea di nuovo l'ISO e riscrivi la chiavetta. Avviando direttamente l'ISO (VM, iLO/iDRAC) il supporto è in sola lettura:
il deploy funziona, ma USMT, catture e monitoraggio richiedono la chiavetta o la deployment share.

## 7. Autopilot

- **Profili JSON** (`AutopilotConfigurationFile.json`): il PC applica il profilo senza registrazione preventiva.
- **AutopilotOOBE**: finestra di registrazione in OOBE (Shift+F10, `Start-AutopilotOOBE`). Disattiva l'account
  locale del wizard, altrimenti l'OOBE viene saltato.
- **Hash su chiavetta**: al primo avvio salva `OSDCloud\Autopilot\<seriale>.csv`; importa i CSV in Intune.
- **Caricamento online**: al primo accesso `Get-WindowsAutopilotInfo -Online` chiede l'accesso Entra ID.
- **Audit + Autopilot** (Regole): Windows parte in modalità controllo e registra subito il PC.

## 8. Strumenti avanzati

- **Aggiornamento sul posto** (`Invoke-OSDCloudIPU`): aggiorna Windows mantenendo dati e app. Funziona fino a Windows 11 24H2.
- **OSDCloudRE da Azure** (`Start-OSDCloudREAzure`): come sopra, ma con l'ISO presa dal container BootImage di OSDCloud Azure.
- **Supporto Windows** (`New-OSDCloudOSWimFile`): setup completo da ESD, anche ISO.
- **OSDCloudRE**: partizione nascosta con l'ISO del workspace e voce nel menu di avvio. Il PC si reinstalla senza chiavetta.
  È possibile anche salvare lo script ed eseguirlo su un altro PC.
- **Office**: `Enable-OSDCloudODT` più i `configuration.xml` in `ODT\<prodotto>\<canale>`. Togli "Salta Office" nelle regole.
- **MDT / ConfigMgr**: importa i driver WinPE di OSDCloud in MDT oppure sostituisci il winpe.wim dell'ADK con il boot.wim
  di OSDCloud (backup automatico, ripristinabile). Comandi pronti per le task sequence.
- **Azure**: strumenti (Az, Bicep, Terraform), creazione di storage e container, ID tecnico.
- **CloudSecret**: script salvato in Key Vault ed eseguito in WinPE, così non resta sulla chiavetta.

### Aggiornare un workspace

`Update-OSDCloudWorkspace` non esiste nel modulo OSD v1 (la pagina della documentazione è vuota). Per aggiornare WinPE
(nuovo ADK, nuovo template) si riesegue `New-OSDCloudWorkspace` sul workspace esistente: OSDCloud rispecchia solo
`Media` dal template e lascia Config, Apps, Drivers, OS, DriverPacks e PowerShell. In DeployBench: pagina Workspace >
**Crea / aggiorna workspace**, poi Supporti > Build completa (riapplica `Edit-OSDCloudWinPE`) e riscrivi la chiavetta dall'ISO con Rufus.

### Prova completa automatica (Hyper-V)

**Strumenti > Prova completa in Hyper-V** (oppure `tools\Test-StudioE2E.ps1 -Workspace <cartella>` come amministratore):
1. **Sì**: prerequisiti, verifica, sincronizzazione, build con ISO, controllo di boot.wim e della configurazione, creazione della VM.
2. Avvia la VM, fai il deploy, spegnila.
3. Di nuovo il menu, **No** (`-Collect`): monta il disco della VM in sola lettura e copia i log (OSDCloud, DeployBench, Panther, SetupComplete...).

Risultati in `<workspace>\Logs\E2E\<data>`: `Riepilogo.csv`, trascrizione e uno .zip da inviare.

## 9. Funzioni in stile MDT (Deployment Workbench)

La finestra ricalca la console di MDT: albero a sinistra (*Deployment share* con Applicazioni, Sistemi operativi,
Driver (Out-of-Box), Sequenze di attività, Configurazione avanzata, Immagine di avvio, Supporti, Monitoraggio),
riquadro **Azioni** a destra con le azioni della pagina, menu *Azione* e *Visualizza*, barra con Indietro/Avanti,
Aggiorna (F5), Salva, Verifica, Sincronizza, Build, Monitoraggio, Guida.

| MDT | DeployBench |
|---|---|
| Import Operating System | *Sistemi operativi* > Importa da ISO / Importa WIM/ESD (anche **Windows Server**), poi *Leggi edizioni dai file*: una riga per indice (file + edizione) |
| Task Sequences | *Sequenze di attività*: tipo Client/Server/Cattura, sistema operativo (importato o `project`), profili app/driver, dati utente, dominio; passi personalizzati nelle fasi PreInstall, PostInstall, FirstBoot, Desktop con condizione PowerShell (`$Model`, `$Manufacturer`, `$Serial`, `$ComputerName`) e "continua se errore". Con più sequenze attive il wizard chiede quale eseguire |
| Selection Profiles | *Profili di selezione*: Id app e cartelle driver (jolly, `;`) |
| Domain join (ZTIDomainJoin) | *Dominio e dati utente*: credenziali chieste sul PC (UnattendedJoin) oppure offline con `djoin /provision` (un file per nome PC in `Config\DomainJoin`) |
| USMT (scenario Refresh) | scanstate offline in WinPE dal Windows esistente in `OSDCloud\UserState\<seriale>`, loadstate al primo avvio. Copia USMT dall'ADK con il pulsante |
| Sysprep and Capture | sequenza di tipo *Cattura*: DISM cattura il disco preparato con sysprep in `OSDCloud\Captures` |
| Deployment share di rete | *Deployment share e rete*: pubblica il workspace su `\\server\share` (crea anche la condivisione SMB se è locale). Se WinPE non trova una chiavetta, collega la share (chiede la password) e avvia il wizard da lì |
| WDS / PXE | *Aggiungi boot.wim a WDS* (`Import-WdsBootImage` sul server WDS, o il comando da eseguire lì) |
| Monitoring | i PC scrivono lo stato in `OSDCloud\Monitoring\<seriale>.json` sulla chiavetta o sulla share; la pagina *Monitoraggio* li mostra e si aggiorna ogni 30 s |

Sicurezza: la password del dominio non viene mai salvata nel progetto né sulla chiavetta; resta in memoria in WinPE e
nell'unattend di Windows, che SetupComplete cancella al primo avvio. I file djoin contengono il segreto dell'account
computer: trattali come riservati. Con la share o con USMT i file necessari al primo avvio vengono copiati in
`C:\DeployBenchCache`, cancellata a fine installazione.

Differenze rimaste rispetto a MDT: niente database MDT/regole per MAC o seriale lato server, niente aggiornamento
automatico di WDS dopo ogni build, niente monitoraggio via servizio web (solo file sulla share), i passi della
sequenza sono una lista per fase e non un albero con gruppi.
## 10. Limiti noti

- **ARM64**: il WinPE di OSD v1 è solo amd64 (`New-OSDCloudTemplate` ha il supporto ARM64 disattivato) e `Start-OSDCloud` installa solo x64.
  Per un PC ARM64 serve un WinPE ARM64 (OSDCloud Boot) con l'avvio "Nuovo modulo OSDCloud" oppure "Recast OSDCloud CLI"
  (`Start-RecastOSDCloudCLI -OSArchitecture arm64 ... -Force`, incluso in OSD ma con licenza Recast Core).
  Aggiornamento sul posto e creazione WIM supportano già ARM64.
- **ARM64 resta fuori portata** senza licenza Recast o un WinPE ARM64: non è un limite di DeployBench ma del WinPE e di Start-OSDCloud di OSD v1.
- Le funzioni MDT di questa versione (sequenze, dominio, USMT, cattura, share, WDS) sono state provate solo con test automatici e simulazioni, non ancora su hardware, dominio o server WDS reali.
- Le funzioni di **OSDCloud Boot** con licenza Recast (BootMenu, certificati, variabili, base WinRE) non sono replicate.
- La password dell'account creato dal wizard è vuota per scelta: impostala o usa Autopilot/Intune.
- Il profilo Wi-Fi esportato contiene la password in chiaro: tratta la chiavetta come dato sensibile.

## 11. Problemi comuni

| Sintomo | Cosa controllare |
|---|---|
| La build fallisce subito | DeployBench non è amministratore, oppure ADK/WinPE add-on mancanti (Prerequisiti) |
| WinPE non trova la rete | driver cloud in Personalizzazione WinPE, oppure `Win32_PnPEntityError.txt` in OSDCloudLogs |
| Il wizard non parte | modalità di avvio diversa da "Wizard di DeployBench", oppure configurazione non sincronizzata (Strumenti > Sincronizza) |
| Le app non si installano | Applicazioni: "File mancanti"; log `C:\OSDCloud\Logs` e `OSDCloud\Logs\<PC>` sulla chiavetta |
| Driver del modello non applicati | la cartella deve iniziare con l'ID mostrato dal wizard (`Drivers\<Produttore>\<ID> - descrizione`); log `C:\OSDCloud\Logs\Dism-Drivers.log` |
