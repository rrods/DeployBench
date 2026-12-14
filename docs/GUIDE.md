# DeployBench user guide

Everything you need to go from a clean PC to your first installed machine.
New here? Start with the [quick start in the README](../README.md#quick-start).

> The numbered badges in the screenshots match the numbered points under them.
## Contents

1. [What you need](#1-what-you-need)
2. [Install DeployBench](#2-install-deploybench)
3. [Install the prerequisites](#3-install-the-prerequisites)
4. [Create a project](#4-create-a-project)
5. [Set up the project](#5-set-up-the-project)
6. [Build the ISO](#6-build-the-iso)
7. [Write the USB stick](#7-write-the-usb-stick)
8. [Install a PC](#8-install-a-pc)
9. [Drivers for each PC model (IdentificaPC.exe)](#9-drivers-for-each-pc-model)
10. [Set it up once, use it for years](#10-set-it-up-once-use-it-for-years)
11. [Problems and fixes](#11-problems-and-fixes)
12. [Words used in this guide](#12-words-used-in-this-guide)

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

1. Go to **Releases** on this page and download `DeployBench-<version>.zip`.
2. Extract the zip.
3. Double-click **Install.cmd** and click **Yes** when Windows asks for administrator rights.
4. Open **DeployBench** from the desktop or the Start menu.

DeployBench is installed in *Program Files*. To remove it, use *Settings > Apps > Installed apps*.

![Welcome page](images/01-welcome.jpg)

1. **New project (wizard)** creates a project and guides you through every page.
2. **Prerequisites on this PC** shows in red what is missing, or in green that everything is ready. **Install prerequisites** installs what is missing.
3. **Recent projects**: double-click one to open it.

## 3. Install the prerequisites

You do this **only once** on each build PC.

Click **Install prerequisites** on the welcome page. It installs everything that is missing, in one go: the OSD
module, then the Windows ADK and its WinPE add-on. It takes 15-30 minutes and you do not need to click anything else.

Once you have a project, the same list is at the top of the **Overview** page:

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

A **project** is a folder with everything that goes on the stick: settings, applications, drivers and, if you want,
Windows itself. You create it once and update it when you need to. The default place is `C:\DeployBench\<name>`.

Click **New project (wizard)**, type a name (for example `Lab` or your company name) and follow the pages.
You can come back to any page later from the tree on the left.

![Overview](images/03-overview.jpg)

1. **Validate project** checks your settings before you build.
2. The results show here. **Red errors** stop the build. **Warnings** are only advice.
3. **Go to Media** takes you to the build page.

## 5. Set up the project

Most pages already work as they are. A new project copies the language, keyboard and time zone of your build PC.
These are the pages people change most.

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
3. **Wi-Fi**: lets the stick connect without a cable. You can export the Wi-Fi of this PC.

![WinPE startup](images/05b-winpe-startup.jpg)

1. **Startup**: what runs when the stick boots. Leave **DeployBench wizard**.

### Operating Systems

![Operating systems](images/06-os.jpg)

1. **Import from ISO...** copies Windows from an ISO file into the project. Use it for Windows Server or your own media.
2. **Windows from catalog**: by default Windows is downloaded from Microsoft while the PC installs. Choose version,
   edition, language and activation. In *Offline Windows* you can put it on the stick to install without Internet.

### Drivers

![Drivers](images/07-drivers.jpg)

1. **Load catalog**: official driver packs from Dell, HP, Lenovo and Microsoft. Pick one and download it.
2. **Drivers per model**: one folder for each PC model. See [section 9](#9-drivers-for-each-pc-model).
3. **Export this PC's drivers**: on a PC that already works, export its drivers in one click.

### Applications

![Applications](images/08-apps.jpg)

1. **Add > Installer...**: pick an installer (`.exe`, `.msi`, or Office `setup.exe` with its XML).
   DeployBench copies it into the project and finds the silent install options for common installers.
   **Add > PowerShell script...** creates an app that is a script (`Apps\<Folder>\<Folder>.ps1`, with a short
   commented template) and opens it in Notepad. Put any other file it needs in the same folder and use `$PSScriptRoot`.
2. The list: **Default** = ticked in the wizard. **Order** = install order (1, 2, 3...): numbered apps go first,
   the others follow in table order. **Args** = silent options. **Timeout** = maximum time for each app.
   **Selected app** acts on the highlighted row: **Edit script** (script apps), **Open folder**, move up/down, remove.
3. **Check files** makes sure every installer is really there.

The apps are installed when the user signs in for the first time, only the ones ticked in the wizard.
A script or a task sequence step can also depend on them: see **Run only in some cases** below.

### Rules and wizard

![Rules](images/09-rules.jpg)

1. **Computer name rule**. Example: `LAB-%SERIAL4%` gives `LAB-` plus the last 4 characters of the serial number.
   You can use `%MODEL%`, `%SERIAL%`, `%SERIAL4%`, `%MFR%`, `%RAND4%`. The preview shows the name for this PC.
2. **Language and time zone** of the installed Windows.

On the same page you choose what the wizard asks, the local account and what happens at the end.
**Passwords are never saved in the project.**

![Unattend preview](images/09b-unattend.jpg)

1. **Generate preview** shows the Windows answer file (2) before you build.

### Task sequences (optional)

![Task sequences](images/10-task-sequences.jpg)

1. A **task sequence** is a recipe: which Windows, which apps and drivers, whether to move user data or join a domain.
   With more than one, the wizard asks which to use.
2. **Steps** run your own scripts at four moments: before the disk is wiped, after Windows is copied, at first boot,
   or on the desktop after the apps.

One standard sequence is already there. Most people never need more.

### Run only in some cases (conditions)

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

### Running order

Scripts in phases 3 and 4 run in alphabetical order. Type a number in the **Order** column (1, 2, 3...) to put a script
before the others; the table shows the scripts in the order they will run. Leave it empty to keep alphabetical order.

Desktop scripts and apps can share one sequence: a desktop script with Order 3 runs right before the first app whose
Order is higher than 3. Apps without a number do not move it, so it still runs after the apps. A **timing** chosen in
**Condition...** (before or after a given app) wins over the number.

The box at the bottom says in words when it will run, and the Scripts page lists each script's condition.

### Project backups

Every time you save (at most once every 15 minutes) DeployBench copies the project settings and scripts to
`%APPDATA%\DeployBench\Backups`, outside the workspace; the last 30 are kept. **File > Back up the project now** makes one
right away, **File > Restore from a backup...** puts settings and scripts back as they were (it saves the current state first).
Installers, drivers and Windows are not in the backup. Scripts outside the workspace are copied into the backup and,
after a restore, are in the workspace folder `Esterni\<phase>`.

Desktop scripts run without a console: windows and message boxes work, but calls such as `[Console]::WindowWidth`
or `$Host.UI.RawUI` fail. Their output goes to `C:\OSDCloud\Logs\Apps.log`.

## 6. Build the ISO

Go to **Media**, or click **Full build** in the toolbar.

![Build](images/11-build.jpg)

1. **Full build** does everything: saves the project, prepares WinPE, copies your settings, apps, drivers and Windows,
   and creates the ISO. The first time takes 10-30 minutes. Next times are faster.
2. When it ends, the ISO path and size show here.
3. **Rufus website** and **Open ISO folder** help you write the stick.
4. **Create test VM** starts the ISO in a Hyper-V virtual machine. It is the fastest way to test your stick.

**Build again after every change** to the project.

## 7. Write the USB stick

1. Open **Rufus**. Pick your USB stick and the ISO (`<project>\OSDCloud.iso`).
2. Partition scheme: **GPT**. File system: **NTFS** if you put Windows on the stick, otherwise **FAT32**.
3. Click **Start**.

Keep the stick plugged in until the apps are installed. Logs and user data are saved on it.

## 8. Install a PC

1. Start the PC from the stick. Use the one-time boot menu (usually **F12**, **F9** or **F10**).
2. The DeployBench wizard opens:

![WinPE wizard](images/12-winpe-wizard.jpg)

- **Computer name** (from your rule) and **user name**.
- **Drivers**: already chosen for this model.
- **Applications**: the default ones are ticked. With many apps the list scrolls and a **Search** box finds an app by name.
- **Disk**: the internal disk to wipe. The USB stick, SD cards and virtual disks are never shown.
- **Install** works only when all checks are OK.

3. Windows is installed and the PC restarts by itself.
4. At the first sign-in a window installs the applications:

![First sign-in](images/13-first-logon.jpg)

5. At the end it says the PC is ready, or lists what failed. On the next sign-in you can **Retry** only what failed.

![Done](images/14-done.jpg)

Logs are in `C:\OSDCloud\Logs` on the PC, and in `OSDCloud\Logs\<PC name>` on the stick.

## 9. Drivers for each PC model

DeployBench finds the drivers by the **model ID**, a short code written in the PC firmware, not by the model name. Names change, IDs do not.

| Brand | ID used | Example folder |
|---|---|---|
| HP | Platform ID | `Drivers\HP\8A3E - EliteBook 840 G9` |
| Lenovo | Machine type (first 4 characters) | `Drivers\Lenovo\21C1 - ThinkPad T14 Gen 3` |
| Dell and others | System SKU | `Drivers\Dell\0B04 - Latitude 5430` |

Only the part **before** ` - ` matters. After it you can write anything.

### Find the model ID with IdentificaPC.exe

**IdentificaPC.exe** is a small tool that comes with DeployBench. It tells you the model ID of a PC and the exact
folder name to use for its drivers. Find it:

- in the **root of every USB stick** made by DeployBench (it also works inside WinPE, before Windows is installed);
- in DeployBench under **Tools > Identify this PC**;
- as a separate download on the **Releases** page, to copy on any USB stick.

![Identify PC](images/15-identify-pc.jpg)

1. **The model ID**, in big letters. All PCs of the same model have the same ID. The **Driver folder** row below
   shows the folder to create in your project for that model's drivers.
2. **Copy ID** and **Copy folder name** copy the text, so you do not have to type it. **Save .txt** saves all the
   details in a text file next to the exe (on the stick), named after the serial number.

It also shows the **serial number** and **UUID**, useful for inventory.

**Step by step, for a new PC model:**

1. Run **IdentificaPC.exe** on one PC of that model and click **Copy folder name**.
2. In DeployBench, open **Drivers** and create a folder with that name under `Drivers\<brand>`.
   Or, on a PC of that model that already works, use **Export this PC's drivers** to do it in one click.
3. Put the drivers (`.inf` files) in the folder and run **Full build** again.

From then on, the wizard picks these drivers by itself on every PC of that model.

For scripts: `IdentificaPC.exe /text > pc.txt` writes the same details as text.

## 10. Set it up once, use it for years

Like MDT, DeployBench is made to keep working without care:

- **The ADK is locked** to the version that works. winget, Intune or other auto-updaters cannot replace it with a
  version that breaks the stick.
- **The OSD module is installed at the tested version**, not just the latest.
- **No passwords are stored.** They are typed in the wizard and deleted when Windows setup ends.
- **Projects can move.** *File > Export project for another PC (.zip)* and *File > Import project from .zip* move a
  project to another build PC.
- **Updating Windows on the build PC is safe.** If the ADK stops matching, the prerequisites list turns red and **Install prerequisites** fixes it.

When you update DeployBench, run **Full build** again and rewrite your sticks.

## 11. Problems and fixes

| Problem | What to do |
|---|---|
| The build fails | Read the job window, or `Logs\Studio` in the project. The Activity panel shows the path. |
| "ADK newer than this Windows" | Overview > **Install prerequisites** |
| The stick stops at boot with 0xc000000f | Fix the ADK as above, then **Full build** again |
| No network on the stick | WinPE customization > Cloud drivers `*` |
| Model drivers not used | The folder must start with the model ID from IdentificaPC.exe |
| Apps not installed | Applications > **Check files**, then `C:\OSDCloud\Logs\Apps.log` on the PC |
| DeployBench closes or errors at start | `%TEMP%\DeployBench-avvio.log` and `%TEMP%\DeployBench-errori.log` |

Found a bug? Open an **Issue** with the log file and the steps to repeat it.

## 12. Words used in this guide

| Word | Meaning |
|---|---|
| Build PC | The PC where DeployBench runs and creates the stick |
| Project | A folder with all your settings, apps and drivers |
| WinPE | A small Windows that starts from the USB stick |
| ADK | Free Microsoft tools that build WinPE |
| ISO | The file you write to the USB stick |
| Task sequence | A recipe of what to install and how |
| Model ID | A short code that names a PC model (shown by IdentificaPC.exe) |
