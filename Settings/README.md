# Maintaining the shortcut configuration

The [main guide](../README.md) lists the user-facing shortcuts. This guide explains which component owns each step, how the rules interact, and where to make a change. The source comments describe individual methods and edge cases. Keep this guide outside the JSON files because Karabiner and other readers expect valid JSON.

## Trace a key before changing it

Win means Command on this keyboard. Alt means Option. A physical shortcut can go through Karabiner, a native macOS shortcut, an application menu, or a custom helper. The same key name can have a different role at each step. For example, physical Win + V opens Clipboard History while the Command + V generated from Ctrl + V must paste.

Start with the selected profile in `~/.config/karabiner/karabiner.json`. Compare it with the [portable rules](karabiner/shortcuts.json) and the [reference profile](karabiner/karabiner.json). The portable rules are the installation input. The full profile also contains hardware IDs and local device choices. Do not copy its devices to a different Mac without checking them. The files named `before-*` are historical snapshots, not installation inputs.

Karabiner evaluates the physical input against the rules in order. The first matching manipulator handles it. An emitted key is not a second physical press that should be remapped by the following rule. This distinction allows Ctrl + Left to produce Option + Left for word movement while a physical Option + Left opens Chrome history. A `from` block defines the physical key and modifiers. `conditions` restrict the app, layout or device. A missing `to` deliberately consumes the matched key. Optional `caps_lock` allows a shortcut while Caps Lock is lit without accepting extra modifiers.

## Karabiner groups

| Group | Reason and boundaries |
| --- | --- |
| Chrome | This group runs before general mappings. It translates Windows shortcut keys and consumes corresponding physical Command shortcuts where necessary. Link clicks require a pointing device enabled in Karabiner. The F16/F17 bookmark routes deliberately leave Win + D to macOS. |
| Alt + F4 and Win + L | Alt + F4 requests a normal application quit using Command + Q. Win + L locks the screen with Control + Command + Q. Do not test these against an application containing unsaved work. |
| Terminal Home and End | Apple Terminal receives Control + A and Control + E for command-line boundaries. Sending Command + arrows here would invoke unrelated application or window commands. |
| Windows editing commands | Map Control to the matching macOS editing commands for select all, formatting, copy, cut, paste, search, new, save, undo and tab management. Control + Y uses Command + Shift + Z for redo. The app exclusions preserve terminal, virtual-machine and IDE shortcuts. The browser-only address-bar rule has its own allowlist. |
| Selection and word navigation | Control + arrows move by word. Shift extends the selection. Plain Home and End use the WindowSwitcher bridge described below. Keep the dedicated Terminal rules and the IDE exclusions when changing this group. |
| Clipboard History and Terminal word navigation | Physical Win + V sends the internal F18 chord to FinderShortcutMini. Terminal word movement uses Escape followed by B or F. The two-event sequence is for the shell, not the general text editor. |
| Alt + Shift language switching | Tap the two modifiers alone to select ABC or Persian–ISIRI 2901 on release. The original modifiers pass through for chords. Both key orders and both sides are handled. |
| VS Code IntelliSense | Physical Ctrl + Space emits Ctrl + Option + F18 in VS Code. The VS Code keymap routes it to the same context-specific commands as Ctrl + Space. |
| Persian punctuation | Two layout-specific groups map Shift + quote to a double quote and Shift + T to the Persian comma. The input-source condition limits these changes to Persian ISIRI 2901. |
| Rider build cancellation | The keyboard can report Pause as F15, Pause or Cancel. All three variants with Control become Control + Shift + Option + F7 only in Rider. This avoids BetterDisplay and matches the Rider cancel-build action. |
| Finder and function keys | Win + G sends Command + Shift + 5 to open the macOS capture and recording toolbar. The physical old chord is consumed. Chrome must not consume physical Win + G before this rule. Forward Delete in Finder sends Command + Backspace to move the selected files or folders to Trash. Ordinary Backspace stays available for text edits. F2/F3/F4 in Finder rename, search and open Go to Folder. Browser and system function keys have application-specific conditions. F10 and F11 exclude IDEs that need their own actions. |

The full profile also has a VS Code Control + click rule tied to the external A4Tech FB10C. Enable event modification for that mouse only. Enabling it for the built-in trackpad previously interfered with Tap to click. The [XPG example](reference/xpg-win-key-opens-apps.json) is a separate, optional device rule for tapping Win alone; it is not included in the active portable groups.

The [optional OBS launcher](reference/obs-launch.json) binds physical Win + Shift + G to Karabiner's `open_application` action. Import it only on a Mac with OBS installed and move it above Chrome's physical shortcut-suppression rule. Keep Win + G for macOS Screenshot. Finder still opens Go to Folder with F4, and Chrome still finds the previous match with Ctrl + Shift + G because those rules emit the app's original chord.

## Interactions between services

**Home and End.** Karabiner sends Command + F19 or Command + F20. [WindowSnap.swift](../Source/WindowSwitcher/WindowSnap.swift) rewrites those two chords to Command + Left/Right and passes them through before interpreting physical Win + arrows as window resizing. The fixed directions can be reversed on Persian lines. The current service does not inspect the text to infer writing direction. Control + Home/End instead comes from [EditingShortcuts.swift](../Source/FinderShortcutMini/EditingShortcuts.swift) and carries the editing-event marker shared with WindowSwitcher. Do not reuse that marker for unrelated events.

