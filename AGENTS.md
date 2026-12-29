# Agent handoff for Shortcuts

This repository contains Windows-style shortcuts for macOS, two Swift login helpers, a local VS Code extension and portable settings. The checkout on the original Mac is `~/Documents/Shortcuts`. Resolve the actual checkout and the current user's home directory on every machine. Use this file as the maintenance guide and the [main README](README.md) as the user-facing shortcut list.

## Navigation

- [Start here](#start-here)
- [Session baseline and evidence](#session-baseline-and-evidence)
- [Boundaries and privacy](#boundaries-and-privacy)
- [Repository and installed files](#repository-and-installed-files)
- [Read-only checks](#read-only-checks)
- [Backup and rollback](#backup-and-rollback)
- [Working with Karabiner](#working-with-karabiner)
- [Physical keys, native settings and application ownership](#physical-keys-native-settings-and-application-ownership)
- [Swift helpers and permissions](#swift-helpers-and-permissions)
- [Debugging the custom helpers](#debugging-the-custom-helpers)
- [Application-specific maintenance](#application-specific-maintenance)
- [Verification and publication](#verification-and-publication)

## Start here

1. Identify the requested outcome, affected app and scope. A request to inspect or explain is read-only. Distinguish a live Mac change, a repository edit, an installation on another Mac and a Git publication. Only commit or push when requested.
2. Run `git status -sb`, `git diff` and `git diff --cached` in this checkout. Preserve existing work. The user's current terminal may be in an unrelated project. Confirm the repository root with `git rev-parse --show-toplevel`.
3. Read the relevant source and current configuration. [Settings/README.md](Settings/README.md) explains the rule groups. [README.txt](README.txt) is the Persian user guide. [Mac-Shortcuts.md](Mac-Shortcuts.md) includes historical implementations. Prefer current source and the selected profile when older sections disagree. [PROMPT.md](PROMPT.md) is a transfer prompt, not a command to install everything.
4. Reproduce the issue with a disposable document, window or tab. Record the physical key, modifiers, keyboard layout, Caps Lock state, focused control, active application and expected result. Distinguish the key reaching Karabiner from the resulting action in the destination app.
5. Before changing live files, back up only affected destinations. Make the smallest change that satisfies the request. Validate the candidate before replacing the live file. Update the portable copy and the relevant guides. Report exactly what was tested and what remains unverified.

The user typically speaks Persian. Reply in Persian unless requested otherwise. Keep source comments and maintenance documentation in English. Explain the reason for each non-obvious branch, the shortcut it protects, the fallback and any interaction with another component. Keep the two user guides consistent.

## Session baseline and evidence

This handoff records the state observed on the original Mac after commit `256d8d3`. Recheck it on every new machine. The repository and installed files have different lifecycles.

- The 10 portable Karabiner groups contain 125 mappings. The reference profile matches those groups. The active profile contains all ten in order plus the external-mouse VS Code rule, for 11 groups and 126 mappings. Compare decoded rules, not line counts. A generated JSON formatting change can look larger than the behavior change.
- The active VS Code keymap matches the repository byte for byte. The supported editor and terminal settings match by key. The installed .NET extension and build script match the executable lines in the repository but have older comments. Do not reinstall them merely to synchronize comments.
- The installer compiles from `Source/`. The files under `Apps/` and the dated ZIP are historical. The last backup archive is not a record of every subsequent live change. The two Swift services have separate permissions and startup paths.
- The previous session changed applications and local settings in several repositories. Do not use the Git branch, project name, startup profile or credentials from another workspace to infer the user's current intent.

### How to interpret earlier reports

| Observation | Evidence and limits |
| --- | --- |
| Win + V, Ctrl + V | The user verified both with Caps Lock on after the rule change. The earlier failure with Caps Lock on produced Paste. A separate failure was resolved by restarting Mini after granting event-posting access. |
| Apps and Clipboard Escape | The two panels each reached zero Spotlight windows after one simulated Escape. The normal Search test did not open Search, so that path still needs a separate regression test. |
| Finder Delete | The user confirmed the physical key. A separate native-command test moved a disposable file and folder together. |
| Chrome bookmarks | The user confirmed Ctrl + D after the menu change and restart. The F17 binding for all tabs was inspected, but the all-tabs operation was not exercised. |
| Chrome navigation | Cmd + [ and Cmd + ] worked in an isolated tab with two history entries. The actual Alt chords were not independently confirmed. |
| OBS | The user verified physical Win + Shift + G opens or focuses OBS without starting a recording. A separate 4.2-second recording contained a changing 1920 × 1080 test pattern and an audible test tone captured from system output with the mic disabled. |
| Capture toolbar | The native command opened `screencaptureui` and Escape dismissed it. The physical Win + G chord was not independently confirmed. No recording was started. |
| Win Snap and editing | The user confirmed both directions for word movement and resizing, and all four Home/End variants on ordinary text. The user later reported reversed Home/End on Persian lines. |
| Alt + Tab | The user confirmed recent-window ordering, preview images after permission renewal and immediate dismissal on Alt release. Preview timing can vary with a cold cache. The user also confirmed that clicking outside or pressing Escape while holding Alt dismisses the picker without activating the highlighted window on Alt release. |
| Rider and Chrome function keys | The user confirmed Ctrl + Pause in Rider after inspecting physical events. Chrome F11 and F12 worked. Do not infer that every F key was tested. |
| VS Code and Terminal | The user confirmed Ctrl + T/W in VS Code and terminal right-click copy and Ctrl + V. The external .NET workflow was exercised on DomesticFlight. The final close test left zero Terminal windows. It did not quit the Terminal application. |

## Boundaries and privacy

- Use the logged-in GUI account. Do not use sudo, edit the macOS privacy database or silently grant permissions. If a rebuilt helper loses access, show the user the exact installed file and the matching privacy pane.
- Do not publish live preference exports, personal backups, browser profiles, clipboard contents, connection strings or secrets. Inspect only the relevant keys in settings. VS Code's user settings can contain database connection details. Copy only explicitly supported settings into the repository.
- Keep project-specific changes in the intended workspace. The CPR and DomesticFlight projects are separate repositories. Their ignored `.vscode` files, User Secrets and service credentials are local. Never copy those into Shortcuts. Use the sanitized example under `Settings/vscode/coreclr-example/`.
- Do not run a real SQL query, close important windows, terminate a running service, lock the screen or start a recording as a shortcut test. Use isolated fixtures. Before restarting an application, check for unsaved work, downloads and private sessions. Obtain confirmation if restarting could discard data.
- Do not assume a successful build, a JSON lint or a synthetic key event proves that the physical keyboard works. Ask for a physical test when the hardware path matters.

## Repository and installed files

| Area | Source of truth | Live destination or role |
| --- | --- | --- |
| Karabiner | [Portable rules](Settings/karabiner/shortcuts.json) | Selected profile in `~/.config/karabiner/karabiner.json` |
| Machine reference | [Full profile](Settings/karabiner/karabiner.json) | Reference only. Device IDs and local bindings may differ. |
| macOS | [Native hotkeys](Settings/preferences/custom-native-hotkeys.plist), [Services](Settings/preferences/pbs-services.plist) | Selected entries in `com.apple.symbolichotkeys` and `pbs` |
| Chrome | [Menu equivalents](Settings/preferences/chrome-menu-shortcuts.plist) | `com.google.Chrome` → `NSUserKeyEquivalents` |
| FinderShortcutMini | [Swift source](Source/FinderShortcutMini/) | `~/Library/Application Support/Codex/FinderShortcutMini/FinderShortcutMini` |
| WindowSwitcher | [Swift source](Source/WindowSwitcher/) | `~/Library/Application Support/Codex/WindowSwitcher/WindowSwitcher.app` |
| Login jobs | [LaunchAgents](LaunchAgents/) | `~/Library/LaunchAgents/com.local.codex.*.plist` |
| VS Code | [Keymap, settings and build tasks](Settings/vscode/) | `~/Library/Application Support/Code/User/` |
| External .NET Terminal | [Extension source](Source/ExternalDotnetTerminal/) | `~/.vscode/extensions/local.dotnet-terminal-focus-1.0.0/` |
| Rider | [Keymaps and options](Settings/rider/) | Selected `~/Library/Application Support/JetBrains/Rider20*/` profile |
| Installation | [install.py](install.py) | Builds the two active helpers, generates login jobs and merges selected preferences |

`Source/FinderShortcut/` is the retired implementation. Its old agent must remain disabled while Mini is active because both claim exclusive hotkeys. `Apps/` contains historical binaries. Build from the current Swift sources. The timestamped ZIP in `Backups/` is a historical archive. It can predate the current code.

## Read-only checks

Use these commands from the repository root. Read only the information needed for the task.

```bash
git status -sb
sw_vers
uname -m
python3 --version
swiftc --version
defaults read -g com.apple.keyboard.fnState
launchctl print "gui/$(id -u)/com.local.codex.finder-shortcut-mini" | grep -E 'state =|pid =|last exit'
tail -n 10 "$HOME/Library/Application Support/Codex/FinderShortcutMini/registration.log"
tail -n 10 "$HOME/Library/Application Support/Codex/WindowSwitcher/registration.log"
```

WindowSwitcher is launched by `open -g`, so its LaunchAgent may finish while the app stays running. Check the actual process and recent log entries. For Mini, launchd runs the executable directly. A registration message confirms that the hotkey was claimed, not that event posting works. Check the latest permission status after startup.

To compare the active profile with the portable rules without dumping personal device details:

```bash
python3 - <<'PY'
import json
from pathlib import Path

live = json.loads((Path.home() / ".config/karabiner/karabiner.json").read_text())
profile = next(p for p in live["profiles"] if p.get("selected"))
active = profile["complex_modifications"]["rules"]
portable = json.loads(Path("Settings/karabiner/shortcuts.json").read_text())["rules"]
print("Active profile:", profile["name"])
print("Portable groups:", len(portable))
print("Portable mappings:", sum(len(group["manipulators"]) for group in portable))
print("Missing or different groups:", [g["description"] for g in portable if g not in active])
print("Local-only groups:", [g["description"] for g in active if g not in portable])
print("Portable order preserved:", [g for g in active if g in portable] == portable)
PY
```

After adding the language and IntelliSense rules, the portable and reference profiles contain 12 groups and 142 manipulators. The active profile on the original Mac also has the VS Code mouse rule and the optional OBS launcher, for 14 groups and 144 manipulators. Recalculate counts after edits. Do not enforce the original machine's totals on other Macs.

## Backup and rollback

Local snapshots use `Backups/YYYY-MM-DD_HH-MM-SS` in local Mac time. Use a private directory with mode 0700. If the timestamp already exists, add a microsecond suffix. Create a README.txt describing the change, original paths, which files are pre-change copies and how to restore them. Preserve file modes and bundle metadata. For manual edits, keep distinct paths for the live profile and the repository copies even if their filenames match.

```bash
python3 - <<'PY'
from datetime import datetime
from pathlib import Path
import shutil

now = datetime.now().astimezone()
stamp = now.strftime("%Y-%m-%d_%H-%M-%S")
backup = Path("Backups") / stamp
try:
    backup.mkdir(mode=0o700, parents=True)
except FileExistsError:
    backup = backup.with_name(f"{stamp}_{now.microsecond:06d}")
    backup.mkdir(mode=0o700)
source = Path.home() / ".config/karabiner/karabiner.json"
shutil.copy2(source, backup / "live.json")
(backup / "README.txt").write_text(
    f"Before editing Karabiner at {now.isoformat()}\n"
    f"Restore live.json to {source} after checking for newer changes.\n",
    encoding="utf-8",
)
print(backup)
PY
```

This example backs up only Karabiner. For a helper, also preserve the installed binary or complete app bundle, its source and relevant agent. Use `ditto` for macOS bundles. For a preference change, record the old value or its absence. Keep any full domain export private. The installer writes `absent.txt` for destinations that did not exist previously.

For rollback, compare the snapshot with the current destination first. Restore only affected keys or files. If a newer change exists, merge it instead of overwriting it. Restore the matching Karabiner rules and helper together when they share an internal chord. Restart only the affected process and verify the restored behavior. For a complete uninstall, follow [Verify and recover](README.md#verify-and-recover). Never use a different Mac's preferences as a rollback source.

### Verified WindowSwitcher snapshot

The local snapshot at `Backups/2026-12-28_15-45-25/` under the Shortcuts checkout contains the complete signed `WindowSwitcher.app` and the matching `Source/WindowSwitcher/` tree from commit `0db7a97`. Both Escape and outside-click dismissal are included. The snapshot is Git-ignored and must be copied separately to restore it on another Mac.

1. From the checkout root, verify the saved bundle with `codesign --verify --strict Backups/2026-12-28_15-45-25/WindowSwitcher.app`. Back up the currently installed app before replacing it.
2. Use **Quit Window Switcher** in the menu bar and confirm the process has exited. Move the current bundle aside, then copy the entire saved bundle to its installed path. Copying individual files into the existing bundle can invalidate its signature.

   ```bash
   snapshot="$PWD/Backups/2026-12-28_15-45-25"
   installed="$HOME/Library/Application Support/Codex/WindowSwitcher/WindowSwitcher.app"
   ditto "$snapshot/WindowSwitcher.app" "$installed" &&
     codesign --verify --strict "$installed" &&
     open -g "$installed"
   ```

3. If macOS requests Accessibility or Screen & System Audio Recording again, reauthorize the restored bundle at the installed path. Open Alt + Tab separately for each test. Cancel once with Escape and once with a click outside the panel. In both tests, releasing Alt should leave the highlighted window unselected.
4. To restore the source as well, compare the snapshot's `Source/WindowSwitcher/` with the checkout's `Source/WindowSwitcher/`. Preserve any newer edits before replacing files. Restoring the app bundle alone does not require changing the source.

## Working with Karabiner

The [configuration guide](Settings/README.md) explains the twelve groups. Karabiner checks physical inputs in group order. An earlier matching rule can consume a key before a later one sees it. A missing `to` means intentional suppression. A generated Command shortcut is distinct from a physical Win press. Win means Command, Alt means Option, and Ctrl means Control.

1. Locate the exact `from` key, required modifiers, optional modifiers, app condition and output. Check both the selected profile and the portable file. Use a physical key code for layout independence. Allow `caps_lock` explicitly when appropriate. Avoid `optional: ["any"]` for shortcuts that must distinguish Ctrl from Ctrl + Shift.
2. Keep Chrome-specific rules ahead of general editing rules. Match app bundle IDs with anchored patterns. Check terminals, remote sessions and IDE exclusions before extending a general rule.
3. For a portable change, update `Settings/karabiner/shortcuts.json` and the corresponding groups in the reference profile. Preserve device settings and local-only groups in the live profile. Never replace the live configuration with the reference file. For a machine-specific rule, document the difference instead of hard-coding it for every user.
4. Lint the portable file, parse the complete JSON separately, then compare the affected groups. For live edits, write a temporary file in the same directory, preserve permissions and replace atomically. Check for concurrent changes before replacing. Karabiner normally reloads automatically.
5. Check the log for a fresh configuration update. A successful reload does not establish that a rule matched. EventViewer may require its own test field to be focused. If an app-specific test needs a temporary diagnostic, limit it to the target chord and remove it immediately after testing.

```bash
cli="/Applications/Karabiner-Elements.app/Contents/Helpers/karabiner_cli"
"$cli" --show-current-profile-name
"$cli" --lint-complex-modifications Settings/karabiner/shortcuts.json
python3 -m json.tool Settings/karabiner/karabiner.json >/dev/null
tail -n 5 /var/log/karabiner/core_service.log
```

### Important interactions

| Input | Route and regression to check |
| --- | --- |
| Win + V | Karabiner routes physical Command + V to Command + Control + Option + Shift + F18. Mini receives that Carbon hotkey and sends Cmd + Space followed by Cmd + 4 directly to Spotlight. Test with Caps Lock on and off. Ctrl + V must still paste. |
| Win + 1 and Esc | The native Apps shortcut uses hotkey ID 160. Mini checks the Spotlight search field placeholder for Applications or Clipboard and sends bounded, targeted Escape events until the panel closes. Ordinary Search keeps its native Escape behavior. English labels may differ on localized systems. |
| Win + G | Karabiner sends Cmd + Shift + 5 for the macOS capture toolbar and consumes the old physical chord. Chrome must not block Win + G. Ctrl + G and F3 should still advance a search. |
| Win + Shift + G | The optional [OBS rule](Settings/reference/obs-launch.json) opens or focuses the installed app by bundle identifier. Keep it ahead of Chrome's suppression of the physical chord. Generated Cmd + Shift + G from Chrome Ctrl + Shift + G and Finder F4 still reach the respective apps. |
| Win + Shift + 3 | Mini owns region selection, saving, copying and the clickable Preview thumbnail. Win + 3 and Print Screen use native settings. Verify the file and preview separately. |
| Win + D | Native Show Desktop, ID 36. It toggles desktop visibility. Chrome bookmarks use F16/F17 internally because Cmd + D conflicts with this system command. |
| Home / End | Karabiner sends Cmd + F19/F20. WindowSwitcher converts these to Cmd + Left/Right before processing Win Snap. The fixed direction can be reversed on Persian lines. Do not silently restore the retired text-inspection handler. |
| Ctrl + Home / End | Mini translates to marked Cmd + Up/Down for document boundaries. WindowSwitcher ignores the editing marker. Test separately from plain Home/End and Shift selection. |
| Ctrl + arrows | Karabiner sends Option + arrows for word navigation. Ctrl + Shift extends selection. Apple Terminal uses Escape followed by B/F for word movement and Ctrl + A/E for line boundaries. VS Code and Rider use their own keymaps. |
| Alt + arrows in Chrome | Physical Alt + Left/Right sends Cmd + [ or Cmd + ] to move through tab history. Verify Ctrl + arrows still move by word in a field. Mini has a fallback for raw Ctrl + arrows in Chrome when Karabiner has not translated them. |
| Win + arrows | WindowSwitcher resizes the active window. Ctrl + Win + Left/Right switches Spaces through native IDs 79 and 81. Preserve both paths. |
| Ctrl + Shift on one side | Mini applies paragraph direction on release only when both modifiers are on the same side and no third key intervened. Test Ctrl + Shift + arrow to check that selection does not change direction. Editor support varies. |
| Finder Delete | Forward Delete sends Cmd + Backspace. Test a disposable file and folder together. Ordinary Backspace must remain usable while renaming. |
| Ctrl + Shift + L in Finder | Mini reads the actual selection and copies file, folder and disk URLs. Check that the selection stays intact and an empty selection preserves the clipboard. |
| Ctrl + Shift + T in Finder | The native New Terminal at Folder service handles this shortcut. Check the selected folder and the Services setting before changing Swift. Chrome uses the same keys to reopen a tab. |

**Known conflict to investigate when relevant.** The current Chrome group consumes physical Win + 1 and emits Cmd + 1 for Ctrl + 1. The native Apps binding also uses Cmd + 1. Check both keys in Chrome and Finder before assuming the Apps shortcut or numbered tab selection works everywhere. Win + 3 has a similar collision with region capture. Keep any repair scoped to the requested behavior.

## Physical keys, native settings and application ownership

Use the [portable Karabiner rules](Settings/karabiner/shortcuts.json) for exact conditions. The [native hotkey template](Settings/preferences/custom-native-hotkeys.plist) is a partial preference set. The installer writes selected IDs with `-dict-add`. The original source-machine exports under `Settings/preferences/` are reference material. The integrated browser, Chrome and Safari can have different shortcuts even if they display the same page.

### System-level bindings

| Physical input | Owner | Behavior and exclusions |
| --- | --- | --- |
| Win alone | macOS modifier | The optional XPG example uses `to_if_alone` to launch Apps. It is not part of the installed portable rules. A normal Win press must remain available for chords. |
| Win + Space | macOS | Spotlight Search. ClipboardLauncher relies on this entry point. Check if another input-source shortcut has taken it. |
| Win + 1 | macOS ID 160 | Apps. Check the Chrome conflict below before diagnosing Spotlight. |
| Print Screen / Win + Print Screen | macOS IDs 29 / 28 | Copy the whole display / save the whole display. The physical key can be reported as F13. Confirm the device code before editing the native tuple. |
| Win + 3 / Win + Shift + 3 | macOS ID 31 / Mini | Select and copy a region / select, save, copy and show a clickable thumbnail. The native ID 30 is assigned to Cmd + Ctrl + 3, leaving Cmd + Shift + 3 for Mini. |
| Win + G | Karabiner → native toolbar | The replacement sends Cmd + Shift + 5. The old physical chord is consumed. Open the toolbar and cancel with Esc for a safe test. |
| Win + D | macOS ID 36 | Show Desktop toggle. A previous attempt at minimizing every window and restoring them was reverted. Keep the native behavior unless the user specifically requests a new implementation. |
| Ctrl + Win + Left/Right | macOS IDs 79/81 | Previous/next Space, including full-screen Spaces. IDs 80/82 are disabled. The former Ctrl-only assignment interfered with word navigation. |
| Win + Tab / Alt + Tab | macOS plus Mini / WindowSwitcher | Switch applications / switch individual windows. A background app with several windows may have several cards. Tabs inside a browser window are not separate cards. |
| Win + L / Alt + F4 | Karabiner | Lock with Ctrl + Cmd + Q / request normal quit with Cmd + Q. Win + Q is the system quit command. Do not turn it into a single-window close. |
| Win + E | Mini | Open Finder at the home directory. The `--open` invocation is a one-shot action and does not register a second set of hotkeys. |
| Win + V | Karabiner and Mini | Spotlight Clipboard History. The previous Win + 4 binding is superseded. No custom history database is involved. |

The standard function-key preference is `com.apple.keyboard.fnState`. With it enabled, bare F keys reach applications and Fn invokes the hardware function. If F5 triggers dictation, inspect this preference and the keyboard's hardware mode first. F1, F7, F8 and F9 retain app behavior. F2/F3/F4 in Finder send Return, Cmd + F and Cmd + Shift + G. F3 in Chrome and Safari sends Cmd + G. Safari F5 sends Cmd + R. Chrome F6 sends Cmd + Option + Down and F12 sends Cmd + Option + I. F10 sends Ctrl + F2 for the menu bar and F11 sends Ctrl + Cmd + F for full screen. The last two exclude Rider, VS Code, VS Code Insiders, Xcode and Cursor so their debugging commands remain available.

### Editing and input sources

Karabiner toggles ABC and Persian–ISIRI 2901 with Alt + Shift using the installed layout IDs. Both key orders and both sides are supported. The original modifiers are passed through for chords, and the switch happens on release if no other key intervenes. Disable only **Select the previous input source** in macOS (symbolic hotkey 60). Preserve the next-source entry 61. This is a separate manual step after installing the rule. The installer leaves this preference alone so that another Mac can keep Ctrl + Space until its replacement works. The original attempt wrote string-valued preferences. The verified entry uses a Boolean for `enabled` and integers for the key tuple.

The general editing group maps Ctrl + A/B/C/V/X/I/F/N/S/Z/T/W to the corresponding Command letter. Ctrl + Y emits Cmd + Shift + Z. Ctrl + L is limited to the browser allowlist in the rule, including Chrome, Safari, Firefox, Edge and Brave. Do not add a blanket Ctrl-to-Command modifier swap. It would also change shell signals, IDE chords and system shortcuts.

- The general letter rules exclude terminals, remote desktops, virtual machines, VS Code and Rider. The navigation rules have their own exclusion lists. Inspect each manipulator before assuming that every rule has the same scope.
- Ctrl + Shift + Z has no special Mini handler. Redo is Ctrl + Y. The retired FinderShortcut used a different approach. Preserve each application's own bindings for other combinations.
- Shift + Home/End sends Cmd + Shift + Left/Right. Ctrl + Shift + Home/End sends Cmd + Shift + Up/Down. These select text and must not trigger Win Snap. The plain Home/End group and the Ctrl + Home/End handler are separate. A test of one says nothing about the others.
- In Persian ISIRI 2901, physical Shift + T emits Shift + 7 for the Persian comma. Shift + quote emits Option + quote for a double quote. Both rules have a specific input-source condition. Do not apply these to ABC or every Persian layout.
- Physical key codes and input-source conditions solve different problems. A program may interpret a generated character using the active layout. Test ABC and Persian with Caps Lock off and on. For Home/End, test the actual line direction independently of the keyboard language.
- The current Home/End routing does not inspect the text. A future RTL repair must distinguish logical line boundaries from visual arrow direction, handle mixed text and avoid reading secure fields. The retired implementation used the first strong bidirectional character and bounded AX text ranges. That is historical context, not a feature of the active Mini. Karabiner alone has no caret-line context.
- Ctrl + Shift on the left or right side is a release gesture. Both press orders are valid. Mixed sides, other modifiers and a third key invalidate it. Left requests LTR and right requests RTL. The AppKit commands are sent directly to the target PID to avoid Mission Control. TextEdit supported this in testing. Chrome, Codex and Teams may ignore it. Changing paragraph direction and aligning text are distinct actions. There is no verified universal Office or Teams override.

For Persian typing, distinguish the two custom mappings from existing layout characters. On Persian–ISIRI 2901, Shift + 7 also produces the comma. Shift + S gives ئ as in ریکوئست, Shift + M gives ء, Shift + N gives the combining hamza ٔ and Shift + Space inserts a zero-width non-joiner. The physical quote key is next to Enter. Test the resulting characters in plain text to avoid smart-quote substitution.

## Swift helpers and permissions

Use `python3 install.py` for a dry run. It builds and signs both active helpers and validates their generated LaunchAgents in a temporary directory. It does not install them. `python3 install.py --apply` changes the account's helpers, preferences and Rider settings. Use it for a requested full installation only. Close affected apps first. If multiple Rider profiles exist, supply `--rider` with the full destination profile path. The installer does not install Karabiner rules or VS Code settings.

For a single-helper repair, build only the affected helper in a temporary location. The following example validates Mini without replacing the live executable.

```bash
stage="$(mktemp -d)"
swiftc -O Source/FinderShortcutMini/*.swift -o "$stage/FinderShortcutMini"
codesign --force --sign - --identifier com.local.codex.finder-shortcut-mini "$stage/FinderShortcutMini"
codesign --verify --strict "$stage/FinderShortcutMini"
```

For WindowSwitcher, create a complete `WindowSwitcher.app` with `Contents/Info.plist` from the source directory and `Contents/MacOS/WindowSwitcher` compiled from every Swift file there. Sign and verify the whole bundle. Keep the existing bundle identifier. Do not copy just the executable into a previously signed bundle without updating its signature.

When installation is requested, back up the old binary or bundle and stop the targeted process before replacement. Verify the installed signature and relaunch only the affected service. For an already loaded Mini agent, use `launchctl kickstart -k "gui/$(id -u)/com.local.codex.finder-shortcut-mini"`. For WindowSwitcher, use its Quit menu and `open -g "$HOME/Library/Application Support/Codex/WindowSwitcher/WindowSwitcher.app"`. Check that the old process has exited before relaunching. The legacy FinderShortcut agent should stay disabled.

A rebuild can invalidate previously granted permissions. If the logs indicate a missing grant, reveal the exact installed file using `open -R` and open the relevant pane:

```bash
open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility'
open 'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture'
```

The user must approve the grant. If a stale entry remains enabled but the helper still reports denial, ask the user to remove that entry from the privacy list and add the installed executable or app again. Follow Quit & Reopen if offered. Restart the affected helper and check the new log entries. A previous log line is not evidence of current access.

- **Mini** needs Accessibility for posting input and controlling windows. The editing tap can resume after permission is granted, but clipboard posting may require a restart. Screen Recording is needed for screenshots. Finder automation may be requested for folder links.
- **WindowSwitcher** needs Accessibility to enumerate and activate windows and to run Win Snap. Screen Recording enables live previews. If selection works but only icons appear, inspect the capture grant before changing the preview code.
- **VS Code** may request Automation access to Terminal for the local debug extension. This is separate from the Swift helpers' permissions.

### Where to change behavior

- [Mini entry point](Source/FinderShortcutMini/main.swift) registers the exclusive hotkeys. The [editing tap](Source/FinderShortcutMini/EditingShortcuts.swift) dispatches contextual actions. AutoScroll handles Escape before SpotlightDismissal. Preserve key-down and key-up pairing, repeat suppression and the marker on generated events.
- [ClipboardLauncher](Source/FinderShortcutMini/ClipboardLauncher.swift) uses an asynchronous Spotlight sequence. Do not read the user's clipboard to diagnose history. [SpotlightDismissal](Source/FinderShortcutMini/SpotlightDismissal.swift) distinguishes panels by placeholder rather than entered search text.
- [DockClickToggle](Source/FinderShortcutMini/DockClickToggle.swift) observes clicks without swallowing them. It cancels pending reopen work in [AppSwitchWindowRestorer](Source/FinderShortcutMini/AppSwitchWindowRestorer.swift) when minimizing intentionally. Check both before modifying Dock restoration.
- [WindowSwitcher](Source/WindowSwitcher/main.swift) owns per-window recency, Alt + Tab, previews and activation. Alt release hides the panel before restoration begins. Left-click chooses a card. Middle-click requests the selected window's native close action and can expose a save prompt.
- [SnapTransitions](Source/WindowSwitcher/SnapTransitions.swift) is the pure decision table. [WindowSnap](Source/WindowSwitcher/WindowSnap.swift) handles physical events, target identity, native animation and Accessibility fallback. Keep those responsibilities separate. A pending animation must not overwrite a newer layout.

Test Win Snap with Win held through each sequence. Right, Down, Up, Up should produce right half, lower-right quarter, right half, maximize. Right, Up, Down, Down, Up should produce right half, upper-right quarter, lower-right quarter, minimize, restore to the lower-right quarter. Test the left mirror and a fresh Win press. Check that moving to another window clears the old restore target. Do not confuse maximize with entering a full-screen Space.

## Debugging the custom helpers

### FinderShortcutMini event flow

Start with [main.swift](Source/FinderShortcutMini/main.swift). The accessory app uses Carbon IDs 1, 2 and 3 for Finder, clipboard and screenshots. A failure to register Finder or the clipboard bridge exits the process. A screenshot registration failure is logged separately. Check for duplicate instances, especially the retired agent, before changing key codes. The program retains the Swift objects while the AppKit run loop is active because the C callbacks use unretained context pointers.

[EditingShortcuts.swift](Source/FinderShortcutMini/EditingShortcuts.swift) installs a session event tap. Its callback checks AutoScroll, Spotlight dismissal, direction gestures, Terminal mouse events, Chrome scrolling, Finder links, Terminal paste and then general navigation. A consumed event returns nil. A passed event may already have been rewritten. Preserve this ordering and the matching releases. A timeout or user-input interruption can disable the tap. Clear transient state and enable it again. The installation retry timer runs every three seconds until the tap is available.

| Component | Special cases and checks |
| --- | --- |
| [ClipboardLauncher](Source/FinderShortcutMini/ClipboardLauncher.swift) | Check `CGPreflightPostEventAccess`, then post Cmd + Space. Wait 180 ms, find Spotlight by bundle ID and post Cmd + 4 to that PID with an explicit ASCII digit. Release the in-progress guard after another 200 ms. Repeated activations during that interval are ignored. If only Search opens, check Clipboard History is enabled and whether Spotlight had time to focus. Never broadcast Cmd + 4 into a browser. |
| [SpotlightDismissal](Source/FinderShortcutMini/SpotlightDismissal.swift) | Spotlight can be visible while the previous app remains frontmost. Inspect the first window's search-field placeholder, not the query. Only Applications and Clipboard match. A tagged down/up Escape pair goes to Spotlight, with up to eight attempts 65 ms apart. Stop when the window disappears or the user starts another action. Handle a held key and its release once. If Search remains open, check the localized placeholder and AX hierarchy. |
| [ScreenshotLauncher](Source/FinderShortcutMini/ScreenshotLauncher.swift) | Run `/usr/sbin/screencapture -i -t png` once at a time. Use `~/Pictures/Screenshots` and a timestamp plus a numeric suffix on collision. Only a successful exit and valid image may replace clipboard data. Publish PNG and available TIFF data. The nonactivating thumbnail appears on the pointer's display for seven seconds. Clicking opens the saved file in Preview. Cancelling must preserve the previous clipboard. |
| [AutoScroll](Source/FinderShortcutMini/AutoScroll.swift) | An unmodified middle click starts scrolling only over eligible content in the foreground app. The AX hit test checks ownership, walks up to 18 ancestors within 75 ms and rejects links, buttons, tabs, menus, fields, scroll bars and other controls. Missing accessibility data fails closed. A click-and-release continues scrolling. A drag beyond the dead zone stops on release. Another click, Esc, key input, modifier change, wheel movement or app change stops the mode. |
| [DockClickToggle](Source/FinderShortcutMini/DockClickToggle.swift) | A listen-only tap observes an unmodified single click. Match the Dock application item to a running bundle by identifier and resolved URL. Require the same target at release, less than ten points of motion and less than 700 ms elapsed. Wait 100 ms to minimize or 300 ms to restore. Ignore drags, long presses and other Dock items. |
| [AppSwitchWindowRestorer](Source/FinderShortcutMini/AppSwitchWindowRestorer.swift) | Observe activation through NSWorkspace. Wait 500 ms for the app or Space transition, then recheck the PID. Ignore Spotlight, Apps and nonregular processes. Reopen only when there is no visible layer-zero window of at least 40 × 40 points. An unknown window list is not proof of absence. Throttle repeat requests for the same PID for two seconds. |

**Auto-scroll tuning.** A 60 Hz timer reads the pointer position relative to the anchor. The first 12 points on each axis are neutral. Velocity rises with distance and is capped at 3,200 pixels per second. Use elapsed time capped at 50 ms and retain fractional pixels. This avoids the earlier sluggish or stalled scroll behavior. Post pixel wheel events at the current pointer, not the anchor, and tag them so they do not cancel the mode. Check horizontal motion, diagonal motion, slow movement and a middle click on a link. The indicator ignores mouse input.

**Dock restoration.** On minimize, cancel any pending application reopen and press the native yellow button to preserve the animation. Fall back to AXMinimized. Remember the window only after success. On the next click, allow Dock to restore it first. If still minimized, clear AXMinimized and raise it. Never set its frame to the screen size. A manually restored window invalidates the remembered state. The application-level reopen request can create a new window if the app chooses to do so. Check this path when investigating an unexpected empty Terminal.

**Finder selection.** Ctrl + Shift + L uses Finder's actual selection through AppleScript. It copies file, folder and disk URLs, one per line. It skips items without a usable file URL, never changes selection and does not infer a folder from the front window. With no valid result, keep the previous clipboard. Test a blue-highlighted child folder, a parent folder, multiple folders, a file-only selection, a mixed selection and an empty selection. Ctrl + Shift + T is a Services binding and should use the selected folder. Delete is Forward Delete in Karabiner. It sends Cmd + Backspace only in Finder. Test ordinary Backspace in a rename field separately.

**Apple Terminal.** Ctrl + V invokes Edit > Paste only in Apple Terminal. A plain right-click invokes Edit > Copy only if the focused field has a nonempty selection and the clicked AX element is that field. Otherwise the context menu remains available. Menu titles are English. Confirm that selection and click target match before diagnosing permissions. Preserve Ctrl + C and Ctrl + Z shell behavior. The VS Code integrated terminal has a separate paste binding. Do not copy the Apple Terminal menu logic into other terminal apps.

**Chrome zoom.** Ctrl + wheel is scoped to Chrome, without Shift, Option or Command. Discrete wheel events use the vertical delta. Continuous input accumulates 32 points per step, resets on direction reversal and ignores momentum. Cap each event at three steps. Zoom in uses Cmd + keypad plus, which avoids layout-sensitive Shift synthesis. Zoom out uses Cmd + minus. Test both directions, a small trackpad movement and a direction reversal. The user confirmed both directions and the keyboard zoom shortcuts at that stage. Later Chrome-only rules consumed several physical Win shortcuts, so retest against the current profile. Other apps should keep ordinary scrolling. VS Code uses its own editor zoom option.

### WindowSwitcher internals

The [switcher](Source/WindowSwitcher/main.swift) uses Carbon for Alt + Tab and Alt + Shift + Tab. It uses Accessibility for window control, WindowServer for geometry and display order, and ScreenCaptureKit for images. The panel is custom AppKit UI. It is independent of the macOS app switcher and Spotlight.

1. Enumerate regular apps and skip the helper, terminated processes and windows smaller than 70 × 48 points. Match each AX window to one unused layer-zero server ID with the same PID and a summed frame difference below 70. Prefer an exact title and then the closest geometry. Keep an unmatched window selectable. Use the application name for an empty title.
2. Keep up to 256 recent AX identities. Observe app activation and focused-window changes. A half-second sample covers missing notifications. Reorder only the current enumeration, using visit history first and preserving the fallback order for unvisited windows. Do not key by title. Two windows can share the same title.
3. On the first forward press, select the previously focused window if available. Reverse starts at the end. Additional presses wrap around the same list. A 35 ms timer checks the physical Option flag. It runs while previews are pending, so a quick release can select a window without presenting the grid.
4. Refresh the in-memory cache on focus changes and every 1.5 seconds outside a switching session. Avoid overlapping refreshes. Prioritize the active window and limit capture concurrency to four. Refresh entries on ownership, geometry or title changes when a batch runs. The active image ages out after 1.5 seconds. A minimized window can retain an earlier image.
5. Present cached thumbnails together. When an image is missing, wait at most 150 ms for the batch. A stale completion cannot present a dismissed panel. Use the app icon if a window cannot be captured or identified. A fallback image requires a unique match by PID, similar frame and compatible title. Never show an ambiguous screenshot. Preview contents stay in memory.
6. On release or left-click, hide the panel first, then defer activation by 32 ms. This avoids holding the overlay on screen during a Dock animation. Restore a minimized window, activate its app and raise the selected AX element. Block overlapping activation requests. If the panel lingers, check the order of `hidePanel` and `activateWindow`.
7. Middle-click presses the selected window's native close button. It does not force-quit the app. A 350 ms recheck uses a token to reject an obsolete callback. If the window remains, bring it forward for a possible save prompt. If it disappeared, preserve the selection by AX identity or clamp the index. Close the picker when the final window disappears.
8. A click outside cancels the gesture through `hidePanel`. Session-scoped local and global mouse-down monitors start before previews appear and are removed by `hidePanel`. Local picker events still reach AppKit for card actions. Outside clicks reach their original target. Test that releasing Alt after cancellation does not raise the previous selection and that a fresh Alt + Tab still works. The existing session event tap also handles Escape while Alt is held. It consumes the press, repeats and matching release even after the panel closes. Outside a switching session, Escape still reaches the foreground app.

If only icons appear, inspect Screen Recording. If the list is empty or a window fails to activate, inspect Accessibility and the AX result. A single selected window can fail to raise even with permissions enabled. The native Dock animation and the activation animation through Alt + Tab may differ. The user accepted that difference as long as Dock animation worked.

### Win Snap transition table

The [pure transition table](Source/WindowSwitcher/SnapTransitions.swift) decides the next action. [WindowSnap.swift](Source/WindowSwitcher/WindowSnap.swift) performs it. These are sequential presses while Win remains held. The same geometry can have different next actions depending on how it was reached.

| Phase | Left or Right | Up | Down |
| --- | --- | --- | --- |
| Fresh Win gesture | Requested full-height half | Restore the last eligible window, otherwise maximize | Minimize immediately, including from maximized |
| First Up | Upper quarter on the requested side | Stay maximized and enter normal maximized phase | Minimize |
| First Down | Restore into the requested lower quarter | Restore the saved window | Stay minimized and enter the locked minimized phase |
| Minimized after a second Down or a quarter | Ignore until Up | Restore the saved frame and layout | Stay minimized |
| Ordinary half | Stay on the same side or cross to the other half | Upper quarter | Lower quarter |
| Upper quarter | Same side expands to half. Opposite side keeps the upper row. | Maximize | Lower quarter on the same side |
| Lower quarter | Same side expands to half. Opposite side keeps the lower row. | Half on the same side, with the ascending phase | Minimize |
| Ascending half | Requested half | Maximize | Lower quarter |
| Restored | Use the saved layout for horizontal moves | Lower quarter goes to half. Otherwise maximize. | Minimize again |
| Normal maximized phase | Requested half | No change | Minimize |

- Releasing Win clears the current gesture. A fresh Win + Up from a lower quarter maximizes directly unless there is an eligible restore target. A fresh horizontal gesture selects a full half. An unrelated key, mouse click or Alt + Tab can clear the saved restore candidate. The same held gesture keeps the original target even if minimizing changes focus.
- Key-down applies immediately. Hardware auto-repeat is ignored. Consume the matching key-up even when Win was released first. Do not wait for modifier release to apply the layout. Cmd + F19/F20 are rewritten before the snap check. The editing marker `0x434F444558454449` must remain consistent with Mini.
- Only a focused standard window in a regular app is eligible. Full-screen windows and panels are excluded. Pick the display with the largest overlap. Convert AppKit visibleFrame to top-left AX coordinates, excluding Dock and the menu bar. Split odd dimensions once and use the exact remainder for the second half. Moving to a neighboring monitor with Win + Shift + arrows was deferred.
- Prefer the native Window > Fill or Window > Move & Resize menu action for animation. Localized or unavailable menus require the direct AX path. Track an animation token for each window and recheck after 650 ms. Ignore stale callbacks. If the menu did nothing, use the direct fallback only when the original window is still focused and has not moved.
- Check that both AX size and position are writable. Resize, move and retry once if the app constrained the original resize at its old position. Align the actual dimensions to the right or bottom edge for apps with minimum sizes. A combined frame difference below eight points is treated as unchanged. Keep at most 100 saved frame records.
- Store the intended destination when minimizing during an animation. Allow a 500 ms grace period for the minimized flag to catch up with rapid input. Restore only the last eligible window. A closed or externally restored window invalidates its record. Reevaluate a fresh Up against the focused window if the restore target has gone stale.

## Application-specific maintenance

### Chrome

Use the [Chrome section](README.md#google-chrome) and [menu settings](Settings/preferences/chrome-menu-shortcuts.plist) together. The native menu keys depend on exact English titles, including the ellipsis. Inspect the installed menu before writing an override. A menu change may require reopening Chrome; Karabiner changes usually do not.

For bookmarks, Ctrl + D sends F16 and Ctrl + Shift + D sends F17. Check the menu equivalents after relaunch. A test bookmark must belong to a unique disposable page and be removed afterward. Never remove an existing user bookmark. For reload, Ctrl + R sends F5, while Ctrl + Shift + R and Shift + F5 send the menu's hard-reload chord. Check that the original physical Win + D still shows the desktop.

### VS Code

The [portable keymap](Settings/vscode/keybindings.json) is a Windows-style VS Code keymap with local overrides. Compare it with the active profile before editing. A profile can have its own settings and keybindings. Preserve unrelated user bindings and check the order of competing `when` expressions. Do not copy the full user settings file into Git.

- Ctrl + K then Ctrl + D formats the document. Ctrl + K then Ctrl + C adds line comments. Ctrl + D duplicates lines. Ctrl + Up/Down scrolls the editor without moving the caret, except when an interactive widget owns those keys.
- Ctrl + click uses a device-specific rule on the original Mac's external A4Tech FB10C. Enable event modification for the external mouse only. The built-in trackpad previously lost Tap to click when Karabiner processed its events. Alt + click adds a cursor.
- Ctrl + wheel changes editor text size through `editor.mouseWheelZoom`. The user wants the workbench size unchanged. C# Dev Kit follows the active file through `dotnet.automaticallySyncWithActiveItem`.
- F5 in a focused SQL editor runs `mssql.runQuery` outside notebooks. Without a selection it runs the entire script. Verify the binding without executing a database command. Keep it after the debug bindings. F5 outside SQL starts or continues debugging.
- Ctrl + F12 invokes Go to Implementations. VS Code jumps directly for one result and shows Peek for multiple results. A C# provider can return the interface declaration alongside the implementation. A custom filtering extension was discussed but explicitly deferred. Do not install one without a new request.

**Build and debug are independent.** The [user task](Settings/vscode/tasks.json) calls [dotnet-terminal-build.sh](Settings/vscode/dotnet-terminal-build.sh) for Ctrl + Shift + B. A workspace build task may take precedence. The script expects one root solution or, in its absence, one root project. It forwards the build result and diagnostics back to VS Code. If the Terminal worker is killed before writing its status file, cancel the waiting task.

For F5, the [coreclr example](Settings/vscode/coreclr-example/) prepares Terminal without an extra shell, builds the target project and uses the external console. Match the launch profile, working directory, target DLL and prelaunch task. Confirm the target with `dotnet msbuild path/to/project.csproj -getProperty:TargetPath -property:Configuration=Debug`. In a workspace with explicit launch entries, select the desired configuration in Run and Debug. Selecting a C# Dev Kit startup project alone does not rewrite a fixed DLL path.

[External .NET Terminal](Source/ExternalDotnetTerminal/extension.js) observes external coreclr launches. It matches the program basename in a Terminal title, focuses the window once and tracks the selected tab's tty. The first matching title wins, so same-name concurrent sessions can be ambiguous. It requests a debugger stop when the tty ends. Polling Terminal windows after closure previously caused unwanted shell windows. Check **Output → External .NET Terminal** and verify that no extra shell remains. Reload the extension host after updating the installed extension, with the user's active work protected.

### Rider

The [custom keymap](Settings/rider/keymaps/Visual%20Studio%202026%20Shortcuts.xml) inherits Visual Studio 2022. Check the active profile and inherited shortcuts, including empty action entries that clear inherited bindings. F5 starts or resumes, Shift + F5 stops, Ctrl + Shift + B builds the solution and Ctrl + B builds the current project. Ctrl + Pause can arrive as F15, Pause or Cancel. Karabiner translates all three only in Rider to the chord used by CancelBuildAction. Verify both the keymap and the physical event before changing BetterDisplay. The [Rider table](README.md#jetbrains-rider) lists the exact action IDs.

### Chrome routing and regression checks

The 77-entry Chrome group matches `com.google.Chrome`. Read it alongside the menu plist. Test the original physical key and the final menu action separately. On a localized installation, inspect the titles actually displayed. Preserve unrelated menu overrides.

| Input | Routing and expected result |
| --- | --- |
| Ctrl + T / W / N / F / S / L | New tab, close tab, new window, find, save, focus address bar. Check the general rules as well as Chrome's overrides. |
| Ctrl + Shift + N / T, Ctrl + J | Native menu equivalents for Incognito, reopen closed tab or window and Downloads. Reopen depends on what was closed last. |
| Ctrl + D / Ctrl + Shift + D | F16 / F17 select `Bookmark This Tab…` / `Bookmark All Tabs…`. An earlier diagnostic confirmed key delivery while the menu failed. The user confirmed the bookmark dialog after the menu fix and restart. |
| Ctrl + R / F5 | Normal reload. The native `Reload This Page` menu uses F5. |
| Ctrl + Shift + R / Shift + F5 | Send Ctrl + R for `Force Reload This Page`. Avoid feeding this synthetic chord back into the normal reload rule. |
| Ctrl + 1–8 / 9 | Select a numbered tab or the last tab. Check Win + 1 and Win + 3 separately because they have system functions. |
| Ctrl + H / Ctrl + Shift + B / Ctrl + Shift + O | History via Cmd + Y, bookmarks bar, Bookmark Manager via Cmd + Option + B. |
| Ctrl + P / O / U | Print, open file, view source. Source uses Cmd + Option + U. |
| Ctrl + G / Ctrl + Shift + G | Next and previous match. Preserve physical Win + G for the capture toolbar. |
| Ctrl + Shift + I / J | Developer Tools and JavaScript Console via Cmd + Option + I / J. F12 toggles Developer Tools. |
| Ctrl + Shift + Delete | Both forward Delete and Backspace variants reach the clear browsing data dialog. Verify the dialog only and cancel it. |
| Ctrl + plus / minus / zero | Zoom in, out and reset. Check both the number row and keypad. Verify the two wheel directions independently. |
| Ctrl + click / Ctrl + Shift + click | Cmd + click opens a background tab. Add Shift to switch to it. The mouse must supply events to Karabiner. |
| Alt + ← / → | Back and Forward via Cmd + [ / ]. Ctrl + arrows remain word movement. Win + arrows belong to Snap. |
| Ctrl + Tab / Ctrl + Shift + Tab | Native tab cycling. Test with several tabs in one window. |

Most corresponding physical Cmd shortcuts are suppressed in Chrome. Check the exact rule before treating a missing Cmd action as a regression. The generated shortcuts still need to reach Chrome. Win + D previously showed the desktop when used as a bookmark target. The dedicated function keys avoid that collision. Verify that a real Win + D still shows the desktop. If a menu change needs a restart, protect unsaved forms, private tabs and downloads. An active download previously delayed the restart. Check the user's current approval before quitting.

### VS Code ownership and troubleshooting

With macOS hotkey 60 off, the open editor still did not log Ctrl + Space, even though its bindings already included `editor.action.triggerSuggest`. The exact intercepting layer was not identified. Ctrl + I resolved to `inlineChat.start` in that editor context. The app-scoped Karabiner rule now sends Ctrl + Option + F18 only to `com.microsoft.VSCode`. The portable VS Code keymap duplicates the existing positive Ctrl + Space bindings for that internal chord, with the original context and arguments. Keep the two files in sync. The user verified that physical Ctrl + Space reopens the IntelliSense member list after `Console.` with no edit to the source. When diagnosing input, look for the internal event in **Developer: Toggle Keyboard Shortcuts Troubleshooting**.

The portable keybindings were based on the Windows defaults for VS Code 1.151.1. Inspect the active profile, default bindings, explicit removals and final overrides in that order. Use **Developer: Toggle Keyboard Shortcuts Troubleshooting** to identify the winning command and its context. A historical status snapshot cannot establish the active profile. Compare the installed extensions with their contributions if a shortcut appears to disappear after a restart.

- Ctrl + T searches workspace symbols, Ctrl + W closes an editor, Ctrl + P opens Quick Open, Ctrl + Shift + P opens the Command Palette and Ctrl + Shift + D opens Run and Debug. Ctrl + Y redoes. In the integrated terminal, test Ctrl + V for paste and Ctrl + Shift + C for copy separately from the editor and Apple Terminal.
- Test both chords beginning with Ctrl + K after releasing the first chord. Check format with a registered formatter and comments in a language supporting line comments. Test duplication with and without a selection. Compare the caret before and after Ctrl + Up/Down in a long file. A suggestion list or another widget can consume the arrow keys.
- The local mouse rule matches `com.microsoft.VSCode` and A4Tech FB10C vendor 2522, product 41040. Check the physical device in EventViewer before adapting this rule to another Mac. Keep event modification disabled for the built-in trackpad. Enabling it caused tap-to-click to fail. Test Ctrl + left-click on a resolvable symbol and Alt + click for a second caret. Check `editor.multiCursorModifier` and `editor.mouseWheelZoom` before changing the device mapping.
- C# Dev Kit supplies Solution Explorer and active-file tracking. The Microsoft C# extension and ReSharper can contribute navigation and debugging. GitLens can add authors and change history above methods. Identify the provider before changing CodeLens. A third-party Solution Explorer was discussed as an alternative. Preserve the active explorer and theme unless asked to change them.
- For Ctrl + F12, distinguish the number of returned locations from the number of concrete method bodies. In the CPR example, `IAuthService.GetCurrentUserId` in `IProviderService.cs` appeared alongside `AspNetAuthService.cs`. A declaration plus a body produces two results. Check project loading and diagnostics first. The user deferred filtering. If requested later, preserve distinct overloads, explicit implementations, partial declarations and multiple concrete matches. Test a single body, multiple bodies, an interface with a default body and zero results.
- F5 depends on focus. Inspect the SQL rule and its order with MSSQL installed. A selection narrows execution. An empty selection can execute the entire file. Check the command resolution without running SQL. Compare the focused editor, notebook, terminal, inactive debugger and paused debugger contexts.

The Windows keymap also provides Ctrl + Shift + T to reopen an editor, Ctrl + N for an untitled file, Ctrl + O to open a file, Ctrl + S to save, Ctrl + B to toggle the sidebar and Ctrl + I for suggestions. Ctrl + F searches the editor and Ctrl + Shift + F searches across files. Ctrl + / toggles comments. F12 goes to the definition. F9 toggles a breakpoint and Shift + F5 stops debugging. Ctrl + backtick toggles the integrated terminal and Ctrl + Shift + backtick creates one. For a terminal paste failure, check the [terminal settings](Settings/vscode/terminal-settings.json) and the winning command in the focused terminal.

The local editor settings use `editor.multiCursorModifier` set to `alt`, `editor.mouseWheelZoom` and `dotnet.automaticallySyncWithActiveItem` set to true, `csharp.debug.console` set to `externalTerminal` and `terminal.external.osxExec` set to `Terminal.app`. Merge individual settings into the active profile. Check the workspace overrides and the launch entry's explicit console before changing the user settings.

### External .NET Terminal lifecycle

1. A build launched with Ctrl + Shift + B uses a separate task. Inspect the default workspace task before the user task. The script starts a temporary `.command` worker through `open -a Terminal` and its `--run` branch. The worker tees diagnostics and records the build command's `PIPESTATUS[0]`. The 30-second limit covers startup. A worker killed before writing status can leave the task awaiting completion. Cancel the waiting task and inspect its output before retrying.
2. F5 uses the selected launch configuration and its matching prelaunch task. On a cold start the preparation step uses AppleScript `launch` and a short wait before building. Opening Terminal normally can create an extra login shell. A second source of unwanted shells was repeated AppleScript window lookup after the debug window closed. Both changes were tested together. Their individual effects were not isolated.
3. The extension registers a `coreclr` tracker for `launch` with `externalTerminal` and a program path. Attach, integrated console and unrelated debuggers are outside its scope. Either a `runInTerminal` request or a `process` event can start tracking. Deduplicate by session ID because both can arrive.
4. Poll for the program basename in Terminal window titles every 250 ms for up to 15 seconds. AppleScript calls have a four-second timeout. The first matching window is unminimized and raised once. The selected tab supplies the tty. A custom title, delayed start or identical basename can prevent a match or select the wrong tab. Avoid concurrent tests with identical titles.
5. After a match, validate the `/dev/ttys` identifier and check device existence and processes with `ps` every 700 ms. A shell that survives the debuggee still owns the tty. A missing device or empty process list indicates the terminal session ended. Recheck the session ID after the asynchronous query before requesting a stop. A completed session or a missing initial match requires no stop.
6. Verify cold and warm starts with a disposable console app. Check foreground placement, closing the debug tab, stopping from VS Code, a failed build and an unrelated Terminal window left open. Check the extension output for a focus event and session termination. If a blank shell appears, record whether it existed before launch. Avoid terminating unrelated Terminal processes.

### Local project context from this session

The following observations explain previous debugging reports. They are local workspace examples. Keep project files, credential values and runtime logs outside this repository.

- With no selected launch entry, F5 offered a debugger picker including ReSharper. An explicit `.vscode/launch.json` resolved the startup choice. In **Run and Debug**, use the dropdown beside the green start button. C# Dev Kit's startup project selection applies to its dynamic configurations. A fixed `program` still points to its configured DLL.
- DomesticFlight used one explicit launch. CPR had 14 entries for the API, MessageHost and 12 providers. The API was the default. Check the chosen entry, its local project path, its matching launch profile and the DLL produced by the prelaunch task. Local `.vscode` files may be ignored by Git. Check the actual workspace before recreating them.
- The user chose the same local User Secrets store for the two CPR services as for DomesticFlight. Check the Development environment, `DOTNET_USER_SECRETS` and configuration provider order. A profile name alone does not establish which values were loaded. Inspect key presence and effective source without printing values.
- The RabbitMQ exception contained `AuthenticationFailureException` and `ACCESS_REFUSED` under `BrokerUnreachableException`. The broker had responded. Check the effective local Docker broker on port 5672, the selected virtual host and both `RabbitMQ` and `IndraRabbitMqSettings` sections. Four connection probes succeeded after the local adjustment. That evidence covers the probes only. Avoid changing shared broker settings or publishing credentials.

### Rider action ownership

Use the active keymap and **Find Actions by Shortcut** to inspect inherited bindings and explicit removals. Check the Run and Debug menus after a reload. The keymap contains these groups.

| Area | Bindings |
| --- | --- |
| Build | Ctrl + Shift + B builds the solution. Ctrl + B builds the current project. Ctrl + Pause or Break cancels the build. |
| Session | F5 starts or resumes according to debugger state. Ctrl + F5 runs without debugging. Shift + F5 stops. Ctrl + Shift + F5 reruns. Ctrl + Alt + Break pauses. |
| Stepping | F10 steps over, F11 steps into, Shift + F11 steps out and Ctrl + F10 runs to the cursor. |
| Breakpoints and evaluation | F9 toggles a line breakpoint. Ctrl + Alt + B lists breakpoints. Shift + F9 and Ctrl + Alt + Q evaluate. Ctrl + Alt + P attaches to a process. |
| Editing | Ctrl + Right moves to the next word. Ctrl + /, Ctrl + Alt + /, Ctrl + Alt + Num / and Ctrl + K followed by C, Ctrl + C, Ctrl + / or Ctrl + U toggle line comments. |
| Bookmarks | Ctrl + K followed by W or Ctrl + W opens Bookmarks. Release the first chord before pressing the second. |

Ctrl + Shift + P was released from Pause. Empty entries for BuildProject and RunAnything clear inherited shortcuts. In the earlier BetterDisplay conflict, the physical key reached macOS as F15. Inspect EventViewer with Rider focused and verify the resulting Ctrl + Alt + Shift + F7. Testing while EventViewer itself has focus bypasses the Rider condition. Test cancellation on a disposable build and distinguish it from stopping a debug session. The user confirmed the Rider action after the focus issue was resolved.

The inherited Visual Studio 2022 bindings include F12 for definition, Ctrl + T for Search Everywhere, Ctrl + Q for Find Action and Ctrl + P for Print. Compare the active Rider keymap with VS Code before diagnosing a different action for the same key. Ctrl + B builds the current Rider project and toggles the VS Code sidebar. Ctrl + T searches symbols in VS Code and opens a tab in Chrome.

### OBS screen and system audio

Install OBS Studio before enabling the [optional launcher](Settings/reference/obs-launch.json). Win + Shift + G only opens or focuses the app. Use **Start Recording** explicitly. The launcher owns the physical Finder chord for Go to Folder, which remains available through F4. Win + G continues to open macOS Screenshot.

Use a display source of type **macOS Screen Capture** (`screen_capture`) and verify its audio meter with a generated tone. One source supplies both picture and system audio. Keep the mic disabled for desktop-only audio and avoid adding a duplicate system-audio source. The original Mac saves Hybrid MP4 to `~/Movies/Screen Recordings` from the **Screen and System Audio** profile at 1080p and 30 fps. Select the destination display manually on another Mac because display IDs are machine-specific.

OBS may appear in the system permissions list while its switch is still off. Verify the switch under **Screen & System Audio Recording** and reopen OBS if requested. Check that the newest OBS log says screen capture permission was granted. Verify the video and non-silent audio tracks in a local test using a disposable visual pattern and a generated tone. Keep recordings and OBS user profiles out of Git.

## Verification and publication

Before handing off, run the checks relevant to the edited components. Use disposable fixtures and avoid unnecessary application restarts. A documentation-only edit needs link and diff checks, not a live reinstall.

```bash
git diff --check
git diff --cached --check
node --check Source/ExternalDotnetTerminal/extension.js
bash -n Settings/vscode/dotnet-terminal-build.sh
plutil -lint Settings/preferences/chrome-menu-shortcuts.plist
python3 install.py
```

For a live change, verify the installed file, running process or selected profile, the intended action and a neighboring shortcut that could regress. Report the difference between a static check, a synthetic event, a physical key test and a user-confirmed result. Record any remaining permission issue or untested case. A pre-existing optional-cast warning in DockClickToggle can appear during compilation.

Update the English and Persian user-facing tables when behavior changes. Update the maintenance guide and source comments when routing changes. Preserve historical notes in Mac-Shortcuts.md and label obsolete behavior clearly. Keep backup counts and paths accurate, and never describe the historical ZIP as a current snapshot.

When the user requests publication, inspect the staged diff and check for local credentials and generated files. The original remote is `git@github.com:meysambagheri96/shortcuts.git` on `main`. Verify the actual remote and branch first. Use the user's configured Git authentication and normal host verification. Do not force-push. After pushing, compare `git rev-parse HEAD origin/main` and check `git status -sb`. Report the commit ID, publication result, any omitted local files and the remaining verification gap.
