import AppKit
import Carbon
import CoreGraphics

/// Middle-click scrolling in the active application. The click point defines
/// the neutral position. Deliver wheel events at the current pointer location.
final class AutoScroll {
    private static let scrollMarker: Int64 = 0x4D494E495343524C
    private static let deadZone: CGFloat = 12
    private var timer: Timer?
    private var anchor = CGPoint.zero
    private var targetPID: pid_t = 0
    private var panel: NSPanel?
    private var swallowMiddleUp = false
    private var swallowEscapeUp = false
    private var dragging = false
    private var remainder = CGPoint.zero
    private var lastTick: TimeInterval = 0

    func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stop()
            swallowMiddleUp = false
            swallowEscapeUp = false
            return false
        }
        if type == .scrollWheel && event.getIntegerValueField(.eventSourceUserData) == Self.scrollMarker {
            return false
        }
        if type == .keyUp && swallowEscapeUp && event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) {
            swallowEscapeUp = false
            return true
        }
        if type == .otherMouseUp && event.getIntegerValueField(.mouseEventButtonNumber) == 2 {
            guard swallowMiddleUp else { return false }
            swallowMiddleUp = false
            if dragging { stop() }
            return true
        }
        if timer != nil {
            switch type {
            case .keyDown:
                stop()
                if event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) {
                    swallowEscapeUp = true
                    return true
                }
            case .leftMouseDown, .rightMouseDown, .scrollWheel, .flagsChanged:
                stop()
            case .otherMouseDown:
                stop()
                if event.getIntegerValueField(.mouseEventButtonNumber) == 2 {
                    swallowMiddleUp = true
                    return true
                }
            default:
                break
            }
            return false
        }
        guard type == .otherMouseDown, event.getIntegerValueField(.mouseEventButtonNumber) == 2,
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
              let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
              canScroll(at: event.location, pid: app.processIdentifier) else { return false }
        swallowMiddleUp = true
        anchor = event.location
        targetPID = app.processIdentifier
        dragging = false
        remainder = .zero
        lastTick = ProcessInfo.processInfo.systemUptime
        let tick = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.scroll() }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
        DispatchQueue.main.async { [weak self] in self?.showIndicator() }
        return true
    }

    private func canScroll(at point: CGPoint, pid: pid_t) -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.025)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return false }
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return false }
        // Leave links, tab bars, buttons and menus with the application.
        let protectedRoles: Set<String> = [
            "AXLink", "AXButton", "AXTabGroup", "AXRadioButton", "AXMenu", "AXMenuItem",
            "AXMenuBar", "AXToolbar", "AXScrollBar", "AXSlider", "AXCheckBox", "AXPopUpButton",
            "AXTextField", "AXComboBox", "AXDisclosureTriangle", "AXTitleBar", "AXSplitter"
        ]
        let contentRoles: Set<String> = [
            "AXWebArea", "AXScrollArea", "AXTextArea", "AXList", "AXOutline", "AXTable", "AXGrid"
        ]
        let deadline = ProcessInfo.processInfo.systemUptime + 0.075
        for _ in 0..<18 {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            AXUIElementSetMessagingTimeout(element, 0.015)
            var role: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
                  let name = role as? String else { return false }
            if protectedRoles.contains(name) { return false }
            if contentRoles.contains(name) { return true }
            if name == "AXWindow" || name == "AXApplication" { return false }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            element = (parent as! AXUIElement)
        }
        return false
    }

    static func speed(_ displacement: CGFloat) -> CGFloat {
        let distance = max(0, abs(displacement) - deadZone)
        let velocity = min(3200, distance * (3 + distance / 55))
        return displacement < 0 ? -velocity : velocity
    }

    private func scroll() {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID,
              let pointer = CGEvent(source: nil)?.location else { stop(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = min(now - lastTick, 0.05)
        lastTick = now
        let dx = pointer.x - anchor.x
        let dy = pointer.y - anchor.y
        if swallowMiddleUp && hypot(dx, dy) > Self.deadZone { dragging = true }
        remainder.x -= Self.speed(dx) * elapsed
        remainder.y -= Self.speed(dy) * elapsed
        let horizontal = Int32(remainder.x)
        let vertical = Int32(remainder.y)
        guard horizontal != 0 || vertical != 0 else { return }
        remainder.x -= CGFloat(horizontal)
        remainder.y -= CGFloat(vertical)
        guard let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: vertical, wheel2: horizontal, wheel3: 0) else { stop(); return }
        // Posting at the anchor would warp the pointer back on every tick.
        wheel.location = pointer
        wheel.flags = []
        wheel.setIntegerValueField(.eventSourceUserData, value: Self.scrollMarker)
        wheel.post(tap: .cghidEventTap)
    }

    private func showIndicator() {
        guard timer != nil, let screen = NSScreen.screens.first else { return }
        let frame = CGRect(x: anchor.x - 15, y: screen.frame.maxY - anchor.y - 15, width: 30, height: 30)
        let overlay = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.level = .popUpMenu
        overlay.ignoresMouseEvents = true
        overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let image = NSImageView(frame: CGRect(origin: .zero, size: frame.size))
        image.image = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right", accessibilityDescription: "Auto-scroll")
        image.contentTintColor = .white
        image.wantsLayer = true
        image.layer?.cornerRadius = 15
        image.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        overlay.contentView = image
        panel = overlay
        overlay.orderFrontRegardless()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
    }
}
