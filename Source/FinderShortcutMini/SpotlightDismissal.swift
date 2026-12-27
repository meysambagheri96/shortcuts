// Close the entire Spotlight Apps or Clipboard panel with a single physical Escape. The first native
// Escape normally returns to Spotlight Search. A bounded sequence of targeted events completes dismissal
// without sending Escape to the underlying application. Normal Spotlight Search keeps its native behavior.

import AppKit
import ApplicationServices
import Carbon

// Spotlight keeps the previous app frontmost. Check the visible panel, not the
// frontmost bundle ID. Never read the search query or clipboard contents.
final class SpotlightDismissal {
    private let marker: Int64 = 0x53504F54455343
    private var closing = false
    private var swallowRelease = false

    // Recognize an unmodified Escape only when an eligible Spotlight window is present. Ignore events
    // tagged with this helper's marker. A different key or mouse press cancels pending dismissal, and a
    // held Escape cannot start a second sequence. Consume the corresponding release only if the press was
    // claimed.
    // The previous application can remain frontmost while Spotlight is visible. Look up Spotlight by
    // bundle ID and inspect its window rather than relying on foreground status. Use a short Accessibility
    // timeout and pass through the original key if the panel cannot be identified.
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

    // Read an Accessibility attribute without throwing on an unavailable or unsupported control. Only
    // structural attributes and the placeholder are needed; never query the user-entered search value or
    // clipboard items.
    private func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name, &result) == .success ? result : nil
    }

    // Return the first window exposed by the specified Spotlight instance. An empty window list or failed
    // accessibility query stops further synthetic input.
    private func windowFor(_ app: AXUIElement) -> AXUIElement? {
        (attribute(app, kAXWindowsAttribute as CFString) as? [AXUIElement])?.first
    }

    // Find the search field in the first group of the Spotlight window and read its placeholder, not its
    // contents. The current English UI labels are Applications and Clipboard. If the UI language or
    // hierarchy changes, inspect the new labels before extending the list of accepted modes.
    private func placeholder(_ window: AXUIElement) -> String? {
        guard let root = (attribute(window, kAXChildrenAttribute as CFString) as? [AXUIElement])?.first,
              let controls = attribute(root, kAXChildrenAttribute as CFString) as? [AXUIElement],
              let field = controls.first(where: { attribute($0, kAXRoleAttribute as CFString) as? String == kAXTextFieldRole })
        else { return nil }
        return attribute(field, kAXPlaceholderValueAttribute as CFString) as? String
    }

    // Post one tagged Escape down/up pair directly to the original Spotlight PID. Recheck the window every
    // 65 ms and stop when it disappears, the user begins another action or eight attempts have been made.
    // The later checks deliberately allow the intermediate Search state because the first Escape may have
    // changed the mode. A weak callback prevents delayed work from retaining a stopped helper.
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
