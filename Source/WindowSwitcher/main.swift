// Entry point for the per-window Alt + Tab switcher. A regular app with two windows contributes two cards;
// browser tabs inside one window share a card. Alt + Shift + Tab reverses the order. Releasing Alt or
// clicking a card activates that window. Middle-click requests a normal close of that single window.
// Escape or an outside click cancels the session. Outside clicks reach their original destination.
// Accessibility supplies window identity, focus and control. WindowServer supplies ordering and image
// identifiers. ScreenCaptureKit supplies optional previews. Win + arrows use WindowSnap.swift and
// SnapTransitions.swift, while Win + Tab remains the macOS application switcher.

import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import ScreenCaptureKit

private let bundleID = "com.local.codex.window-switcher"
private let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Codex/WindowSwitcher/registration.log")

// Append timestamped diagnostics under the current user's Application Support directory. The menu-bar app
// has no terminal attached, so permission, hotkey and activation failures need a persistent log. Log
// failures must not block window switching.
func log(_ message: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    if !FileManager.default.fileExists(atPath: logURL.path) {
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
    }
    if let handle = try? FileHandle(forWritingTo: logURL) {
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}

// Read one AX property and return nil when a window disappears, times out or does not implement that
// attribute. Callers must validate the type before interpreting the returned object.
func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name, &result) == .success ? result : nil
}

// Read AXPosition and AXSize as separate values. Both must be correctly typed and convertible before
// building a rectangle. A missing frame prevents reliable matching and placement, so callers skip that
// window rather than guessing.
func windowFrame(_ element: AXUIElement) -> CGRect? {
    guard let p = attribute(element, kAXPositionAttribute as CFString),
          let s = attribute(element, kAXSizeAttribute as CFString),
          CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
    else { return nil }
    var position = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &position),
          AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
    return CGRect(origin: position, size: size)
}

// Keep the AX element as the controllable identity. The optional WindowServer ID is for previews and can
// be missing for minimized windows. Store a snapshot of focus, title and geometry so the displayed list
// stays stable while the user cycles.
private struct WindowRecord {
    let application: NSRunningApplication
    let element: AXUIElement
    let title: String
    let frame: CGRect
    let minimized: Bool
    let zOrder: Int
    let windowID: CGWindowID?
    let wasFocused: Bool
}

// Represent a WindowServer entry without assuming it can be activated. The process ID, bounds, title and
// stacking order are used to match it to an AX window.
private struct ServerWindow {
    let pid: pid_t
    let frame: CGRect
    let id: CGWindowID
    let order: Int
    let title: String?
}

