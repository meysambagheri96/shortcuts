import AppKit
import ApplicationServices

/// Adds a minimize/restore toggle to ordinary application-icon clicks in Dock.
/// Dock still receives every mouse event and handles launching, dragging and menus.
final class DockClickToggle {
    private struct Click {
        let application: NSRunningApplication
        let window: AXUIElement
        let restoring: Bool
        let location: CGPoint
        let timestamp: CGEventTimestamp
    }

    private let restorer: AppSwitchWindowRestorer
    private var minimizedWindows = [pid_t: AXUIElement]()
    private var mouseDown: Click?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retryTimer: Timer?

    init(restorer: AppSwitchWindowRestorer) {
        self.restorer = restorer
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
        let mask = (CGEventMask(1) << CGEventType.leftMouseDown.rawValue) |
                   (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let toggle = Unmanaged<DockClickToggle>.fromOpaque(context).takeUnretainedValue()
                toggle.handle(type, event: event)
                return Unmanaged.passUnretained(event)
            }, userInfo: pointer
        ) else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
        tap = port
        CGEvent.tapEnable(tap: port, enable: true)
        retryTimer?.invalidate()
        retryTimer = nil
        FileHandle.standardError.write(Data("Dock click minimize/restore enabled.\n".utf8))
    }

    private func handle(_ type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            mouseDown = nil
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }

        let modifiers = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        if type == .leftMouseDown {
            mouseDown = nil
            guard modifiers.isEmpty, event.getIntegerValueField(.mouseEventClickState) == 1,
                  let application = dockApplication(at: event.location) else { return }
            let pid = application.processIdentifier

            if let window = minimizedWindows[pid] {
                if minimized(window) == true {
                    mouseDown = Click(application: application, window: window, restoring: true,
                                      location: event.location, timestamp: event.timestamp)
                    return
                }
                minimizedWindows.removeValue(forKey: pid)
            }

            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let window = focusedWindow(of: pid), minimized(window) == false else { return }
            mouseDown = Click(application: application, window: window, restoring: false,
                              location: event.location, timestamp: event.timestamp)
            return
        }

        guard type == .leftMouseUp, let click = mouseDown else { return }
        mouseDown = nil
        guard modifiers.isEmpty, event.timestamp >= click.timestamp,
              event.timestamp - click.timestamp < 700_000_000,
              hypot(event.location.x - click.location.x, event.location.y - click.location.y) < 10,
              dockApplication(at: event.location)?.processIdentifier == click.application.processIdentifier else { return }

        // Let Dock finish its normal click before minimizing or restoring a window.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(click.restoring ? 300 : 100)) { [weak self] in
            self?.finish(click)
        }
    }

    private func finish(_ click: Click) {
        let pid = click.application.processIdentifier
        guard !click.application.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        if click.restoring {
            // Dock usually restores the window itself. If needed, use its native
            // AX minimized state; changing position or size is never necessary.
            if minimized(click.window) == true {
                guard AXUIElementSetAttributeValue(click.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success else { return }
                _ = AXUIElementPerformAction(click.window, kAXRaiseAction as CFString)
            }
            minimizedWindows.removeValue(forKey: pid)
        } else {
            guard minimized(click.window) == false else { return }
            restorer.cancelPendingRestore()
            // Press the native yellow window button to retain the Dock animation.
            if let button = elementAttribute(click.window, kAXMinimizeButtonAttribute),
               AXUIElementPerformAction(button, kAXPressAction as CFString) == .success {
                minimizedWindows[pid] = click.window
            } else if AXUIElementSetAttributeValue(click.window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success {
                minimizedWindows[pid] = click.window
            }
        }
    }

    private func dockApplication(at location: CGPoint) -> NSRunningApplication? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(dockElement, 0.15)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(dockElement, Float(location.x), Float(location.y), &element) == .success,
              let element,
              attribute(element, kAXSubroleAttribute as String) as? String == "AXApplicationDockItem",
              let url = attribute(element, kAXURLAttribute as String) as? URL,
              let bundleID = Bundle(url: url)?.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { application in
            application.bundleURL?.resolvingSymlinksInPath() == url.resolvingSymlinksInPath()
        }
    }

    private func focusedWindow(of pid: pid_t) -> AXUIElement? {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let window = elementAttribute(application, kAXFocusedWindowAttribute) ??
                           elementAttribute(application, kAXMainWindowAttribute),
              attribute(window, kAXSubroleAttribute as String) as? String == kAXStandardWindowSubrole as String else { return nil }
        return window
    }

    private func minimized(_ window: AXUIElement) -> Bool? {
        (attribute(window, kAXMinimizedAttribute as String) as? NSNumber)?.boolValue
    }

    private func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return value as! AXUIElement
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    func stop() {
        retryTimer?.invalidate()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        mouseDown = nil
        minimizedWindows.removeAll()
    }
}
