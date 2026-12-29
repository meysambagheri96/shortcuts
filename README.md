# Windows-style shortcuts for macOS

[Persian guide](README.txt) · [Shortcut configuration](Settings/karabiner/shortcuts.json) · [Installation](#installation)

Use **Alt + Tab** to switch between individual windows, **Win + arrow keys** to arrange them, and **Ctrl** for common editing commands. Two Swift tools handle window management and desktop actions. Karabiner-Elements handles physical key mappings.

On a Windows keyboard, **Win** means macOS **Command (⌘)** and **Alt** means **Option (⌥)**. On an Apple keyboard, use Command and Option directly. The examples below use Windows key names.

## WindowSwitcher

[Swift source](Source/WindowSwitcher/main.swift) · [Window sizing](Source/WindowSwitcher/WindowSnap.swift) · [Transition rules](Source/WindowSwitcher/SnapTransitions.swift)

### Alt + Tab

![Illustration of the window picker with four previews and the previous window highlighted](docs/images/window-switcher.png)

*Illustration with sample windows. The live picker uses thumbnails of your open windows.*

Press **Alt + Tab** to select the previous window. Hold Alt to keep the picker open. Windows appear in order of most recent use, including separate windows of the same app. For example, two Chrome windows get two cards. Tabs inside one window share a card.

| Input | Result |
| --- | --- |
| Tab while holding Alt | Select the next window |
| Shift + Tab while holding Alt | Move backward |
| Release Alt | Dismiss the picker immediately and activate the selection |
| Esc while holding Alt | Dismiss the picker without activating the highlighted window |
| Left-click a card | Activate that window immediately |
| Click outside the picker | Dismiss it without activating the highlighted window. The click still reaches the item under the pointer. |
| Middle-click a card | Request a normal window close, allowing the app to prompt for unsaved work |

After either cancellation, releasing Alt leaves the highlighted window unselected.

WindowSwitcher prepares thumbnails in advance and refreshes the active preview about every 1.5 seconds. It uses ScreenCaptureKit for previews and Accessibility for window selection, restoration and closing. A window may lack a preview if capture is unavailable. The picker disappears before a minimized window finishes its Dock animation.

### Win Snap

![Diagram of the two halves, four corners, maximize and minimize](docs/images/window-snap.png)

*The blue area shows the resulting window position. Hold Win while pressing the arrows in sequence.*

WindowSwitcher resizes the focused standard window on its current display. It uses the available desktop area and native macOS tiling animations where supported. Maximize fills the work area without entering a full-screen Space. Each key press takes effect immediately.

| Shortcut | Result |
| --- | --- |
| Win + ← / → | Left or right half |
| Win + ↑ | Maximize, or restore the last window minimized by Win + ↓ |
| Win + ↓ | Minimize to the Dock, including from maximized |
| Win + ↑ then ← / → | Upper-left or upper-right quarter |
| Win + ↓ then ← / → | Lower-left or lower-right quarter |
| Ctrl + Win + ← / → | Switch Spaces using Mission Control |
| Win + D | Show the desktop. Press again to bring windows back |

**Keep Win held for a sequence.** The current position determines the next step.

- **→, ↓, ↑, ↑** moves through the right half, lower-right quarter, right half and maximized.
- **→, ↑, ↓, ↓, ↑** moves through the right half, upper-right quarter, lower-right quarter, minimized and restored to the lower-right quarter.
- From a quarter, press the opposite horizontal arrow to move across at the same height. Press the same horizontal arrow to fill that side vertically.
- Release Win to start a new sequence. If you select another window after minimizing, Win + ↑ acts on the newly focused window.

## FinderShortcutMini

[Swift source](Source/FinderShortcutMini/main.swift) · [Editing and mouse behavior](Source/FinderShortcutMini/EditingShortcuts.swift) · [Auto-scroll](Source/FinderShortcutMini/AutoScroll.swift)

| Input | Action |
| --- | --- |
| Win + E | Open your Home folder in Finder |
| Ctrl + Shift + L in Finder | Copy the selected files’ and folders’ `file://` URLs, one per line, without changing the selection |
| Win + V | Open Spotlight Clipboard History. Enable Clipboard History in Spotlight first |
| Ctrl + V | Paste, including in Apple Terminal |
| Ctrl + Backspace / Delete | Delete the previous / next word |
| Ctrl + Home / End | Move to the start / end of the document |
| Left or right Ctrl + Shift, then release both | Set paragraph direction to left-to-right or right-to-left in supported editors |
| Ctrl + mouse wheel in Chrome | Zoom in or out |
| Right-click selected text in Apple Terminal | Copy the selection. With no selection, open the context menu |
| Click the active app’s Dock icon | Minimize its window. Click again to restore the previous size |
| Win + Tab | Use the macOS app switcher and restore a minimized window when needed |

Direction controls depend on editor support. TextEdit supports them, while Chrome and Codex may ignore them.

**Auto-scroll.** Middle-click on scrollable content, release the wheel and move the pointer. Move farther from the marker to scroll faster, vertically or horizontally. Return to the marker to pause. Click again, press Esc or turn the wheel to stop. If you hold the wheel while moving, releasing it stops the scroll. The helper uses Accessibility to identify content and leaves links, buttons and toolbars to the app. Support varies by application.

## Keyboard overrides

[Configuration notes for maintainers](Settings/README.md) explain the rule order, app exceptions and dependencies between tools.

[Karabiner rules](Settings/karabiner/shortcuts.json) · [Native macOS bindings](Settings/preferences/custom-native-hotkeys.plist)

The Karabiner rules requiring Ctrl also accept Caps Lock. Karabiner translates the **physical Ctrl shortcut** into the corresponding macOS command. Command shortcuts remain available except for the overrides in this guide. The general mappings exclude terminals, Rider and VS Code so their own keymaps can handle those commands.

| Press | Action |
| --- | --- |
| Ctrl + A / C / X / V | Select all / copy / cut / paste |
| Ctrl + B / I | Bold / italic |
| Ctrl + F / N / S | Find / new / save |
| Ctrl + Z / Y | Undo / redo. Redo sends Cmd + Shift + Z |
| Ctrl + T / W | New tab / close |
| Ctrl + L | Focus the address bar in supported browsers |
| Ctrl + ← / → | Move to the previous or next word in editable text across macOS |
| Ctrl + Shift + ← / → | Select by word |
| Home / End | Move to the start / end of the line |
| Shift + Home / End | Select to the beginning / end of the line |
| Ctrl + Shift + Home / End | Select to the beginning / end of the document |
| Alt + F4 | Request a normal app quit using Cmd + Q |
| Win + L | Lock the screen using Ctrl + Cmd + Q |

**Home / End** use Karabiner and WindowSwitcher. Karabiner sends Cmd + F19 / F20, which WindowSwitcher translates to Cmd + ← / → before Win Snap handles physical Win + arrows. **Known limitation:** Home and End can act in reverse on Persian lines because the mapping uses fixed arrow directions. Outside text fields, the app may navigate or scroll. Apple Terminal uses Ctrl + A / E. VS Code and Rider use their own keymaps. Replace the old Selection and word navigation rule when upgrading.

**Ctrl + ← / →** works across macOS. Karabiner sends Option + ← / → in general apps. Terminal uses shell commands, and Rider and VS Code use their own keymaps.

The physical **Win + V** works with Caps Lock on or off and goes through a dedicated F18 combination to FinderShortcutMini. This keeps the Cmd + V generated by Ctrl + V available for Paste. Mini leaves Ctrl + Shift + Z to the application.

### macOS

F1–F12 act as standard function keys. Hold Fn for the keyboard’s system functions, such as dictation on F5. The installer enables this setting for the current macOS account.

| Shortcut | Action |
| --- | --- |
| Win + 1 | Show Apps |
| Esc in Apps or Clipboard History | Close the entire Spotlight panel in one press |
| Win + 3 | Select a region and copy it to the clipboard |
| **Win + Shift + 3** | Select a region, copy it immediately, save it in `~/Pictures/Screenshots` and click the preview to edit it |
| Print Screen | Copy the whole screen |
| Win + Print Screen | Save the whole screen in `~/Pictures/Screenshots` |
| Win + Space | Open Spotlight |
| Win + G | Open the native capture and recording toolbar |
| Win + Shift + G | Open or focus OBS Studio. Start recording from its controls. |

### Record the screen with system audio

Install OBS Studio and enable the [optional Karabiner rule](Settings/reference/obs-launch.json) above the Chrome group. In macOS **Privacy & Security → Screen & System Audio Recording**, enable OBS and reopen it if prompted. Add **macOS Screen Capture** to an OBS scene, choose **Display Capture**, and select the display. This source supplies both the picture and desktop audio. Use **Start Recording** and **Stop Recording** in OBS. Disable unused microphone inputs for a desktop-audio-only recording.

The original Mac uses the **Screen and System Audio** profile at 1920 × 1080 and 30 fps. It saves Hybrid MP4 recordings to `~/Movies/Screen Recordings`. Use F4 for **Go to Folder** in Finder after enabling the OBS shortcut.

### Function keys

Karabiner maps these unmodified keys. F10 and F11 keep their app-specific behavior in Rider, VS Code, VS Code Insiders, Xcode and Cursor.

| Key | App | Action | Sent by Karabiner |
| --- | --- | --- | --- |
| F2 | Finder | Rename the selected item | Return |
| F3 | Finder | Search files | Cmd + F |
| F4 | Finder | Open Go to Folder to enter a path | Cmd + Shift + G |
| F3 | Chrome, Safari | Find the next match | Cmd + G |
| F5 | Safari | Reload the page | Cmd + R |
| F6 | Chrome | Cycle focus through toolbars and dialogs | Cmd + Option + ↓ |
| F10 | macOS | Focus the menu bar | Ctrl + F2 |
| F11 | Supported apps | Toggle full screen | Ctrl + Cmd + F |
| F12 | Chrome | Toggle Developer Tools | Cmd + Option + I |

Chrome uses its menu shortcut for F5 and its built-in F7 for caret browsing. F1, F7, F8 and F9 remain app-specific.

### Finder

| Shortcut | Action |
| --- | --- |
| Delete | Move selected files and folders to Trash (Cmd + Backspace) |
| Ctrl + Shift + L | Copy the selected files’ and folders’ `file://` URLs without changing the selection |
| Ctrl + Shift + T | Open Terminal in the selected folder through the macOS service |
| Win + E | Open Home in Finder |

**If Win + Shift + 3 lets you select a region but produces no image**, check **System Settings → Privacy & Security → Screen & System Audio Recording** for FinderShortcutMini. After a rebuild, remove the old entry and add the installed executable at `~/Library/Application Support/Codex/FinderShortcutMini/FinderShortcutMini`. Choose **Quit & Reopen** if prompted. Accessibility alone does not grant screen capture.

### Google Chrome

Karabiner applies the Chrome-only group first. It maps physical Ctrl shortcuts to Chrome commands and blocks the corresponding physical Win shortcuts. Link clicks require a mouse enabled in Karabiner. For bookmarks, Karabiner sends F16 or F17 to the Chrome menu so Win + D can still show the desktop. Restart Chrome after installing the menu settings. The [Chrome menu settings](Settings/preferences/chrome-menu-shortcuts.plist) provide downloads, reload, Incognito and reopening closed tabs or windows. FinderShortcutMini handles zoom. Tab cycling is built into Chrome.

| Shortcut | Action |
| --- | --- |
| `Ctrl + T` | Open a tab |
| `Ctrl + W` | Close the current tab |
| `Ctrl + N` | Open a window |
| `Ctrl + F` | Find on the page |
| `Ctrl + L` | Focus the address bar |
| `Ctrl + J` | Open Downloads |
| `Ctrl + R` | Reload normally |
| `Ctrl + Shift + R` / `Shift + F5` | Reload without using cached content |
| `Ctrl + D` / `Ctrl + Shift + D` | Bookmark this tab / all tabs |
| `Ctrl + Shift + B` / `Ctrl + Shift + O` | Toggle bookmarks bar / open Bookmark Manager |
| `Ctrl + H` | Open history |
| `Ctrl + 1–8` / `Ctrl + 9` | Select a numbered tab / last tab |
| `Ctrl + Shift + W` | Close the current window |
| `Ctrl + P` / `Ctrl + O` | Print / open a file |
| `Ctrl + U` | View source |
| `Ctrl + G` / `Ctrl + Shift + G` | Find next / previous |
| `Ctrl + Shift + I` / `Ctrl + Shift + J` | Developer Tools / JavaScript Console |
| `Ctrl + Shift + Delete` | Open Delete Browsing Data |
| `Ctrl + +` / `Ctrl + −` / `Ctrl + 0` | Zoom in / out / reset |
| `Ctrl + Click` / `Ctrl + Shift + Click` | Open link in a background tab / switch to the new tab |
| `F5` | Reload normally |
| `Ctrl + Shift + N` | Open an Incognito window |
| `Ctrl + Shift + T` | Reopen the last closed tab or window |
| `Ctrl + mouse wheel` | Zoom in or out |
| `Alt + ← / →` | Previous / next page in the current tab (Cmd + [ / ]) |
| `Ctrl + ← / →` | Move by word in editable text |
| `Ctrl + Tab` | Next tab |
| `Ctrl + Shift + Tab` | Previous tab |

### Apple Terminal

Karabiner handles navigation. FinderShortcutMini handles paste and right-click copy. Ctrl + C keeps its original shell behavior.

| Shortcut | Action |
| --- | --- |
| `Home / End` | Move to the start / end of the command line |
| `Ctrl + ← / →` | Move by word in zsh with Escape then B / F |
| `Ctrl + V` | Paste |
| `Right-click` | Copy selected text. With no selection, open the context menu |
| `Ctrl + C` | Interrupt a running command |

### Visual Studio Code

The [Windows keymap](Settings/vscode/keybindings.json) from VS Code 1.151.1 defines these common bindings. The [terminal settings](Settings/vscode/terminal-settings.json) route paste to VS Code when the integrated terminal has focus.

| Shortcut | Action |
| --- | --- |
| `Ctrl + T` | Search workspace symbols |
| `Ctrl + Space` | Open IntelliSense at the caret. For example, after `Console.` it reopens the list of members. |
| `Ctrl + P` | Open a file by name |
| `Ctrl + Shift + P` | Open the Command Palette |
| `Ctrl + W` | Close the active editor |
| `Ctrl + Shift + T` | Reopen a closed editor |
| `Ctrl + N` | Create an untitled file |
| `Ctrl + O` | Open a file |
| `Ctrl + S` | Save the current file |
| `Ctrl + B` | Toggle the sidebar |
| `Ctrl + I` | Trigger suggestions in the editor |
| `Ctrl + F` | Find in the editor |
| `Ctrl + Shift + F` | Search across files |
| `Ctrl + /` | Toggle line comments |
| `Ctrl + K → Ctrl + D` | Format document |
| `Ctrl + K → Ctrl + C` | Add line comments |
| `Ctrl + D` | Duplicate the current line or selected lines below |
| `Ctrl + ↑ / ↓` | Scroll one line without moving the caret |
| `Ctrl + ←` | Move one word left |
| `Ctrl + →` | Move one word right |
| `F12` | Go to definition |
| `Ctrl + Click` | Go to definition with the external A4Tech FB10C mouse |
| `Ctrl + Mouse wheel` | Zoom the editor text only |
| `Ctrl + Shift + B` | Build .NET in macOS Terminal with the custom user task |
| `F5` in a SQL editor | Run the selected text with MSSQL. **With no selection, F5 runs the entire script.** |
| `F5` outside SQL | Start debugging or continue a paused session |
| `Shift + F5` | Stop debugging |
| `F9` | Toggle a breakpoint |
| ``Ctrl + ` `` | Toggle the integrated terminal |
| ``Ctrl + Shift + ` `` | Create a terminal |
| `Ctrl + V` | Paste in the integrated terminal |
| `Ctrl + Shift + C` | Copy the terminal selection |

#### VS Code setup on this Mac

The following settings are local additions to the portable keymap. Merge them into your user settings with C# Dev Kit, C# and MSSQL installed.

```json
{
  "editor.multiCursorModifier": "alt",
  "editor.mouseWheelZoom": true,
  "dotnet.automaticallySyncWithActiveItem": true,
  "csharp.debug.console": "externalTerminal",
  "terminal.external.osxExec": "Terminal.app"
}
```

Solution Explorer follows the active file in the loaded solution. For Ctrl + Click, enable **Modify events** for the external mouse in Karabiner and leave the built-in trackpad disabled there. In VS Code only (bundle ID `com.microsoft.VSCode`), restrict the rule to the mouse (vendor ID 2522, product ID 41040) and map Control + button1 to Command + button1. Alt + Click adds a cursor.

The supplied keymap already includes this SQL entry. When merging manually, keep it after the debug bindings so it takes precedence only while the SQL editor has focus.

```json
{
  "key": "f5",
  "command": "mssql.runQuery",
  "when": "editorTextFocus && editorLangId == 'sql' && !notebookEditorFocused"
}
```

#### External .NET Terminal on macOS

Copy the [extension source](Source/ExternalDotnetTerminal/) into the local VS Code extensions folder. Reload the VS Code window and allow VS Code to control Terminal if macOS asks.

```bash
mkdir -p "$HOME/.vscode/extensions/local.dotnet-terminal-focus-1.0.0"
cp Source/ExternalDotnetTerminal/{package.json,extension.js} "$HOME/.vscode/extensions/local.dotnet-terminal-focus-1.0.0/"
```

With a `coreclr` launch and `"console": "externalTerminal"`, VS Code starts the program. The extension searches for a Terminal window whose title contains the program filename for up to 15 seconds. It brings that window forward once and checks its macOS terminal session every 700 ms. Closing the window and confirming **Terminate** ends the session and requests a stop for that debugger. See **Output → External .NET Terminal** for diagnostics.

For a web API, merge the [example launch and build tasks](Settings/vscode/coreclr-example/) into the project's `.vscode` directory. Replace `MyApp`, `net10.0` and the launch profile name with the actual values. Keep project-specific environment variables in the local launch profile. The prelaunch task starts Terminal without a shell window if needed, then builds the API. Select the new configuration in **Run and Debug** and press F5. Check that closing the API window leaves no extra shell.

For **Ctrl + Shift + B**, copy [dotnet-terminal-build.sh](Settings/vscode/dotnet-terminal-build.sh) to the VS Code User directory and merge the [user task](Settings/vscode/tasks.json) into its `tasks.json`. This builds one root solution or, if absent, one root project and reports errors to Problems. A workspace default build task can take precedence. Choose **Tasks: Run Task → Build .NET in macOS Terminal** to run it explicitly.

### JetBrains Rider

The [Visual Studio 2026 Shortcuts keymap](Settings/rider/keymaps/Visual%20Studio%202026%20Shortcuts.xml) extends Visual Studio 2022. The table lists every explicit binding. For a sequence such as Ctrl + K → W, press Ctrl + K, release it, then press W.

| Shortcut | Action | Action ID |
| --- | --- | --- |
| `Ctrl + Shift + B` | Build the solution | `BuildWholeSolutionAction` |
| `Ctrl + B` | Build the current project | `BuildCurrentProject` |
| `Ctrl + Pause, Ctrl + Break, Ctrl + Alt + Shift + F7` | Cancel the build | `CancelBuildAction` |
| `F5` | Start debugging | `Debug` |
| `F5` | Resume a paused session | `Resume` |
| `Ctrl + F5` | Run without debugging | `Run` |
| `Shift + F5` | Stop debugging | `Stop` |
| `Ctrl + Shift + F5` | Restart the run configuration | `Rerun` |
| `Ctrl + Alt + Break` | Pause debugging | `Pause` |
| `F10` | Step over | `StepOver` |
| `F11` | Step into | `StepInto` |
| `Shift + F11` | Step out | `StepOut` |
| `Ctrl + F10` | Run to cursor | `RunToCursor` |
| `F9` | Toggle a line breakpoint | `ToggleLineBreakpoint` |
| `Ctrl + Alt + B` | View breakpoints | `ViewBreakpoints` |
| `Shift + F9, Ctrl + Alt + Q` | Evaluate an expression | `EvaluateExpression` |
| `Ctrl + Alt + P` | Attach the debugger to a process | `XDebugger.AttachToProcess` |
| `Ctrl + →` | Move to the next word | `EditorNextWord` |
| `Ctrl + /, Ctrl + Alt + /, Ctrl + Alt + Num /, Ctrl + K → C, Ctrl + K → Ctrl + C, Ctrl + K → Ctrl + /, Ctrl + K → Ctrl + U` | Toggle line comments | `CommentByLineComment` |
| `Ctrl + K → W, Ctrl + K → Ctrl + W` | Open Bookmarks | `ActivateBookmarksToolWindow` |

**Cancel a build.** Press Ctrl + Pause while Rider is active. Karabiner sends Ctrl + Alt + Shift + F7 for Ctrl + Pause, Ctrl + Break or Ctrl + F15. The physical Pause key can reach macOS as F15. This mapping avoids the BetterDisplay shortcut.

**Released bindings.** Ctrl + Shift + P was removed from Pause. The local keymap clears the inherited shortcuts for BuildProject and RunAnything.

**Inherited from Visual Studio 2022**

| Shortcut | Action |
| --- | --- |
| `F12` | Go to definition |
| `Ctrl + T` | Search Everywhere |
| `Ctrl + Q` | Find Action |
| `Ctrl + P` | Print |

### Switch keyboard language

Tap and release **Alt + Shift** by itself to switch between **ABC** and **Persian–ISIRI 2901**. A third key cancels the language switch, so shortcuts such as Alt + Shift + F can still run. Enable the language-switching rule in Karabiner after adding both layouts. Then go to **System Settings → Keyboard → Keyboard Shortcuts → Input Sources** and turn off **Select the previous input source** to free Ctrl + Space. Keep **Select next source in Input menu** as configured.

### Persian keyboard

With **Persian–ISIRI 2901**, use the physical keys shown below. Karabiner applies the comma and double-quote overrides only to this layout.

| Shortcut | Character |
| --- | --- |
| Shift + T or Shift + 7 | Persian comma `،` |
| Shift + ' (next to Enter) | Straight double quote `"` |
| Shift + S | `ئ` as in ریکوئست |
| Shift + M | `ء` |
| Shift + N | Combining hamza `ٔ` |
| Shift + Space | Zero-width non-joiner |

## Installation

This setup was tested on macOS 26 on Apple silicon. WindowSwitcher requires macOS 15 or later. Use a regular logged-in account. The installer rebuilds the helpers from Swift source and signs them locally.

1. Install Xcode Command Line Tools with `xcode-select --install` if needed. Check `python3 --version` and install [Karabiner-Elements](https://karabiner-elements.pqrs.org/). Complete its setup and enable the keyboard you use.
2. Clone the repository and run the build check. This checks compilation, signatures and LaunchAgent files without installing anything.

   ```bash
   git clone https://github.com/meysambagheri96/shortcuts.git "$HOME/Documents/Shortcuts"
   cd "$HOME/Documents/Shortcuts"
   python3 install.py
   ```

3. Save your work and quit Chrome, Rider and any running copies of the helpers. Run the installer from the repository root.

   ```bash
   python3 install.py --apply
   ```

   The installer backs up destination files and preferences under `Backups/YYYY-MM-DD_HH-MM-SS`, installs WindowSwitcher and FinderShortcutMini, registers both LaunchAgents and applies native macOS, Chrome and available Rider settings. If several Rider profiles exist, pass `--rider` with the full path of the intended profile. The original FinderShortcut is retained for recovery and should stay disabled.

4. In **System Settings → Privacy & Security**, grant both helpers **Accessibility** and **Screen & System Audio Recording**. Allow Finder automation for Mini if prompted. Reopen the helpers if macOS asks. They start automatically at login. If a rebuilt version loses access, remove its old entry and add the installed copy again.
5. **Install the Karabiner rules separately.** Back up `~/.config/karabiner/karabiner.json`. Copy the portable rules into Karabiner’s import directory.

   ```bash
   mkdir -p "$HOME/.config/karabiner/assets/complex_modifications"
   cp Settings/karabiner/shortcuts.json "$HOME/.config/karabiner/assets/complex_modifications/shortcuts.json"
   ```

   Open **Karabiner-Elements → Complex Modifications → Add predefined rule** and enable the twelve groups in the active profile once. Remove conflicting duplicates. The full `Settings/karabiner/karabiner.json` is a reference snapshot with device-specific settings.
6. **Configure VS Code separately.** Back up `~/Library/Application Support/Code/User/keybindings.json` and `settings.json` if present. Copy `Settings/vscode/keybindings.json` into that directory, merging personal bindings as needed. Merge the entries from `Settings/vscode/terminal-settings.json` and `Settings/vscode/editor-settings.json` into the existing `settings.json`. Reopen Chrome and Rider. Chrome menu names in the supplied settings are English. For Ctrl + Space, install both the VS Code keymap and its Karabiner rule. Test in a C# editor after `Console.` by dismissing the list with Esc and pressing Ctrl + Space.

### Verify and recover

Test Alt + Tab with two windows, Win + → then ↓, Ctrl + V in a text box and Win + V for history. Check the installed files and logs under `~/Library/Application Support/Codex/`. The helpers are `WindowSwitcher/WindowSwitcher.app` and `FinderShortcutMini/FinderShortcutMini`. Each directory contains a `registration.log`.

To undo the setup, restore your **destination** Karabiner backup first, then stop the helpers and disable their login jobs.

```bash
for job in finder-shortcut-mini window-switcher; do
  label="gui/$(id -u)/com.local.codex.$job"
  launchctl disable "$label"
  launchctl bootout "$label"
done
osascript -e 'tell application id "com.local.codex.window-switcher" to quit'
```

Local snapshots use `Backups/YYYY-MM-DD_HH-MM-SS` in Mac local time. Each snapshot has a README.txt describing the change. A second snapshot within the same second adds a microsecond suffix. Restore the affected preferences and editor files from your own backups. The [archive](Backups/2026-12-27_16-04-20/Mac-Shortcuts-Backup.zip) contains historical versions for the original Mac. The [Persian technical guide](Mac-Shortcuts.md) includes implementation notes and earlier configurations. [Transfer prompt](PROMPT.md) is available for an assistant-guided setup.
