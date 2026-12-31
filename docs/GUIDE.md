# DeployBench user guide

DeployBench is a graphical interface for the **OSD** PowerShell module (OSDCloud). Like the MDT Deployment Wizard, it
prepares everything that goes on a Windows install USB stick or ISO: the WinPE boot image, the operating system,
drivers, applications and install rules.

This guide takes you from a clean PC to your first installed machine, and then covers every feature in detail.
New here? Start with the [quick start in the README](../README.md#quick-start).
Versione italiana: [GUIDA.md](GUIDA.md).

> The numbered badges in the screenshots match the numbered points under them.

## Contents

1. [What you need](#1-what-you-need)
2. [Install DeployBench](#2-install-deploybench)
3. [Install the prerequisites](#3-install-the-prerequisites)
4. [Create a project](#4-create-a-project)
5. [The pages](#5-the-pages)
6. [Set up the project](#6-set-up-the-project)
7. [What runs in WinPE](#7-what-runs-in-winpe)
8. [Build the ISO](#8-build-the-iso)
9. [Write the USB stick](#9-write-the-usb-stick)
10. [Install a PC](#10-install-a-pc)
11. [Drivers for each PC model](#11-drivers-for-each-pc-model)
12. [Autopilot](#12-autopilot)
13. [Advanced tools](#13-advanced-tools)
14. [MDT-style features](#14-mdt-style-features)
15. [Set it up once, use it for years](#15-set-it-up-once-use-it-for-years)
16. [Known limits](#16-known-limits)
17. [Problems and fixes](#17-problems-and-fixes)
18. [Words used in this guide](#18-words-used-in-this-guide)

---

## 1. What you need

- **A Windows 10, Windows 11 or Windows Server PC.** We call it the *build PC*. DeployBench runs here.
- **Administrator rights** on the build PC.
- **Internet** on the build PC, for the first setup.
- **About 20 GB of free disk space.**
- **A USB stick of 16 GB or more** (32 GB or more if you want Windows itself on the stick).
- **[Rufus](https://rufus.ie)**, a free tool to write the ISO to the stick.

You do **not** need to install anything else by hand. DeployBench installs what it needs for you.

## 2. Install DeployBench

1. Go to **Releases** on the project page and download `DeployBench-<version>.zip`.
2. Extract the zip.
3. Double-click **Install.cmd** and click **Yes** when Windows asks for administrator rights.
4. Open **DeployBench** from the desktop or the Start menu.

DeployBench is installed in `C:\Program Files\DeployBench` with `DeployBench.exe` (it opens without a console and
already as administrator), shortcuts in the Start menu and on the desktop, and an entry in
*Settings > Apps > Installed apps* to uninstall it.

The release package is built with `tools\Build-Release.ps1`; from the source code, `Install-Studio.ps1` is enough (it
compiles the exe with the .NET that comes with Windows, without downloading anything).

**Without installing:** run `DeployBench.ps1` (right-click > Run with PowerShell) and accept the restart as
administrator. **Tools > Create shortcuts (desktop and Start menu)** puts DeployBench on the desktop and in the Start menu.

**Language:** DeployBench starts in English. To change it: menu **? > Language / Lingua** (Italiano or English). The DeployBench interface changes after a restart.
The WinPE wizard and the apps window on the stick follow the DeployBench language too: it reaches the stick with the
next **Full build** (or with **Save**, which updates `Media` right away).
Logs and the messages in the operations console are always in English.

![Welcome page](images/01-welcome.jpg)

1. **New project (wizard)** creates a project and guides you through every page.
2. **Prerequisites on this PC** shows in red what is missing, or in green that everything is ready. **Install prerequisites** installs what is missing.
3. **Recent projects**: double-click one to open it.

## 3. Install the prerequisites

You do this **only once** on each build PC.

Click **Install prerequisites** on the welcome page. It installs everything that is missing, in one go: the OSD
module, then the Windows ADK and its WinPE add-on. It takes 15-30 minutes and you do not need to click anything else.

What DeployBench checks:

- Windows ADK and WinPE add-on: required.
- OSD module: required.
- Hyper-V: optional, for tests in a virtual machine.
- PowerShell 7, the new OSDCloud module, MDT/DaRT: optional.

Once you have a project, the same list is at the bottom of the **Overview** page (**Prerequisites on this PC**):

![Prerequisites](images/02-prerequisites.jpg)

1. Each part and its status. **Missing** must be fixed. **Warning** is optional.
2. **Install prerequisites** installs or fixes everything in the list. **Refresh** checks again.

Good to know:

- DeployBench always picks an ADK version that **works with your Windows**. A too-new ADK makes the stick fail at
  boot (error 0xc000000f), so DeployBench avoids it and removes it if it finds one.
- It works without winget too (Windows Server, LTSC). Then it downloads the installers straight from Microsoft and
  checks their signature.
- Every job opens its own window with the full output. The **Activity** panel at the bottom follows it.

## 4. Create a project

A **project** is a folder (the OSDCloud **workspace**, with a `studio.json` file inside) with everything that goes on
the stick: settings, applications, drivers and, if you want, Windows itself. Like the MDT deployment share, it holds
the whole deployment; the **ISO** is generated from the project whenever you need it.

- **File > New project (wizard)** creates the project and walks through the main pages with Next/Back (like the MDT
  wizard); the last step is the **Create the ISO and test** page, where the ISO is created.
- **File > New project (empty)** creates the project and lets you move freely between the pages.

Just type a name (for example `Lab` or your company name): the project is created in `C:\DeployBench\<name>`
(e.g. `C:\DeployBench\Office`), like `C:\DeploymentShare` in MDT. For another place, type the full path
(e.g. `D:\DeployBench\Office`). You can come back to any page later from the tree on the left.

The project is saved with **Ctrl+S** and when you close DeployBench.

![Overview](images/03-overview.jpg)

1. **Validate project** checks your settings before you build.
2. The results show here. **Red errors** stop the build. **Warnings** are only advice.
3. **Go to Create the ISO** takes you to the build page.

### Move a project to another PC

The project is the `studio.json` file in the workspace folder; paths inside the workspace are saved as relative
(`.\Config\...`).

- Copy the whole workspace folder and open it with **File > Open project**; or
- **File > Export project for another PC (.zip)**: untick what you do not want in the package (whole folders or single
  apps, drivers and OS images). Files used by the project but outside the workspace go in the `Import` folder.
- **File > Import project from .zip** on the other PC: choose the drive and folder of the new workspace (the required
  and free space are shown). Missing files are reported (also in **Overview > Validate project**).
### Project backups

Every time you save (at most once every 15 minutes) DeployBench copies the project settings and scripts to
`%APPDATA%\DeployBench\Backups`, outside the workspace; the last 30 are kept. **File > Back up the project now** makes one
right away, **File > Restore from a backup...** puts settings and scripts back as they were (it saves the current state first).
Installers, drivers and Windows are not in the backup. Scripts outside the workspace are copied into the backup and,
after a restore, are in the workspace folder `Esterni\<phase>` (`Esterni` = external).

### Reuse an existing OSDCloud stick

Copy what you need into the new project: **Applications > Import Apps.json...** for the app catalog, the `Drivers`
folder into the workspace (**Drivers** page > **Rescan Drivers folder**) and your WIM with
**Operating Systems > Import WIM/ESD...**. The scripts of the old stick are not needed: DeployBench uses its own
(wizard, unattend, app install). Add your own scripts on the **Scripts** page or as task sequence steps.

## 5. The pages

The window follows the MDT console: on the left the tree of pages, in groups (**Project**, **Boot image**, **Content**,
**Deploy**, **Integrations**, **Media**); on the right, if you turn it on in **View > Action pane**, the **Actions** pane
with the actions of the page (see [section 14](#14-mdt-style-features)).

| Page | What it is for |
|---|---|
| Overview | status of template, workspace, configuration and ISO; **Validate project** reports errors and mismatches |
| Applications | installers run at first sign-in (exe, msi, ps1, Office); silent options found by themselves; install order = table order, changed with **▲ Up** / **▼ Down** |
| Operating Systems | Windows from the Microsoft catalog, a custom WIM on the stick or a WIM from a URL; offline Windows; imported Windows images |
| Drivers | manufacturer driver packs (OSDCloud catalog) and driver folders per model, matched by the hardware code |
| Task Sequences | recipes: which Windows, which apps and drivers, user data, domain, custom steps |
| Selection Profiles, Domain and user data, Deployment share and network | MDT-style features, see [section 14](#14-mdt-style-features) |
| Rules and wizard | the questions of the wizard in WinPE, PC name, account, language, OOBE, Audit mode, advanced OSDCloud options |
| OSDCloud GUI | default values if you start with Start-OSDCloudGUI; v2 interface; forced manufacturer/product |
| Autopilot and OOBE | Autopilot profiles, .ppkg packages, OOBEDeploy, AutopilotOOBE, hardware hash |
| Scripts | scripts per phase: WinPE at startup (StartNet), end of deployment (Shutdown), first boot as SYSTEM (SetupComplete), **user desktop after the apps** (Desktop), OSDCloud Startup; New/Edit/Open folder; **Condition...** and order with **▲ Up** / **▼ Down** (phases 3 and 4) |
| WinPE template | the base WinPE made by the ADK: languages, keyboard, WinRE (for Wi-Fi), cumulative update, public template without DaRT |
| Workspace | the project folder: from the template or from an ISO |
| WinPE customization | drivers in WinPE, PowerShell modules, wallpaper, Wi-Fi, **what runs at startup** |
| Create the ISO and test | build, ISO, test VM in Hyper-V |
| Utility | useful files and scripts copied to the media in the `OSDCloud\Tools` folder; not run during the deployment, they stay on the stick |
| Advanced tools | in-place upgrade, Windows media, OSDCloudRE, Office, MDT, Azure, CloudSecret, Live |

Every long job opens a **separate console** with the OSDCloud output (some commands ask for confirmation, for example
the USB disk). The log stays in `Logs\Studio` in the workspace; the **Activity** panel at the bottom follows it.

## 6. Set up the project

Most pages already work as they are. A new project copies the language, keyboard and time zone of your build PC.
These are the pages people change most, in the order of the new-project wizard.

### WinPE template

*WinPE* is the small Windows that starts from the USB stick.

![WinPE template](images/04-template.jpg)

1. **Language and keyboard** of the stick.
2. **More languages** (optional).
3. **Create template** builds the base WinPE. *Full build* does this for you if it is missing.

### WinPE customization

![WinPE customization](images/05-winpe.jpg)

1. **Cloud drivers**: network and disk drivers for the stick. Leave `*` (all).
2. **Wallpaper** for the stick (optional).
3. **Wi-Fi**: lets the stick connect without a cable. You can export the Wi-Fi of this PC (the exported profile
   contains the Wi-Fi password in clear text, see [section 16](#16-known-limits)).

![WinPE startup](images/05b-winpe-startup.jpg)

1. **Startup**: what runs when the stick boots. Leave **DeployBench wizard**. The other choices are in
   [section 7](#7-what-runs-in-winpe).

### Operating Systems

![Operating systems](images/06-os.jpg)

1. **Import from ISO...** copies Windows from an ISO file into the project (also **Import WIM/ESD...**, and **Read editions from files** for files already copied). Use it for Windows Server or your own media.
   Each row is an image (file + index): the **Activate** column decides whether that edition is offered in WinPE. Clear the tick to keep it out: the file stays in the workspace and reappears here on rescan.
2. **Windows from catalog**: by default Windows is downloaded from Microsoft while the PC installs. Choose version,
   edition, language and activation. In *Offline Windows* you can put it on the stick to install without Internet.

### Drivers

![Drivers](images/07-drivers.jpg)

With **Driver pack at deployment** you choose how drivers are applied during setup: *Automatic* (OSDCloud matches and
downloads the model driver pack, if internet is available) or *Off* (only the project Drivers folder).

1. **Load catalog**: official driver packs from Dell, HP, Lenovo and Microsoft. Pick one and download it.
2. **Drivers per model**: one folder for each PC model. See [section 11](#11-drivers-for-each-pc-model).
3. **Export this PC's drivers**: on a PC that already works, export its drivers in one click.
   It lets you [choose which ones](#choose-the-drivers-to-save) first.
4. **Remove** takes the model off the list and asks whether to move its project folder to the Recycle Bin too: if it stays, it still
   goes into the ISO and the wizard can use it.

### Applications

![Applications](images/08-apps.jpg)

1. **Add > Installer...**: pick an installer (`.exe`, `.msi`, or Office `setup.exe` with its XML).
   DeployBench copies it into the project and finds the silent install options for common installers.
   **Add > PowerShell script...** creates an app that is a script (`Apps\<Folder>\<Folder>.ps1`, with a short
   commented template) and opens it in Notepad. Put any other file it needs in the same folder and use `$PSScriptRoot`.
2. The list: **Default** = ticked in the wizard, **Name**, **Group**, **Type**, **Arguments** (silent options).
   Apps install in table order, top to bottom: move an app with **▲ Up** / **▼ Down**.
   The **Options** column sums up the rest (space, verify, console, timeout).
   **Selected app:** acts on the highlighted row: **Details...**, **Edit script** (script apps), **Open folder**,
   **Test in Sandbox**, move up/down, **Remove**. Like OS and drivers, **Remove** also asks whether to send the removed
   apps' folders under `Apps\` to the Recycle Bin, so they also leave the ISO at the next build.
3. **Details...** opens all the settings of the selected app.
4. **Internet**: tick the apps that download something while they install. They are skipped if the PC is offline.

**Check files** makes sure every installer is really there.

**Details...** (or double-click a row) opens all the settings of the app, each with a short explanation: file to run
and folder, **Timeout (min)** (maximum time) and **Soft timeout** (when time runs out, carry on without an error),
PowerShell window, space and verify. At the bottom right, **Available variables** lists only the variables that
apply to that app, each with a **Copy** button.

![App details](images/08b-app-details.jpg)

#### Apps that install another program (wrapper script)

An app of **type `ps1`** is a script, not an installer: DeployBench runs it with
`powershell -File` and the script's folder as the working directory, so inside the script
`$PSScriptRoot` is the app's folder. Use it when the install is not a plain `.exe`/`.msi`
but needs logic around it (prechecks, several files, verifications, copies, activation):
the script can launch the real installer itself.

Two things to watch:

- **Importing copies a single file.** *Add > Installer...* copies **only** the file you pick
  into the project, not the folder. If your script launches a separate `.exe`, that exe is
  **not** brought along. Prepare the folder yourself under `Apps\<AppName>\` with **the
  script and every file it needs** (installer, libraries, subfolders), then add the row with
  **Type = ps1** and **File = `<AppName>\<script>.ps1`**. Or *Add > PowerShell script...*
  creates the folder with a template: just drop the other files in.
- **Check files only checks the script.** The *Check files* button (and the "Missing files"
  count) looks **only** at the file set in *File*, i.e. the `.ps1`, not the other files in the
  folder. If you forget the installer next to the script, DeployBench does **not** warn you:
  you find out only at deploy time, when the script fails because it cannot find its installer.
  Make sure everything is in the folder yourself.

#### Apps that need internet

Tick the **Internet** column (or **Needs internet** in **Details...**) for the apps to skip when the PC is offline, for
example a script that downloads the program. The others are installed from the USB stick anyway.

- The check runs right before each app: if the connection comes up halfway, the following apps are installed.
- A skipped app **is not an error**: the final summary lists it as "skipped: no internet" and the PC counts as ready.
- A skipped app has to be installed by hand later. Only if something else failed and you choose to retry at the next
  sign-in does DeployBench also retry the skipped apps.

How long to wait for the connection is set in [Rules and wizard](#rules-and-wizard).

The apps are installed when the user signs in for the first time, only the ones ticked in the wizard.
A script or a task sequence step can also depend on them: see [Scripts: run only in some cases](#scripts-run-only-in-some-cases-conditions) below.

#### App groups

With many apps (say 70 audio plugins) type the same name in the **Group** column: in the wizard the group becomes one
row, "VST (70) - 12 of 70 selected", and its button opens a window with one row per app, search, **Select all** / **None**.

Apps always install on the Windows disk: in the wizard you only choose which ones to install. If a program has to live
on another disk, use a script app that installs it or moves its files where you want.

**Variables.** You do not need to know where files end up on the PC: in **Details...** the **Available variables** box
shows the ones that apply to the app, with a **Copy** button.

**PowerShell script...** creates a ready script with these examples: an installer and the copy of a library to
the folder where the program looks for it.

**Console.** For script apps (ps1), ticking **Show the PowerShell window** in **Details...** shows it while the script runs (useful to
see what it does, or for scripts that ask something); unticked it stays hidden.

**Verify.** An installer can end "fine" without installing anything. In **Details...**, under **Verify after installing**, type the file that must
exist after installing, e.g. `%CommonProgramFiles%\VST3\Omnisphere.vst3` or `%ProgramData%\Library\*.db` (one per line, with environment variables and `*`). If it is still missing after a minute the app counts as
**failed** in the final summary: one real install tells you which plugins did not work.

**Test in Sandbox.** Select an app and press **Test in Sandbox**: Windows Sandbox opens (a disposable Windows, included
in Windows 10/11 Pro), installs the app as at first sign-in with the same variables, checks **Verify** and shows the
result. Closing it wipes everything: the quickest way to test a script while writing it. If the Sandbox is not enabled, DeployBench offers
to enable it (a restart is needed). The Sandbox is a trimmed-down Windows without some services: if an installer
fails there but not on a real PC, test it in a virtual machine with a "clean" checkpoint to go back to after each test.

**Disk space.** Each app has a size: **Space (GB)** in **Details...** if you fill it in (say 65 for a big library), otherwise
the size of its folder in `Apps` (installer + libraries). In the group window each row shows its size, you can
**Sort by:** name, size or selected first, and the bottom line shows the space left on the Windows disk with the current
choices (red when it does not fit). The same line appears in the checks before **Install**. It is an estimate:
compressed installers take more once installed, so type the value for those.

### Rules and wizard

![Rules](images/09-rules.jpg)

1. **Computer name rule**. Example: `LAB-%SERIAL4%` gives `LAB-` plus the last 4 characters of the serial number.
   You can use `%MODEL%`, `%SERIAL%`, `%SERIAL4%`, `%MFR%`, `%RAND4%`. The preview shows the name for this PC.
2. **Language and time zone** of the installed Windows.

On the same page you choose what the wizard asks, the local account and what happens at the end.
**Passwords are never saved in the project.** Two exceptions: a Wi-Fi profile you choose to export contains the Wi-Fi
password in clear text on the stick, and djoin files contain the computer-account secret (see
[section 14](#14-mdt-style-features)).

#### Internet wait

![Installation and desktop](images/09c-desktop.jpg)

At the first sign-in, if the PC is offline, a window asks whether to connect it. **Internet wait** (1) is how many
seconds it waits for an answer: then the work goes on by itself without internet. The initial value is 60; with `0` the
window waits forever. To hide it, untick **Ask to connect to the internet**.

![Unattend preview](images/09b-unattend.jpg)

1. **Generate preview** shows the Windows answer file (2) before you build.

### Task sequences (optional)

![Task sequences](images/10-task-sequences.jpg)

1. A **task sequence** is a recipe: which Windows, which apps and drivers, whether to move user data or join a domain.
   With more than one, the wizard asks which to use.
2. **Steps** run your own scripts at four moments: before the disk is wiped, after Windows is copied, at first boot,
   or on the desktop after the apps.

One standard sequence is already there. Most people never need more.

**Sequence or profile?** The sequence is the installation you pick in the wizard. The
[selection profile](#different-drivers-for-windows-10-and-windows-11) is a filter: it says which apps and drivers that
sequence can see. On its own it does nothing: you choose it in the **App profile** and **Driver profile** columns.

### Scripts: run only in some cases (conditions)

![Condition](images/10b-condition.jpg)

A script (Scripts page, phases 3 and 4) or a task sequence step can run only in some cases.
On the Scripts page each phase has a table: tick or untick **Active** to turn a script on or off without removing it,
double-click to edit it. Select the script (or the step on the Task sequences page), then press **Condition...**:

- **Always** (default).
- **Only if**: tick what must be true. An app chosen in the wizard (for example a settings script that runs only
  when MobaXterm is installed), the manufacturer, the model, or the start of the PC name.
  Choose whether the ticked items must **all** be true (AND) or **at least one** (OR). With more than one app ticked,
  choose **at least one of these apps** (OR, for example Ubuntu or Debian) or **all of these apps** (AND).
  While **Only if** is not selected, this part is locked, so nothing can be ticked by mistake.
- **PowerShell expression** for anything else (`$Apps`, `$Manufacturer`, `$Model`, `$Serial`, `$ComputerName`).

For desktop scripts (phase 4) you also choose **when**, relative to the apps: after all apps (default), before all apps,
right before or right after a given app. If that app is not installed, the script runs after all apps.
The box at the bottom and the **When** column say in words when it will run.

#### Running order

Scripts in phases 3 and 4 and apps run in table order, top to bottom. To change it, select a row and press
**▲ Up** or **▼ Down**.

Desktop scripts run after all apps, unless you pick another **timing** in **Condition...** (before all apps, or right
before or after a given app).

#### PowerShell window of desktop scripts

Desktop scripts show the PowerShell window. If you untick **Show the PowerShell window while the script runs** in
the **Condition** window they run without a console: windows and message boxes work, but calls such as
`[Console]::WindowWidth` or `$Host.UI.RawUI` fail, and the output goes to `C:\OSDCloud\Logs\Apps.log`.

#### Scripts that stay running during the installation

Normally a desktop script must finish before the next app starts (60 minutes at most). A script that stays open, for
example to keep the PC awake, would therefore block everything. In **Condition** choose **Before all apps** and tick
**Do not wait for the script to finish**: the apps start right away and the script is closed when they are done.

#### Attached files

A SetupComplete or desktop script sometimes needs a file (a zip to extract, a certificate, a config). The
**Condition** window has **Files attached to the script**: **Add files...** copies them into the project
(`<phase folder>\Allegati\<script name>`, `Allegati` = attachments) and the build takes them to the stick. The script
finds them in `$env:DEPLOYBENCH_FILES`:

```powershell
Expand-Archive "$env:DEPLOYBENCH_FILES\package.zip" 'C:\Tools' -Force
```

Attachments are never run, even if they are scripts.

#### Testing a script without reinstalling

Select a SetupComplete or desktop script and press **Test in Sandbox**. You choose which apps to install (the ones the
script's condition or timing mention are already ticked), then Windows Sandbox does everything as in a deployment:

- **SetupComplete**: the script runs first and **as SYSTEM**, as at first boot; then the apps install;
- **desktop**: the apps install and the script runs as the user, at the time chosen in **Condition...**
  (before the apps, right before or after one, at the end), with or without the PowerShell window;
- attachments are in `$env:DEPLOYBENCH_FILES`, as on the PC.

At the end a summary shows the result of each app and of the script, the exit code and the last lines the script wrote.
If the condition is false in the Sandbox (for example it asks for a PC brand) the script is tested anyway and the
summary says so. Closing the Sandbox wipes everything.

![Testing a script in Sandbox](images/10c-script-sandbox.jpg)

## 7. What runs in WinPE

Chosen in **WinPE customization > Startup**.

| Mode | What happens | Uses the DeployBench rules |
|---|---|---|
| DeployBench wizard | PC name, user, drivers, apps, then Start-OSDCloud | yes |
| OSDCloud GUI | Start-OSDCloudGUI with the defaults of the OSDCloud GUI page | no |
| Unattended install (ZTI) | no questions, **it wipes the disk** | operating system only |
| Start-OSDCloud / OSDPad / URL / Command / Startnet | whatever you type in the Value field | no |
| New OSDCloud module | `Deploy-OSDCloud` (Recast), also for ARM64 | no |
| OSDCloud Azure | images and drivers from Azure Storage | no |
| OSDCloud Live / test | script from deploy.osdcloud.live / test.osdcloud.live (needs Internet) | no |
| Sandbox | functions from sandbox.osdcloud.com | no |
| Script from Key Vault | Invoke-CloudSecret after signing in to Azure | no |

## 8. Build the ISO

Go to **Create the ISO and test** (**Media** group), or click **Full build** in the toolbar.

![Build](images/11-build.jpg)

1. **Full build** does everything: saves the project, prepares WinPE, copies your settings, apps, drivers and Windows,
   and creates the ISO. The first time takes 10-30 minutes. Next times are faster.
   **Create ISO only** rebuilds just the ISO.
2. When it ends, the ISO path and size show here.
3. **Rufus website** and **Open ISO folder** help you write the stick.
4. **Create test VM** starts the ISO in a Hyper-V virtual machine. It is the fastest way to test your stick.

If the Windows to install no longer exists (file moved or deleted), **Save** shows an error with the wrong path and the
ISO is not created until you choose another one.

**Build again after every change** to the project.

## 9. Write the USB stick

Like MDT, DeployBench only creates the ISO; the stick is written with [Rufus](https://rufus.ie) or a similar tool:

1. Open **Rufus**. Pick your USB stick and the ISO (`<project>\OSDCloud.iso`, button **Open ISO folder**).
2. Partition scheme: **GPT** (UEFI). File system: **NTFS** if the ISO contains files over 4 GB (for example Windows on
   the stick with a large install.wim), otherwise **FAT32** is fine.
3. Click **Start**: the stick contains WinPE and the `OSDCloud` folder with settings, apps, drivers and Windows.

DeployBench finds the stick by its content (`OSDCloud\Config\Studio\Deploy.json`), not by its label. The stick stays
writable: user data (USMT) and captures are saved on it (logs only if you ask, see below). After every change to the project, create
the ISO again and rewrite the stick. If you boot the ISO directly (VM, iLO/iDRAC) the media is read-only: the
deployment works, but USMT and captures need the stick or the deployment share.

### Utility: tools on the media

In the **Media** group, the **Utility** page collects useful files and scripts that are copied to the boot media in the `OSDCloud\Tools` folder (USB stick, ISO or disk). They are not run during the deployment: they stay on the stick for when you need them (checks, maintenance, various tools).

![Utility](images/11b-utility.jpg)

- **New script...** creates an empty `.ps1` file in the `Tools` folder and opens it; **Add files...** copies the chosen files into the workspace (`Tools` folder); **Remove** deletes them; **Open folder** opens the workspace `Tools` folder, where you can also drop files by hand.
- The copy to the media happens when you create the ISO/stick, if the **Copy content to the media** option is on (**Create the ISO and test** page).

## 10. Install a PC

1. Start the PC from the stick. Use the one-time boot menu (usually **F12**, **F9** or **F10**).
2. The DeployBench wizard opens:

![WinPE wizard](images/12-winpe-wizard.jpg)

- **Computer name** (from your rule) and **user name**.
- **Drivers**: already chosen for this model.
- **Applications**: the default ones are ticked. With many apps the list scrolls and a **Search** box finds an app by name.
- **Disk**: the internal disk to install Windows on, which is wiped. With a single disk it is already selected. The USB stick, SD cards and virtual disks are never shown.
- **Install** works only when all checks are OK.

3. Windows is installed and the PC restarts by itself.
4. At the first sign-in, if the PC is offline, DeployBench asks whether to connect it:

![Internet connection](images/13b-internet.jpg)

   - If nobody answers, it goes on without internet when the countdown ends.
   - If you press **Connect** the countdown stops, so you have time to type the Wi-Fi password.
   - If the connection comes up by itself, for example with a cable, it goes on right away.
   - The list shows the apps that will be skipped without internet.

   Then a window installs the applications:

![First sign-in](images/13-first-logon.jpg)

5. At the end it says the PC is ready, or lists what failed.

![Done](images/14-done.jpg)

If something failed, you can choose right away:

![Setup incomplete](images/14b-remove-all.jpg)

- **Remove all**: give up and clean up now, after a confirmation. It deletes the copied installers, the deployment files and the task, and asks
  nothing more. The restart only removes the last files still in use.
- **Restart now** or **Close**: at the next sign-in you can try again only what is missing.

The list also shows the apps that complete after the restart: **Remove all** does not touch them.

The reason of the error is in the log (**Open the log**): for apps that use a script, you also find what the script printed.

**Keep the stick plugged in** until the apps are installed. Logs and user data are saved on it.

### What happens behind the scenes

1. The PC boots from the stick; WinPE runs `OSDCloud\Config\Studio\Start-Deploy.ps1`.
2. The wizard proposes the name (from the rule, e.g. `%MODEL%`), the user, the driver pack of the model, the apps and
   the final action.
3. Start-OSDCloud installs Windows with the project options (`$Global:MyOSDCloud` included).
4. DeployBench writes `unattend.xml`, adds the drivers with DISM and copies its state to `C:\OSDCloud\Studio`.
5. At first boot SetupComplete runs the custom scripts, saves the Autopilot hash if asked, and registers the task that
   shows the progress window and installs the apps at the first sign-in.
   If something fails (an app, a Desktop script, a step), at the next sign-in a window lists what is missing and asks:
   **Try again** repeats only what failed (apps already installed and scripts already run are not repeated);
   **Remove all** asks for confirmation, deletes the copied installers, the deployment files and the task, and asks nothing more. The logs
   stay in `C:\Windows\Logs\DeployBench`.
6. The logs stay on the PC in `C:\Windows\Logs\DeployBench`. During the deployment DeployBench writes nothing to the stick,
   unless in **Create the ISO and test** you tick **During the deployment, write the logs to the USB stick** (then also in
   `OSDCloud\Logs\<PC name>` and `OSDCloudLogs\<serial>`).

## 11. Drivers for each PC model

DeployBench finds the drivers by the **model ID**, a short hardware code written in the PC firmware, not by the
commercial model name, which can be written in different ways. Names change, IDs do not.

Folders are named `Drivers\<Manufacturer>\<ID> - <description>`. The wizard picks the folder by itself **only from the
ID** (the part **before** ` - `). After it you can write anything: the description is only for you.

| Brand | ID used | Example folder | How to read it on the PC |
|---|---|---|---|
| HP | Platform ID of the motherboard | `Drivers\HP\8A3E - EliteBook 840 G9` | `(Get-CimInstance Win32_BaseBoard).Product` |
| Dell | System SKU | `Drivers\Dell\0B04 - Latitude 5430` | `(Get-CimInstance Win32_ComputerSystem).SystemSKUNumber` |
| Lenovo | Machine type (first 4 characters of the model) | `Drivers\Lenovo\21C1 - ThinkPad T14 Gen 3` | `(Get-CimInstance Win32_ComputerSystem).Model` |
| Microsoft and others | System SKU | `Drivers\Microsoft\Surface_Laptop_4_1952 - Surface Laptop 4` | `(Get-CimInstance Win32_ComputerSystem).SystemSKUNumber` |

### Different drivers for Windows 10 and Windows 11

Drivers exported from Windows 11 can contain parts that do not work on Windows 10, and the other way round. If you
install both on the same model, keep two folders and let each task sequence see only its own.

**1. Two folders per model.** Same ID, description ending with `W10` or `W11`:

```
Drivers\Lenovo\21HD - ThinkPad T14 Gen 4 W10
Drivers\Lenovo\21HD - ThinkPad T14 Gen 4 W11
```

When you export drivers, `W10` or `W11` is added by itself after the Windows of that PC; when you import them, type it
at the end of the description. For a folder you already have,
rename it in File Explorer and type the same name in the table on the **Drivers** page.

**2. Two profiles.** On the **Selection Profiles** page press **New profile** and call them `Win10` and `Win11`.

![Selection profiles](images/10d-selection-profiles.jpg)

1. Each row is a **profile**: which applications and drivers a task sequence can see. `*` means all.
2. **Choose drivers...** opens the folder choice for the selected profile.

![Choose drivers](images/10e-choose-drivers.jpg)

- **All folders**: no filter.
- **Only these**: tick folders one by one, type a name rule, or both together. The asterisk stands for any text:
  `*W10` = the name ends with W10, `*Latitude*` = it contains Latitude, `HP` = all HP folders. Separate several rules
  with `;`.
- The box at the bottom shows right away which folders the wizard will see.

With a rule, folders you add later join the profile by themselves. Ticked folders have to be added one at a time.

**3. Connect the profiles.** On the **Task Sequences** page choose `Win10` in the **Driver profile** column of the
Windows 10 sequence, and `Win11` in the Windows 11 one. Then press **Save** and create the ISO again.

In the wizard, pick the sequence and the right folder for that PC is selected by itself. If a model has no folder for that Windows, the
wizard offers *No custom drivers*. Without profiles, with two folders that share an ID, the first in alphabetical order
is offered.

### Find the model ID with IdentificaPC.exe

**IdentificaPC.exe** is a small tool that comes with DeployBench. It tells you the model ID of a PC and the exact
folder name to use for its drivers. Find it:

- in the **root of every USB stick** made by DeployBench (it also works inside WinPE, before Windows is installed);
- in DeployBench under **Tools > Identify this PC (model ID for drivers)...**;
- as a separate download on the **Releases** page, to copy on any USB stick.

![Identify PC](images/15-identify-pc.jpg)

1. **The model ID**, in big letters. All PCs of the same model have the same ID. The **Driver folder** row below
   shows the folder to create in your project for that model's drivers.
2. **Copy ID** and **Copy folder name** copy the text, so you do not have to type it. **Save .txt** saves all the
   details in a text file next to the exe (on the stick), named after the serial number.
3. **Save drivers...** lets you [choose the drivers](#choose-the-drivers-to-save) installed on that PC. Then it asks
   where to save them, for example on the stick, and makes one `.zip` file that contains
   `Drivers\<brand>\<ID> - <model> W10` (or `W11`, after the Windows of that PC).
   It asks for administrator rights and does not work in WinPE, where the PC's drivers are not installed.

It also shows the **serial number** and **UUID**, useful for inventory.

**Step by step, for a new PC model:**

1. Run **IdentificaPC.exe** on one PC of that model and click **Copy folder name**.
2. In DeployBench, open **Drivers** and create a folder with that name under `Drivers\<brand>`.
   Or, if that PC already works, press **Save drivers...** in IdentificaPC.exe, extract the zip
   into your project folder and press **Rescan Drivers folder** on the **Drivers** page. If DeployBench is installed on
   that PC, **Export this PC's drivers** is enough.
3. Put the drivers (`.inf` files) in the folder and run **Full build** again.

From then on, the wizard picks these drivers by itself on every PC of that model.

For scripts: `IdentificaPC.exe /text > pc.txt` writes the same details as text. The tool is in English; `/it` shows it in Italian.

### Name of the manufacturer folder

For HP, Dell, Lenovo and Microsoft the folder must have the brand name. For other PCs (ASUS, custom-built, smaller brands)
the code is what counts: the manufacturer folder can have any name, because many motherboards only report
"System manufacturer". Note: some codes are shared by several similar motherboards.

### Rename or move the driver folders

You can rename the folders in File Explorer: only the code before ` - ` counts. Then press **Rescan Drivers folder**: the
list matches the folders that are really there. Renamed folders keep their row, missing ones leave the list and new ones
are added. Nothing is deleted from the disk.

### Choose the drivers to save

**Save drivers...** (IdentificaPC.exe) and **Export this PC's drivers** (DeployBench) open the same list:

![Choose drivers](images/15b-choose-drivers.jpg)

1. Tick the drivers you want. At first the **non-Microsoft** ones are ticked: Windows puts the others back by itself. On
   Surface PCs all are ticked, because there the Microsoft drivers run the hardware. Click a column to sort.
2. **All**, **None** and **Non-Microsoft only** change the ticks in one go. Next to them you see how many drivers you
   chose and their size.

Drivers included in Windows are not listed: every Windows already has them. If a name ends with `(+2)`, that driver also
serves two more devices.

### Other ways to get the ID

- **Export this PC's drivers** writes the ID by itself.
- **Import folder...** (e.g. a DoubleDriver backup) asks whether the drivers belong to this PC: if yes, the ID is
  filled in by itself, otherwise you type it (the message shows the command to run on the source PC).
- When you boot the stick on a new model, the wizard shows the ID next to the model: if no folder matches, the
  technician picks one from the list and the ID stays in the log, so you know how to name the folder.
- **Validate project** warns about folders that do not start with a valid ID (e.g. old folders named after the model).

## 12. Autopilot

On the **Autopilot and OOBE** page:

- **JSON profiles** (`AutopilotConfigurationFile.json`): the PC applies the profile without being registered first.
- **AutopilotOOBE**: a registration window in OOBE (Shift+F10, `Start-AutopilotOOBE`). Turn off the local account of
  the wizard, otherwise OOBE is skipped.
- **Hash on the stick**: at first boot it saves `OSDCloud\Autopilot\<serial>.csv`; import the CSV files into Intune.
- **Online upload**: at the first sign-in `Get-WindowsAutopilotInfo -Online` asks to sign in to Entra ID.
- **Audit + Autopilot** (Rules): Windows starts in Audit mode and registers the PC right away.

## 13. Advanced tools

On the **Advanced tools** page:

- **In-place upgrade** (`Invoke-OSDCloudIPU`): upgrades Windows keeping data and apps. Works up to Windows 11 24H2.
- **OSDCloudRE from Azure** (`Start-OSDCloudREAzure`): like OSDCloudRE below, but with the ISO taken from the
  BootImage container of OSDCloud Azure.
- **Create Windows media** (`New-OSDCloudOSWimFile`): full setup from an ESD, ISO too.
- **OSDCloudRE**: a hidden partition with the workspace ISO and an entry in the boot menu. The PC reinstalls itself
  without a stick. You can also save the script and run it on another PC.
- **Office**: `Enable-OSDCloudODT` plus the `configuration.xml` files in `ODT\<product>\<channel>`. Untick
  **Skip Office (OSDCloud ODT)** in the rules.
- **MDT / ConfigMgr**: import the OSDCloud WinPE drivers into MDT, or replace the ADK winpe.wim with the OSDCloud
  boot.wim (automatic backup, can be restored). Ready-made commands for task sequences.
- **Azure**: tools (Az, Bicep, Terraform), creation of storage and containers, technician ID.
- **CloudSecret**: a script saved in Key Vault and run in WinPE, so it does not stay on the stick.

### Update a workspace

`Update-OSDCloudWorkspace` does not exist in the OSD v1 module (its documentation page is empty). To update WinPE (new
ADK, new template) you run `New-OSDCloudWorkspace` again on the existing workspace: OSDCloud only mirrors `Media` from
the template and leaves Config, Apps, Drivers, OS, DriverPacks and PowerShell alone. In DeployBench: **Workspace** page >
**Create / update workspace**, then **Create the ISO and test > Full build** (it applies `Edit-OSDCloudWinPE` again) and rewrite the stick
from the ISO with Rufus.

### Automatic end-to-end test (Hyper-V)

**Tools > End-to-end test in Hyper-V (script with log)...** (or `tools\Test-StudioE2E.ps1 -Workspace <folder>` as
administrator):

1. **Yes**: prerequisites, validation, sync, build with ISO, check of boot.wim and of the configuration, creation of the VM.
2. Start the VM, run the deployment, shut it down.
3. Open the menu again and choose **No** (`-Collect`): it mounts the VM disk read-only and copies the logs (OSDCloud,
   DeployBench, Panther, SetupComplete...).

Results in `<workspace>\Logs\E2E\<date>`: `Riepilogo.csv` (summary), a transcript and a .zip to send.

## 14. MDT-style features

The window follows the MDT console (Deployment Workbench): the tree on the left with the pages in groups (*Project*,
*Boot image*, *Content* with Operating Systems, Drivers and Applications, *Deploy* with Rules, Scripts, Task Sequences
and Selection Profiles, *Integrations*, *Media*), the **Actions** pane on the right with the actions of the page (turn it on
in **View > Action pane**), the *Action* and *View* menus, and a toolbar with
Previous/next page, Refresh (F5), Save, Validate, Build, Help. **Save** (Ctrl+S) also updates `Media`.

| MDT | DeployBench |
|---|---|
| Import Operating System | *Operating Systems* > **Import from ISO...** / **Import WIM/ESD...** (**Windows Server** too), then **Read editions from files**: one row per index (file + edition). The **Activate** column decides whether the edition is offered in WinPE: clear the tick to keep it out, the file stays in the workspace and reappears on rescan |
| Task Sequences | *Task Sequences*: type Client/Server/Capture, operating system (imported or `project`), app/driver profiles, user data, domain; custom steps in the PreInstall, PostInstall, FirstBoot and Desktop phases with a PowerShell condition (`$Model`, `$Manufacturer`, `$Serial`, `$ComputerName`) and "continue on error". With more than one active sequence the wizard asks which to run |
| Selection Profiles | *Selection Profiles*: app Ids and driver folders, ticked or by name rule (wildcards, `;`), see [section 11](#different-drivers-for-windows-10-and-windows-11) |
| Domain join (ZTIDomainJoin) | *Domain and user data*: credentials asked on the PC (UnattendedJoin) or offline with `djoin /provision` (one file per PC name in `Config\DomainJoin`) |
| USMT (Refresh scenario) | offline scanstate in WinPE from the existing Windows into `OSDCloud\UserState\<serial>`, loadstate at first boot. Copy USMT from the ADK with the **Copy USMT from the ADK to the workspace** button |
| Sysprep and Capture | a task sequence of type *Capture*: DISM captures the disk prepared with sysprep into `OSDCloud\Captures` |
| Network deployment share | *Deployment share and network*: publishes the workspace to `\\server\share` (it also creates the SMB share if it is local). If WinPE does not find a stick, it connects the share (it asks for the password) and starts the wizard from there |
| WDS / PXE | **Add boot.wim to WDS** (`Import-WdsBootImage` on the WDS server, or the command to run there) |

Security: the domain password is never saved in the project or on the stick; it stays in memory in WinPE and in the
Windows unattend file, which SetupComplete deletes at first boot. djoin files contain the computer-account secret:
treat them as confidential. With the share or with USMT, the files needed at first boot are copied to
`C:\DeployBenchCache`, which is deleted when the install ends.

Differences left compared with MDT: no MDT database or server-side rules by MAC or serial, no automatic WDS update
after each build, no monitoring, and task sequence steps are a list
per phase, not a tree with groups.

## 15. Set it up once, use it for years

Like MDT, DeployBench is made to keep working without care:

- **The ADK is locked** to the version that works. winget, Intune or other auto-updaters cannot replace it with a
  version that breaks the stick.
- **The OSD module is installed at the tested version**, not just the latest.
- **No passwords are stored in the project.** They are typed in the wizard and deleted when Windows setup ends.
  Two exceptions: the Wi-Fi profile you choose to export contains the Wi-Fi password in clear text on the stick, and
  djoin files contain the computer-account secret. Treat the stick as sensitive data.
- **Projects can move.** **File > Export project for another PC (.zip)** and **File > Import project from .zip** move a
  project to another build PC.
- **Projects are backed up** automatically (see [Project backups](#project-backups)).
- **Updating Windows on the build PC is safe.** If the ADK stops matching, the prerequisites list turns red and **Install prerequisites** fixes it.

When you update DeployBench, run **Full build** again and rewrite your sticks.

## 16. Known limits

- **ARM64**: the OSD v1 WinPE is amd64 only (`New-OSDCloudTemplate` has ARM64 support turned off) and `Start-OSDCloud`
  installs x64 only. An ARM64 PC needs an ARM64 WinPE (OSDCloud Boot) with the "New OSDCloud module" or
  "Recast OSDCloud CLI" startup (`Start-RecastOSDCloudCLI -OSArchitecture arm64 ... -Force`, included in OSD but under
  the Recast Core license). In-place upgrade and WIM creation already support ARM64.
- **ARM64 stays out of reach** without a Recast license or an ARM64 WinPE: this is not a DeployBench limit but one of
  the OSD v1 WinPE and Start-OSDCloud.
- The MDT features of this version (task sequences, domain, USMT, capture, share, WDS) have been tested only with
  automatic tests and simulations, not yet on real hardware, domains or WDS servers.
- The **OSDCloud Boot** features under the Recast license (BootMenu, certificates, variables, WinRE base) are not replicated.
- The password of the account created by the wizard is empty by choice: set one, or use Autopilot/Intune.
- The exported Wi-Fi profile contains the password in clear text: treat the stick as sensitive data.

## 17. Problems and fixes

| Problem | What to do |
|---|---|
| The build fails right away | DeployBench is not running as administrator, or the ADK/WinPE add-on is missing (**Prerequisites**) |
| The build fails | Read the job window, or `Logs\Studio` in the project. The Activity panel shows the path. |
| "... newer than this Windows" (ADK) | Overview > **Install prerequisites** |
| "The specified image is not in a valid state" during the build | An earlier build was interrupted (window closed, PC asleep) and left WinPE open. DeployBench closes it by itself at the start of the build: run it again. Automatic sleep is off while it works, but do not close the lid or put the PC to sleep yourself. If it says it cannot close it, restart the PC |
| The stick stops at boot with 0xc000000f | Fix the ADK as above, then **Full build** again |
| No network on the stick | WinPE customization > Cloud drivers `*`, or `Win32_PnPEntityError.txt` in OSDCloudLogs |
| The wizard does not start | Startup mode other than "DeployBench wizard", or configuration not updated (press **Save**, then create the ISO or the USB stick again) |
| Model drivers not used | The folder must start with the model ID shown by IdentificaPC.exe or by the wizard (`Drivers\<Manufacturer>\<ID> - description`); log `C:\OSDCloud\Logs\Dism-Drivers.log` |
| Apps not installed | Applications > **Check files** ("Missing files"), then `C:\Windows\Logs\DeployBench\Apps.log` on the PC |
| DeployBench closes or errors at start | `%TEMP%\DeployBench-avvio.log` and `%TEMP%\DeployBench-errori.log` |

Found a bug? Open an **Issue** with the log file and the steps to repeat it.

## 18. Words used in this guide

| Word | Meaning |
|---|---|
| Build PC | The PC where DeployBench runs and creates the stick |
| Project | A folder with all your settings, apps and drivers |
| Workspace | The OSDCloud name for the project folder |
| WinPE | A small Windows that starts from the USB stick |
| ADK | Free Microsoft tools that build WinPE |
| ISO | The file you write to the USB stick |
| Task sequence | A recipe of what to install and how |
| Model ID | A short code that names a PC model (shown by IdentificaPC.exe) |
