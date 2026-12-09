**English** | [Русский](README.ru.md)

# LMTweaker

Tweaks and disk cleanup for Windows 10 and 11 with a graphical interface: a single PowerShell script (WPF), no installation and no third-party dependencies.

![AI tab](docs/en-ai.png)

- 121 tweaks on 9 tabs: notifications and ads, privacy, built-in AI, File Explorer, taskbar, system (including updates), performance, enhancements, risky.
- One-time disk cleanup: temporary files, downloaded updates, the Recycle Bin, browser caches (Edge, Chrome, Yandex, Opera, Firefox and others), the component store and more; each item shows how much it frees.
- Removal and restoration of built-in apps (Widgets, News, Copilot, Teams, Xbox and more).
- Checks the Windows version at startup: tweaks that do not fit it are shown but cannot be applied.
- Every tweak is backed up and can be undone; every change is verified after it is applied. Risky tweaks sit on their own tab and ask for confirmation.
- Light and dark theme, English and Russian interface.

## Requirements

Windows 10 (2004 and later) or Windows 11; tested on Windows 10 22H2 and Windows 11 23H2, 24H2, 25H2 and 26H2. Windows PowerShell 5.1, which ships with Windows. Administrator rights are needed only for PC-wide tweaks.

## Getting started

Download the repository (**Code → Download ZIP**) and unpack it, or clone it with git. Double-click `LMTweaker.cmd`.

If Windows warns about a file downloaded from the internet, open the file's **Properties**, tick **Unblock** and click OK. You can also unblock the whole folder in PowerShell: `Get-ChildItem -Recurse | Unblock-File`.

The window opens without a PowerShell console (via `conhost.exe --headless`); the `.cmd` window itself may flash for a split second. To avoid even that, click **Create shortcuts** in the program: shortcuts appear on the desktop and in the Start menu, and starting from them shows no console at all. If you move the folder, create the shortcuts again.

If you start `LMTweaker.ps1` with "Run with PowerShell", the program hides its own console window. When started from an open terminal, the terminal is left alone.

## Using it

A checked box means "the tweak is applied". A one-time cleanup is the exception: check it to run it on Apply, and the box clears itself afterwards. Check or uncheck items and click **Apply**. Items that will change are highlighted. Search looks through all tabs: tabs show the number of matches, tabs without matches are hidden.

![Light theme](docs/en-light.png)
![Dark theme](docs/en-dark.png)

- 🛡 **administrator** — a PC-wide tweak (HKLM). Without administrator rights these items are disabled; the **Restart as administrator** button relaunches the program elevated.
- ↻ **Explorer** — takes effect after Explorer restarts. The program offers to restart it.
- Tweaks that Windows reads only at sign-in are pushed to the system right away where possible (menu delay, animations, mouse acceleration, Sticky Keys); if the system does not accept a value, the log says so.

The **AI** tab covers built-in Windows AI features: the Copilot button and policy, Recall (snapshots and the component itself), Click to Do, the AI agent in Settings, AI in Paint and Notepad, Copilot and the sidebar in Edge, typing insights. Policy values follow Microsoft documentation (Policy CSP WindowsAI, Notepad management); some policies first appear in preview builds and simply have no effect on older builds. The Copilot app itself is removed on the **Apps** tab.

The **Enhancements** tab holds conveniences that the usual Windows settings do not offer. **Sign in to Windows automatically**: the computer starts straight to the desktop, with no password and no clicks. When you turn it on, the program asks for the account (the current one is filled in: `COMPUTER\name` or `MicrosoftAccount\e-mail`) and the password, checks them and keeps the password in the protected LSA store, as the built-in `netplwiz` does, not as plain text in the registry. The password never goes to the log or `backup.json`. Unchecking the box turns automatic sign-in off and deletes the stored password. On the command line `-Apply auto-logon` asks for the account and password in the console; a wrong password stops the run before any change.

The same tab has **one-time disk cleanup**: temporary files older than a day (the user TEMP and `C:\Windows\Temp`), downloaded update files (`SoftwareDistribution\Download`), the Recycle Bin, browser caches (Edge, Chrome, Yandex Browser, Opera and Opera GX, Brave, Vivaldi, Chromium, Atom, Firefox, Waterfox, LibreWolf, in every profile; history, passwords, bookmarks and sign-ins are not touched, a running browser is skipped), File Explorer's thumbnail and icon cache, the Delivery Optimization cache, error reports and memory dumps, driver installer leftovers (`C:\NVIDIA`, `C:\AMD`, `C:\Intel`) and the WinSxS component store (`DISM /StartComponentCleanup` without `/ResetBase`: updates can still be uninstalled). Each item shows how much it would free now. These are actions, not settings: on Apply they run once, the log says how much was freed, and the box clears itself; there is nothing to undo. Files in use and recent files are kept; links and junctions inside the folders are not followed, so nothing outside them is touched.

