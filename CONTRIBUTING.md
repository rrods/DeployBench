# Contributing to DeployBench

Thanks for helping! Every bug report, idea, translation fix or pull request makes DeployBench better for the next
technician. You do not need to be a PowerShell expert: a clear bug report is already a big help.

## Contents

- [Report a bug](#report-a-bug)
- [Suggest an idea](#suggest-an-idea)
- [Change the code](#change-the-code)
- [Rules for the code](#rules-for-the-code)
- [Test your change](#test-your-change)
- [Open a pull request](#open-a-pull-request)
- [License](#license)

## Report a bug

Open an [issue](../../issues/new) and include:

1. **What you did**, step by step (for example "New project, Applications, Add from file, picked an .msi").
2. **What you expected** and **what happened** instead.
3. **Versions**: DeployBench (*? > About DeployBench*), Windows of the build PC, and the OSD module version shown in
   the status bar.
4. **Logs**, if you have them:

| Where it went wrong | Log to attach |
|---|---|
| A job on the build PC (build, ADK, drivers...) | `Logs\Studio\<date>-<job>.log` in the project folder |
| DeployBench closes or shows an error | `%TEMP%\DeployBench-errori.log` and `%TEMP%\DeployBench-avvio.log` |
| WinPE / Windows setup on the PC | `OSDCloud\Logs\<PC name>` on the USB stick |
| Apps at first sign-in | `C:\OSDCloud\Logs\Apps.log` on the PC |

> **Before you attach a log, remove anything private**: computer names, user names, domain names, serial numbers,
> Wi-Fi names. DeployBench never writes passwords to its logs, but please check anyway.

## Suggest an idea

Open an issue that starts with **Idea:** and explain the problem it solves ("I deploy 30 PCs a week and I always have
to..."). A short story is more useful than a finished design.

## Change the code

### What you need

- Windows 10/11 with **Windows PowerShell 5.1** (built into Windows). DeployBench does not run on PowerShell 7.
- [Git](https://git-scm.com) and any editor ([VS Code](https://code.visualstudio.com) with the PowerShell extension
  works well).
- For real builds: administrator rights and the prerequisites (the app installs them for you).

### Get the code and run it

```powershell
git clone https://github.com/rrods/DeployBench.git
cd DeployBench
powershell -ExecutionPolicy Bypass -File .\DeployBench.ps1
```

No build step: the app runs straight from the source folder.

### Where things are

| Folder / file | What it does |
|---|---|
| `DeployBench.ps1` | Starts the app (STA thread, elevation, error handling) |
| `src/MainWindow.xaml` | The window: pages, buttons, grids (WPF) |
| `src/Studio.UI.ps1` | What the buttons do, page by page |
| `src/Studio.Core.ps1` | Project model (`studio.json`), validation, prerequisites |
| `src/Studio.Engine.ps1` | Jobs: OSD commands, ADK install, workspace sync |
| `payload/Studio/` | Scripts that run **on the target PC**: WinPE wizard, deployment, first sign-in apps |
| `payload/Scripts/` | `SetupComplete` and shutdown scripts for the target PC |
| `lang/en.json` | English text of the app |
| `payload/Studio/Lang-en.json` | English text of the scripts that run on the target PC |
| `tools/` | Exe launcher, IdentificaPC.exe source, release package, end-to-end test |
| `docs/` | User guide and screenshots |

## Rules for the code

These keep DeployBench working on every Windows PC, for years:

1. **Windows PowerShell 5.1 only.** Do not use PowerShell 7 syntax: no `? :`, `??`, `?.`, `&&`, `||`.
2. **ASCII only** in `.ps1`, `.xaml` and `.json` files: no accented letters, curly quotes or emoji.
   Write `e'` instead of an accented `e`.
3. **Keep each file's line endings** (some files use CRLF, others LF). Do not reformat files you did not change.
4. **Texts in the code are in Italian** and are translated when shown:
   - App: add the English text to `lang/en.json`. Fixed text goes in `"strings"`; text with values goes in
     `"patterns"`, with `{0}`, `{1}` for the values.
   - Target PC scripts: wrap the text in `T "..."` and add it to `payload/Studio/Lang-en.json`.
5. **Never store secrets.** Passwords (local account, domain join, Wi-Fi) must never end up in the project, on the
   USB stick, or in logs.
6. **Never wipe the wrong disk.** Any change near disk selection must keep USB, SD and virtual disks excluded.
7. **Use `-LiteralPath`** for paths that come from the user: folder names can contain `[ ]` and `'`.

Check that every script still parses before you commit:

```powershell
Get-ChildItem -Recurse -Filter *.ps1 | ForEach-Object {
    $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$e)
    if ($e) { "$($_.Name): $($e[0].Message)" }
}
```

No output means no syntax errors. GitHub runs the same check on every release.

## Test your change

Pick what fits your change:

- **Interface only**: run `DeployBench.ps1`, open a test project and click through the pages you touched, in English
  and in Italian (*? > Lingua / Language*).
- **Build or WinPE**: run a **Full build** on a test project and boot the ISO with **Create test VM** (Hyper-V).
- **Whole deployment**: `tools\Test-StudioE2E.ps1 -Workspace <project>` builds, starts a VM and, after the
  install, collects all logs with `-Collect`.

Use a **virtual machine or a spare PC**: DeployBench wipes disks by design. Never test on a PC with data you need.

## Open a pull request

1. **Fork** the repository on GitHub (button at the top right) and clone your fork.
2. Create a branch with a short name: `git checkout -b fix-app-timeout`.
3. Make **one change per pull request**: it is easier to review and to undo.
4. Commit with a clear message: what changed and why.
5. Push and open the pull request. In the description write:
   - what problem it solves (link the issue if there is one);
   - how you tested it (VM, real PC, which Windows);
   - screenshots if the interface changed.

A maintainer will review it, maybe ask for changes, then merge it. Releases are made by pushing a version tag: you do
not need to touch version numbers.

## License

DeployBench is released under the [GNU GPL v3](LICENSE). By opening a pull request you agree that your contribution
is released under the same license.