// Read all WindowServer entries except desktop elements, including off-screen entries that may correspond
// to minimized windows. Keep only layer-zero windows with complete geometry and identifiers. Retain the
// original enumeration index for the fallback stacking order.
private func serverWindows() -> [ServerWindow] {
    let raw = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    return raw.enumerated().compactMap { index, window in
        guard (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let id = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        return ServerWindow(pid: pid, frame: frame, id: id, order: index,
                            title: window[kCGWindowName as String] as? String)
    }
}

// Sum absolute differences across both origin coordinates and both dimensions. This is a matching score,
// not a physical distance. Small accessibility and WindowServer frame differences are tolerated by the
// caller.
private func frameDistance(_ first: CGRect, _ second: CGRect) -> CGFloat {
    abs(first.minX - second.minX) + abs(first.minY - second.minY)
        + abs(first.width - second.width) + abs(first.height - second.height)
}

// Enumerate ordinary running apps and ignore this service and terminated apps. Bound AX requests per
// process and skip very small windows. Prefer a matching title and then the closest geometry within the
// same PID. Use each server ID once so two similarly sized windows cannot share an image.
// Keep unmatched AX windows selectable. Use the app name when a window has no title. Seed the order with
// focus, minimized state, stacking order and a stable name fallback before applying visit history.
private func enumerateWindows() -> [WindowRecord] {
    let workspace = NSWorkspace.shared
    let frontPID = workspace.frontmostApplication?.processIdentifier
    let server = serverWindows()
    var usedWindowIDs = Set<CGWindowID>()
    var windows = [WindowRecord]()
    for application in workspace.runningApplications where application.activationPolicy == .regular {
        guard application.bundleIdentifier != bundleID, !application.isTerminated else { continue }
        let axApp = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 0.20)
        guard let appWindows = attribute(axApp, kAXWindowsAttribute as CFString) as? [AXUIElement] else { continue }
        let focused = attribute(axApp, kAXFocusedWindowAttribute as CFString)
        for window in appWindows {
            guard let frame = windowFrame(window), frame.width >= 70, frame.height >= 48 else { continue }
            let title = (attribute(window, kAXTitleAttribute as CFString) as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let minimized = (attribute(window, kAXMinimizedAttribute as CFString) as? NSNumber)?.boolValue ?? false
            let matches = server.filter {
                $0.pid == application.processIdentifier && !usedWindowIDs.contains($0.id)
                    && frameDistance($0.frame, frame) < 70
            }
            let match = matches.min { first, second in
                let firstExactTitle = !title.isEmpty && first.title == title
                let secondExactTitle = !title.isEmpty && second.title == title
                if firstExactTitle != secondExactTitle { return firstExactTitle }
                return frameDistance(first.frame, frame) < frameDistance(second.frame, frame)
            }
            if let match { usedWindowIDs.insert(match.id) }
            let isFocused = application.processIdentifier == frontPID && focused.map { CFEqual($0, window) } == true
            windows.append(WindowRecord(application: application, element: window,
                title: title.isEmpty ? (application.localizedName ?? "Window") : title,
                frame: frame, minimized: minimized, zOrder: match?.order ?? Int.max,
                windowID: match?.id, wasFocused: isFocused))
        }
    }
    return windows.sorted {
        if $0.wasFocused != $1.wasFocused { return $0.wasFocused }
        if $0.minimized != $1.minimized { return !$0.minimized }
        if $0.zOrder != $1.zOrder { return $0.zOrder < $1.zOrder }
        return ($0.application.localizedName ?? "", $0.title) < ($1.application.localizedName ?? "", $1.title)
    }
}

// Keep a session-local list of focused window identities, newest first.
// Maintain the most recently focused AX identities in memory for this login session. The title alone
// cannot distinguish multiple windows of the same app. Never store this history as a preference or on
// disk.
private final class WindowRecency {
    var onFocusChange: (() -> Void)?
    private let workspace = NSWorkspace.shared
    private var recent = [AXUIElement]()
    private var activationObserver: NSObjectProtocol?
    private var focusObserver: AXObserver?
    private var observedApp: AXUIElement?
    private var observedPID: pid_t?
    private var fallbackTimer: Timer?

    // Observe application activation and sample focus every half second. Some applications omit focus
    // notifications, so the timer is a fallback. Capture the initial foreground window immediately to seed
    // recency before the first Alt + Tab.
    func start() {
        activationObserver = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.captureFrontmost()
        }
        // Some applications do not publish focus-change notifications reliably.
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.captureFrontmost()
        }
        fallbackTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        captureFrontmost()
        log("Most-recently-used window tracking enabled.")
    }

    // Track only the active regular app. Move the AX observer when the PID changes and record the
    // currently focused window if the app exposes one. An unavailable focus attribute must not erase the
    // existing order.
    func captureFrontmost() {
        guard AXIsProcessTrusted(), let app = workspace.frontmostApplication,
              app.activationPolicy == .regular, app.bundleIdentifier != bundleID,
              !app.isTerminated else { return }
        if observedPID != app.processIdentifier { observe(app.processIdentifier) }
        guard let observedApp,
              let focused = attribute(observedApp, kAXFocusedWindowAttribute as CFString),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return }
        record(focused as! AXUIElement)
    }

    // Detach the previous observer before subscribing to this app's focused-window change notification.
    // Use the main run loop to serialize history changes with panel presentation. If the registration
    // fails, periodic sampling can still discover the active window.
    private func observe(_ pid: pid_t) {
        removeFocusObserver()
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        observedApp = app
        observedPID = pid

        var observer: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, context in
            guard let context else { return }
            Unmanaged<WindowRecency>.fromOpaque(context).takeUnretainedValue().captureFrontmost()
        }, &observer) == .success, let observer else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard AXObserverAddNotification(observer, app, kAXFocusedWindowChangedNotification as CFString, context) == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        focusObserver = observer
    }

    // Move the window to the front using CFEqual identity. Ignore a duplicate notification for the first
    // item, trim history to 256 records and notify the preview refresh hook only on an actual change.
    func record(_ window: AXUIElement) {
        if let first = recent.first, CFEqual(first, window) { return }
        recent.removeAll { CFEqual($0, window) }
        recent.insert(window, at: 0)
        if recent.count > 256 { recent.removeLast(recent.count - 256) }
        onFocusChange?()
    }

    // Refresh the focused entry, rank each live window by its position in recent and preserve the original
    // order for unvisited windows. Closed windows may still be in the history, but the result is built
    // solely from the current enumeration.
    func ordered(_ windows: [WindowRecord]) -> [WindowRecord] {
        if let focused = windows.first(where: { $0.wasFocused }) { record(focused.element) }
        // Retain the original z-order for windows not visited since this process started.
        let ranked = windows.enumerated().map { index, window in
            (index: index, window: window, rank: recent.firstIndex { CFEqual($0, window.element) } ?? Int.max)
        }
        return ranked.sorted {
            if $0.rank != $1.rank { return $0.rank < $1.rank }
            return $0.index < $1.index
        }.map(\.window)
    }

    // Remove the notification and run-loop source together before releasing the process reference. A stale
    // observer must not reorder the new application's windows.
    private func removeFocusObserver() {
        if let observer = focusObserver {
            if let app = observedApp {
                AXObserverRemoveNotification(observer, app, kAXFocusedWindowChangedNotification as CFString)
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        focusObserver = nil
        observedApp = nil
        observedPID = nil
    }

    // Invalidate the sampling timer and unsubscribe from both activation and AX notifications. Release the
    // old process state so a subsequent start can attach a fresh observer.
    func stop() {
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        if let activationObserver { workspace.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        removeFocusObserver()
    }

    // Use the same cleanup path on destruction. The explicit quit path can call stop() first, so repeated
    // cleanup must be harmless.
    deinit { stop() }
}

// Use a top-left origin for the scrollable card grid. AppKit otherwise positions rows from the bottom of
// the document view.
final class FlippedView: NSView {
    // Align the document origin with the top row of the card grid.
    override var isFlipped: Bool { true }
}

// A single interactive card. The icon doubles as a placeholder when no screenshot is available. The card
// reports user actions through closures; it does not close or activate apps directly.
final class WindowCard: NSView {
    private let preview = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let appLabel = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let onSelect: () -> Void
    private let onClose: () -> Void

    // Build the card from a window snapshot and the two callbacks. Keep the title and application
    // separate, mark minimized windows and truncate long labels rather than changing the grid dimensions.
    // Set the initial visual selection independently of actual app focus.
    fileprivate init(frame: CGRect, window: WindowRecord, onSelect: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onSelect = onSelect
        self.onClose = onClose
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.borderWidth = 2
        layer?.masksToBounds = true
        preview.frame = CGRect(x: 12, y: 49, width: frame.width - 24, height: frame.height - 60)
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.imageAlignment = .alignCenter
        preview.image = window.application.icon
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
        preview.layer?.cornerRadius = 7
        addSubview(preview)
        icon.frame = CGRect(x: 12, y: 16, width: 23, height: 23)
        icon.image = window.application.icon
        icon.imageScaling = .scaleProportionallyDown
        addSubview(icon)
        titleLabel.frame = CGRect(x: 42, y: 23, width: frame.width - 54, height: 18)
        titleLabel.stringValue = window.title
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        addSubview(titleLabel)
        appLabel.frame = CGRect(x: 42, y: 8, width: frame.width - 54, height: 14)
        appLabel.stringValue = (window.application.localizedName ?? "") + (window.minimized ? " · Minimized" : "")
        appLabel.font = .systemFont(ofSize: 10)
        appLabel.textColor = .secondaryLabelColor
        appLabel.lineBreakMode = .byTruncatingTail
        addSubview(appLabel)
        setSelected(false)
    }
    // The switcher creates cards programmatically. A decoded card would lack the selection and close
    // callbacks, so the coder initializer is intentionally unavailable.
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    // Allow the first click to choose a window even when the floating panel is not the key window.
    // Otherwise the click would merely activate the switcher.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Treat a hit on any label, icon or image as a hit on the card. Preserve nil outside the card so
    // neighboring cards remain independently clickable.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    // Convert the click to local coordinates and select only when it is inside the card bounds. Selection
    // follows the same activation path as releasing Alt.
    override func mouseDown(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onSelect() }
    }

    // Button number two is the middle button. Request normal closure only for a hit inside this card.
    // Forward other mouse buttons to AppKit.
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 && bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClose()
        } else {
            super.otherMouseDown(with: event)
        }
    }

    // Use the system accent to distinguish the selected card. This is a visual update only; switching
    // focus during cycling would reorder the list and disrupt the selection.
    func setSelected(_ selected: Bool) {
        layer?.backgroundColor = (selected ? NSColor.controlAccentColor.withAlphaComponent(0.19) : NSColor.controlBackgroundColor.withAlphaComponent(0.55)).cgColor
        layer?.borderColor = (selected ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
    }
    // Display the supplied image in the preview area. Leave the application icon in the label area so the
    // app remains identifiable when the preview is similar to another window.
    func setPreview(_ image: CGImage) {
        preview.image = NSImage(cgImage: image, size: .zero)
    }
}

