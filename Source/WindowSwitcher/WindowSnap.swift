import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

/// Handles physical Command+arrow gestures and resizes the focused standard window.
/// Geometry is in Accessibility coordinates, using the current display's work area.
final class WindowSnap {
    private struct SavedWindow {
        let element: AXUIElement
        var applied: CGRect
        let layout: SnapLayout
        var animation: UUID?
    }

    private struct Gesture {
        let window: AXUIElement
        var phase: SnapPhase
    }

    private struct MinimizedWindow {
        let element: AXUIElement
        let application: NSRunningApplication
        var frame: CGRect
        let layout: SnapLayout?
        let minimizedAt: Date
    }

    private var saved = [SavedWindow]()
    private var gesture: Gesture?
    private var lastMinimized: MinimizedWindow?
    private var consumed = Set<UInt16>()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retry: Timer?
    private let editingEventMarker: Int64 = 0x434F444558454449

    func start() {
        installIfPossible()
        if tap == nil {
            let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
                self?.installIfPossible()
            }
            retry = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func installIfPossible() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
                   (CGEventMask(1) << CGEventType.keyUp.rawValue) |
                   (CGEventMask(1) << CGEventType.flagsChanged.rawValue) |
                   (CGEventMask(1) << CGEventType.leftMouseDown.rawValue) |
                   (CGEventMask(1) << CGEventType.rightMouseDown.rawValue) |
                   (CGEventMask(1) << CGEventType.otherMouseDown.rawValue)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let snap = Unmanaged<WindowSnap>.fromOpaque(context).takeUnretainedValue()
                return snap.handle(type, event: event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: pointer
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        self.tap = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        retry?.invalidate()
        retry = nil
        log("Window Snap enabled: Command+arrows with native macOS tiling animation where available.")
    }

    private func handle(_ type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            consumed.removeAll()
            gesture = nil
            lastMinimized = nil
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // Karabiner reserves Command+F19/F20 for line navigation. Translate
        // in place and pass the event on before handling physical Win Snap.
        if type == .keyDown || type == .keyUp {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let modifiers = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
            if modifiers == .maskCommand && (code == kVK_F19 || code == kVK_F20) {
                let left = code == kVK_F19
                event.setIntegerValueField(.keyboardEventKeycode, value: Int64(left ? kVK_LeftArrow : kVK_RightArrow))
                event.flags.formUnion([.maskSecondaryFn, .maskNumericPad])
                var character = UniChar(left ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey)
                event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &character)
                return false
            }
        }
        // Keep document navigation synthesized by the text-editing helper.
        guard event.getIntegerValueField(.eventSourceUserData) != editingEventMarker else { return false }
        if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
            DispatchQueue.main.async { [weak self] in self?.clearSequence() }
            return false
        }
        let modifiers = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        if type == .flagsChanged {
            if !modifiers.contains(.maskCommand) {
                DispatchQueue.main.async { [weak self] in self?.gesture = nil }
            } else if modifiers != .maskCommand {
                DispatchQueue.main.async { [weak self] in self?.gesture = nil }
            }
            return false
        }

