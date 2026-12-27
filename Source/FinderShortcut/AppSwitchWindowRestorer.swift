// Historical FinderShortcut implementation. Retained for recovery; do not run it alongside
// FinderShortcutMini.
// Restore a usable window after macOS activates an application, including via Win + Tab or a Dock click.
// The native application switcher may bring an app forward while all of its windows remain minimized. This
// helper sends the same reopen request as a Dock click when the app has no visible window. Alt + Tab is
// implemented separately by WindowSwitcher and targets individual windows.

import AppKit
import CoreGraphics

final class AppSwitchWindowRestorer {
    private let workspace = NSWorkspace.shared
    private var observer: NSObjectProtocol?
    private var scheduledRestore: DispatchWorkItem?
    private var lastRequest: (pid: pid_t, time: Date)?

    // Observe application activation rather than intercepting Win + Tab itself. This covers keyboard, Dock
    // and programmatic activation without overriding the system switcher's selection logic. Deliver
    // notifications on the main queue so the scheduled work and DockClickToggle share one ordering.
    func start() {
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication else { return }
            self?.scheduleRestore(for: application)
        }
    }

    // Cancel queued work before intentionally minimizing the current window. Otherwise the activation
    // caused by the preceding Dock click can immediately undo the minimize action. This only cancels
    // pending work, not a reopen already submitted to NSWorkspace.
    func cancelPendingRestore() {
        scheduledRestore?.cancel()
        scheduledRestore = nil
    }

    // Replace any previous request when the foreground app changes. Ignore the helper, accessory processes
    // and the Spotlight/Apps panels, which are not ordinary document windows. Wait 500 ms for macOS to
    // unhide a window or enter a different Space before deciding that a reopen is necessary.
    private func scheduleRestore(for application: NSRunningApplication) {
        scheduledRestore?.cancel()
        guard application.activationPolicy == .regular,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !["com.apple.apps.launcher", "com.apple.Spotlight"].contains(application.bundleIdentifier ?? "")
        else { return }

        let action = DispatchWorkItem { [weak self] in
            self?.restoreIfNecessary(application)
        }
        scheduledRestore = action

        // Allow macOS to finish moving to another Space or unhiding an app.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500), execute: action)
    }

    // Revalidate the process, its bundle URL and foreground status after the delay. A failed window-list
    // query is not proof that the app has no windows. Throttle repeated requests to the same PID for two
    // seconds because reopening may trigger another activation notification.
    // Open the existing bundle with activation enabled, without starting a second instance, prompting or
    // adding a recent item. The application decides whether to restore a minimized window or create a new
    // one.
    private func restoreIfNecessary(_ application: NSRunningApplication) {
        let pid = application.processIdentifier
        guard workspace.frontmostApplication?.processIdentifier == pid,
              !application.isTerminated,
              let url = application.bundleURL,
              let isVisible = Self.hasVisibleWindow(pid: pid),
              !isVisible else { return }

        if let previous = lastRequest,
           previous.pid == pid,
           Date().timeIntervalSince(previous.time) < 2 { return }
        lastRequest = (pid, Date())

        // Opening an already-running application sends its normal Dock-style
        // reopen request, which usually restores a minimized window.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        workspace.openApplication(at: url, configuration: configuration)
    }

    // Return true for an on-screen, nontransparent, layer-zero window owned by pid that is at least 40
    // points wide and high. Ignore desktop elements and small overlays that would otherwise prevent a
    // restore. Return nil when WindowServer cannot supply a list so the caller can fail safely.
    private static func hasVisibleWindow(pid: pid_t) -> Bool? {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        return windows.contains { window in
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return rect.width >= 40 && rect.height >= 40
        }
    }

    // Cancel delayed work and unregister the workspace observer. The callback holds a weak reference, so
    // it cannot keep the service alive after shutdown.
    deinit {
        scheduledRestore?.cancel()
        if let observer { workspace.notificationCenter.removeObserver(observer) }
    }
}