The **Risky** tab holds what speeds things up or gets out of the way at the cost of security or stability: Microsoft Defender protection, automatic updates, virtualization-based security and memory integrity, the Hyper-V hypervisor, Spectre/Meltdown protection, UAC prompts, SmartScreen, search indexing, SysMain, reserved storage, power throttling, network throttling, processor priority, fullscreen optimizations, IPv4 over IPv6, closing programs at shutdown, and deleting the previous Windows version (`Windows.old`) and old restore points (the newest one stays). Each description says what is lost. Before applying them the window lists them and asks for confirmation; on the command line `-Apply` of a risky tweak needs `-AcceptRisk`. They are backed up and undone like any other tweak.

Turning off **Microsoft Defender protection** covers real-time, behaviour, download and cloud protection. Windows ignores the Defender settings while Tamper Protection is on, so the program checks it first and says how to turn it off in Windows Security. Windows has no switch for security updates alone: turning off automatic updates stops all of them, and you install them by hand in Windows Update. Both are undone by unchecking the box.

![Enhancements](docs/en-improvements.png)

**Language** is chosen from the list at the top right, **theme** next to it. The list contains every file in `lang\`. On the first start the language follows the Windows display language; English is used if there is no translation for it. After that the language you pick in the list is remembered. The theme "System" follows the Windows theme and switches a couple of seconds after it changes. Both choices are saved in `%LOCALAPPDATA%\LMTweaker\settings.json`.

The program used to be called WinTweaker. On the first start LMTweaker copies backups, settings and logs from `%LOCALAPPDATA%\WinTweaker`, so undo keeps working; the old folder is left in place and can be deleted afterwards.

## Windows version

At start LMTweaker detects the installed Windows and shows it under the title, for example `Windows 11 Pro 26H2 (26300.9974)`. The same line goes to the log, to `-List` and to the troubleshooting report, together with the release key (`win10-22h2`, `win11-24h2`, `win11-26h2`, ...). Supported: Windows 10 2004 and later and Windows 11, client editions; on other versions the window warns at start and the log says that the version was not tested.

Some tweaks exist only in certain Windows versions (for example, Recall from Windows 11 24H2, News and interests only in Windows 10). Such a tweak is shown greyed out with the note "Not for this Windows version: needs ..." and cannot be applied; the window log and `-List` say how many tweaks are available for the installed Windows, and `-List` has the columns `Fits` and `Windows`. `-Apply` of a tweak that does not fit stops the run before any change. A tweak left applied from an older Windows can still be undone.

## Verification

After **Apply** every changed item is checked again: registry values are read back right after writing, command tweaks run their `Test` command, apps are checked against the list of installed packages. A summary "applied N of M" appears at the bottom. If something did not apply, a window lists the items and the reasons, the items are highlighted in red with an explanation, and their tabs get a ⚠ mark. The highlight is cleared by the next **Apply** or **Reset selection**.

Apps whose installation was started through the Store are counted as waiting: click **Reset selection** after the installation finishes.

Some newer Windows builds protect individual registry values with UCPD (User Choice Protection Driver), for example the widgets policy. LMTweaker detects that the value was not written and says so; for widgets, remove the **Widgets** package on the **Apps** tab instead.

## Log

All actions are written to `%LOCALAPPDATA%\LMTweaker\logs\LMTweaker-YYYY-MM-DD.log` (one file per day, kept for 30 days), both from the window and from the command line, in the interface language. The **Logs and backups** button opens the folder.

```
2026-12-05 15:59:51  ==== Start: window; Windows 11 Pro 26H2 (build 26300.9974); user PC\User; not elevated
2026-12-05 15:59:56  Applying: classic-context-menu (Classic context menu (like Windows 10))
2026-12-05 15:59:56      registry HKCU:\Software\Classes\CLSID\{86ca1aa0-...}\InprocServer32\(default): (none) -> ''
2026-12-05 15:59:56  Applied: Classic context menu (like Windows 10)
2026-12-05 15:59:56  Result: applied 1 of 1
```

The log contains: starts (mode, Windows version, user, rights), every registry change "before → after", deleted keys, commands and their exit codes, app package operations, Explorer restarts, errors and the verification result. Reading state (`-List`) is not logged.

## Troubleshooting report

If a tweak does not work on some PC, click **Collect report** (or run `.\LMTweaker.ps1 -Report`). `LMTweaker-report-<PC>-<date>.zip` appears on the desktop. Collecting takes up to a minute, mostly because of `gpresult`. The report is always in English.

| File | Contents |
|---|---|
| `system.txt` | LMTweaker version (commit, file dates and hashes); Windows edition, version, build, languages, boot and Explorer start times; user rights and UAC; PC model and type (desktop or laptop), battery, VM, CPU, memory; domain and MDM enrollment; UCPD driver state and the widgets policy |
| `tweaks-list.txt`, `apps-list.txt` | the same as `-List` and `-ListApps` |
| `gpresult.txt` | `gpresult /r`: applied group policies (the computer part is visible only when elevated) |
| `dsregcmd.txt` | `dsregcmd /status`: Entra ID and domain |
| `policies.txt` | `reg query` of the Policies keys in HKLM and HKCU |
| `logs\`, `backup.json`, `settings.json` | action logs, backups, chosen theme and language |

The report contains the user and computer names, app package paths and the list of policies. It contains no passwords and no user files. Describe in words what the report cannot know: what exactly did not work and how it should have looked (a screenshot helps), and what you restarted after applying: Explorer, sign-out, reboot.

## Built-in apps

The **Apps** and **Microsoft services** tabs list the apps from `tabs\08-apps.json` and `tabs\09-microsoft.json`. Here a checked box means "the app is installed": uncheck to remove it, check again to restore it. The program asks for confirmation before removing.

![Apps](docs/en-apps.png)

- Removal is `Remove-AppxPackage` for the current user only; no administrator rights needed.
- Before removal the package path is saved to `backup.json`.
- Restore, in order: re-register the package from the saved folder (`Add-AppxPackage -Register`, fast, offline) → if Windows has already deleted the files, install from the Microsoft Store via `winget` in a separate window (winget asks about the Store terms itself) → without winget, open the app page in the Store (for Teams, the download page on the Microsoft website).

## Undo

Before a tweak is applied for the first time, the previous registry values are saved to `%LOCALAPPDATA%\LMTweaker\backup.json`. Unchecking the tweak restores exactly those values. Without a backup (the tweak was already on before LMTweaker), the Windows defaults are set.

## Command line

```powershell
.\LMTweaker.ps1 -List                              # state of all tweaks
.\LMTweaker.ps1 -Apply file-extensions,hidden-files
.\LMTweaker.ps1 -Revert classic-context-menu
.\LMTweaker.ps1 -Apply sysmain-off -AcceptRisk       # a tweak from the Risky tab
.\LMTweaker.ps1 -ListApps                          # built-in apps: installed / backup available
.\LMTweaker.ps1 -RemoveApp Clipchamp.Clipchamp
.\LMTweaker.ps1 -RestoreApp Clipchamp.Clipchamp
.\LMTweaker.ps1 -Report                            # diagnostic zip on the desktop
.\LMTweaker.ps1 -List -Lang ru                     # any command in another language
.\LMTweaker.ps1 -Lang en -Theme Dark -Snapshot dark.png -SnapshotTab 2   # window snapshot (tab index from 0)
```

`LMTweaker.cmd` passes its arguments through, so `LMTweaker.cmd -List` works too.

## Project layout

```
LMTweaker.cmd, LMTweaker.ps1   launchers: parameters, paths, loading of the modules
src\Core\                      engine: registry, tweaks, backup, apps, languages, log, report, settings
src\Cli.ps1                    command-line mode
src\Gui\                       window: MainWindow.xaml, theme, tab list, button actions, icon
tabs\NN-<id>.json              one file per tab; NN sets the tab order
lang\<code>.json               one file per interface language
tests\Test-AllTweaks.ps1       check of every tweak on a test VM (apply, verify, undo, verify)
```

`tests\Test-AllTweaks.ps1` changes the settings of the PC it runs on: run it only on a test virtual machine that is rolled back afterwards, in an elevated PowerShell. For every tweak that fits the Windows it applies the tweak, reads the registry back, undoes it and checks that every value is as it was; a tweak that does not fit must be refused without changes. One line per tweak (PASS / FAIL / SKIP), the exit code is the number of failures.

Every function has comment-based help in English: read the `<# .SYNOPSIS #>` block at the top of the function, or use `Get-Help` after dot-sourcing the file.

