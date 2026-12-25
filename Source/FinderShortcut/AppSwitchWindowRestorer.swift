import AppKit
import CoreGraphics

final class AppSwitchWindowRestorer {
    private let workspace = NSWorkspace.shared
    private var observer: NSObjectProtocol?
    private var scheduledRestore: DispatchWorkItem?
    private var lastRequest: (pid: pid_t, time: Date)?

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

    func cancelPendingRestore() {
        scheduledRestore?.cancel()
        scheduledRestore = nil
    }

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

    deinit {
        scheduledRestore?.cancel()
        if let observer { workspace.notificationCenter.removeObserver(observer) }
    }
}
