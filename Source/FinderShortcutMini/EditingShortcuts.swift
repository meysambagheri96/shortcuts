// Active context-dependent input handling for FinderShortcutMini. Karabiner owns the general Windows-style
// Ctrl mappings, word movement and plain Home/End. WindowSwitcher converts the internal line-navigation
// chords before checking Win Snap. This file handles exceptions that depend on the foreground process,
// focused field or mouse location.
// The shared tap gives AutoScroll and SpotlightDismissal first refusal. It also tracks paragraph
// direction, Chrome zoom, Finder folder links, Terminal copy/paste, word deletion and document boundaries.
// Win + V is registered separately in main.swift. Do not run this service together with the legacy
// FinderShortcut.

import AppKit
import Carbon
import CoreGraphics

/// Translates only the explicitly configured editing shortcuts in the session.
final class EditingShortcuts {
    // Track a possible same-side Ctrl + Shift gesture separately from ordinary shortcuts. idle has no
    // candidate, first remembers the first physical modifier, armed remembers the direction and original
    // process, and blocked waits for all modifiers to be released. A third key must invalidate the
    // candidate so word selection never changes paragraph direction.
    private enum DirectionGesture {
        case idle
        case first(CGKeyCode)
        case armed(right: Bool, pid: pid_t)
        case blocked
    }

    // AutoScroll consumes Escape first when its overlay is active. SpotlightDismissal handles Escape
    // only after that check. Keep these handlers before the general editing path to avoid double use.
    private let autoScroll = AutoScroll()
    private var directionGesture = DirectionGesture.idle
    // Keep the translated key code, modifiers and optional Unicode character together. The key-up event
    // must repeat the same mapping even if the user has released a modifier or changed focus since
    // key-down.
    private struct RemappedKey {
        let code: CGKeyCode
        let flags: CGEventFlags
        let character: UniChar?

