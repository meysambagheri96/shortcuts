import AppKit
import Carbon
import CoreGraphics

/// Translates only the explicitly configured editing shortcuts in the session.
/// Line navigation reads a bounded text range only to infer writing direction.
final class EditingShortcuts {
    private enum DirectionGesture {
        case idle
        case first(CGKeyCode)
        case armed(right: Bool, pid: pid_t)
        case blocked
    }

    private let autoScroll = AutoScroll()
    private var directionGesture = DirectionGesture.idle
    private struct RemappedKey {
        let code: CGKeyCode
        let flags: CGEventFlags
        let character: UniChar?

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
    private var suppressedLineKeys = Set<CGKeyCode>()
    private var lineNavigationKeys = [CGKeyCode: (RemappedKey, pid_t)]()
    private var copyingFolderLink = false
    private var zoomScrollPoints = 0.0
    private var reportedPending = false
    private var requestedListening = false

    private func log(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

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
        log("Middle-click auto-scroll enabled.")
        log("FinderShortcutMini active: folder links, word deletion, paragraph direction, Chrome zoom and navigation, Terminal paste and copy, Home and End.")
    }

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
        if let app = NSWorkspace.shared.frontmostApplication,
           nativeControlApps.contains(app.bundleIdentifier ?? "") { return false }
        // A web view may expose the focused editor below its window but not
        // through the application's AXFocusedUIElement attribute.
        guard let application = NSWorkspace.shared.frontmostApplication else {
            suppressedLineKeys.insert(key)
            return true
        }
        let pid = application.processIdentifier
        let home = key == CGKeyCode(kVK_Home)
        let focused = focusedElement(in: pid)
        let direct = focused.map { isTextInput($0) == true } ?? false
        guard let field = direct ? focused : focusedWebEditor(in: pid) else {
            suppressedLineKeys.insert(key)
            return true
        }
        // The same editor can be reported directly or via the web area.
        // Use logical line offsets in either case, including right-to-left text.
        if (!direct || isWebEditor(field)), moveWebCaret(in: field, home: home) {
            suppressedLineKeys.insert(key)
            return true
        }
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

    private var cachedWebEditor: (pid: pid_t, field: AXUIElement)?

    private func focusedWebEditor(in pid: pid_t) -> AXUIElement? {
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
            return value
        }
        func hasFocus(_ element: AXUIElement) -> Bool {
            (attribute(element, kAXFocusedAttribute) as? NSNumber)?.boolValue == true
        }
        if let cached = cachedWebEditor, cached.pid == pid, hasFocus(cached.field) {
            return cached.field
        }
        cachedWebEditor = nil
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.025)
        let window: AXUIElement
        if let raw = attribute(app, kAXFocusedWindowAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() {
            window = (raw as! AXUIElement)
        } else if let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement], windows.count == 1 {
            window = windows[0]
        } else { return nil }

        let deadline = ProcessInfo.processInfo.systemUptime + 0.12
        var pending = [window]
        var visited = 0
        while let element = pending.popLast(), visited < 64, ProcessInfo.processInfo.systemUptime < deadline {
            visited += 1
            guard let role = attribute(element, kAXRoleAttribute) as? String else { continue }
            if role == "AXWebArea" {
                let query = ["AXSearchKey": "AXTextFieldSearchKey", "AXDirection": "AXDirectionNext",
                             "AXResultsLimit": 40] as CFDictionary
                var matches: CFTypeRef?
                guard AXUIElementCopyParameterizedAttributeValue(element, "AXUIElementsForSearchPredicate" as CFString,
                                                                query, &matches) == .success,
                      let fields = matches as? [AXUIElement] else { continue }
                if let field = fields.first(where: { hasFocus($0) && isTextInput($0) == true }) {
                    cachedWebEditor = (pid, field)
                    return field
                }
            } else if [kAXWindowRole, kAXGroupRole, kAXScrollAreaRole, kAXSplitGroupRole].contains(role),
                      let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] {
                pending.append(contentsOf: children.reversed())
            }
        }
        return nil
    }

    private func isWebEditor(_ field: AXUIElement) -> Bool {
        var attributes: CFArray?
        guard AXUIElementCopyAttributeNames(field, &attributes) == .success,
              let names = attributes as? [String] else { return false }
        return names.contains("AXDOMIdentifier") && names.contains("AXSelectedTextMarkerRange")
    }

    private func moveWebCaret(in field: AXUIElement, home: Bool) -> Bool {
        var lineNumber: CFTypeRef?
        var rawRange: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXInsertionPointLineNumberAttribute as CFString, &lineNumber) == .success,
              let lineNumber,
              AXUIElementCopyParameterizedAttributeValue(field, kAXRangeForLineParameterizedAttribute as CFString,
                                                        lineNumber, &rawRange) == .success,
              let rawRange, CFGetTypeID(rawRange) == AXValueGetTypeID() else { return false }
        var range = CFRange()
        guard AXValueGetValue(rawRange as! AXValue, .cfRange, &range), range.location >= 0,
              range.length > 0, range.length <= 8192, range.location <= Int.max - range.length else { return false }
        // AXRangeForLine can include the paragraph separator. Keep End on this line.
        if !home, let text = string(in: field, range: range) {
            let buffer = text as NSString
            while range.length > 0, range.length <= buffer.length,
                  [10, 13, 0x2028, 0x2029].contains(buffer.character(at: range.length - 1)) {
                range.length -= 1
            }
        }
        var caret = CFRange(location: home ? range.location : range.location + range.length, length: 0)
        guard let value = AXValueCreate(.cfRange, &caret) else { return false }
        return AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    private func focusedTextInput(in pid: pid_t) -> Bool? {
        guard let field = focusedElement(in: pid) else { return nil }
        return isTextInput(field)
    }

    private func focusedElement(in pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusedValue) == .success,
              let focusedValue, CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else { return nil }
        return (focusedValue as! AXUIElement)
    }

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

    private static func isRTL(_ line: String) -> Bool {
        let range = NSRange(line.startIndex..., in: line)
        guard let first = strongCharacter.firstMatch(in: line, range: range) else { return false }
        return rightToLeft.firstMatch(in: line, range: first.range) != nil
    }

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

    private func string(in field: AXUIElement, range: CFRange) -> String? {
        var range = range
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
                                                        parameter, &result) == .success else { return nil }
        return result as? String
    }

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

    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            remappedKeys.removeAll()
            suppressedLineKeys.removeAll()
            lineNavigationKeys.removeAll()
            cachedWebEditor = nil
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

    func stop() {
        autoScroll.stop()
        retryTimer?.invalidate()
        retryTimer = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        remappedKeys.removeAll()
        suppressedLineKeys.removeAll()
        lineNavigationKeys.removeAll()
        cachedWebEditor = nil
    }

    deinit { stop() }
}
