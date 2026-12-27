// Historical FinderShortcut implementation. Retained for recovery; do not run it alongside
// FinderShortcutMini.
// Open the macOS Spotlight Clipboard History panel for Win + V. Spotlight owns the history and its UI.
// This helper does not read or store clipboard entries. The current Mini receives an internal F18 chord
// from Karabiner; the legacy service intercepts Command + V in its editing tap.

import AppKit
import Carbon
import CoreGraphics

// Uses the system Spotlight shortcuts. It never reads the pasteboard.
final class ClipboardLauncher {
    private var opening = false
    private var requestedConsent = false

    // Ask macOS for event-posting access once per process. A successful preflight avoids an unnecessary
    // prompt. Record the result on stderr for the LaunchAgent log. A denied request is not retried on
    // every keystroke; after the user grants access, open() checks the current state again.
    func requestConsent() {
        guard !requestedConsent else { return }
        requestedConsent = true
        let granted = CGPreflightPostEventAccess() || CGRequestPostEventAccess()
        let status = granted ? "Accessibility posting permission is granted." :
                              "Accessibility posting permission is pending user approval."
        FileHandle.standardError.write(Data((status + "\n").utf8))
    }

    // Ignore overlapping activations and check permission before generating any input. Send Cmd + Space
    // through the HID event stream to open ordinary Spotlight rather than the Apps grid. Wait 180 ms for
    // the process to receive focus, then address Cmd + 4 to Spotlight alone.
    // The additional 200 ms debounce prevents a second Win + V from toggling Spotlight while its view is
    // changing. If the event pair cannot be created, release the guard immediately. The delays are
    // heuristics, not confirmation that Clipboard History is enabled.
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

    // Send the Cmd + 4 down/up pair to the supplied Spotlight PID. Broadcasting this chord can select tab
    // four in the previously active browser. If the process is missing or event allocation fails, leave
    // the current app untouched.
    private func selectClipboard(in pid: pid_t) {
        guard let (down, up) = commandEvents(for: CGKeyCode(kVK_ANSI_4)) else { return }
        down.postToPid(pid)
        up.postToPid(pid)
    }

    // Use a private event source so physically held modifiers do not become part of the synthesized
    // shortcut. Both events carry Command. Supply the ASCII digit explicitly for the 4 key so a Persian
    // input source does not turn the shortcut into a different character. Return nil if either event is
    // unavailable.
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

    // Release the in-progress guard on the main queue. This marks the end of the launch attempt, not a
    // successful read of the Clipboard view.
    private func finish() {
        opening = false
    }
}
