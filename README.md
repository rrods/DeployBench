<div align="center">

# DeployBench

**One USB stick. Any PC. Windows, drivers and apps installed while you get a coffee.**

[![Release](https://img.shields.io/github/v/release/rrods/DeployBench?style=flat-square&color=4f46e5)](../../releases/latest) [![License](https://img.shields.io/badge/license-GPL--3.0-4f46e5?style=flat-square)](LICENSE) ![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011%20%7C%20Server-0078D4?style=flat-square) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE?style=flat-square)

[**Download**](../../releases/latest) &nbsp;&middot;&nbsp; [**User guide**](docs/GUIDE.md) &nbsp;&middot;&nbsp; [**Report a bug**](../../issues) &nbsp;&middot;&nbsp; [**Contribute**](CONTRIBUTING.md)

<img src="docs/images/00-hero.jpg" alt="DeployBench" width="900">

</div>

## Why DeployBench

- **MDT is gone.** DeployBench is the familiar replacement: a deployment share, task sequences and rules, in one app.
- **No commands.** It drives [OSDCloud](https://www.powershellgallery.com/packages/OSD) for you. Everything is a click.
- **Set it up once.** It installs and locks the right tools, so it keeps working for years.

## How it works

1. **Install** - run `Install.cmd`, then click *Install prerequisites* once.
2. **Configure** - a wizard walks you through Windows, drivers, apps and rules.
3. **Build** - one click makes the ISO. Write it to a USB stick with [Rufus](https://rufus.ie).
4. **Deploy** - boot any PC from the stick, answer a short wizard, walk away.

<table>
  <tr>
    <td width="50%" align="center"><b>Choose what to install</b><br><img src="docs/images/12-winpe-wizard.jpg" alt="Wizard on the USB stick"></td>
    <td width="50%" align="center"><b>Find the model ID of any PC</b><br><img src="docs/images/15-identify-pc.jpg" alt="IdentificaPC"></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>Apps install by themselves</b><br><img src="docs/images/13-first-logon.jpg" alt="Installing apps"></td>
    <td width="50%" align="center"><b>Done: the PC is ready</b><br><img src="docs/images/14-done.jpg" alt="PC ready"></td>
  </tr>
</table>

## Features

| | |
|---|---|
| **Windows** | From the Microsoft catalog or your own ISO. Online, or fully offline from the stick. |
| **Drivers** | Vendor packs (Dell, HP, Lenovo, Microsoft) or one folder per model, picked automatically. |
| **Apps** | `.exe`, `.msi`, PowerShell and Microsoft 365. Silent switches are detected for you. Groups for long lists (e.g. 70 plugins) with search, install order, free-space check, and a check that each app really got installed. |
| **Rules** | Computer name from serial or model, local account, language, time zone. |
| **Task sequences** | Domain join, user data migration (USMT) and your own scripts. |
| **Scripts** | Run at each phase, with conditions (apps chosen, model, PC name), order relative to the apps and attached files. |
| **Testing** | One-click Hyper-V virtual machine to try your stick; try an app, or a script with the apps it needs, in Windows Sandbox. |
| **Projects** | Automatic backups of your projects, restore from the File menu. |
| **Safe** | Never wipes the USB stick. No passwords are stored, except the Wi-Fi profile you choose to export (its password is in clear text on the stick). |

## Quick start

You need a Windows 10/11 or Server PC with admin rights, Internet, 20 GB free and a 16 GB USB stick.

1. Download `DeployBench-<version>.zip` from [**Releases**](../../releases/latest), extract it, double-click **Install.cmd** (the only file to run).
2. Open DeployBench and click **Install prerequisites** (once, 15-30 min).
3. Click **New project (wizard)** and follow the pages.
4. Click **Full build**, then write the ISO to a USB stick with Rufus.
5. Boot a PC from the stick.

**Step-by-step guide with screenshots: [docs/GUIDE.md](docs/GUIDE.md)**

<details>
<summary><b>For developers</b></summary>

Want to help? Read [CONTRIBUTING.md](CONTRIBUTING.md): how to report bugs, run from source and open a pull request.

Run from source: `powershell -ExecutionPolicy Bypass -File .\DeployBench.ps1`

```
DeployBench.ps1          start (STA, elevation)
src/                     app: project model, OSD engine, user interface
payload/                 scripts copied to the stick (WinPE and first boot)
lang/en.json             English text of the app
tools/                   exe launcher, IdentificaPC, release package
.github/workflows/       release build: push a tag vX.Y.Z
```

</details>

## License

[GNU GPL v3](LICENSE), like the OSD module it uses. No warranty: DeployBench wipes disks by design, so try it on a
spare PC or a VM first.

DeployBench is an independent project. It does not include OSD, Windows ADK, MDT or Windows files, and is not
affiliated with or endorsed by Microsoft or the OSDCloud authors. Product names are trademarks of their owners.

<!-- EASY-SETUP-START -->
## Easy Setup

### 1. Clone the repository

```powershell
git clone https://github.com/rrods/DeployBench.git
cd DeployBench

```

### 2. Install DeployBench

```powershell

powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-Studio.ps1
```

<!-- EASY-SETUP-END -->
