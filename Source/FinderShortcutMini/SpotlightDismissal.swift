import AppKit
import ApplicationServices
import Carbon

// Spotlight keeps the previous app frontmost. Check the visible panel, not the
// frontmost bundle ID. Never read the search query or clipboard contents.
final class SpotlightDismissal {
    private let marker: Int64 = 0x53504F54455343
    private var closing = false
    private var swallowRelease = false

    func handle(type: CGEventType, event: CGEvent) -> Bool {
        guard event.getIntegerValueField(.eventSourceUserData) != marker else { return false }
        if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
            closing = false
            return false
        }
        guard type == .keyDown || type == .keyUp else { return false }
        guard event.getIntegerValueField(.keyboardEventKeycode) == kVK_Escape else {
            if type == .keyDown { closing = false }
            return false
        }
        if type == .keyUp {
            defer { swallowRelease = false }
            return swallowRelease
        }
        if swallowRelease { return true }
        guard event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Spotlight").first
        else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.04)
        guard let window = windowFor(element),
              let panel = placeholder(window), ["Applications", "Clipboard"].contains(panel)
        else { return false }
        closing = true
        swallowRelease = true
        dismiss(element, pid: app.processIdentifier, remaining: 8)
        return true
    }

    private func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name, &result) == .success ? result : nil
    }

    private func windowFor(_ app: AXUIElement) -> AXUIElement? {
        (attribute(app, kAXWindowsAttribute as CFString) as? [AXUIElement])?.first
    }

    private func placeholder(_ window: AXUIElement) -> String? {
        guard let root = (attribute(window, kAXChildrenAttribute as CFString) as? [AXUIElement])?.first,
              let controls = attribute(root, kAXChildrenAttribute as CFString) as? [AXUIElement],
              let field = controls.first(where: { attribute($0, kAXRoleAttribute as CFString) as? String == kAXTextFieldRole })
        else { return nil }
        return attribute(field, kAXPlaceholderValueAttribute as CFString) as? String
    }

    private func dismiss(_ app: AXUIElement, pid: pid_t, remaining: Int) {
        guard closing, remaining > 0, windowFor(app) != nil else {
            closing = false
            return
        }
        // A single Escape returns to search. Continue only while Spotlight
        // still has a window and stop if the user starts a different action.
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: down)
            else { closing = false; return }
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            event.postToPid(pid)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(65)) { [weak self] in
            self?.dismiss(app, pid: pid, remaining: remaining - 1)
        }
    }
}