## Adding a tweak

1. Add an object to `Items` of the tab file, for example `tabs\04-explorer.json`:

   ```json
   {
     "Id": "unique-id",
     "Explorer": true,
     "Entries": [
       { "Path": "HKCU:\\Software\\...", "Name": "Value", "Type": "DWord", "On": 0, "Off": 1 }
     ]
   }
   ```

2. Add its texts to every language file under `Tweaks`, keyed by `Id`:

   ```json
   "unique-id": { "Name": "What it does", "Description": "More details" }
   ```

   A missing translation falls back to English, a missing English text to the `Id`.

- A new tab is a new file `tabs\NN-<id>.json` with `"Id": "<id>"`, `"Type": "tweaks"` (or `"apps"`) and `"Items"`; its name goes into `Categories` of the language files. `"Risky": true` on a tab marks all its tweaks as risky (warning, confirmation, `-AcceptRisk`).
- `On` — the value when the tweak is applied; `Off` — the Windows default, `null` — no value (deleted).
- `Type`: `DWord`, `QWord` or `String`. `Name: ""` is the key's "(default)" value.
- `OffRemoveKey` — a key deleted on undo (for example, for the classic context menu).
- `Mask` — the value is a bit field: only these bits are checked and changed, the user's other bits stay (for example `StickyKeys\Flags`, `Mask: 4` — the 5×Shift shortcut).
- `Explorer: true` — needs an Explorer restart.
- `Admin: true` — needs administrator rights (detected automatically for `HKLM:`).
- `MinBuild` / `MaxBuild` — the Windows builds the tweak is for, inclusive (for example `22000` — Windows 11 only, `MaxBuild: 21999` — Windows 10 only, `26100` — Windows 11 24H2 and later). Without them the tweak is for every version.
- `Action: true` — a one-time action (cleanup): `Commands.Apply` runs on Apply, `Commands.Measure` (optional) returns a size in bytes, shown under the item; the difference before and after goes to the log. There is no applied state, `-Revert` is refused.
- `Live` — apply immediately, without signing out, via `SystemParametersInfo`: `menu`, `animation`, `mouse`, `stickykeys`. After every apply the program also broadcasts `WM_SETTINGCHANGE` (theme, policies).