// Coordinate the panel, selection, capture cache and hotkeys. The active selection timer identifies an
// open switching session, including the short interval before the panel appears.
final class WindowSwitcher: NSObject {
    private let recency = WindowRecency()
    private let windowSnap = WindowSnap()
    private var hotkeys = [EventHotKeyRef]()
    private var eventHandler: EventHandlerRef?
    private var panel: NSPanel?
    private var scrollView: NSScrollView?
    private var cards = [WindowCard]()
    private var windows = [WindowRecord]()
    private var selection = 0
    private var timer: Timer?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    // Store only the current in-memory capture, the process that owns it, its last geometry, optional
    // title and capture time. These fields are needed to reject stale images when a window ID is reused.
    private struct Preview {
        let pid: pid_t
        let image: CGImage
        let frame: CGRect
        let title: String?
        let captured: Date
    }

    private var previews = [CGWindowID: Preview]()
    private var previewRefresh: Task<Void, Never>?
    private var previewTimer: Timer?
    private var pendingPresentation: DispatchWorkItem?
    private var pendingClose: UUID?
    private var activationPending = false
    private var lastPermissionRequest: Date?
    private var statusItem: NSStatusItem?

    // Register exclusive Carbon hotkeys for Alt + Tab and Alt + Shift + Tab. Start focus tracking, Win
    // Snap and the menu-bar controls. Refresh previews on focus changes and every 1.5 seconds while no
    // switching session is active. Check permissions after startup so a missing grant does not prevent the
    // status menu from appearing.
    func start() {
        let target = GetApplicationEventTarget()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let install = InstallEventHandler(target, { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == 0x57494E53 else { return OSStatus(eventNotHandledErr) }
            let switcher = Unmanaged<WindowSwitcher>.fromOpaque(userData).takeUnretainedValue()
            switcher.handleHotkey(id.id)
            return noErr
        }, 1, &eventType, pointer, &eventHandler)
        guard install == noErr else { log("Could not install hotkey handler: \(install)"); return }
        register(key: UInt32(kVK_Tab), modifiers: UInt32(optionKey), id: 1)
        register(key: UInt32(kVK_Tab), modifiers: UInt32(optionKey | shiftKey), id: 2)
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Window Switcher")
        let menu = NSMenu()
        let permissions = NSMenuItem(title: "Check Permissions…", action: #selector(requestPermissions), keyEquivalent: "")
        permissions.target = self
        menu.addItem(permissions)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Window Switcher", action: #selector(quit), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
        status.menu = menu
        statusItem = status
        recency.onFocusChange = { [weak self] in
            guard let self, self.timer == nil else { return }
            self.preparePreviews()
        }
        recency.start()
        windowSnap.onEscape = { [weak self] in self?.cancelForEscape() ?? false }
        windowSnap.start()
        let refresh = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, self.timer == nil else { return }
            self.preparePreviews()
        }
        previewTimer = refresh
        RunLoop.main.add(refresh, forMode: .common)
        preparePreviews()
        log("Started trial switcher. Accessibility=\(AXIsProcessTrusted()), Screen Recording=\(CGPreflightScreenCaptureAccess()).")
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) { [weak self] in self?.requestPermissions() }
    }

    // Use a shared signature and distinct event IDs to distinguish forward and reverse cycling. Save only
    // successful registrations so quit can release exactly the installed hotkeys. Log failures for
    // shortcut conflicts.
    private func register(key: UInt32, modifiers: UInt32, id: UInt32) {
        var reference: EventHotKeyRef?
        let result = RegisterEventHotKey(key, modifiers, EventHotKeyID(signature: 0x57494E53, id: id), GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &reference)
        if result == noErr, let reference { hotkeys.append(reference); log("Registered hotkey \(id).") }
        else { log("Could not register hotkey \(id): \(result).") }
    }

    // Request Accessibility for enumeration and activation, and Screen Recording for thumbnails. The menu
    // action can recheck both grants. A missing image grant should degrade to icons rather than disable
    // all window selection.
    @objc func requestPermissions() {
        lastPermissionRequest = Date()
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        log("Permissions checked. Accessibility=\(AXIsProcessTrusted()), Screen Recording=\(CGPreflightScreenCaptureAccess()).")
    }

    // Clear any pending Win Snap gesture and ignore input while activation is pending. With an active
    // session, advance by one card in the chosen direction. Otherwise refresh the foreground record,
    // enumerate and order the windows, and choose the previous window when the first record is focused.
    // Reverse cycling starts at the end.
    // Poll the physical Option flag every 35 ms because Carbon reports the shortcut press, not the end of
    // the held-Alt gesture. Keep this timer active during preview preparation so a quick release can
    // finish before the panel appears.
    private func handleHotkey(_ id: UInt32) {
        windowSnap.clearSequence()
        guard !activationPending else { return }
        guard AXIsProcessTrusted() else {
            if lastPermissionRequest.map({ Date().timeIntervalSince($0) > 5 }) ?? true { requestPermissions() }
            log("Cannot enumerate or activate windows until Accessibility is granted.")
            return
        }
        if timer != nil {
            moveSelection(by: id == 2 ? -1 : 1)
        } else {
            recency.captureFrontmost()
            windows = recency.ordered(enumerateWindows())
            guard !windows.isEmpty else { log("No selectable windows."); return }
            selection = id == 2 ? windows.count - 1 : (windows.count > 1 && windows[0].wasFocused ? 1 : 0)
            let timer = Timer(timeInterval: 0.035, repeats: true) { [weak self] _ in
                guard let self else { return }
                if !CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate) {
                    self.finishSelection()
                }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
            monitorOutsideClicks()
            presentPreviews()
        }
    }

    // A nonactivating panel stays visible when another app receives a click. Observe both AppKit
    // routes for the duration of the session. Start before preview preparation so a click during the
    // short presentation delay also cancels the session.
    private func monitorOutsideClicks() {
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] _ in
            self?.cancelForOutsideClick(in: nil)
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: buttons) { [weak self] event in
            self?.cancelForOutsideClick(in: event.window)
            return event
        }
    }

    private func cancelForOutsideClick(in clickedWindow: NSWindow?) {
        guard timer != nil else { return }
        // Keep card actions and scrolling in the panel. A global click belongs to another app and
        // has no local window. Use hidePanel directly so releasing Alt cannot activate the selection.
        if let panel, clickedWindow === panel { return }
        hidePanel()
        log("Outside click dismissed the window picker.")
    }

    // Clear the session before the Alt-release timer can activate the current selection. The event
    // tap consumes Escape only when this method reports that a switching session was cancelled.
    private func cancelForEscape() -> Bool {
        guard timer != nil else { return false }
        hidePanel()
        log("Escape dismissed the window picker.")
        return true
    }

    // Build a floating grid sized to the current screen's usable area. The scroll view handles more rows
    // than fit vertically. Each card uses the captured list index for its callbacks. Use icons for
    // unmatched windows and show the current selection even without image access.
    private func showPanel() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 720)
        let cardWidth: CGFloat = min(220, max(140, (area.width - 68) / 4))
        let cardHeight: CGFloat = 157
        let gap: CGFloat = 12
        let columns = min(windows.count, max(1, Int((area.width - 60) / (cardWidth + gap))))
        let rows = (windows.count + columns - 1) / columns
        let width = CGFloat(columns) * cardWidth + CGFloat(columns - 1) * gap + 38
        let contentHeight = CGFloat(rows) * cardHeight + CGFloat(rows - 1) * gap + 22
        let height = min(area.height - 36, contentHeight + 58)
        let frame = CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = false
        let background = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 16
        background.layer?.masksToBounds = true
        panel.contentView = background
        let heading = NSTextField(labelWithString: CGPreflightScreenCaptureAccess() ? "Windows" : "Windows · enable Screen Recording for previews")
        heading.frame = CGRect(x: 19, y: height - 33, width: width - 38, height: 22)
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        background.addSubview(heading)
        let hint = NSTextField(labelWithString: "Tab: next  ·  Shift-Tab: previous  ·  Click: choose  ·  Middle-click: close")
        hint.frame = CGRect(x: 19, y: 7, width: width - 38, height: 15)
        hint.font = .systemFont(ofSize: 10)
        hint.textColor = .secondaryLabelColor
        background.addSubview(hint)
        let scroll = NSScrollView(frame: CGRect(x: 8, y: 27, width: width - 16, height: height - 67))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = contentHeight > scroll.frame.height
        scroll.autohidesScrollers = true
        let document = FlippedView(frame: CGRect(x: 0, y: 0, width: width - 16, height: contentHeight))
        scroll.documentView = document
        background.addSubview(scroll)
        cards = []
        for (index, window) in windows.enumerated() {
            let row = index / columns
            let col = index % columns
            let card = WindowCard(
                frame: CGRect(x: 11 + CGFloat(col) * (cardWidth + gap), y: 8 + CGFloat(row) * (cardHeight + gap), width: cardWidth, height: cardHeight),
                window: window,
                onSelect: { [weak self] in self?.chooseWindow(at: index) },
                onClose: { [weak self] in self?.closeWindow(at: index) }
            )
            if let image = preview(for: window) { card.setPreview(image) }
            document.addSubview(card)
            cards.append(card)
        }
        self.panel = panel
        scrollView = scroll
        updateSelection()
        let ready = windows.filter { preview(for: $0) != nil }.count
        panel.orderFrontRegardless()
        log("Showing \(windows.count) windows; previews ready at presentation=\(ready).")
    }

    // Wrap the index in either direction without rebuilding the list. The session begins only with a
    // nonempty window list, which is required for the modulo operation.
    private func moveSelection(by delta: Int) {
        selection = (selection + delta + windows.count) % windows.count
        updateSelection()
    }

    // Update every card's highlight and scroll the selected card into view if the panel is already
    // visible. The selection can change while waiting for the preview cache.
    private func updateSelection() {
        for (index, card) in cards.enumerated() { card.setSelected(index == selection) }
        if cards.indices.contains(selection) { cards[selection].superview?.scrollToVisible(cards[selection].frame) }
    }

    // Prefer an exact window ID and matching PID. A minimized window may lack a server ID; accept a
    // fallback only for one unambiguous match by PID, similar frame and compatible title. Return nil
    // rather than risk showing another window's contents.
    private func preview(for record: WindowRecord) -> CGImage? {
        let pid = record.application.processIdentifier
        if let id = record.windowID, let match = previews[id], match.pid == pid {
            return match.image
        }
        // Some minimized windows have no match in the WindowServer list.
        let matches = previews.values.filter {
            $0.pid == pid && frameDistance($0.frame, record.frame) < 70
                && ($0.title == record.title || $0.title == nil)
        }
        return matches.count == 1 ? matches.first?.image : nil
    }

    // Show cached images immediately when possible. If a new window has not been sampled, start a refresh
    // and bound the wait to 150 ms. The user can keep cycling or release Alt while waiting.
    private func presentPreviews() {
        let allowed = CGPreflightScreenCaptureAccess()
        if !allowed { previews.removeAll() }
        guard allowed, windows.contains(where: { preview(for: $0) == nil }) else {
            showPanel()
            return
        }
        // A newly opened window may not have been sampled yet. Bound the
        // wait, while keeping Alt release and additional Tab presses live.
        let request = DispatchWorkItem { [weak self] in self?.showReadyPanel() }
        pendingPresentation = request
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150), execute: request)
        preparePreviews()
    }

    // Both the capture completion and the deadline can request presentation. Check the pending request,
    // timer and existing panel and cancel the deadline before showing anything. This prevents a second
    // panel or a late panel after Alt was released.
    private func showReadyPanel() {
        guard pendingPresentation != nil, timer != nil, panel == nil else { return }
        pendingPresentation?.cancel()
        pendingPresentation = nil
        showPanel()
    }

    // Clear images if permission is lost and avoid overlapping refresh tasks. Compare current server
    // geometry and ownership to the cache. Refresh stale active-window images first and keep useful older
    // captures for minimized windows.
    // Use at most four concurrent captures. The main actor owns cache updates, and pending presentation
    // can complete after the batch. Do not fetch a fresh screenshot for every card on every Tab press.
    private func preparePreviews() {
        guard CGPreflightScreenCaptureAccess() else {
            previews.removeAll()
            return
        }
        guard previewRefresh == nil else { return }
        let apps = NSWorkspace.shared.runningApplications
        let regular = Set(apps.filter { $0.activationPolicy == .regular && !$0.isTerminated }.map(\.processIdentifier))
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let visible = serverWindows().filter { regular.contains($0.pid) && $0.frame.width >= 70 && $0.frame.height >= 48 }
        previews = previews.filter { regular.contains($0.value.pid) }
        let activeID = visible.first { $0.pid == frontPID }?.id
        let now = Date()
        let needsRefresh = visible.contains { window in
            guard let cached = previews[window.id], cached.pid == window.pid else { return true }
            return frameDistance(cached.frame, window.frame) >= 70 ||
                (window.id == activeID && now.timeIntervalSince(cached.captured) >= 1.5)
        }
        guard needsRefresh || pendingPresentation != nil else { return }
        previewRefresh = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.previewRefresh = nil
                if self.pendingPresentation != nil { self.showReadyPanel() }
            }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false),
                  !Task.isCancelled else { return }
            let candidates = content.windows.filter { window in
                guard let pid = window.owningApplication?.processID, regular.contains(pid),
                      window.windowLayer == 0, window.frame.width >= 70, window.frame.height >= 48 else { return false }
                return true
            }
            let ids = Set(candidates.map(\.windowID))
            self.previews = self.previews.filter { ids.contains($0.key) }
            let needed = candidates.filter { window in
                guard let old = self.previews[window.windowID], old.pid == window.owningApplication?.processID else { return true }
                return frameDistance(old.frame, window.frame) >= 70 || old.title != window.title ||
                    (window.windowID == activeID && now.timeIntervalSince(old.captured) >= 1.5)
            }.sorted { $0.windowID == activeID && $1.windowID != activeID }
            // Limit parallel captures to avoid saturating WindowServer.
            await withTaskGroup(of: (CGWindowID, Preview?).self) { group in
                var queue = needed.makeIterator()
                for _ in 0..<4 {
                    guard let next = queue.next() else { break }
                    group.addTask { await Self.capture(next) }
                }
                for await (id, preview) in group {
                    guard !Task.isCancelled else { group.cancelAll(); return }
                    if let preview { self.previews[id] = preview }
                    if let next = queue.next() { group.addTask { await Self.capture(next) } }
                }
            }
        }
    }

    // Capture one independent SCWindow without the pointer. Use a width of 440 pixels and constrain the
    // height to 80–360 pixels to bound memory and capture cost. Return the ID with a nil preview when
    // cancellation, missing ownership or capture failure makes the result unusable.
    private static func capture(_ window: SCWindow) async -> (CGWindowID, Preview?) {
        guard !Task.isCancelled, let pid = window.owningApplication?.processID else { return (window.windowID, nil) }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        configuration.width = 440
        configuration.height = min(360, max(80, Int(440 * window.frame.height / max(window.frame.width, 1))))
        configuration.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else {
            return (window.windowID, nil)
        }
        return (window.windowID, Preview(pid: pid, image: image, frame: window.frame, title: window.title, captured: Date()))
    }

    // Reject stale card indices or a click during an outstanding close. Store the selected index before
    // calling the same completion routine used for Alt release.
    private func chooseWindow(at index: Int) {
        guard panel != nil, windows.indices.contains(index), pendingClose == nil else { return }
        selection = index
        log("Mouse selected a window.")
        finishSelection()
    }

    // Press the window's native close button so the owning app can prompt for unsaved work. Never
    // terminate the whole process. After 350 ms, confirm that the token still belongs to this panel and
    // re-enumerate the windows.
    // If the window remains, bring it forward to expose any save dialog. If it disappeared, preserve the
    // selection by AX identity where possible, otherwise clamp the old index. Hide the panel if no windows
    // remain.
    private func closeWindow(at index: Int) {
        guard panel != nil, windows.indices.contains(index), pendingClose == nil else { return }
        let window = windows[index]
        guard let rawCloseButton = attribute(window.element, kAXCloseButtonAttribute as CFString),
              CFGetTypeID(rawCloseButton) == AXUIElementGetTypeID() else {
            log("This window has no accessible Close button.")
            NSSound.beep()
            return
        }
        let closeButton = rawCloseButton as! AXUIElement
        // Press the window's real Close button so the owning app can handle saving changes.
        let result = AXUIElementPerformAction(closeButton, kAXPressAction as CFString)
        log("Middle-click requested normal window close; AXPress status=\(result.rawValue).")
        guard result == .success else { NSSound.beep(); return }
        let token = UUID()
        pendingClose = token
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) { [weak self] in
            guard let self, self.pendingClose == token, self.panel != nil else { return }
            self.pendingClose = nil
            let selectedBefore = self.windows.indices.contains(self.selection) ? self.windows[self.selection].element : nil
            let updated = self.recency.ordered(enumerateWindows())
            if updated.contains(where: { CFEqual($0.element, window.element) }) {
                // The app may be asking the user to save changes. Bring that window forward.
                self.selection = self.windows.firstIndex { CFEqual($0.element, window.element) } ?? self.selection
                self.finishSelection()
                return
            }
            guard !updated.isEmpty else { self.hidePanel(); return }
            let preserved = selectedBefore.flatMap { element in updated.firstIndex { CFEqual($0.element, element) } }
            let nextIndex = preserved ?? min(index, updated.count - 1)
            self.panel?.orderOut(nil)
            self.panel = nil
            self.windows = updated
            self.selection = nextIndex
            self.showPanel()
            log("Closed window removed from switcher; \(updated.count) windows remain.")
        }
    }

    // Snapshot the chosen window before clearing the card list. Hide the switcher immediately and defer
    // activation briefly so Dock's restore animation cannot hold the overlay on screen. Block new
    // switching gestures until activation finishes.
    private func finishSelection() {
        guard timer != nil, windows.indices.contains(selection), pendingClose == nil else { return }
        let selected = windows[selection]
        hidePanel()
        activationPending = true
        // Let AppKit commit the panel dismissal before a synchronous AX restore
        // can block the main thread while the Dock animates a minimized window.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(32)) { [weak self] in
            guard let self else { return }
            defer { self.activationPending = false }
            self.activateWindow(selected)
        }
    }

    // Skip an app that has exited. Restore a minimized window, activate its app and raise the selected AX
    // element. Set the main window and update recency only for a successful raise.
    private func activateWindow(_ selected: WindowRecord) {
        let app = selected.application
        guard !app.isTerminated else { return }
        if selected.minimized { AXUIElementSetAttributeValue(selected.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        app.activate(options: [])
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let raise = AXUIElementPerformAction(selected.element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(selected.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        if raise == .success { recency.record(selected.element) }
        log("Selected a window; AXRaise status=\(raise.rawValue).")
    }

    // Stop the Alt-release timer, cancel queued presentation and invalidate pending close callbacks. Make
    // the overlay transparent and noninteractive before ordering it out. Release card and window
    // references so stale clicks cannot affect the next session.
    private func hidePanel() {
        timer?.invalidate()
        timer = nil
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        globalClickMonitor = nil
        localClickMonitor = nil
        pendingClose = nil
        pendingPresentation?.cancel()
        pendingPresentation = nil
        panel?.ignoresMouseEvents = true
        panel?.alphaValue = 0
        panel?.orderOut(nil)
        panel = nil
        scrollView = nil
        cards.removeAll()
        windows.removeAll()
    }

    // Tear down the panel, preview refresh, focus tracking and Win Snap tap. Release Carbon registrations
    // and remove the event handler before terminating the menu-bar application.
    @objc private func quit() {
        hidePanel()
        previewTimer?.invalidate()
        previewRefresh?.cancel()
        previews.removeAll()
        recency.onFocusChange = nil
        recency.stop()
        windowSnap.stop()
        for hotkey in hotkeys { UnregisterEventHotKey(hotkey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        NSApplication.shared.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let switcher = WindowSwitcher()
switcher.start()
withExtendedLifetime(switcher) { app.run() }
