// Historical FinderShortcut event tap retained for recovery. This implementation predates the split
// between Karabiner, FinderShortcutMini and WindowSwitcher. Do not install it beside the current service.
// Its Chrome history shortcuts, plain Home/End handling and direct interception of Command + V differ from
// the current rules.

import AppKit
import Carbon
import CoreGraphics

/// Translates only the explicitly configured editing shortcuts in the session.
/// Line navigation reads a bounded text range only to infer writing direction.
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
    private let editingKeys: [CGKeyCode: String] = [
        CGKeyCode(kVK_ANSI_A): "a", CGKeyCode(kVK_ANSI_C): "c",
        CGKeyCode(kVK_ANSI_X): "x", CGKeyCode(kVK_ANSI_V): "v",
        CGKeyCode(kVK_ANSI_S): "s", CGKeyCode(kVK_ANSI_Z): "z",
        CGKeyCode(kVK_ANSI_F): "f", CGKeyCode(kVK_ANSI_B): "b",
        CGKeyCode(kVK_ANSI_I): "i", CGKeyCode(kVK_ANSI_Y): "y"
    ]
    private let riderKeys: [CGKeyCode: String] = [
        CGKeyCode(kVK_ANSI_P): "p", CGKeyCode(kVK_ANSI_Q): "q",
        CGKeyCode(kVK_ANSI_Y): "y", CGKeyCode(kVK_ANSI_Z): "z",
        CGKeyCode(kVK_ANSI_T): "t", CGKeyCode(kVK_ANSI_K): "k",
        CGKeyCode(kVK_ANSI_Comma): ",", CGKeyCode(kVK_ANSI_Slash): "/"
    ]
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
    private let clipboardLauncher: ClipboardLauncher

    // Inject the same ClipboardLauncher instance used by the entry point. This keeps the consent prompt
    // and the in-progress guard shared between startup and the Win + V event handler.
    init(clipboardLauncher: ClipboardLauncher) {
        self.clipboardLauncher = clipboardLauncher
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retryTimer: Timer?
    private var remappedKeys = [CGKeyCode: RemappedKey]()
    private var suppressedLineKeys = Set<CGKeyCode>()
    private var lineNavigationKeys = [CGKeyCode: (RemappedKey, pid_t)]()
    private var suppressedChromeHistoryKeys = Set<CGKeyCode>()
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
                   (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let shortcuts = Unmanaged<EditingShortcuts>.fromOpaque(context).takeUnretainedValue()
                shortcuts.trackWritingDirection(type: type, event: event)
                if type == .rightMouseDown || type == .rightMouseUp {
                    return shortcuts.handleTerminalClick(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
                }
                if type == .flagsChanged || type == .leftMouseDown || type == .otherMouseDown {
                    return Unmanaged.passUnretained(event)
                }
                if type == .scrollWheel {
                    return shortcuts.handleChromeZoomScroll(event) ? nil : Unmanaged.passUnretained(event)
                }
                if shortcuts.suppressNativeChromeHistory(type: type, event: event) { return nil }
                if shortcuts.handleFinderFolderLink(type: type, event: event) { return nil }
                if shortcuts.handlePhysicalShortcut(type: type, event: event) { return nil }
                if shortcuts.handleLineNavigation(type: type, event: event) { return nil }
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
        log("Editing shortcuts enabled: system-wide menu and key undo/redo, Terminal right-click copy and Ctrl+V paste, VS Code native bindings, Win+V Clipboard History except terminals, Ctrl+A/B/C/I/X/V/S/Y/Z/F, Ctrl+Shift+Z, Ctrl(+Shift)+Left/Right, Ctrl+Backspace/Delete, Home/End, Ctrl(+Shift)+Home/End, Ctrl+Wheel Zoom and Ctrl+Left/Right history (Chrome only; native Command+Left/Right history suppressed).")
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

    // In the legacy configuration, consume physical Command + Left/Right outside Chrome text inputs to
    // avoid duplicate history shortcuts. Preserve the matching release and the events marked as
    // synthesized editing commands. Leave an unknown focus state alone.
    private func suppressNativeChromeHistory(type: CGEventType, event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp else { return false }
        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        guard wordNavigationKeys.contains(key) else { return false }
        if type == .keyUp { return suppressedChromeHistoryKeys.remove(key) != nil }

        let modifiers = event.flags.intersection([.maskControl, .maskCommand, .maskAlternate, .maskShift])
        guard modifiers == .maskCommand, let application = NSWorkspace.shared.frontmostApplication,
              application.bundleIdentifier == "com.google.Chrome",
              NSRunningApplication.runningApplications(withBundleIdentifier: "com.local.codex.window-switcher").isEmpty,
              focusedTextInput(in: application.processIdentifier) == false else { return false }
        suppressedChromeHistoryKeys.insert(key)
        return true
    }

    // The legacy helper intercepts unmodified Home/End and delivers a Command + arrow directly to the
    // focused editor. It reverses the physical direction for right-to-left lines. Outside editable text,
    // suppress both halves to prevent page scrolling. Remember the target PID and mapping for repeats and
    // release so a focus change cannot redirect the second half of a gesture.
    private func handleLineNavigation(type: CGEventType, event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp else { return false }
        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        guard key == CGKeyCode(kVK_Home) || key == CGKeyCode(kVK_End) else { return false }
        if type == .keyUp {
            if suppressedLineKeys.remove(key) != nil { return true }
            guard let (mapping, pid) = lineNavigationKeys.removeValue(forKey: key) else { return false }
            mapping.apply(to: event)
            event.postToPid(pid)
            return true
        }

        let modifiers = event.flags.intersection([.maskControl, .maskCommand, .maskAlternate, .maskShift])
        guard modifiers.isEmpty else { return false }
        // Keep repeats and release paired with the original key press.
        if suppressedLineKeys.contains(key) { return true }
        if let (mapping, pid) = lineNavigationKeys[key] {
            mapping.apply(to: event)
            event.postToPid(pid)
            return true
        }
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.microsoft.VSCode" { return false }
        // Never let a bare Home/End reach a page as a scroll command.
        guard let application = NSWorkspace.shared.frontmostApplication,
              let field = focusedElement(in: application.processIdentifier),
              isTextInput(field) == true else {
            suppressedLineKeys.insert(key)
            return true
        }
        if application.bundleIdentifier == "com.jetbrains.rider" { return false }

        let home = key == CGKeyCode(kVK_Home)
        let left = home != isRightToLeftLine(field)
        let mapping = RemappedKey(
            code: CGKeyCode(left ? kVK_LeftArrow : kVK_RightArrow),
            flags: event.flags.union(.maskCommand),
            character: UniChar(left ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey)
        )
        lineNavigationKeys[key] = (mapping, application.processIdentifier)
        // Deliver line navigation directly to the focused application, so a
        // global shortcut for Command+Left/Right cannot intercept the event.
        mapping.apply(to: event)
        event.postToPid(application.processIdentifier)
        return true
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

    // Use the first strong bidirectional character, ignoring digits and punctuation.
    private static let strongCharacter = try! NSRegularExpression(pattern: #"\p{bc=R}|\p{bc=AL}|\p{bc=L}"#)
    private static let rightToLeft = try! NSRegularExpression(pattern: #"\p{bc=R}|\p{bc=AL}"#)

    // Find the first strong bidirectional character and classify it as R or AL for right-to-left. Leading
    // punctuation and digits are neutral for this decision. An empty line or a line with no strong
    // character uses the left-to-right fallback.
    private static func isRTL(_ line: String) -> Bool {
        let range = NSRange(line.startIndex..., in: line)
        guard let first = strongCharacter.firstMatch(in: line, range: range) else { return false }
        return rightToLeft.firstMatch(in: line, range: first.range) != nil
    }

    // Skip secure fields. Prefer the AX range for the insertion line when it is valid and contains the
    // caret. For editors without line numbers, read only a bounded region around the current selection and
    // isolate the line in UTF-16 coordinates. Return false if the required accessibility data is
    // unavailable.
    private func isRightToLeftLine(_ field: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(field, 0.025)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXSubroleAttribute as CFString, &value) != .success ||
              (value as? String) != kAXSecureTextFieldSubrole else { return false }
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let selected = value, CFGetTypeID(selected) == AXValueGetTypeID() else { return false }
        var selection = CFRange()
        guard AXValueGetValue(selected as! AXValue, .cfRange, &selection), selection.location >= 0 else { return false }
        let cursor = selection.location
        var line = CFRange()
        if AXUIElementCopyAttributeValue(field, kAXInsertionPointLineNumberAttribute as CFString, &value) == .success,
           let number = value as? NSNumber,
           AXUIElementCopyParameterizedAttributeValue(field, kAXRangeForLineParameterizedAttribute as CFString,
                                                      number, &value) == .success,
           let range = value, CFGetTypeID(range) == AXValueGetTypeID(),
           AXValueGetValue(range as! AXValue, .cfRange, &line),
           line.location >= 0, line.length > 0, line.length <= 8192,
           cursor >= line.location, cursor - line.location <= line.length,
           let text = string(in: field, range: line) {
            return Self.isRTL(text)
        }

        // Some web editors expose ranges but no line numbers. Read only a bounded
        // area around the caret and isolate its line. Never log or retain the text.
        guard AXUIElementCopyAttributeValue(field, kAXNumberOfCharactersAttribute as CFString, &value) == .success,
              let count = (value as? NSNumber)?.intValue, count >= cursor else { return false }
        let start = max(0, cursor - 2048)
        let length = min(count - start, cursor - start + 2048)
        guard let text = string(in: field, range: CFRange(location: start, length: length)) else { return false }
        let buffer = text as NSString
        let offset = cursor - start
        guard offset <= buffer.length else { return false }
        let current = buffer.lineRange(for: NSRange(location: offset, length: 0))
        return Self.isRTL(buffer.substring(with: current))
    }

    // Request the text for a specific AX range using the parameterized string attribute. A missing range
    // or unsupported attribute returns nil. The content is used immediately for direction detection and is
    // never logged.
    private func string(in field: AXUIElement, range: CFRange) -> String? {
        var range = range
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
                                                        parameter, &result) == .success else { return nil }
        return result as? String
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

    // Detect physical Command + V and Command + Q before general Ctrl handling. Exclude terminal paste and
    // synthetic editing events from clipboard history. For undo/redo, prefer enabled menu actions; for
    // other editing and Chrome commands, use the app-specific menu path and fall back to a targeted
    // keyboard event when a matching letter exists.
    // Normalize physical letter keys where a Persian layout would otherwise produce a different character.
    // Keep the special Finder service and Rider keymap handling separate. Track consumed keys so releases
    // and auto-repeat cannot trigger a second command.
    private func handlePhysicalShortcut(type: CGEventType, event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp else { return false }
        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp, menuKeys.remove(key) != nil { return true }
        if type == .keyUp, let mapping = remappedKeys.removeValue(forKey: key) {
            mapping.apply(to: event)
            return false
        }
        let modifiers = event.flags.intersection([.maskControl, .maskCommand, .maskAlternate, .maskShift])
        if type == .keyDown, modifiers == .maskCommand, key == CGKeyCode(kVK_ANSI_V),
           event.getIntegerValueField(.eventSourceUserData) != 0x434F444558454449,
           let app = NSWorkspace.shared.frontmostApplication,
           !terminalApps.contains(app.bundleIdentifier ?? ""), CGPreflightPostEventAccess() {
            menuKeys.insert(key)
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                DispatchQueue.main.async { [weak self] in self?.clipboardLauncher.open() }
            }
            return true
        }
        if type == .keyDown, modifiers == .maskCommand, key == CGKeyCode(kVK_ANSI_Q) {
            menuKeys.insert(key)
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
               let app = NSWorkspace.shared.frontmostApplication {
                DispatchQueue.main.async { [weak self] in self?.quitApplication(app) }
            }
            return true
        }
        if modifiers == .maskCommand || (modifiers == [.maskCommand, .maskShift] && key == CGKeyCode(kVK_ANSI_Z)) {
            if let letter = editingKeys[key] {
                let value = modifiers.contains(.maskShift) ? letter.uppercased() : letter
                if var unit = value.utf16.first {
                    event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unit)
                }
            }
            return false
        }
        guard modifiers.contains(.maskControl), let app = NSWorkspace.shared.frontmostApplication else { return false }
        if app.bundleIdentifier == "com.apple.finder", modifiers == [.maskControl, .maskAlternate, .maskCommand],
           key == CGKeyCode(kVK_ANSI_T) {
            // Finder's Terminal service still uses the character-based key equivalent.
            var letter = UniChar(UInt8(ascii: "t"))
            event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &letter)
            return false
        }
        if app.bundleIdentifier == "com.jetbrains.rider", modifiers == .maskControl || modifiers == [.maskControl, .maskShift] {
            if let letter = riderKeys[key], !modifiers.contains(.maskShift) || key == CGKeyCode(kVK_ANSI_P) {
                let value = modifiers.contains(.maskShift) ? letter.uppercased() : letter
                if var unit = value.utf16.first {
                    event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unit)
                }
            }
            return false
        }
        let terminalPaste = app.bundleIdentifier == "com.apple.Terminal" && key == CGKeyCode(kVK_ANSI_V)
            && modifiers == .maskControl
        guard terminalPaste || !nativeControlApps.contains(app.bundleIdentifier ?? ""),
              modifiers == .maskControl || modifiers == [.maskControl, .maskShift] else { return false }
        let shifted = modifiers.contains(.maskShift)
        if key == CGKeyCode(kVK_ANSI_Z) || (key == CGKeyCode(kVK_ANSI_Y) && !shifted) {
            // Native menus can execute an enabled editing command even when
            // the focused web view ignores a translated keyboard event.
            let redo = key == CGKeyCode(kVK_ANSI_Y)
            let useShift = shifted || redo
            let action = useShift ? "Redo" : "Undo"
            if type == .keyDown, pressMenu(["Edit", action], app: app) {
                menuKeys.insert(key)
                return true
            }
            let target = redo ? CGKeyCode(kVK_ANSI_Z) : key
            guard let letter = editingKeys[target] else { return false }
            let value = useShift ? letter.uppercased() : letter
            let flags: CGEventFlags = useShift ? [.maskCommand, .maskShift] : .maskCommand
            let mapping = RemappedKey(code: target, flags: flags, character: value.utf16.first)
            remappedKeys[key] = mapping
            mapping.apply(to: event)
            return false
        }
        let chrome = app.bundleIdentifier == "com.google.Chrome"
        let path: [String]
        switch Int(key) {
        case kVK_ANSI_A where !shifted: path = ["Edit", "Select All"]
        case kVK_ANSI_C where !shifted: path = ["Edit", "Copy"]
        case kVK_ANSI_X where !shifted: path = ["Edit", "Cut"]
        case kVK_ANSI_V where !shifted: path = ["Edit", "Paste"]
        case kVK_ANSI_S where !shifted: path = ["File", chrome ? "Save Page As…" : "Save"]
        case kVK_ANSI_B where !shifted: path = ["Format", "Font", "Bold"]
        case kVK_ANSI_I where !shifted: path = ["Format", "Font", "Italic"]
        case kVK_ANSI_F where !shifted: path = ["Edit", "Find", "Find…"]
        case kVK_ANSI_T where chrome: path = ["File", shifted ? "Reopen Closed Tab" : "New Tab"]
        case kVK_ANSI_N where chrome: path = ["File", shifted ? "New Incognito Window" : "New Window"]
        case kVK_ANSI_W where chrome && !shifted: path = ["File", "Close Tab"]
        case kVK_ANSI_J where chrome && !shifted: path = ["Window", "Downloads"]
        case kVK_ANSI_R where chrome && !shifted: path = ["View", "Force Reload This Page"]
        case kVK_ANSI_L where chrome && !shifted: path = ["File", "Open Location…"]
        default: return false
        }
        guard type == .keyDown else { return false }
        menuKeys.insert(key)
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { [weak self] in
                guard let self, !app.isTerminated,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return }
                if !self.pressMenu(path, app: app), let letter = self.editingKeys[key] {
                    let mapping = RemappedKey(code: key, flags: .maskCommand, character: letter.utf16.first)
                    let source = CGEventSource(stateID: .privateState)
                    for down in [true, false] {
                        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
                        mapping.apply(to: event)
                        event.postToPid(app.processIdentifier)
                    }
                }
            }
        }
        return true
    }

    // Request a normal application termination only for the still-active regular application. Exclude
    // Finder and already-terminated processes. The application may prompt to save changes or decline the
    // request; this is not a forced quit.
    private func quitApplication(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, app.bundleIdentifier != "com.apple.finder",
              !app.isTerminated, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return }
        // Request a normal quit so the application can prompt to save changes.
        let requested = app.terminate()
        log("Win+Q application quit requested: \(requested).")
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
                if name == title || (title == "Reopen Closed Tab" && name == "Reopen Closed Window") { return true }
                if title == "Undo" || title == "Redo" { return name.hasPrefix(title + " ") }
                if title == "Save" { return name == "Save…" || name == "Save..." }
                if title == "Paste", app.bundleIdentifier == "com.apple.finder" { return name.hasPrefix("Paste ") }
                if title == "Copy", app.bundleIdentifier == "com.apple.finder" { return name.hasPrefix("Copy ") }
                return false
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

    // Reset transient state after an event tap interruption. For eligible Ctrl navigation, translate word
    // movement and word deletion to Option, document boundaries to Command + Up/Down, and unshifted Chrome
    // history outside a text field to Command + Left/Right. Preserve Shift when selecting text. Store the
    // mapping until key-up and keep terminal and IDE exceptions intact.
    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            remappedKeys.removeAll()
            suppressedLineKeys.removeAll()
            lineNavigationKeys.removeAll()
            suppressedChromeHistoryKeys.removeAll()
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
        let wordNavigation = wordNavigationKeys.contains(key)
        let wordDeletion = key == CGKeyCode(kVK_Delete) || key == CGKeyCode(kVK_ForwardDelete)
        let documentNavigation = key == CGKeyCode(kVK_Home) || key == CGKeyCode(kVK_End)
        guard type == .keyDown, wordNavigation || wordDeletion || documentNavigation else { return }
        let flags = event.flags
        guard flags.contains(.maskControl),
              flags.intersection([.maskCommand, .maskAlternate]).isEmpty,
              !flags.contains(.maskShift) || wordNavigation || documentNavigation else { return }

        let application = NSWorkspace.shared.frontmostApplication
        let bundleID = application?.bundleIdentifier ?? ""
        guard !nativeControlApps.contains(bundleID) else { return }

        var translated = flags
        translated.remove(.maskControl)
        // Chrome uses Command+Left/Right for history when focus is outside text.
        // In editable fields, retain the usual word-navigation behavior.
        let chromeHistory = wordNavigation && !flags.contains(.maskShift) && bundleID == "com.google.Chrome"
            && application.map { focusedTextInput(in: $0.processIdentifier) == false } == true
        translated.insert((wordNavigation || wordDeletion) && !chromeHistory ? .maskAlternate : .maskCommand)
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
        retryTimer?.invalidate()
        retryTimer = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        remappedKeys.removeAll()
        suppressedLineKeys.removeAll()
        lineNavigationKeys.removeAll()
        suppressedChromeHistoryKeys.removeAll()
    }

    // Use the same cleanup path when the object is released. Explicit shutdown may already have run, so
    // stop() must be safe with no remaining tap or timer.
    deinit { stop() }
}
