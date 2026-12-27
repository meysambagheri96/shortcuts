import AppKit
import Carbon
import CoreGraphics

// Uses the system Spotlight shortcuts. It never reads the pasteboard.
final class ClipboardLauncher {
    private var opening = false
    private var requestedConsent = false

    func requestConsent() {
        guard !requestedConsent else { return }
        requestedConsent = true
        let granted = CGPreflightPostEventAccess() || CGRequestPostEventAccess()
        let status = granted ? "Accessibility posting permission is granted." :
                              "Accessibility posting permission is pending user approval."
        FileHandle.standardError.write(Data((status + "\n").utf8))
    }

    func open() {
        guard !opening else { return }
        guard CGPreflightPostEventAccess() else {
            requestConsent()
            return
        }

        opening = true

        // Open the normal Spotlight search bar using the macOS shortcut.
        // This avoids displaying the Apps grid before switching modes.
        guard let (down, up) = commandEvents(for: CGKeyCode(kVK_Space)) else {
            finish()
            return
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)

        // Give Spotlight time to acquire keyboard focus before selecting Clipboard.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180)) { [weak self] in
            guard let self else { return }
            if let spotlight = NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.apple.Spotlight"
            ).first {
                self.selectClipboard(in: spotlight.processIdentifier)
            }
            // Debounce repeated requests while Spotlight switches modes.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
                self?.finish()
            }
        }
    }

    private func selectClipboard(in pid: pid_t) {
        guard let (down, up) = commandEvents(for: CGKeyCode(kVK_ANSI_4)) else { return }
        down.postToPid(pid)
        up.postToPid(pid)
    }

    private func commandEvents(for key: CGKeyCode) -> (CGEvent, CGEvent)? {
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return nil }
        down.flags = .maskCommand
        up.flags = .maskCommand
        if key == CGKeyCode(kVK_ANSI_4) {
            var digit = UniChar(UInt8(ascii: "4"))
            down.keyboardSetUnicodeString(stringLength: 1, unicodeString: &digit)
            up.keyboardSetUnicodeString(stringLength: 1, unicodeString: &digit)
        }
        return (down, up)
    }

    private func finish() {
        opening = false
    }
}