        let key = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp { return consumed.remove(key) != nil }
        guard type == .keyDown else { return false }
        guard modifiers == .maskCommand, let direction = SnapDirection(rawValue: key) else {
            DispatchQueue.main.async { [weak self] in self?.clearSequence() }
            return false
        }
        consumed.insert(key)
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { [weak self] in self?.apply(direction) }
        }
        return true
    }

    private func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let raw = attribute(application, kAXFocusedWindowAttribute as CFString),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        let window = raw as! AXUIElement
        guard attribute(window, kAXSubroleAttribute as CFString) as? String == kAXStandardWindowSubrole as String,
              (attribute(window, "AXFullScreen" as CFString) as? NSNumber)?.boolValue != true else { return nil }
        return window
    }

    private func apply(_ direction: SnapDirection) {
        let phase = gesture?.phase ?? .start
        let decision = SnapTransition.decide(direction, phase: phase,
                                             canRestore: lastMinimized != nil,
                                             minimizedLayout: lastMinimized?.layout)

        switch decision.action {
        case .none:
            gesture?.phase = decision.next

        case .restore, .restoreAndSnap:
            guard let minimized = lastMinimized else { return }
            guard restoreMinimized(minimized) else {
                // An invalid or externally restored record must not stop a
                // fresh Up from acting on the currently focused window.
                if lastMinimized == nil, phase == .start { apply(direction) }
                return
            }
            gesture = Gesture(window: minimized.element, phase: .restored(minimized.layout))
            if case .restoreAndSnap(let layout) = decision.action,
               let frame = windowFrame(minimized.element),
               snap(minimized.element, from: frame, to: layout) {
                gesture?.phase = decision.next
            }

        case .snap(let layout):
            guard let window = gesture?.window ?? focusedWindow(), let frame = windowFrame(window) else { return }
            lastMinimized = nil
            if snap(window, from: frame, to: layout) {
                gesture = Gesture(window: window, phase: decision.next)
            }

        case .minimize:
            guard let window = gesture?.window ?? focusedWindow(), let frame = windowFrame(window) else { return }
            let previous = savedWindow(window, matching: frame)
            let layout = phase.knownLayout ?? previous?.layout
            // Native tiling updates AXPosition and AXSize throughout the
            // animation. Save the destination, not an intermediate frame.
            let restoreFrame = previous?.animation != nil ? previous?.applied ?? frame : frame
            if minimize(window, frame: restoreFrame, layout: layout) {
                gesture = Gesture(window: window, phase: decision.next)
            }
        }
    }

    func clearSequence() {
        gesture = nil
        lastMinimized = nil
    }

    private func minimize(_ window: AXUIElement, frame: CGRect, layout: SnapLayout?) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              let application = NSRunningApplication(processIdentifier: pid),
              AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success else { return false }
        lastMinimized = MinimizedWindow(element: window, application: application, frame: frame,
                                         layout: layout, minimizedAt: Date())
        return true
    }

    private func restoreMinimized(_ minimized: MinimizedWindow) -> Bool {
        guard !minimized.application.isTerminated,
              let isMinimized = (attribute(minimized.element, kAXMinimizedAttribute as CFString) as? NSNumber)?.boolValue,
              isMinimized || Date().timeIntervalSince(minimized.minimizedAt) < 0.5 else {
            lastMinimized = nil
            return false
        }
        guard AXUIElementSetAttributeValue(minimized.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success else { return false }
        lastMinimized = nil
        minimized.application.activate(options: [])
        let application = AXUIElementCreateApplication(minimized.application.processIdentifier)
        _ = AXUIElementSetAttributeValue(application, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementPerformAction(minimized.element, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(minimized.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        let animationPending = saved.contains { CFEqual($0.element, minimized.element) && $0.animation != nil }
        if !animationPending, let current = windowFrame(minimized.element), !framesMatch(current, minimized.frame) {
            _ = setFrame(minimized.frame, on: minimized.element)
        }
        return true
    }

    private func savedWindow(_ window: AXUIElement, matching frame: CGRect) -> SavedWindow? {
        guard let index = saved.firstIndex(where: { CFEqual($0.element, window) }) else { return nil }
        let previous = saved[index]
        if previous.animation != nil || framesMatch(previous.applied, frame) { return previous }
        saved.remove(at: index)
        return nil
    }

    private func framesMatch(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.minX - second.minX) + abs(first.minY - second.minY)
        + abs(first.width - second.width) + abs(first.height - second.height) < 8
    }

    private func snap(_ window: AXUIElement, from current: CGRect, to layout: SnapLayout) -> Bool {
        guard let area = workArea(for: current) else { return false }
        let target = layout.frame(in: area)
        let previous = savedWindow(window, matching: current)
        if let previous, previous.animation != nil, previous.layout == layout { return true }

        if (previous?.animation != nil || !framesMatch(current, target)),
           performNativeTiling(layout, on: window) {
            let token = UUID()
            remember(window, frame: target, layout: layout, animation: token)
            // AXPress starts AppKit's built-in animation asynchronously. Allow
            // further key presses to retarget it immediately, then record the
            // final geometry only if this is still the latest destination.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(650)) { [weak self] in
                self?.finishNativeTiling(window, token: token, initialFrame: current, area: area)
            }
            return true
        }

        return applyDirectLayout(window, from: current, to: layout, in: area)
    }

    private func applyDirectLayout(_ window: AXUIElement, from current: CGRect, to layout: SnapLayout, in area: CGRect) -> Bool {
        let target = layout.frame(in: area)
        if !framesMatch(current, target), !setFrame(target, on: window) { return false }
        // Some apps have a minimum size. Align the actual window with the
        // requested right or bottom edge if its minimum exceeds the tile.
        if let resized = windowFrame(window) {
            let x = layout.horizontal == .right ? max(area.minX, target.maxX - resized.width) : target.minX
            let y = layout.vertical == .down ? max(area.minY, target.maxY - resized.height) : target.minY
            if abs(resized.minX - x) > 1 || abs(resized.minY - y) > 1 {
                _ = setPosition(CGPoint(x: x, y: y), on: window)
            }
        }
        guard let actual = windowFrame(window) else { return false }
        remember(window, frame: actual, layout: layout, animation: nil)
        return true
    }

    private func remember(_ window: AXUIElement, frame: CGRect, layout: SnapLayout, animation: UUID?) {
        saved.removeAll { CFEqual($0.element, window) }
        saved.append(SavedWindow(element: window, applied: frame, layout: layout, animation: animation))
        if saved.count > 100 { saved.removeFirst(saved.count - 100) }
    }

    private func finishNativeTiling(_ window: AXUIElement, token: UUID, initialFrame: CGRect, area: CGRect) {
        guard let index = saved.firstIndex(where: { CFEqual($0.element, window) && $0.animation == token }) else { return }
        guard let actual = windowFrame(window) else {
            saved.remove(at: index)
            return
        }
        let previous = saved[index]
        // A menu item may exist in an app without implementing native tiling.
        // Recover using Accessibility only if its focused window never moved.
        if !framesMatch(actual, previous.applied), framesMatch(actual, initialFrame),
           let focused = focusedWindow(), CFEqual(focused, window),
           (attribute(window, kAXMinimizedAttribute as CFString) as? NSNumber)?.boolValue != true {
            _ = applyDirectLayout(window, from: actual, to: previous.layout, in: area)
            if let index = saved.firstIndex(where: { CFEqual($0.element, window) && $0.animation == token }) {
                saved[index].animation = nil
                saved[index].applied = actual
            }
            return
        }
        saved[index].applied = actual
        saved[index].animation = nil
        if let minimized = lastMinimized, CFEqual(minimized.element, window) {
            lastMinimized?.frame = actual
        }
    }

    private func performNativeTiling(_ layout: SnapLayout, on window: AXUIElement) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.2)
        guard let focused = elementAttribute(application, kAXFocusedWindowAttribute as CFString), CFEqual(focused, window),
              let menuBar = elementAttribute(application, kAXMenuBarAttribute as CFString),
              let windowMenu = children(menuBar).first(where: { title($0) == "Window" }) else { return false }

        let windowItems = menuItems(windowMenu)
        let command: AXUIElement?
        if layout == .maximized {
            command = windowItems.first { title($0) == "Fill" }
        } else {
            let name: String
            switch layout {
            case .left: name = "Left"
            case .right: name = "Right"
            case .upperLeft: name = "Top Left"
            case .upperRight: name = "Top Right"
            case .lowerLeft: name = "Bottom Left"
            case .lowerRight: name = "Bottom Right"
            case .maximized: return false
            }
            guard let resize = windowItems.first(where: { title($0) == "Move & Resize" }) else { return false }
            command = menuItems(resize).first { title($0) == name }
        }
        guard let command,
              (attribute(command, kAXEnabledAttribute as CFString) as? NSNumber)?.boolValue == true else { return false }
        return AXUIElementPerformAction(command, kAXPressAction as CFString) == .success
    }

    private func elementAttribute(_ element: AXUIElement, _ name: CFString) -> AXUIElement? {
        guard let raw = attribute(element, name), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute as CFString) as? [AXUIElement] ?? []
    }

    private func menuItems(_ element: AXUIElement) -> [AXUIElement] {
        children(element).flatMap { child in
            attribute(child, kAXRoleAttribute as CFString) as? String == kAXMenuRole as String ? children(child) : [child]
        }
    }

    private func title(_ element: AXUIElement) -> String {
        attribute(element, kAXTitleAttribute as CFString) as? String ?? ""
    }

    private func workArea(for window: CGRect) -> CGRect? {
        let displays = NSScreen.screens.compactMap { screen -> (bounds: CGRect, work: CGRect)? in
            guard let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let bounds = CGDisplayBounds(display.uint32Value)
            let usable = screen.visibleFrame
            let work = CGRect(x: bounds.minX + usable.minX - screen.frame.minX,
                              y: bounds.minY + screen.frame.maxY - usable.maxY,
                              width: usable.width, height: usable.height)
            return (bounds, work)
        }
        let overlap: (CGRect) -> CGFloat = { bounds in
            let intersection = bounds.intersection(window)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        return displays.max { overlap($0.bounds) < overlap($1.bounds) }?.work
    }

    private func setPosition(_ position: CGPoint, on window: AXUIElement) -> Bool {
        var point = position
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }

    private func setFrame(_ frame: CGRect, on window: AXUIElement) -> Bool {
        var size = frame.size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        var canResize = DarwinBoolean(false)
        var canMove = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &canResize) == .success, canResize.boolValue,
              AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &canMove) == .success, canMove.boolValue else { return false }
        var resized = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success
        let moved = setPosition(frame.origin, on: window)
        if moved, let actual = windowFrame(window),
           !resized || abs(actual.width - frame.width) > 1 || abs(actual.height - frame.height) > 1 {
            // Some apps constrain a resize at the old position. Retry once
            // after moving so transitions from maximized to a quarter fit.
            resized = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success
            _ = setPosition(frame.origin, on: window)
        }
        return resized && moved
    }

    func stop() {
        retry?.invalidate()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        gesture = nil
        lastMinimized = nil
        consumed.removeAll()
    }
}
