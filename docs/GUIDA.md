# DeployBench - Guida

DeployBench è un'interfaccia grafica per il modulo PowerShell **OSD** (OSDCloud). Serve a preparare,
come il Deployment Wizard di MDT, tutto quello che va su una chiavetta o un'ISO di installazione Windows:
immagine di avvio WinPE, sistema operativo, driver, applicazioni e regole di installazione.

Questa guida ti porta da un PC pulito al primo PC installato, poi spiega ogni funzione nel dettaglio.
Prima volta? Parti dall'[avvio rapido nel README](../README.md#quick-start).
English version: [GUIDE.md](GUIDE.md).

> I numeri nelle immagini corrispondono ai punti numerati sotto ogni immagine.

## Indice

1. [Cosa serve](#1-cosa-serve)
2. [Installare DeployBench](#2-installare-deploybench)
3. [Installare i prerequisiti](#3-installare-i-prerequisiti)
4. [Creare un progetto](#4-creare-un-progetto)
5. [Le pagine](#5-le-pagine)
6. [Configurare il progetto](#6-configurare-il-progetto)
7. [Cosa parte in WinPE](#7-cosa-parte-in-winpe)
8. [Creare l'ISO](#8-creare-liso)
9. [Scrivere la chiavetta](#9-scrivere-la-chiavetta)
10. [Installare un PC](#10-installare-un-pc)
11. [Driver per ogni modello di PC](#11-driver-per-ogni-modello-di-pc)
12. [Autopilot](#12-autopilot)
13. [Strumenti avanzati](#13-strumenti-avanzati)
14. [Funzioni in stile MDT](#14-funzioni-in-stile-mdt)
15. [Configuri una volta, usi per anni](#15-configuri-una-volta-usi-per-anni)
16. [Limiti noti](#16-limiti-noti)
17. [Problemi e soluzioni](#17-problemi-e-soluzioni)
18. [Parole usate in questa guida](#18-parole-usate-in-questa-guida)

---

## 1. Cosa serve

- **Un PC con Windows 10, Windows 11 o Windows Server.** Lo chiamiamo *PC di preparazione*. DeployBench gira qui.
- **Diritti di amministratore** sul PC di preparazione.
- **Internet** sul PC di preparazione, per la prima configurazione.
- **Circa 20 GB di spazio libero.**
- **Una chiavetta USB da 16 GB o più** (32 GB o più se vuoi mettere anche Windows sulla chiavetta).
- **[Rufus](https://rufus.ie)**, un programma gratuito per scrivere l'ISO sulla chiavetta.

**Non** serve installare altro a mano: DeployBench installa da solo quello che gli serve.

## 2. Installare DeployBench

1. Vai su **Releases** nella pagina del progetto e scarica `DeployBench-<versione>.zip`.
2. Estrai lo zip.
3. Fai doppio clic su **Install.cmd** e premi **Sì** quando Windows chiede i diritti di amministratore.
4. Apri **DeployBench** dal desktop o dal menu Start.

DeployBench viene installato in `C:\Program Files\DeployBench` con `DeployBench.exe` (si apre senza console e già come
amministratore), collegamenti nel menu Start e sul desktop e la voce in *Impostazioni > App > App installate* per
disinstallarlo.

Il pacchetto si crea con `tools\Build-Release.ps1`; dal codice sorgente basta `Install-Studio.ps1` (compila l'exe con
il .NET di Windows, senza scaricare nulla).

**Senza installare:** avvia `DeployBench.ps1` (tasto destro > Esegui con PowerShell) e accetta il riavvio come
amministratore. **Strumenti > Crea collegamenti (desktop e menu Start)** mette DeployBench sul desktop e nel menu Start.

**Lingua:** DeployBench parte in inglese. Per l'italiano: menu **? > Language / Lingua** (Italiano o English). L'interfaccia di DeployBench cambia al riavvio.
Anche il wizard in WinPE e la finestra delle app sulla chiavetta seguono la lingua di DeployBench: arriva sulla
chiavetta con la successiva **Build completa** (o con **Salva**, che aggiorna subito `Media`).
I log e i messaggi nella console delle operazioni sono sempre in inglese.

![Pagina iniziale](images/01-welcome.jpg)

1. **Nuovo progetto (procedura guidata)** crea un progetto e ti accompagna in tutte le pagine.
2. **Prerequisiti di questo PC** mostra in rosso cosa manca, o in verde che è tutto pronto. **Installa prerequisiti** installa quello che manca.
3. **Progetti recenti**: doppio clic per aprirne uno.

## 3. Installare i prerequisiti

Si fa **una volta sola** su ogni PC di preparazione.

Premi **Installa prerequisiti** nella pagina iniziale. Installa in un colpo tutto quello che manca: il modulo OSD,
poi Windows ADK e il suo WinPE add-on. Ci vogliono 15-30 minuti e non devi premere altro.

Cosa controlla DeployBench:

- Windows ADK e WinPE add-on: obbligatori.
- Modulo OSD: obbligatorio.
- Hyper-V: facoltativo, per i test in VM.
- PowerShell 7, modulo OSDCloud nuovo, MDT/DaRT: facoltativi.

Quando hai un progetto, lo stesso elenco è in fondo alla pagina **Panoramica** (**Prerequisiti di questo PC**):

![Prerequisiti](images/02-prerequisites.jpg)

1. Ogni componente e il suo stato. **Mancante** va sistemato. **Avviso** è facoltativo.
2. **Installa prerequisiti** installa o ripara tutto quello che c'è nell'elenco. **Aggiorna** controlla di nuovo.

Da sapere:

- DeployBench sceglie sempre una versione dell'ADK **che funziona con il tuo Windows**. Un ADK troppo nuovo fa
  fallire l'avvio della chiavetta (errore 0xc000000f): DeployBench lo evita e, se lo trova, lo rimuove.
- Funziona anche senza winget (Windows Server, LTSC): in quel caso scarica gli installer direttamente da Microsoft e
  ne controlla la firma.
- Ogni operazione apre una sua finestra con tutto l'output. Il pannello **Attività** in basso la segue.

## 4. Creare un progetto

Un **progetto** è una cartella (il **workspace** di OSDCloud, con dentro `studio.json`) con tutto quello che va sulla
chiavetta: impostazioni, applicazioni, driver e, se vuoi, Windows stesso. Come la deployment share di MDT, contiene
tutto il deploy; l'**ISO** si genera dal progetto ogni volta che serve.

- **File > Nuovo progetto (procedura guidata)**: crea il progetto e percorre le pagine principali con Avanti/Indietro
  (come il wizard di MDT); l'ultimo passo è la pagina **Crea l'ISO e prova**, dove si crea l'ISO.
- **File > Nuovo progetto (vuoto)**: crea il progetto e lascia libera la navigazione fra le pagine.

Basta scrivere il nome (per esempio `Lab` o il nome della tua azienda): il progetto viene creato in
`C:\DeployBench\<nome>` (es. `C:\DeployBench\Ufficio`), come `C:\DeploymentShare` di MDT. Per un'altra posizione si
scrive il percorso completo (es. `D:\DeployBench\Ufficio`). Puoi tornare su ogni pagina quando vuoi dall'albero a sinistra.

Il progetto si salva con **Ctrl+S** e alla chiusura.

![Panoramica](images/03-overview.jpg)

1. **Verifica progetto** controlla le impostazioni prima della build.
2. Qui compaiono i risultati. Gli **errori in rosso** bloccano la build. Gli **avvisi** sono solo consigli.
3. **Vai a Crea l'ISO** porta alla pagina della build.

### Portare un progetto su un altro PC

Il progetto è il file `studio.json` nella cartella del workspace; i percorsi dentro il workspace sono salvati relativi
(`.\Config\...`).

- Copia l'intera cartella del workspace e aprila con **File > Apri progetto**; oppure
- **File > Esporta progetto per un altro PC (.zip)**: solo configurazione e script (piccolo) o anche Apps/Drivers/OS.
  I file citati dal progetto ma fuori dal workspace (sfondo, script, ISO...) vengono inclusi nella cartella `Import`.
- **File > Importa progetto da .zip** sull'altro PC: chiede la cartella del nuovo workspace e segnala i file che
  mancano (anche in **Panoramica > Verifica progetto**).

### Backup del progetto

A ogni salvataggio (al massimo uno ogni 15 minuti) DeployBench copia configurazione e script del progetto in
`%APPDATA%\DeployBench\Backups`, fuori dal workspace; restano gli ultimi 30. **File > Backup del progetto ora** ne fa uno
subito, **File > Ripristina da un backup...** rimette configurazione e script come allora (prima salva lo stato attuale).
Installer, driver e Windows non sono nel backup. Gli script che stanno fuori dal workspace vengono copiati nel backup e,
dopo un ripristino, si trovano nella cartella `Esterni\<fase>` del workspace.

### Riutilizzare una chiavetta OSDCloud già esistente

Copia i contenuti che ti servono nel nuovo progetto: **Applicazioni > Importa Apps.json...** per il catalogo app, la
cartella `Drivers` nel workspace (pagina **Driver** > **Rileggi cartella Drivers**) e il tuo WIM con
**Sistemi operativi > Importa WIM/ESD...**. Gli script della vecchia chiavetta non servono: DeployBench usa i propri
(wizard, unattend, installazione app); eventuali script tuoi aggiungili nella pagina **Script** o come passi di una sequenza.

## 5. Le pagine

La finestra ricalca la console di MDT: a sinistra l'albero delle pagine, divise in gruppi (**Progetto**, **Immagine di
avvio**, **Contenuto**, **Deploy**, **Integrazioni**, **Supporti**); a destra, se lo attivi da **Visualizza > Riquadro
azioni**, il riquadro **Azioni** con le azioni della pagina (vedi [sezione 14](#14-funzioni-in-stile-mdt)).

| Pagina | A cosa serve |
|---|---|
| Panoramica | stato di template, workspace, configurazione, ISO; **Verifica progetto** segnala errori e incongruenze |
| Applicazioni | installer eseguiti al primo accesso (exe, msi, ps1, Office); argomenti silenziosi rilevati da soli; ordine di installazione = ordine della tabella, si cambia con **▲ Su** / **▼ Giù** |
| Sistemi operativi | Windows dal catalogo Microsoft, WIM personalizzato sulla chiavetta o WIM da URL; Windows offline; Windows importati |
| Driver | driver pack dei produttori (catalogo OSDCloud) e cartelle di driver per modello, riconosciute dal codice hardware |
| Sequenze di attività | ricette: quale Windows, quali app e driver, dati utente, dominio, passi personalizzati |
| Profili di selezione, Dominio e dati utente, Deployment share e rete | funzioni in stile MDT, vedi [sezione 14](#14-funzioni-in-stile-mdt) |
| Regole e wizard | domande del wizard in WinPE, nome PC, account, lingua, OOBE, modalità Audit, opzioni avanzate di OSDCloud |
| OSDCloud GUI | valori predefiniti se all'avvio usi Start-OSDCloudGUI; interfaccia v2; produttore/prodotto forzati |
| Autopilot e OOBE | profili Autopilot, pacchetti .ppkg, OOBEDeploy, AutopilotOOBE, hash hardware |
| Script | script per fase: WinPE all'avvio (StartNet), fine deploy (Shutdown), primo avvio come SYSTEM (SetupComplete), **desktop dell'utente dopo le app** (Desktop), OSDCloud Startup; Nuovo/Modifica/Apri cartella; **Condizione...** e ordine con **▲ Su** / **▼ Giù** (fasi 3 e 4) |
| Template WinPE | il WinPE di base creato dall'ADK: lingue, tastiera, WinRE (per il Wi-Fi), aggiornamento cumulativo, template pubblico senza DaRT |
| Workspace | cartella del progetto: da template o da ISO |
| Personalizzazione WinPE | driver in WinPE, moduli PowerShell, sfondo, Wi-Fi, **cosa parte all'avvio** |
| Crea l'ISO e prova | build, ISO, VM di prova in Hyper-V |
| Utility | file e script utili copiati sul supporto nella cartella `OSDCloud\Tools`; non vengono eseguiti durante il deploy, restano a disposizione sulla chiavetta |
| Strumenti avanzati | aggiornamento sul posto, supporto Windows, OSDCloudRE, Office, MDT, Azure, CloudSecret, Live |

Ogni operazione lunga apre una **console separata** con l'output di OSDCloud (alcuni comandi chiedono conferme,
per esempio il disco USB). Il log resta in `Logs\Studio` nel workspace; il pannello **Attività** in basso lo segue.

## 6. Configurare il progetto

Quasi tutte le pagine funzionano già così come sono. Un progetto nuovo copia lingua, tastiera e fuso orario del PC di
preparazione. Queste sono le pagine che si cambiano più spesso, nell'ordine della procedura guidata.

### Template WinPE

*WinPE* è il piccolo Windows che parte dalla chiavetta.

![Template WinPE](images/04-template.jpg)

1. **Lingua e tastiera** della chiavetta.
2. **Altre lingue** (facoltativo).
3. **Crea template** crea il WinPE di base. Se manca, la *Build completa* lo crea da sola.

### Personalizzazione WinPE

![Personalizzazione WinPE](images/05-winpe.jpg)

1. **Driver dal cloud**: driver di rete e disco per la chiavetta. Lascia `*` (tutti).
2. **Sfondo** della chiavetta (facoltativo).
3. **Wi-Fi**: la chiavetta si collega senza cavo. Puoi esportare il Wi-Fi di questo PC (il profilo esportato contiene
   la password del Wi-Fi in chiaro, vedi [sezione 16](#16-limiti-noti)).

![Avvio di WinPE](images/05b-winpe-startup.jpg)

1. **Avvio**: cosa parte quando si avvia la chiavetta. Lascia **Wizard di DeployBench**. Le altre scelte sono nella
   [sezione 7](#7-cosa-parte-in-winpe).

### Sistemi operativi

![Sistemi operativi](images/06-os.jpg)

1. **Importa da ISO...** copia Windows da un file ISO nel progetto (anche **Importa WIM/ESD...** e, per i file già copiati, **Leggi edizioni dai file**). Usalo per Windows Server o per i tuoi supporti.
   Ogni riga è un'immagine (file + indice): la colonna **Attiva in PE** decide se quell'edizione viene proposta nel WinPE. Togli la spunta per tenerla fuori: il file resta nel workspace e ricompare qui alla rilettura.
2. **Windows dal catalogo**: di base Windows viene scaricato da Microsoft mentre il PC si installa. Scegli versione,
   edizione, lingua e attivazione. In *Windows offline* puoi metterlo sulla chiavetta per installare senza Internet.

### Driver

![Driver](images/07-drivers.jpg)

Con **Driver pack al deploy** decidi come vengono applicati i driver durante l'installazione: *Automatico* (OSDCloud abbin
e scarica il driver pack del modello, se c'è internet) oppure *Disattivato* (solo la cartella Drivers del progetto).

1. **Carica catalogo**: i driver pack ufficiali di Dell, HP, Lenovo e Microsoft. Scegline uno e scaricalo.
2. **Driver per modello**: una cartella per ogni modello di PC. Vedi la [sezione 11](#11-driver-per-ogni-modello-di-pc).
3. **Esporta i driver di questo PC**: su un PC che funziona già, esporta i suoi driver con un clic.
   Prima ti fa [scegliere quali](#scegliere-i-driver-da-salvare).
4. **Rimuovi** toglie il modello dall'elenco e chiede se spostare nel Cestino anche la sua cartella del progetto: se resta, finisce ancora
   nell'ISO e il wizard può usarla.

### Applicazioni

![Applicazioni](images/08-apps.jpg)

1. **Aggiungi > Installer...**: scegli un installer (`.exe`, `.msi`, oppure il `setup.exe` di Office con il suo XML).
   DeployBench lo copia nel progetto e trova da solo le opzioni di installazione silenziosa degli installer più comuni.
   **Aggiungi > Script PowerShell...** crea un'app che è uno script (`Apps\<Cartella>\<Cartella>.ps1`, con un breve
   modello commentato) e lo apre nel Blocco note. Metti gli altri file che servono nella stessa cartella e usa `$PSScriptRoot`.
2. L'elenco: **Predefinita** = spuntata nel wizard, **Nome**, **Gruppo**, **Tipo**, **Argomenti** (opzioni silenziose).
   Le app si installano nell'ordine della tabella, dall'alto in basso: sposta un'app con **▲ Su** / **▼ Giù**.
   La colonna **Opzioni** riassume il resto (spazio, verifica, console, timeout).
   **App selezionata:** agisce sulla riga evidenziata: **Dettagli...**, **Modifica script** (app di tipo script),
   **Apri cartella**, **Prova in Sandbox**, sposta su/giù, **Rimuovi**. Come per OS e driver, **Rimuovi** chiede anche se
   spostare nel Cestino le cartelle in `Apps\` delle app tolte: così spariscono anche dall'ISO alla prossima creazione.
3. **Dettagli...** apre tutte le impostazioni dell'app scelta.
4. **Internet**: spunta le app che scaricano qualcosa mentre si installano. Se il PC non è connesso vengono saltate.

**Verifica file** controlla che ogni installer ci sia davvero.

**Dettagli...** (o doppio clic su una riga) apre tutte le impostazioni dell'app, con una spiegazione accanto a ognuna:
file da eseguire e cartella, **Timeout (min)** (tempo massimo) e **Timeout morbido** (allo scadere si prosegue senza
errore), finestra di PowerShell, spazio e verifica. In basso a destra il riquadro **Variabili disponibili**
elenca solo le variabili che valgono per quell'app, ognuna con il pulsante **Copia**.

![Dettagli app](images/08b-app-details.jpg)

#### App che installano un altro programma (script wrapper)

Un'app di **tipo `ps1`** e' uno script, non un installer: DeployBench la esegue con
`powershell -File` e la cartella dello script come cartella di lavoro, quindi dentro
lo script `$PSScriptRoot` e' la cartella dell'app. Serve quando l'installazione non e'
un semplice `.exe`/`.msi` ma richiede logica attorno (precheck, piu' file, verifiche,
copie, attivazione): lo script puo' lanciare lui stesso l'installer vero.

Due cose a cui fare attenzione:

- **L'import copia un solo file.** *Aggiungi > Installer...* copia nel progetto **solo**
  il file che scegli, non la cartella. Se il tuo script lancia un `.exe` separato, quell'exe
  **non** viene portato dietro. Prepara tu la cartella in `Apps\<NomeApp>\` con dentro **lo
  script e tutti i file che gli servono** (installer, librerie, sottocartelle), poi aggiungi
  la riga con **Tipo = ps1** e **File = `<NomeApp>\<script>.ps1`**. In alternativa
  *Aggiungi > Script PowerShell...* crea gia' la cartella con un modello: ci lasci cadere
  gli altri file.
- **Verifica file controlla solo lo script.** Il pulsante *Verifica file* (e il conteggio
  "File mancanti") guarda **solo** il file indicato in *File*, cioe' il `.ps1`, non gli altri
  file nella cartella. Se dimentichi l'installer accanto allo script, DeployBench **non** te
  lo segnala: te ne accorgi solo al deploy, quando lo script fallisce perche' non trova il
  suo installer. Controlla tu che nella cartella ci sia tutto.

#### App che hanno bisogno di internet

Spunta la colonna **Internet** (oppure **Serve internet** in **Dettagli...**) per le app da saltare quando il PC non è
connesso, per esempio uno script che scarica il programma. Le altre si installano comunque dalla chiavetta.

- Il controllo si fa subito prima di ogni app: se la connessione arriva a metà lavoro, le app successive si installano.
- Un'app saltata **non è un errore**: il riepilogo finale la elenca con "saltata: manca internet" e il PC risulta pronto.
- Un'app saltata va poi installata a mano. Solo se qualcos'altro non è riuscito e scegli di riprovare al prossimo
  accesso, DeployBench riprova anche le app saltate.

Quanto aspettare la connessione si decide in [Regole e wizard](#regole-e-wizard).

Le app si installano al primo accesso dell'utente, solo quelle spuntate nel wizard.
Anche uno script o un passo di una sequenza può dipendere da loro: vedi
[Script: eseguire solo in certi casi](#script-eseguire-solo-in-certi-casi-condizioni) più sotto.

#### Gruppi di app

Con molte app (per esempio 70 plugin audio) scrivi lo stesso nome nella colonna **Gruppo**: nel wizard il gruppo diventa
una riga sola, "VST (70) - 12 di 70 selezionate", e il pulsante apre una finestra con una riga per app, la ricerca,
**Seleziona tutte** / **Nessuna**.

Le app si installano sempre sul disco di Windows: nel wizard si sceglie solo quali installare. Se un programma deve
stare su un altro disco, usa un'app di tipo script che lo installa o sposta i file dove vuoi tu.

**Variabili.** Non serve sapere dove finiranno i file sul PC: in **Dettagli...** il riquadro **Variabili disponibili**
mostra quelle che valgono per l'app, con il pulsante **Copia**.

**Script PowerShell...** crea uno script già pronto con questi esempi: installer e copia di una
libreria nella cartella dove il programma la cerca.

**Console.** Per le app di tipo script (ps1) la spunta **Mostra la finestra di PowerShell** in **Dettagli...** mostra la finestra di PowerShell
mentre lo script gira (utile per vedere cosa fa o per script che chiedono qualcosa); senza spunta resta nascosta.

**Verifica.** Un installer può finire "bene" senza aver installato niente. In **Dettagli...**, sotto **Verifica dopo l'installazione**, scrivi il file che
deve esistere dopo l'installazione, per esempio `%CommonProgramFiles%\VST3\Omnisphere.vst3` o
`%ProgramData%\Libreria\*.db` (uno per riga, con variabili d'ambiente e `*`). Se manca anche dopo un
minuto, l'app risulta **non riuscita** nel riepilogo finale: con una sola installazione vedi quali plugin non sono andati.

**Prova in Sandbox.** Seleziona un'app e premi **Prova in Sandbox**: si apre Windows Sandbox (un Windows usa e getta,
incluso in Windows 10/11 Pro) che installa l'app come al primo accesso, con le stesse variabili, controlla la
**Verifica** e mostra il risultato. Chiudendola si cancella tutto: è il modo più rapido per provare uno script mentre lo
scrivi. Se la Sandbox non è
attiva, DeployBench propone di attivarla (serve un riavvio). La Sandbox però è un Windows ridotto, senza alcuni
servizi: se un installer lì fallisce ma su un PC vero no, provalo in una macchina virtuale con un checkpoint
"pulito" a cui tornare dopo ogni prova.

**Spazio sul disco.** Ogni app ha un peso: quello di **Spazio (GB)** in **Dettagli...** se lo compili (per esempio 65 per una
libreria grande), altrimenti quanto pesa la sua cartella in `Apps` (installer + librerie). Nella finestra del gruppo
ogni riga mostra il peso, con **Ordina per:** si ordina per nome, peso o prima le scelte, e in basso si legge
quanto spazio resta sul disco di Windows con le scelte fatte (in rosso se non basta). La stessa riga compare nelle verifiche
prima di **Installa**. È una stima: gli installer compressi occupano di più una volta installati, per quelli scrivi il
valore a mano.

### Regole e wizard

![Regole](images/09-rules.jpg)

1. **Regola per il nome computer**. Esempio: `LAB-%SERIAL4%` dà `LAB-` più gli ultimi 4 caratteri del numero di serie.
   Puoi usare `%MODEL%`, `%SERIAL%`, `%SERIAL4%`, `%MFR%`, `%RAND4%`. L'anteprima mostra il nome per questo PC.
2. **Lingua e fuso orario** del Windows installato.

Nella stessa pagina scegli cosa chiede il wizard, l'account locale e cosa succede alla fine.
**Le password non vengono mai salvate nel progetto.** Due eccezioni: il profilo Wi-Fi che scegli di esportare contiene
la password del Wi-Fi in chiaro sulla chiavetta, e i file djoin contengono il segreto dell'account computer (vedi
[sezione 14](#14-funzioni-in-stile-mdt)).

#### Attesa per internet

![Installazione e desktop](images/09c-desktop.jpg)

Al primo accesso, se il PC non è connesso, una finestra chiede se collegarlo. **Attesa per internet** (1) dice per
quanti secondi aspettare una risposta: poi il lavoro continua da solo senza internet. Il valore iniziale è 60;
con `0` la finestra aspetta sempre. Per non mostrarla, togli la spunta a **Chiedi la connessione a internet**.

![Anteprima unattend](images/09b-unattend.jpg)

1. **Genera anteprima** mostra il file di risposte di Windows (2) prima della build.

### Sequenze di attività (facoltativo)

![Sequenze di attività](images/10-task-sequences.jpg)

1. Una **sequenza di attività** è una ricetta: quale Windows, quali app e driver, se spostare i dati utente o unire il
   PC a un dominio. Se ce n'è più di una, il wizard chiede quale usare.
2. I **passi** eseguono i tuoi script in quattro momenti: prima che il disco venga cancellato, dopo la copia di
   Windows, al primo avvio, oppure sul desktop dopo le app.

C'è già una sequenza standard. Quasi sempre non ne servono altre.

**Sequenza o profilo?** La sequenza è l'installazione che scegli nel wizard. Il [profilo di selezione](#driver-diversi-per-windows-10-e-windows-11)
è un filtro: dice quali app e quali driver quella sequenza può vedere. Da solo non fa nulla: si sceglie nelle colonne
**Profilo app** e **Profilo driver** della sequenza.

### Script: eseguire solo in certi casi (condizioni)

![Condizione](images/10b-condition.jpg)

Uno script (pagina Script, fasi 3 e 4) o un passo di una sequenza può partire solo in certi casi.
Nella pagina Script ogni fase ha una tabella: spunta o togli la spunta da **Attivo** per accendere o spegnere uno
script senza toglierlo, doppio clic per modificarlo. Seleziona lo script (o il passo nella pagina Sequenze di attività)
e premi **Condizione...**:

- **Sempre** (predefinito).
- **Solo se**: spunta cosa deve valere. Un'app scelta nel wizard (per esempio uno script di impostazioni che parte solo
  se viene installato MobaXterm), il produttore, il modello, l'inizio del nome del PC.
  Scegli se le condizioni spuntate devono valere **tutte (E)** o **almeno una (O)**. Con più app spuntate scegli
  **almeno una di queste app (O)** (per esempio Ubuntu o Debian) oppure **tutte queste app (E)**.
  Finché non scegli **Solo se** questa parte resta bloccata: non si spunta nulla per sbaglio.
- **Espressione PowerShell** per tutto il resto (`$Apps`, `$Manufacturer`, `$Model`, `$Serial`, `$ComputerName`).

Per gli script del desktop (fase 4) scegli anche il **momento** rispetto alle app: dopo tutte (predefinito), prima di
tutte, subito prima o subito dopo una certa app. Se quell'app non viene installata, lo script parte dopo tutte le app.
Il riquadro in basso e la colonna **Quando** dicono a parole quando parte.

#### Ordine di esecuzione

Gli script delle fasi 3 e 4 e le app girano nell'ordine della tabella, dall'alto in basso.
Per cambiarlo seleziona una riga e premi **▲ Su** o **▼ Giù**.

Gli script del desktop partono dopo tutte le app, a meno che in **Condizione...** non scegli un momento diverso
(prima di tutte le app, subito prima o subito dopo una certa app).

#### Finestra di PowerShell degli script del desktop

Gli script del desktop mostrano la finestra di PowerShell. Se nella finestra **Condizione** togli la spunta a
**Mostra la finestra di PowerShell mentre lo script gira**, girano senza console: finestre e messaggi funzionano, ma
comandi come `[Console]::WindowWidth` o `$Host.UI.RawUI` danno errore, e l'output finisce in `C:\OSDCloud\Logs\Apps.log`.

#### Script che restano attivi durante l'installazione

Di solito si aspetta che uno script del desktop finisca prima di passare alla prossima app (al massimo 60 minuti). Uno
script che resta aperto, per esempio per tenere sveglio il PC, bloccherebbe quindi tutto. In **Condizione** scegli
**Prima di tutte le app** e spunta **Non aspettare che lo script finisca**: le app partono subito e lo script viene chiuso quando hanno finito.

#### File allegati

Uno script di SetupComplete o del desktop a volte ha bisogno di un file (uno zip da estrarre, un certificato, una
configurazione). Nella finestra **Condizione** c'è **File allegati allo script**: **Aggiungi file...** li copia nel
progetto (`<cartella della fase>\Allegati\<nome script>`) e la build li porta sulla chiavetta. Lo script li trova nella
cartella `$env:DEPLOYBENCH_FILES`:

```powershell
Expand-Archive "$env:DEPLOYBENCH_FILES\pacchetto.zip" 'C:\Strumenti' -Force
```

Gli allegati non vengono mai eseguiti, anche se sono script.

#### Provare uno script senza reinstallare

Seleziona uno script di SetupComplete o del desktop e premi **Prova in Sandbox**. Si sceglie quali app installare
(già spuntate quelle che la condizione o il momento dello script citano), poi Windows Sandbox fa tutto come nel deploy:

- **SetupComplete**: lo script gira per primo e **come SYSTEM**, come al primo avvio; poi si installano le app;
- **desktop**: si installano le app e lo script gira come l'utente, nel momento scelto in **Condizione...**
  (prima delle app, subito prima o dopo una, alla fine), con o senza finestra di PowerShell;
- gli allegati sono in `$env:DEPLOYBENCH_FILES`, come sul PC.

Alla fine compare il riepilogo: esito di ogni app e dello script, codice di uscita e ultime righe scritte dallo script.
Se la condizione nella Sandbox è falsa (per esempio chiede un produttore di PC) lo script si prova lo stesso e il
riepilogo lo dice. Chiudendo la Sandbox si cancella tutto.

![Prova di uno script in Sandbox](images/10c-script-sandbox.jpg)

## 7. Cosa parte in WinPE

Si sceglie in **Personalizzazione WinPE > Avvio**.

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

## 8. Creare l'ISO

Vai su **Crea l'ISO e prova** (gruppo **Supporti**), oppure premi **Build completa** nella barra degli strumenti.

![Build](images/11-build.jpg)

1. **Build completa** fa tutto: salva il progetto, prepara WinPE, copia impostazioni, app, driver e Windows e crea
   l'ISO. La prima volta ci vogliono 10-30 minuti, le volte successive meno. **Crea solo ISO** rifà solo l'ISO.
2. Alla fine qui compaiono percorso e dimensione dell'ISO.
3. **Sito di Rufus** e **Apri cartella dell'ISO** aiutano a scrivere la chiavetta.
4. **Crea VM di test** avvia l'ISO in una macchina virtuale Hyper-V. È il modo più rapido per provare la chiavetta.

Se il Windows da installare non esiste più (file spostato o eliminato), **Salva** mostra un errore con il percorso sbagliato
e l'ISO non viene creata finché non ne scegli un altro.

**Rifai la build dopo ogni modifica** al progetto.

## 9. Scrivere la chiavetta

Come con MDT, DeployBench crea solo l'ISO; la chiavetta si scrive con [Rufus](https://rufus.ie) o un programma simile:

1. Apri **Rufus**. Scegli la chiavetta e l'ISO (`<progetto>\OSDCloud.iso`, pulsante **Apri cartella dell'ISO**).
2. Schema partizione **GPT** (UEFI); file system **NTFS** se l'ISO contiene file oltre 4 GB (es. Windows sulla chiavetta
   con un install.wim grande), altrimenti va bene **FAT32**.
3. Premi **Avvia**: la chiavetta contiene WinPE e la cartella `OSDCloud` con configurazione, app, driver e Windows.

DeployBench trova la chiavetta dal contenuto (`OSDCloud\Config\Studio\Deploy.json`), non dall'etichetta. La chiavetta
resta scrivibile: dati utente (USMT) e catture vengono salvati lì (i log solo se lo chiedi, vedi sotto). Dopo ogni modifica al progetto
crea di nuovo l'ISO e riscrivi la chiavetta. Avviando direttamente l'ISO (VM, iLO/iDRAC) il supporto è in sola lettura:
il deploy funziona, ma USMT e catture richiedono la chiavetta o la deployment share.

### Utility: strumenti sul supporto

Nel gruppo **Supporti**, la pagina **Utility** raccoglie file e script utili che vengono copiati sul supporto di avvio nella cartella `OSDCloud\Tools` (chiavetta, ISO o disco). Non vengono eseguiti durante il deploy: restano a disposizione sulla chiavetta per quando servono (controlli, manutenzione, strumenti vari).

![Utility](images/11b-utility.jpg)

- **Nuovo script...** crea un file `.ps1` vuoto nella cartella `Tools` e lo apre; **Aggiungi file...** copia i file scelti nel workspace (cartella `Tools`); **Rimuovi** li toglie; **Apri cartella** apre la cartella `Tools` del workspace, dove puoi anche trascinare i file a mano.
- La copia sul supporto avviene quando crei l'ISO/chiavetta, se e' attiva l'opzione **Copia i contenuti sul supporto** (pagina **Crea l'ISO e prova**).

## 10. Installare un PC

1. Avvia il PC dalla chiavetta. Usa il menu di avvio una tantum (di solito **F12**, **F9** o **F10**).
2. Si apre il wizard di DeployBench:

![Wizard in WinPE](images/12-winpe-wizard.jpg)

- **Nome computer** (dalla tua regola) e **nome utente**.
- **Driver**: già scelti per questo modello.
- **Applicazioni**: quelle predefinite sono già spuntate. Con molte app l'elenco scorre e la casella **Cerca** trova un'app per nome.
- **Disco**: il disco interno su cui installare Windows, che verrà cancellato. Con un disco solo è già scelto. Chiavetta USB, schede SD e dischi virtuali non vengono mai mostrati.
- **Installa** funziona solo quando tutti i controlli sono a posto.

3. Windows viene installato e il PC si riavvia da solo.
4. Al primo accesso, se il PC non è connesso, DeployBench chiede se vuoi collegarlo:

![Connessione a internet](images/13b-internet.jpg)

   - Se nessuno risponde, alla fine del conto alla rovescia continua senza internet.
   - Se premi **Connetti** il conto alla rovescia si ferma, così hai il tempo di scrivere la password del Wi-Fi.
   - Se la connessione arriva da sola, per esempio con il cavo, prosegue subito.
   - L'elenco mostra le app che senza internet verranno saltate.

   Poi una finestra installa le applicazioni:

![Primo accesso](images/13-first-logon.jpg)

5. Alla fine dice che il PC è pronto, oppure elenca cosa non è riuscito.

![Fine](images/14-done.jpg)

Se qualcosa non è riuscito puoi scegliere subito:

![Configurazione incompleta](images/14b-remove-all.jpg)

- **Rimuovi tutto**: rinunci e pulisci adesso, dopo una conferma. Cancella installer copiati, file del deploy e attività, e non ti chiede più
  nulla. Il riavvio serve solo a togliere gli ultimi file ancora in uso.
- **Riavvia ora** o **Chiudi**: al prossimo accesso potrai riprovare solo quello che manca.

L'elenco mostra anche le app che si completano con il riavvio: **Rimuovi tutto** non le tocca.

Il motivo dell'errore è nel log (**Apri il log**): per le app con uno script trovi anche quello che lo script ha scritto.

**Lascia la chiavetta inserita** fino alla fine dell'installazione delle app: log e dati utente vengono salvati lì.

### Cosa succede dietro le quinte

1. Il PC si avvia dalla chiavetta; WinPE esegue `OSDCloud\Config\Studio\Start-Deploy.ps1`.
2. Il wizard propone il nome (dalla regola, es. `%MODEL%`), l'utente, il pacchetto driver del modello, le app, l'azione finale.
3. Start-OSDCloud installa Windows con le opzioni del progetto (`$Global:MyOSDCloud` compreso).
4. DeployBench scrive `unattend.xml`, integra i driver con DISM, copia lo stato in `C:\OSDCloud\Studio`.
5. Al primo avvio SetupComplete esegue gli script personalizzati, salva l'hash Autopilot se richiesto
   e registra l'attività che al primo accesso mostra la finestra di avanzamento e installa le app.
   Se qualcosa non riesce (un'app, uno script Desktop, un passo), all'accesso successivo una finestra elenca cosa manca
   e chiede: **Riprova** rifà solo quello che non è riuscito (le app già installate e gli script già eseguiti non si
   ripetono); **Rimuovi tutto** chiede conferma, cancella installer copiati, file del deploy e attività, e non chiede più nulla.
   I log restano in `C:\Windows\Logs\DeployBench`.
6. I log restano sul PC in `C:\Windows\Logs\DeployBench`. Durante il deploy DeployBench non scrive niente sulla chiavetta,
   a meno che in **Crea l'ISO e prova** spunti **Durante il deploy scrivi i log sulla chiavetta** (allora anche in
   `OSDCloud\Logs\<nome PC>` e `OSDCloudLogs\<seriale>`).

## 11. Driver per ogni modello di PC

DeployBench trova i driver dall'**ID del modello**, un breve codice hardware scritto nel firmware del PC, non dal nome
commerciale, che può essere scritto in modi diversi. I nomi cambiano, gli ID no.

Le cartelle si chiamano `Drivers\<Produttore>\<ID> - <descrizione>`. Il wizard sceglie la cartella in automatico
**solo dall'ID** (la parte **prima** di ` - `). Dopo puoi scrivere quello che vuoi: la descrizione serve solo a te.

| Produttore | Codice usato | Cartella di esempio | Come leggerlo sul PC |
|---|---|---|---|
| HP | Platform ID della scheda madre | `Drivers\HP\8A3E - EliteBook 840 G9` | `(Get-CimInstance Win32_BaseBoard).Product` |
| Dell | System SKU | `Drivers\Dell\0B04 - Latitude 5430` | `(Get-CimInstance Win32_ComputerSystem).SystemSKUNumber` |
| Lenovo | machine type (prime 4 lettere del modello) | `Drivers\Lenovo\21C1 - ThinkPad T14 Gen 3` | `(Get-CimInstance Win32_ComputerSystem).Model` |
| Microsoft e altri | System SKU | `Drivers\Microsoft\Surface_Laptop_4_1952 - Surface Laptop 4` | `(Get-CimInstance Win32_ComputerSystem).SystemSKUNumber` |

### Driver diversi per Windows 10 e Windows 11

I driver esportati da Windows 11 possono contenere parti che su Windows 10 non funzionano, e viceversa. Se installi
entrambi sullo stesso modello, tieni due cartelle e fai vedere a ogni sequenza di attività solo la sua.

**1. Due cartelle per modello.** Stesso ID, descrizione che finisce con `W10` o `W11`:

```
Drivers\Lenovo\21HD - ThinkPad T14 Gen 4 W10
Drivers\Lenovo\21HD - ThinkPad T14 Gen 4 W11
```

Quando esporti i driver, `W10` o `W11` viene aggiunto da solo in base al Windows di quel PC; quando li importi, scrivilo tu
alla fine della descrizione. Per una cartella che hai già,
rinominala in Esplora file e scrivi lo stesso nome nella tabella della pagina **Driver**.

**2. Due profili.** Nella pagina **Profili di selezione** premi **Nuovo profilo** e chiamali `Win10` e `Win11`.

![Profili di selezione](images/10d-selection-profiles.jpg)

1. Ogni riga è un **profilo**: quali applicazioni e quali driver può vedere una sequenza. `*` vuol dire tutto.
2. **Scegli driver...** apre la scelta delle cartelle per il profilo selezionato.

![Scegli driver](images/10e-choose-drivers.jpg)

- **Tutte le cartelle**: nessun filtro.
- **Solo queste**: spunta le cartelle una per una, scrivi una regola sul nome, o tutte e due le cose insieme.
  L'asterisco sta per qualsiasi testo: `*W10` = il nome finisce con W10, `*Latitude*` = contiene Latitude, `HP` = tutte
  le cartelle HP. Più regole si separano con `;`.
- Il riquadro in basso mostra subito quali cartelle vedrà il wizard.

Con una regola, le cartelle che aggiungi in futuro entrano da sole nel profilo. Quelle spuntate a mano invece vanno
aggiunte una alla volta.

**3. Collega i profili.** Nella pagina **Sequenze di attività** scegli `Win10` nella colonna **Profilo driver** della
sequenza di Windows 10, e `Win11` in quella di Windows 11. Poi premi **Salva** e ricrea l'ISO.

Nel wizard scegli la sequenza e la cartella giusta per quel PC viene selezionata da sola. Se per un modello manca la cartella di quel
Windows, il wizard propone *Nessun driver personalizzato*. Senza profili, con due cartelle con lo stesso ID, viene
proposta la prima in ordine alfabetico.

### Trovare l'ID del modello con IdentificaPC.exe

**IdentificaPC.exe** è un piccolo programma che arriva con DeployBench. Ti dice l'ID del modello di un PC e il nome
esatto della cartella da usare per i suoi driver. Lo trovi:

- nella **radice di ogni chiavetta** creata da DeployBench (funziona anche dentro WinPE, prima di installare Windows);
- in DeployBench in **Strumenti > Identifica questo PC (ID del modello per i driver)...**;
- come download separato nella pagina **Releases**, da copiare su una chiavetta qualsiasi.

![Identifica PC](images/15-identify-pc.jpg)

1. **L'ID del modello**, in grande. Tutti i PC dello stesso modello hanno lo stesso ID. La riga **Cartella driver**
   sotto mostra la cartella da creare nel progetto per i driver di quel modello.
2. **Copia ID** e **Copia nome cartella** copiano il testo, così non devi scriverlo. **Salva .txt** salva tutti i
   dettagli in un file di testo accanto all'exe (sulla chiavetta), con il numero di serie come nome.
3. **Salva i driver...** ti fa [scegliere i driver](#scegliere-i-driver-da-salvare) installati su quel PC. Poi ti chiede
   dove salvarli, per esempio sulla chiavetta, e crea un file `.zip` con dentro
   `Drivers\<produttore>\<ID> - <modello> W10` (o `W11`, secondo il Windows del PC).
   Chiede i privilegi di amministratore e non funziona in WinPE, dove i driver del PC non sono installati.

Mostra anche **numero di serie** e **UUID**, utili per l'inventario.

**Passo passo, per un nuovo modello di PC:**

1. Avvia **IdentificaPC.exe** su un PC di quel modello e premi **Copia nome cartella**.
2. In DeployBench apri **Driver** e crea una cartella con quel nome in `Drivers\<produttore>`.
   Oppure, se quel PC funziona già, premi **Salva i driver...** in IdentificaPC.exe, estrai lo zip
   nella cartella del progetto e premi **Rileggi cartella Drivers** nella pagina **Driver**. Se DeployBench è
   installato su quel PC, basta **Esporta i driver di questo PC**.
3. Metti i driver (file `.inf`) nella cartella e rifai la **Build completa**.

Da quel momento il wizard sceglie da solo questi driver su ogni PC di quel modello.

Per gli script: `IdentificaPC.exe /text > pc.txt` scrive gli stessi dettagli come testo. Il programma è in inglese; con `/it` è in italiano.

### Nome della cartella del produttore

Per HP, Dell, Lenovo e Microsoft la cartella deve avere il nome della marca. Per gli altri PC (ASUS, assemblati, marche
minori) conta il codice: la cartella del produttore può chiamarsi come vuoi, perché molte schede madri dichiarano solo
"System manufacturer". Attenzione: alcuni codici valgono per più schede madri simili.

### Rinominare o spostare le cartelle dei driver

Puoi rinominare le cartelle da Esplora file: conta solo il codice prima di ` - `. Poi premi **Rileggi cartella Drivers**:
l'elenco si allinea alle cartelle che ci sono davvero. Le cartelle rinominate restano nella stessa riga, quelle sparite
escono dall'elenco e quelle nuove si aggiungono. Sul disco non viene cancellato niente.

### Scegliere i driver da salvare

**Salva i driver...** (IdentificaPC.exe) ed **Esporta i driver di questo PC** (DeployBench) aprono lo stesso elenco:

![Scegli i driver](images/15b-choose-drivers.jpg)

1. Spunta i driver che vuoi. All'inizio sono spuntati quelli **non Microsoft**: gli altri li rimette Windows da solo. Sui
   Surface sono spuntati tutti, perché lì i driver Microsoft fanno funzionare l'hardware. Clic su una colonna per ordinare.
2. **Tutti**, **Nessuno** e **Solo non Microsoft** cambiano le spunte in un colpo. Accanto vedi quanti driver hai scelto e
   quanto pesano.

I driver inclusi in Windows non sono nell'elenco: ogni Windows li ha già. Se un nome finisce con `(+2)`, quel driver serve
anche altri due dispositivi.

### Altri modi per avere l'ID

- **Esporta i driver di questo PC** scrive l'ID da solo.
- **Importa cartella...** (es. un backup di DoubleDriver) chiede se i driver sono di questo PC: se sì l'ID viene inserito
  da solo, altrimenti lo scrivi tu (il messaggio mostra il comando da lanciare sul PC di origine).
- Avviando la chiavetta su un modello nuovo, il wizard mostra l'ID accanto al modello: se nessuna cartella corrisponde,
  il tecnico sceglie dalla lista e l'ID resta nel log, così sai come chiamare la cartella.
- **Verifica progetto** avvisa per le cartelle che non iniziano con un codice valido (es. cartelle vecchie chiamate col nome del modello).

## 12. Autopilot

Nella pagina **Autopilot e OOBE**:

- **Profili JSON** (`AutopilotConfigurationFile.json`): il PC applica il profilo senza registrazione preventiva.
- **AutopilotOOBE**: finestra di registrazione in OOBE (Shift+F10, `Start-AutopilotOOBE`). Disattiva l'account
  locale del wizard, altrimenti l'OOBE viene saltato.
- **Hash su chiavetta**: al primo avvio salva `OSDCloud\Autopilot\<seriale>.csv`; importa i CSV in Intune.
- **Caricamento online**: al primo accesso `Get-WindowsAutopilotInfo -Online` chiede l'accesso Entra ID.
- **Audit + Autopilot** (Regole): Windows parte in modalità controllo e registra subito il PC.

## 13. Strumenti avanzati

Nella pagina **Strumenti avanzati**:

- **Aggiornamento sul posto** (`Invoke-OSDCloudIPU`): aggiorna Windows mantenendo dati e app. Funziona fino a Windows 11 24H2.
- **OSDCloudRE da Azure** (`Start-OSDCloudREAzure`): come OSDCloudRE qui sotto, ma con l'ISO presa dal container
  BootImage di OSDCloud Azure.
- **Supporto Windows** (`New-OSDCloudOSWimFile`): setup completo da ESD, anche ISO.
- **OSDCloudRE**: partizione nascosta con l'ISO del workspace e voce nel menu di avvio. Il PC si reinstalla senza chiavetta.
  È possibile anche salvare lo script ed eseguirlo su un altro PC.
- **Office**: `Enable-OSDCloudODT` più i `configuration.xml` in `ODT\<prodotto>\<canale>`. Togli
  **Salta Office (ODT di OSDCloud)** nelle regole.
- **MDT / ConfigMgr**: importa i driver WinPE di OSDCloud in MDT oppure sostituisci il winpe.wim dell'ADK con il boot.wim
  di OSDCloud (backup automatico, ripristinabile). Comandi pronti per le task sequence.
- **Azure**: strumenti (Az, Bicep, Terraform), creazione di storage e container, ID tecnico.
- **CloudSecret**: script salvato in Key Vault ed eseguito in WinPE, così non resta sulla chiavetta.

### Aggiornare un workspace

`Update-OSDCloudWorkspace` non esiste nel modulo OSD v1 (la pagina della documentazione è vuota). Per aggiornare WinPE
(nuovo ADK, nuovo template) si riesegue `New-OSDCloudWorkspace` sul workspace esistente: OSDCloud rispecchia solo
`Media` dal template e lascia Config, Apps, Drivers, OS, DriverPacks e PowerShell. In DeployBench: pagina **Workspace** >
**Crea / aggiorna workspace**, poi **Crea l'ISO e prova > Build completa** (riapplica `Edit-OSDCloudWinPE`) e riscrivi la chiavetta
dall'ISO con Rufus.

### Prova completa automatica (Hyper-V)

**Strumenti > Prova completa in Hyper-V (script con log)...** (oppure `tools\Test-StudioE2E.ps1 -Workspace <cartella>`
come amministratore):

1. **Sì**: prerequisiti, verifica, sincronizzazione, build con ISO, controllo di boot.wim e della configurazione, creazione della VM.
2. Avvia la VM, fai il deploy, spegnila.
3. Di nuovo il menu, **No** (`-Collect`): monta il disco della VM in sola lettura e copia i log (OSDCloud, DeployBench,
   Panther, SetupComplete...).

Risultati in `<workspace>\Logs\E2E\<data>`: `Riepilogo.csv`, trascrizione e uno .zip da inviare.

## 14. Funzioni in stile MDT

La finestra ricalca la console di MDT (Deployment Workbench): albero a sinistra con le pagine in gruppi (*Progetto*,
*Immagine di avvio*, *Contenuto* con Sistemi operativi, Driver e Applicazioni, *Deploy* con Regole, Script, Sequenze di attività e Profili di selezione, *Integrazioni*, *Supporti*), riquadro **Azioni** a destra con le azioni della pagina (si attiva da **Visualizza > Riquadro azioni**), menu *Azione* e *Visualizza*, barra con
Pagina precedente/successiva, Aggiorna (F5), Salva, Verifica, Build, Guida. **Salva** (Ctrl+S) aggiorna anche `Media`.

| MDT | DeployBench |
|---|---|
| Import Operating System | *Sistemi operativi* > **Importa da ISO...** / **Importa WIM/ESD...** (anche **Windows Server**), poi **Leggi edizioni dai file**: una riga per indice (file + edizione). La colonna **Attiva in PE** decide se l'edizione viene proposta nel WinPE: togli la spunta per tenerla fuori, il file resta nel workspace e ricompare alla rilettura |
| Task Sequences | *Sequenze di attività*: tipo Client/Server/Cattura, sistema operativo (importato o `project`), profili app/driver, dati utente, dominio; passi personalizzati nelle fasi PreInstall, PostInstall, FirstBoot, Desktop con condizione PowerShell (`$Model`, `$Manufacturer`, `$Serial`, `$ComputerName`) e "continua se errore". Con più sequenze attive il wizard chiede quale eseguire |
| Selection Profiles | *Profili di selezione*: Id app e cartelle driver, spuntate o con una regola sul nome (jolly, `;`), vedi [sezione 11](#driver-diversi-per-windows-10-e-windows-11) |
| Domain join (ZTIDomainJoin) | *Dominio e dati utente*: credenziali chieste sul PC (UnattendedJoin) oppure offline con `djoin /provision` (un file per nome PC in `Config\DomainJoin`) |
| USMT (scenario Refresh) | scanstate offline in WinPE dal Windows esistente in `OSDCloud\UserState\<seriale>`, loadstate al primo avvio. Copia USMT dall'ADK con il pulsante **Copia USMT dall'ADK nel workspace** |
| Sysprep and Capture | sequenza di tipo *Cattura*: DISM cattura il disco preparato con sysprep in `OSDCloud\Captures` |
| Deployment share di rete | *Deployment share e rete*: pubblica il workspace su `\\server\share` (crea anche la condivisione SMB se è locale). Se WinPE non trova una chiavetta, collega la share (chiede la password) e avvia il wizard da lì |
| WDS / PXE | **Aggiungi boot.wim a WDS** (`Import-WdsBootImage` sul server WDS, o il comando da eseguire lì) |

Sicurezza: la password del dominio non viene mai salvata nel progetto né sulla chiavetta; resta in memoria in WinPE e
nell'unattend di Windows, che SetupComplete cancella al primo avvio. I file djoin contengono il segreto dell'account
computer: trattali come riservati. Con la share o con USMT i file necessari al primo avvio vengono copiati in
`C:\DeployBenchCache`, cancellata a fine installazione.

Differenze rimaste rispetto a MDT: niente database MDT/regole per MAC o seriale lato server, niente aggiornamento
automatico di WDS dopo ogni build, niente monitoraggio, i passi della
sequenza sono una lista per fase e non un albero con gruppi.

## 15. Configuri una volta, usi per anni

Come MDT, DeployBench è fatto per continuare a funzionare senza manutenzione:

- **L'ADK è bloccato** sulla versione che funziona. winget, Intune o altri aggiornamenti automatici non possono
  sostituirlo con una versione che rompe la chiavetta.
- **Il modulo OSD viene installato alla versione provata**, non semplicemente all'ultima.
- **Nessuna password viene salvata nel progetto.** Si scrivono nel wizard e vengono cancellate alla fine
  dell'installazione di Windows. Due eccezioni: il profilo Wi-Fi che scegli di esportare contiene la password del Wi-Fi
  in chiaro sulla chiavetta, e i file djoin contengono il segreto dell'account computer. Tratta la chiavetta come dato sensibile.
- **I progetti si spostano.** **File > Esporta progetto per un altro PC (.zip)** e **File > Importa progetto da .zip**
  portano un progetto su un altro PC di preparazione.
- **I progetti hanno un backup** automatico (vedi [Backup del progetto](#backup-del-progetto)).
- **Aggiornare Windows sul PC di preparazione non è un problema.** Se l'ADK non corrisponde più, l'elenco dei
  prerequisiti diventa rosso e **Installa prerequisiti** lo sistema.

Quando aggiorni DeployBench, rifai la **Build completa** e riscrivi le chiavette.

## 16. Limiti noti

- **ARM64**: il WinPE di OSD v1 è solo amd64 (`New-OSDCloudTemplate` ha il supporto ARM64 disattivato) e `Start-OSDCloud` installa solo x64.
  Per un PC ARM64 serve un WinPE ARM64 (OSDCloud Boot) con l'avvio "Nuovo modulo OSDCloud" oppure "Recast OSDCloud CLI"
  (`Start-RecastOSDCloudCLI -OSArchitecture arm64 ... -Force`, incluso in OSD ma con licenza Recast Core).
  Aggiornamento sul posto e creazione WIM supportano già ARM64.
- **ARM64 resta fuori portata** senza licenza Recast o un WinPE ARM64: non è un limite di DeployBench ma del WinPE e di Start-OSDCloud di OSD v1.
- Le funzioni MDT di questa versione (sequenze, dominio, USMT, cattura, share, WDS) sono state provate solo con test automatici e simulazioni, non ancora su hardware, dominio o server WDS reali.
- Le funzioni di **OSDCloud Boot** con licenza Recast (BootMenu, certificati, variabili, base WinRE) non sono replicate.
- La password dell'account creato dal wizard è vuota per scelta: impostala o usa Autopilot/Intune.
- Il profilo Wi-Fi esportato contiene la password in chiaro: tratta la chiavetta come dato sensibile.

## 17. Problemi e soluzioni

| Sintomo | Cosa fare |
|---|---|
| La build fallisce subito | DeployBench non è amministratore, oppure ADK/WinPE add-on mancanti (**Prerequisiti**) |
| La build fallisce | Leggi la finestra dell'operazione, oppure `Logs\Studio` nel progetto. Il pannello Attività mostra il percorso. |
| "... più nuova di questo Windows" (ADK) | Panoramica > **Installa prerequisiti** |
| "L'immagine specificata non è valida" durante la build | Una build precedente si è interrotta (finestra chiusa, PC in sospensione) e ha lasciato aperto il WinPE. DeployBench lo chiude da solo all'inizio della build: rilanciala. Mentre lavora la sospensione automatica è bloccata, ma non chiudere il coperchio e non sospendere il PC a mano. Se dice che non riesce a chiuderlo, riavvia il PC |
| La chiavetta si ferma all'avvio con 0xc000000f | Sistema l'ADK come sopra, poi rifai la **Build completa** |
| WinPE non trova la rete | Personalizzazione WinPE > Driver dal cloud `*`, oppure `Win32_PnPEntityError.txt` in OSDCloudLogs |
| Il wizard non parte | modalità di avvio diversa da "Wizard di DeployBench", oppure configurazione non aggiornata (premi **Salva**, poi ricrea l'ISO o la chiavetta) |
| Driver del modello non applicati | la cartella deve iniziare con l'ID mostrato da IdentificaPC.exe o dal wizard (`Drivers\<Produttore>\<ID> - descrizione`); log `C:\OSDCloud\Logs\Dism-Drivers.log` |
| Le app non si installano | Applicazioni > **Verifica file** ("File mancanti"), poi `C:\Windows\Logs\DeployBench\Apps.log` sul PC |
| DeployBench si chiude o dà errore all'avvio | `%TEMP%\DeployBench-avvio.log` e `%TEMP%\DeployBench-errori.log` |

Hai trovato un bug? Apri una **Issue** con il file di log e i passi per ripeterlo.

## 18. Parole usate in questa guida

| Parola | Significato |
|---|---|
| PC di preparazione | Il PC dove gira DeployBench e dove si crea la chiavetta |
| Progetto | Una cartella con tutte le impostazioni, le app e i driver |
| Workspace | Il nome che OSDCloud dà alla cartella del progetto |
| WinPE | Un piccolo Windows che parte dalla chiavetta |
| ADK | Strumenti gratuiti di Microsoft che creano WinPE |
| ISO | Il file che scrivi sulla chiavetta |
| Sequenza di attività | Una ricetta di cosa installare e come |
| ID del modello | Un breve codice che identifica un modello di PC (mostrato da IdentificaPC.exe) |