A tweak that cannot be expressed as registry values (power plan, hibernation) uses PowerShell commands instead of `Entries`:

```json
"Commands": {
  "Test":    "(powercfg /getactivescheme) -match '8c5e7fda-...'",
  "Save":    "...return the current state as a string...",
  "Apply":   "powercfg /setactive 8c5e7fda-...",
  "Restore": "powercfg /setactive $State",
  "Revert":  "powercfg /setactive 381b4222-..."
}
```

`"Input": "logon"` — before `Apply`, ask the user for an account and password (a window or the console); the input goes to `Apply` as `$Params` and is never logged. This is the only kind of input so far.

`Test` — whether the tweak is applied; `Save`/`Restore` (optional) — save the state before applying and bring it back (`$State`); `Revert` — undo when there is no saved state. A non-zero exit code of an external program is treated as an error.

Built-in apps work the same way: an object in a tab file of type `apps` (`Name` — package name as in `Get-AppxPackage`, `StoreId` — Microsoft Store ID, or `RestoreUrl`) plus `DisplayName` and `Description` under `Apps` in the language files.

## Adding a language

Copy `lang/en.json` to `lang/<code>.json`, where `<code>` is a two-letter language code (`de`, `uk`, …), translate the values and set `Language` to the language's own name. The new language appears in the language list automatically. Keep placeholders such as `{0}` in the strings.

All `.ps1` files are stored as UTF-8 **with BOM**: without it Windows PowerShell 5.1 reads non-ASCII characters as ANSI. Language and tab files are plain UTF-8.

## Feedback

The buttons at the top right of the window:

- **Report a bug** opens a new issue on GitHub with the Windows version, build and language already filled in. If a tweak has no effect, attach the zip from **Collect report**.
- **Suggest an improvement** opens a form for a new tweak, an app or an idea.
- **Support the author** opens the author's page on Boosty.

A GitHub account is needed for issues. You can write in English or Russian.

## License

[GNU General Public License v3.0](LICENSE).