**Clipboard History and Apps.** The F18 chord reaches the Carbon handler in [main.swift](../Source/FinderShortcutMini/main.swift). [ClipboardLauncher](../Source/FinderShortcutMini/ClipboardLauncher.swift) opens Spotlight and then sends Command + 4 directly to Spotlight. Enable Clipboard History in Spotlight first. Win + 1 uses the macOS Apps shortcut. [SpotlightDismissal](../Source/FinderShortcutMini/SpotlightDismissal.swift) recognizes the Applications and Clipboard placeholders and closes either panel with one Escape. It leaves ordinary Search alone. A translated interface may use different placeholder strings. Do not read the search field's value to determine the mode.

**Application switching.** Win + Tab switches apps via macOS. [AppSwitchWindowRestorer](../Source/FinderShortcutMini/AppSwitchWindowRestorer.swift) reopens an activated app only if it has no visible window. The [Dock toggle](../Source/FinderShortcutMini/DockClickToggle.swift) cancels that pending reopen when minimizing intentionally. Alt + Tab switches individual windows using [WindowSwitcher](../Source/WindowSwitcher/main.swift). If a change affects only a sequence of Win + arrows, edit [SnapTransitions.swift](../Source/WindowSwitcher/SnapTransitions.swift) first. Use WindowSnap.swift for geometry, native animation, permissions and event routing.

**Input priorities.** AutoScroll runs before Spotlight dismissal, then the editing tap checks writing direction, terminal clicks, Chrome zoom, Finder links and terminal paste before applying general navigation. A handler that consumes a key-down must also account for its release. Synthetic events need a marker or a direct target to avoid re-entering the same handler. The legacy FinderShortcut has its own editing rules and must remain disabled while Mini is active.

## Native preferences and Chrome

[install.py](../install.py) merges selected preference entries rather than importing a full source-machine domain. In [native hotkeys](preferences/custom-native-hotkeys.plist), ID 36 shows the desktop, 160 opens Apps, 79 and 81 switch Spaces, and 28–31 cover screenshots. IDs 80 and 82 disable conflicting alternatives. For language switching, first enable the Karabiner Alt + Shift rule with both layouts installed. In System Settings → Keyboard → Keyboard Shortcuts → Input Sources, disable **Select the previous input source** (ID 60). Leave the next-source setting (ID 61) as configured. This step is manual and outside the installer. The [Services settings](preferences/pbs-services.plist) bind Control + Shift + T to New Terminal at Folder. The script also enables standard F keys and macOS writing-direction bindings and chooses the screenshot folder.

[Chrome menu settings](preferences/chrome-menu-shortcuts.plist) use exact English menu titles. Control + D and Control + Shift + D become F16 and F17 for bookmarking the current tab and all tabs. Control + R becomes F5 for normal reload; Control + Shift + R becomes the menu's Control + R for a hard reload. Restart Chrome after changing menu equivalents. Avoid quitting while downloads are active.

Physical Alt + Left/Right produces Command + [ or Command + ] in Chrome only. These are native history commands and do not collide with Win Snap. The generated Option + arrows from Control + arrows still move by word in text. Verify both operations in the same tab, then check that Win + arrows still resize the window.

## VS Code and Rider

Install the Karabiner Ctrl + Space rule together with the VS Code keybindings. Ctrl + Option + F18 is the internal event, scoped to `com.microsoft.VSCode`. The new keymap entries preserve context checks and arguments for suggestions in the editor and terminal, suggestion details and the Markdown editor. Physical Ctrl + Space reopens the member list after `Console.`. The rule never inserts a dot. Test Ctrl + Space in the editor and inspect the internal event when troubleshooting.

The [VS Code keybindings](vscode/keybindings.json) are a Windows-style keymap with local overrides. Place the MSSQL F5 rule after debug bindings. Its editor-focus and language conditions limit it to SQL outside notebooks. It executes the selected text, or the entire script when there is no selection. Control + Up/Down must scroll without moving the caret, except while a suggestion or code-action menu owns the arrows. Merge [editor](vscode/editor-settings.json) and [terminal](vscode/terminal-settings.json) settings with the user's file instead of replacing unrelated preferences.

The [user build task](vscode/tasks.json) calls [dotnet-terminal-build.sh](vscode/dotnet-terminal-build.sh) for Control + Shift + B. A workspace build task can take precedence. The launcher waits for a status file and replays the output for the MSBuild problem matcher. If the external worker is killed before writing status, cancel the VS Code task.

The [coreclr example](vscode/coreclr-example/) prepares Terminal without opening a default shell, builds the project and starts the .NET debugger. Adapt the project path, framework and launch profile. [External .NET Terminal](../Source/ExternalDotnetTerminal/extension.js) observes only external coreclr launches. It matches the program filename in the window title, then tracks the selected tab's tty. Concurrent programs with identical filenames can be ambiguous. Do not poll Terminal directly after a window closes, since this can create an unwanted new shell.

The [Rider keymap](rider/keymaps/Visual%20Studio%202026%20Shortcuts.xml) inherits Visual Studio 2022. Empty action elements clear inherited bindings. Check both the Karabiner Pause rule and CancelBuildAction before changing the cancellation shortcut. The [active keymap setting](rider/options/mac/keymap.xml) selects the profile.

## Verification and recovery

Back up the active configuration before editing. Local snapshots use `Backups/YYYY-MM-DD_HH-MM-SS` in Mac local time. Each local snapshot includes a README with its purpose. The date-stamped ZIP is a historical archive, not a live copy of the current configuration.

Run `python3 install.py` without `--apply` to validate compilation, signing and LaunchAgents without replacing installed helpers. Validate the portable Karabiner rules with `karabiner_cli --lint-complex-modifications Settings/karabiner/shortcuts.json`. Check the active profile and the affected application's behavior on a disposable document or tab. Test Caps Lock on and off where relevant. Check the helper registration logs for permission failures before rebuilding. A rebuild may require granting access again.
