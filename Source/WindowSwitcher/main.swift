import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import ScreenCaptureKit

private let bundleID = "com.local.codex.window-switcher"
private let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Codex/WindowSwitcher/registration.log")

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

func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name, &result) == .success ? result : nil
}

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

private struct ServerWindow {
    let pid: pid_t
    let frame: CGRect
    let id: CGWindowID
    let order: Int
    let title: String?
}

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

private func frameDistance(_ first: CGRect, _ second: CGRect) -> CGFloat {
    abs(first.minX - second.minX) + abs(first.minY - second.minY)
        + abs(first.width - second.width) + abs(first.height - second.height)
}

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
private final class WindowRecency {
    var onFocusChange: (() -> Void)?
    private let workspace = NSWorkspace.shared
    private var recent = [AXUIElement]()
    private var activationObserver: NSObjectProtocol?
    private var focusObserver: AXObserver?
    private var observedApp: AXUIElement?
    private var observedPID: pid_t?
    private var fallbackTimer: Timer?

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

    func record(_ window: AXUIElement) {
        if let first = recent.first, CFEqual(first, window) { return }
        recent.removeAll { CFEqual($0, window) }
        recent.insert(window, at: 0)
        if recent.count > 256 { recent.removeLast(recent.count - 256) }
        onFocusChange?()
    }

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

    func stop() {
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        if let activationObserver { workspace.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        removeFocusObserver()
    }

    deinit { stop() }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class WindowCard: NSView {
    private let preview = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let appLabel = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let onSelect: () -> Void
    private let onClose: () -> Void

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
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onSelect() }
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 && bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClose()
        } else {
            super.otherMouseDown(with: event)
        }
    }

    func setSelected(_ selected: Bool) {
        layer?.backgroundColor = (selected ? NSColor.controlAccentColor.withAlphaComponent(0.19) : NSColor.controlBackgroundColor.withAlphaComponent(0.55)).cgColor
        layer?.borderColor = (selected ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
    }
    func setPreview(_ image: CGImage) {
        preview.image = NSImage(cgImage: image, size: .zero)
    }
}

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

    private func register(key: UInt32, modifiers: UInt32, id: UInt32) {
        var reference: EventHotKeyRef?
        let result = RegisterEventHotKey(key, modifiers, EventHotKeyID(signature: 0x57494E53, id: id), GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &reference)
        if result == noErr, let reference { hotkeys.append(reference); log("Registered hotkey \(id).") }
        else { log("Could not register hotkey \(id): \(result).") }
    }

    @objc func requestPermissions() {
        lastPermissionRequest = Date()
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        log("Permissions checked. Accessibility=\(AXIsProcessTrusted()), Screen Recording=\(CGPreflightScreenCaptureAccess()).")
    }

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
            presentPreviews()
        }
    }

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

    private func moveSelection(by delta: Int) {
        selection = (selection + delta + windows.count) % windows.count
        updateSelection()
    }

    private func updateSelection() {
        for (index, card) in cards.enumerated() { card.setSelected(index == selection) }
        if cards.indices.contains(selection) { cards[selection].superview?.scrollToVisible(cards[selection].frame) }
    }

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

    private func showReadyPanel() {
        guard pendingPresentation != nil, timer != nil, panel == nil else { return }
        pendingPresentation?.cancel()
        pendingPresentation = nil
        showPanel()
    }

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

    private func chooseWindow(at index: Int) {
        guard panel != nil, windows.indices.contains(index), pendingClose == nil else { return }
        selection = index
        log("Mouse selected a window.")
        finishSelection()
    }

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

    private func hidePanel() {
        timer?.invalidate()
        timer = nil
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
