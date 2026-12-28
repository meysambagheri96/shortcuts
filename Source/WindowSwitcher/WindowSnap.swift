// Execute Win + arrow gestures on the active standard window. The transition table in
// SnapTransitions.swift decides what to do. This class owns the event tap, the selected window, temporary
// restoration state and the native tiling fallback. Ctrl + Win + arrows must remain available to Mission
// Control for changing Spaces.
// Karabiner sends Command + F19/F20 for plain Home/End. This handler converts those chords into Command +
// Left/Right before the snap check. FinderShortcutMini marks synthesized document-navigation events
// separately to keep Ctrl + Home/End out of the window manager.

import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

/// Handles physical Command+arrow gestures and resizes the focused standard window.
/// Geometry is in Accessibility coordinates, using the current display's work area.
final class WindowSnap {
    // Keep the last applied frame, layout and optional animation token for one AX window. An older
    // asynchronous completion must not overwrite a newer destination.
    private struct SavedWindow {
        let element: AXUIElement
        var applied: CGRect
        let layout: SnapLayout
        var animation: UUID?
    }

    // Keep the initial target and current transition phase together. A minimize operation can transfer
    // focus, but the next key in the same gesture should still refer to the original window.
    private struct Gesture {
        let window: AXUIElement
        var phase: SnapPhase
    }

    // Retain the window, owning application, pre-minimize geometry, optional layout and timestamp for Win
    // + Up. This is a single recent restore candidate, not a list of every minimized window.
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
    var onEscape: (() -> Bool)?
    private var consumed = Set<UInt16>()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retry: Timer?
    private let editingEventMarker: Int64 = 0x434F444558454449

    // Try to install the tap immediately and retry every three seconds while Accessibility is unavailable.
    // Stop retrying when installation succeeds.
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

    // Listen for key-down, key-up, modifier changes and mouse-down at the session level. This tap can
    // consume a physical snap gesture but must pass unrelated input through. Keep the port and run-loop
    // source alive and perform window work on the main queue rather than blocking the event callback.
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

    // Recover after tap interruption by clearing key, gesture and restore state. Rewrite the internal
    // line-navigation chords on both press and release, and pass through tagged editing events before
    // checking physical Win Snap. This order keeps cursor movement separate from resizing.
    // Only plain Command + arrow is eligible. Ignore hardware auto-repeat so a held direction cannot
    // traverse multiple phases. Consume the matching key-up even when Win was released first. Modifier
    // changes and unrelated actions clear the appropriate gesture state.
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
        // Reuse the session tap so the foreground app never receives the Escape that cancelled
        // Alt + Tab. Keep consuming repeats until key-up, even after the picker is hidden.
        if key == kVK_Escape {
            if consumed.contains(key) { return true }
            if modifiers.contains(.maskAlternate), event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
               onEscape?() == true {
                consumed.insert(key)
                return true
            }
        }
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

    // Require a foreground regular application with a focused standard AX window. Exclude full-screen
    // windows and nonstandard panels. Bound the accessibility query so an unresponsive app cannot freeze
    // the entire shortcut handler.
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

    // Ask the transition table for the next action. Use the existing gesture target when possible, and
    // advance state only after a successful operation. When a saved restore target is invalidated during a
    // fresh Up gesture, reevaluate Up against the currently focused window.
    // For a minimize during native tiling, prefer the intended destination over an intermediate animated
    // frame. For restoreAndSnap, restore first and then apply the lower quarter to that same window.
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

    // Drop the gesture and pending restore candidate when the user explicitly changes targets, such as a
    // mouse click or Alt + Tab. Otherwise a later Up could reopen an unrelated window.
    func clearSequence() {
        gesture = nil
        lastMinimized = nil
    }