        // Rewrite the existing event instead of adding a second keystroke. Mark it with the shared editing
        // identifier so WindowSwitcher does not interpret a synthesized Command + arrow as a window
        // resize. Set the Unicode character only when a specific character is required by the receiving
        // editor.
        func apply(to event: CGEvent) {
            // WindowSwitcher recognizes this marker on editing events that
            // happen to translate to Command+Arrow.
            event.setIntegerValueField(.eventSourceUserData, value: 0x434F444558454449)
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(code))
            event.flags = flags
            if var character {
                event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &character)
            }
        }
    }
    private var menuKeys = Set<CGKeyCode>()
    private var copiedTerminalSelection = false
    private let wordNavigationKeys: Set<CGKeyCode> = [
        CGKeyCode(kVK_LeftArrow), CGKeyCode(kVK_RightArrow)
    ]
    private let terminalApps: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty"
    ]
    private lazy var nativeControlApps = terminalApps.union(["com.jetbrains.rider", "com.microsoft.VSCode"])
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retryTimer: Timer?
    private var remappedKeys = [CGKeyCode: RemappedKey]()
    private let spotlight = SpotlightDismissal()
    private var copyingFolderLink = false
    private var zoomScrollPoints = 0.0
    private var reportedPending = false
    private var requestedListening = false

    // Send diagnostics to the LaunchAgent's stderr log. Avoid logging typed text, paths copied to the
    // clipboard or individual key presses.
    private func log(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    // Install the event tap immediately. When macOS has not yet granted access, retry every three seconds
    // on the main run loop. A successful installation invalidates the timer so only one tap handles each
    // event.
    func start() {
        installIfPossible()
        if tap == nil {
            let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
                self?.installIfPossible()
            }
            retryTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    // Create a session-level tap that can rewrite or consume events. Retain the tap and attach its source
    // in common run-loop modes. The callback must pass unhandled events through and return nil only for
    // gestures claimed by this helper. Keep contextual checks before the general key translator.
    // If installation fails, report it once and request input monitoring only when posting is allowed but
    // listening is not. Do not retry permission prompts on every timer tick.
    private func installIfPossible() {
        guard tap == nil else { return }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
                   (CGEventMask(1) << CGEventType.keyUp.rawValue) |
                   (CGEventMask(1) << CGEventType.flagsChanged.rawValue) |
                   (CGEventMask(1) << CGEventType.leftMouseDown.rawValue) |
                   (CGEventMask(1) << CGEventType.rightMouseDown.rawValue) |
                   (CGEventMask(1) << CGEventType.rightMouseUp.rawValue) |
                   (CGEventMask(1) << CGEventType.otherMouseDown.rawValue) |
                   (CGEventMask(1) << CGEventType.otherMouseUp.rawValue) |
                   (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let shortcuts = Unmanaged<EditingShortcuts>.fromOpaque(context).takeUnretainedValue()
                if shortcuts.autoScroll.handle(type: type, event: event) { return nil }
                if shortcuts.spotlight.handle(type: type, event: event) { return nil }
                shortcuts.trackWritingDirection(type: type, event: event)
                if type == .rightMouseDown || type == .rightMouseUp {
                    return shortcuts.handleTerminalClick(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
                }
                if type == .flagsChanged || type == .leftMouseDown || type == .otherMouseDown || type == .otherMouseUp {
                    return Unmanaged.passUnretained(event)
                }
                if type == .scrollWheel {
                    return shortcuts.handleChromeZoomScroll(event) ? nil : Unmanaged.passUnretained(event)
                }
                if shortcuts.handleFinderFolderLink(type: type, event: event) { return nil }
                if shortcuts.handleTerminalPaste(type: type, event: event) { return nil }
                shortcuts.handle(type: type, event: event)
                return Unmanaged.passUnretained(event)
            }, userInfo: pointer
        ) else {
            if !reportedPending {
                reportedPending = true
                log("Editing shortcuts pending macOS keyboard-event permission.")
            }
            if CGPreflightPostEventAccess(), !CGPreflightListenEventAccess(), !requestedListening {
                requestedListening = true
                _ = CGRequestListenEventAccess()
            }
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        tap = port
        self.source = source
        CGEvent.tapEnable(tap: port, enable: true)
        retryTimer?.invalidate()
        retryTimer = nil
        log("Middle-click auto-scroll enabled.")
        log("FinderShortcutMini active: folder links, word deletion, paragraph direction, Chrome zoom and navigation, Terminal paste and copy, Ctrl+Home and Ctrl+End.")
    }

    // Use physical left/right modifier key codes to recognize either order of Ctrl and Shift on the same
    // side. Record the PID when the pair is complete and apply the direction only when both modifiers have
    // been released. Mixed sides, other modifiers, repeated presses or a third key invalidate the gesture
    // until the modifiers are clear. Key-up alone is not a new gesture.
    private func trackWritingDirection(type: CGEventType, event: CGEvent) {
        let modifiers = event.flags.intersection([.maskControl, .maskShift, .maskAlternate, .maskCommand])
        guard type == .flagsChanged else {
            if type != .keyUp, !modifiers.intersection([.maskControl, .maskShift]).isEmpty {
                directionGesture = .blocked
            }
            return
        }
        if modifiers.isEmpty {
            if case .armed(let right, let pid) = directionGesture {
                DispatchQueue.main.async { [weak self] in self?.setWritingDirection(right: right, pid: pid) }
            }
            directionGesture = .idle
            return
        }
        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let left: Set<CGKeyCode> = [CGKeyCode(kVK_Control), CGKeyCode(kVK_Shift)]
        let right: Set<CGKeyCode> = [CGKeyCode(kVK_RightControl), CGKeyCode(kVK_RightShift)]
        guard left.contains(key) || right.contains(key), modifiers.isSubset(of: [.maskControl, .maskShift]) else {
            directionGesture = .blocked
            return
        }
        switch directionGesture {
        case .idle:
            directionGesture = modifiers == [.maskControl, .maskShift] ? .blocked : .first(key)
        case .first(let first):
            let pair: Set<CGKeyCode> = [first, key]
            guard modifiers == [.maskControl, .maskShift], pair == left || pair == right,
                  let app = NSWorkspace.shared.frontmostApplication else {
                directionGesture = .blocked
                return
            }
            directionGesture = .armed(right: pair == right, pid: app.processIdentifier)
        case .armed:
            // The first release leaves exactly one modifier held.
            if modifiers == [.maskControl, .maskShift] { directionGesture = .blocked }
        case .blocked:
            break
        }
    }

    // Recheck that the original process is frontmost and that an editable field has focus. Leave terminal
    // and IDE keymaps in charge of their own shortcuts. AppKit uses Ctrl + Cmd + Left for right-to-left
    // and Ctrl + Cmd + Right for left-to-right. Send both events directly to that PID so Mission Control
    // cannot switch Spaces. Editors without the matching AppKit action may ignore this command.
    private func setWritingDirection(right: Bool, pid: pid_t) {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              !nativeControlApps.contains(app.bundleIdentifier ?? ""),
              focusedTextInput(in: pid) == true else { return }
        // AppKit binds paragraph RTL to Control-Command-Left and LTR to Right.
        // Deliver directly to the editor so Mission Control cannot switch Spaces.
        let key = CGKeyCode(right ? kVK_LeftArrow : kVK_RightArrow)
        let character = UniChar(right ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey)
        let mapping = RemappedKey(code: key, flags: [.maskControl, .maskCommand, .maskSecondaryFn, .maskNumericPad],
                                  character: character)
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
            mapping.apply(to: event)
            event.postToPid(pid)
        }
    }

    // Return true for a recognized text input, false for a known non-input, or nil if focus or its role
    // cannot be read. The distinction matters because a missing Accessibility response must not be
    // interpreted as permission to navigate away from the editor.
    private func focusedTextInput(in pid: pid_t) -> Bool? {
        guard let field = focusedElement(in: pid) else { return nil }
        return isTextInput(field)
    }

    // Ask the specified process for its focused accessibility element, with a bounded timeout. Validate
    // the returned Core Foundation type before casting. If an app exposes only its window or web
    // container, the caller may not have enough information to handle a text-specific shortcut.
    private func focusedElement(in pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusedValue) == .success,
              let focusedValue, CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else { return nil }
        return (focusedValue as! AXUIElement)
    }

    // Recognize standard text fields, text areas and combo boxes. For custom controls, use AXEditable when
    // available. This is a role check, not a read of the text content or a test of whether a particular
    // editing action is enabled.
    private func isTextInput(_ focused: AXUIElement) -> Bool? {
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused, kAXRoleAttribute as CFString, &role) == .success,
              let role = role as? String else { return nil }
        if [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) { return true }
        var editable: CFTypeRef?
        return AXUIElementCopyAttributeValue(focused, "AXEditable" as CFString, &editable) == .success
            && (editable as? NSNumber)?.boolValue == true
    }

    // Handle Ctrl + wheel only in Google Chrome and only without Command, Option or Shift. Reset
    // accumulated motion when the context changes or the direction reverses. Consume trackpad momentum to
    // avoid continuing to zoom after the user stops scrolling.
    // Discrete wheels provide steps directly. For continuous input, accumulate point deltas until they
    // reach the threshold, then retain the unused fraction. Cap each event at three steps so
    // high-resolution devices cannot jump through all zoom levels at once.
    private func handleChromeZoomScroll(_ event: CGEvent) -> Bool {
        let flags = event.flags
        guard flags.contains(.maskControl),
              flags.intersection([.maskCommand, .maskAlternate, .maskShift]).isEmpty,
              let application = NSWorkspace.shared.frontmostApplication,
              application.bundleIdentifier == "com.google.Chrome" else {
            zoomScrollPoints = 0
            return false
        }
        // Keep the zoom tied to intentional scrolling, not trackpad momentum.
        if event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 { return true }

        let delta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        if continuous {
            let points = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            guard points != 0 else { return false }
            if zoomScrollPoints * points < 0 { zoomScrollPoints = 0 }
            zoomScrollPoints += points
            let steps = min(3, Int(abs(zoomScrollPoints) / 32))
            guard steps > 0 else { return true }
            let zoomIn = zoomScrollPoints > 0
            zoomScrollPoints += Double(steps * 32) * (zoomIn ? -1 : 1)
            return postChromeZoom(in: zoomIn, steps: steps, pid: application.processIdentifier)
        }

        zoomScrollPoints = 0
        guard delta != 0 else { return false }
        return postChromeZoom(in: delta > 0, steps: min(3, Int(abs(delta))), pid: application.processIdentifier)
    }

    // Translate each step into a down/up pair sent only to Chrome. Use Command + keypad plus for zoom in
    // because it works without generating Shift on different keyboard layouts. Use Command + minus for
    // zoom out. Return false on event creation failure so the caller can fall back to normal scrolling.
    private func postChromeZoom(in zoomIn: Bool, steps: Int, pid: pid_t) -> Bool {
        // Chrome accepts Command+keypad-plus as Zoom In regardless of the
        // active keyboard layout. It does not need a synthesized Shift key.
        let key = CGKeyCode(zoomIn ? kVK_ANSI_KeypadPlus : kVK_ANSI_Minus)
        let flags: CGEventFlags = zoomIn ? [.maskCommand, .maskNumericPad] : .maskCommand
        let source = CGEventSource(stateID: .privateState)
        for _ in 0..<steps {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
            down.flags = flags
            up.flags = flags
            down.postToPid(pid)
            up.postToPid(pid)
        }
        return true
    }

    // Consume both events so Finder never changes the selection for this shortcut.
    // Claim Ctrl + Shift + L only while Finder is active. Consume both halves of the gesture, suppress
    // auto-repeat and defer AppleScript execution to the main queue. A held key must not repeatedly
    // replace the clipboard.
    private func handleFinderFolderLink(type: CGEventType, event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_L) else { return false }
        if type == .keyUp {
            let handled = copyingFolderLink
            copyingFolderLink = false
            return handled
        }
        if copyingFolderLink { return true }
        let modifiers = event.flags.intersection([.maskControl, .maskCommand, .maskAlternate, .maskShift])
        guard modifiers == [.maskControl, .maskShift],
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return false }
        copyingFolderLink = true
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { [weak self] in self?.copyFinderFolderLinks() }
        }
        return true
    }

    // Recheck the active application before running Finder's selection query. Use the actual selection and
    // accept only folders or disks; do not navigate into a selected item or infer a parent folder from the
    // window. Preserve the selection and copy one validated file URL per line.
    // On a scripting error, empty selection or invalid URL, report the failure without clearing the
    // clipboard. The log records only the error number or item count.
    private func copyFinderFolderLinks() {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
        let script = NSAppleScript(source: """
            tell application "Finder"
                set links to {}
                repeat with selectedItem in (get selection)
                    if class of selectedItem is folder or class of selectedItem is disk then
                        set end of links to URL of selectedItem
                    end if
                end repeat
                return links
            end tell
            """)
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        if let error {
            log("Finder folder link failed: \(error[NSAppleScript.errorNumber] ?? "unknown").")
            return
        }
        guard let result, result.numberOfItems > 0 else {
            NSSound.beep()
            return
        }
        var links: [String] = []
        for index in 1...result.numberOfItems {
            guard let link = result.atIndex(index)?.stringValue, URL(string: link)?.isFileURL == true else { continue }
            links.append(link)
        }
        guard !links.isEmpty else {
            NSSound.beep()
            return
        }
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        if clipboard.setString(links.joined(separator: "\n"), forType: .string) {
            log("Finder folder links copied: \(links.count).")
        }
    }

    // Convert a plain right-click to Copy only when Apple Terminal has a nonempty selection and the
    // hit-tested element is the same focused terminal field. This avoids copying text when the user clicks
    // a title bar, a different window or a context-menu target. Consume the matching mouse-up only if the
    // down event was claimed.
    private func handleTerminalClick(type: CGEventType, event: CGEvent) -> Bool {
        if type == .rightMouseUp {
            defer { copiedTerminalSelection = false }
            return copiedTerminalSelection
        }
        copiedTerminalSelection = false
        guard event.flags.intersection([.maskCommand, .maskControl, .maskShift, .maskAlternate]).isEmpty,
              let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.apple.Terminal",
              let field = focusedElement(in: app.processIdentifier) else { return false }
        AXUIElementSetMessagingTimeout(field, 0.025)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let selected = value, CFGetTypeID(selected) == AXValueGetTypeID() else { return false }
        var range = CFRange()
        guard AXValueGetValue(selected as! AXValue, .cfRange, &range), range.length > 0 else { return false }

        // Only consume clicks inside the focused terminal, not its title bar or other windows.
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.025)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(event.location.x), Float(event.location.y), &hit) == .success,
              let hit, CFEqual(hit, field) else { return false }
        copiedTerminalSelection = true
        DispatchQueue.main.async { [weak self] in
            _ = self?.pressMenu(["Edit", "Copy"], app: app)
        }
        return true
    }

    // Intercept plain Ctrl + V only in Apple Terminal. Press Edit > Paste on the main queue instead of
    // passing a control character to the shell. Consume auto-repeat and the matching key-up. Other
    // terminals and Ctrl + C retain their own behavior.
    private func handleTerminalPaste(type: CGEventType, event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_V) else { return false }
        let key = CGKeyCode(kVK_ANSI_V)
        if type == .keyUp { return menuKeys.remove(key) != nil }
        let modifiers = event.flags.intersection([.maskControl, .maskCommand, .maskAlternate, .maskShift])
        guard modifiers == .maskControl, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == "com.apple.Terminal" else { return false }
        menuKeys.insert(key)
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { [weak self] in
                _ = self?.pressMenu(["Edit", "Paste"], app: app)
            }
        }
        return true
    }

    // Follow the supplied English menu path in the still-frontmost application. Accessibility may expose a
    // single intermediate menu wrapper; unwrap it before matching the next title. Press only a matching
    // enabled item. Return false for a missing or disabled item so the caller can decide whether a
    // keyboard fallback is appropriate. Localized menu titles require corresponding changes here.
    private func pressMenu(_ path: [String], app: NSRunningApplication) -> Bool {
        guard !app.isTerminated, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return false }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.15)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXMenuBarAttribute as CFString, &bar) == .success,
              let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return false }
        var parent = bar as! AXUIElement
        for title in path {
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(parent, kAXChildrenAttribute as CFString, &raw) == .success,
                  let children = raw as? [AXUIElement] else { return false }
            let items: [AXUIElement]
            if children.count == 1, let menu = children.first {
                var nested: CFTypeRef?
                guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &nested) == .success,
                      let menuItems = nested as? [AXUIElement] else { return false }
                items = menuItems
            } else {
                items = children
            }
            guard let item = items.first(where: { item in
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &value) == .success,
                      let name = value as? String else { return false }
                return name == title
            }) else { return false }
            parent = item
        }
        var enabled: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, kAXEnabledAttribute as CFString, &enabled) == .success,
              (enabled as? NSNumber)?.boolValue == true else { return false }
        let status = AXUIElementPerformAction(parent, kAXPressAction as CFString)
        // A timeout may already have dispatched the action, so avoid repeating it.
        return status == .success || status == .cannotComplete
    }

    // Recover a disabled tap by clearing transient key, click, gesture and zoom state. On release, apply
    // the exact mapping stored at key-down. Ignore other events and combinations with additional
    // modifiers.
    // Convert Ctrl + Backspace/Delete to Option + Backspace/Delete and Ctrl + Home/End to Command +
    // Up/Down in eligible apps. Karabiner normally turns physical Ctrl + arrows into Option + arrows
    // before this tap sees them. The residual Chrome-only branch handles an untranslated Ctrl + arrow:
    // outside text it selects Command, otherwise Option. It is not the primary Alt + arrow history
    // mapping.
    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            remappedKeys.removeAll()
            copyingFolderLink = false
            menuKeys.removeAll()
            copiedTerminalSelection = false
            directionGesture = .idle
            zoomScrollPoints = 0
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }

        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp {
            if let mapping = remappedKeys.removeValue(forKey: key) { mapping.apply(to: event) }
            return
        }
        guard type == .keyDown else { return }
        let wordNavigation = wordNavigationKeys.contains(key)
        let wordDeletion = key == CGKeyCode(kVK_Delete) || key == CGKeyCode(kVK_ForwardDelete)
        let documentNavigation = key == CGKeyCode(kVK_Home) || key == CGKeyCode(kVK_End)
        guard wordNavigation || wordDeletion || documentNavigation else { return }
        let flags = event.flags
        guard flags.intersection([.maskControl, .maskShift, .maskCommand, .maskAlternate]) == .maskControl,
              let app = NSWorkspace.shared.frontmostApplication,
              !nativeControlApps.contains(app.bundleIdentifier ?? "") else { return }
        // Karabiner owns word movement except the unshifted arrows in Chrome.
        if wordNavigation && app.bundleIdentifier != "com.google.Chrome" { return }
        // Only a raw Ctrl + arrow that bypassed Karabiner can reach this branch in Chrome. The
        // portable Chrome rule handles physical Alt + arrows before events reach this tap.
        let history = wordNavigation && focusedTextInput(in: app.processIdentifier) == false
        let useCommand = history || documentNavigation
        var translated = flags.subtracting(.maskControl)
        translated.insert(useCommand ? .maskCommand : .maskAlternate)
        let mapping: RemappedKey
        if documentNavigation {
            let home = key == CGKeyCode(kVK_Home)
            let arrow = CGKeyCode(home ? kVK_UpArrow : kVK_DownArrow)
            let character = UniChar(home ? NSUpArrowFunctionKey : NSDownArrowFunctionKey)
            mapping = RemappedKey(code: arrow, flags: translated, character: character)
        } else {
            mapping = RemappedKey(code: key, flags: translated, character: nil)
        }
        remappedKeys[key] = mapping
        mapping.apply(to: event)
    }

    // Cancel retry work and detach the event tap and its run-loop source. Clear any pending key
    // translations and gesture state so the next start cannot consume a release from the previous session.
    func stop() {
        autoScroll.stop()
        retryTimer?.invalidate()
        retryTimer = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        remappedKeys.removeAll()
    }

    // Use the same cleanup path when the object is released. Explicit shutdown may already have run, so
    // stop() must be safe with no remaining tap or timer.
    deinit { stop() }
}