    // Resolve the application from the window PID, set AXMinimized and save the frame, layout and time
    // only after the operation succeeds. A failed request must not replace the previous valid restore
    // candidate.
    private func minimize(_ window: AXUIElement, frame: CGRect, layout: SnapLayout?) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              let application = NSRunningApplication(processIdentifier: pid),
              AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success else { return false }
        lastMinimized = MinimizedWindow(element: window, application: application, frame: frame,
                                         layout: layout, minimizedAt: Date())
        return true
    }

    // Verify that the application and window are still valid. Allow a 500 ms grace period for the
    // AXMinimized flag to catch up with rapid key presses. Clear stale state rather than restoring an
    // unrelated window.
    // After unminimizing, activate the owner and raise the original window. Correct its frame only if no
    // native animation is pending and the current frame differs from the saved one.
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

    // Find the last record by AX identity. Accept it while animation is in progress or when current
    // geometry still matches. If the user manually resized or moved the window, discard the stale layout.
    private func savedWindow(_ window: AXUIElement, matching frame: CGRect) -> SavedWindow? {
        guard let index = saved.firstIndex(where: { CFEqual($0.element, window) }) else { return nil }
        let previous = saved[index]
        if previous.animation != nil || framesMatch(previous.applied, frame) { return previous }
        saved.remove(at: index)
        return nil
    }

    // Compare all four frame components with a combined tolerance of less than eight points. This absorbs
    // small rounding differences without treating a manual resize as the previous layout.
    private func framesMatch(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.minX - second.minX) + abs(first.minY - second.minY)
        + abs(first.width - second.width) + abs(first.height - second.height) < 8
    }

    // Select the work area and compute the requested tile. Avoid repeating a native animation already
    // moving toward the same layout. Prefer the system menu command for native motion, then store a unique
    // token and reconcile the final frame after 650 ms. If native tiling is unavailable, use Accessibility
    // directly.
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

    // Resize and move the window to the tile. Some apps enforce a minimum size; read back the actual
    // dimensions and align the requested right or bottom edge without placing the window outside the work
    // area. Remember the resulting geometry rather than assuming the exact requested dimensions were
    // accepted.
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

    // Replace an older record for this AX element, append the new state and cap the list at 100 windows.
    // The most recent token owns the final geometry update.
    private func remember(_ window: AXUIElement, frame: CGRect, layout: SnapLayout, animation: UUID?) {
        saved.removeAll { CFEqual($0.element, window) }
        saved.append(SavedWindow(element: window, applied: frame, layout: layout, animation: animation))
        if saved.count > 100 { saved.removeFirst(saved.count - 100) }
    }

    // Ignore callbacks for superseded animations. If the menu command succeeded but the window never
    // moved, apply the direct fallback only while the same window is focused and not minimized. Do not
    // override a frame changed by the user or another command. Update a pending restore record with the
    // settled geometry.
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

    // Recheck the focused AX element and its owner before invoking a menu item. Use Window > Fill for
    // maximization and Window > Move & Resize for halves and quarters. These English titles may be absent
    // in localized or custom menus. Missing or disabled entries return false so snap can use the direct
    // path.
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

    // Validate the Core Foundation type before returning an AX element. A missing window or menu bar is a
    // normal failure during application changes.
    private func elementAttribute(_ element: AXUIElement, _ name: CFString) -> AXUIElement? {
        guard let raw = attribute(element, name), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    // Read a container's accessible children and return an empty list when the control has no usable child
    // array. This makes unsupported menus fail without a forced cast.
    private func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute as CFString) as? [AXUIElement] ?? []
    }

    // Extract entries from the intermediate menu container exposed by AppKit. The caller searches these
    // entries by exact title rather than by their position.
    private func menuItems(_ element: AXUIElement) -> [AXUIElement] {
        children(element).flatMap { child in
            attribute(child, kAXRoleAttribute as CFString) as? String == kAXMenuRole as String ? children(child) : [child]
        }
    }

    // Read the accessibility title for a native menu command. A missing title must never match one of the
    // requested actions.
    private func title(_ element: AXUIElement) -> String {
        attribute(element, kAXTitleAttribute as CFString) as? String ?? ""
    }

    // Convert each screen's AppKit visibleFrame into top-left Accessibility coordinates using the
    // corresponding CG display bounds. Exclude the Dock and menu bar. Choose the display with the greatest
    // overlap with the current window so snap stays on its monitor.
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

    // Write a single AXPosition value. This separate operation also lets the direct layout path correct
    // alignment after an application enforces a minimum size.
    private func setPosition(_ position: CGPoint, on window: AXUIElement) -> Bool {
        var point = position
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }

    // Check that both size and position are writable before changing either. Resize and then move. Some
    // apps constrain the first resize at the old location, so retry once after moving when the dimensions
    // are still wrong. Return success only if both requested operations succeed.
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

    // Cancel retry work and detach the tap and run-loop source. Discard the active gesture, remembered
    // minimized window and consumed key releases so a stopped service cannot finish an old gesture.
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
