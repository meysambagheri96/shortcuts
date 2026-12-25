import AppKit
import Carbon
import CoreGraphics

/// Capture the requested region, save it and copy it before showing an optional editor preview.
final class ScreenshotLauncher: NSObject {
    static let eventID: UInt32 = 3

    private let signature: OSType
    private let target: EventTargetRef
    private var hotKey: EventHotKeyRef?
    private var captureProcess: Process?
    private var previewPanel: NSPanel?
    private var previewTimer: Timer?
    private var previewURL: URL?

    init(signature: OSType, target: EventTargetRef) {
        self.signature = signature
        self.target = target
    }

    private func log(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    @discardableResult
    func register() -> OSStatus {
        RegisterEventHotKey(
            UInt32(kVK_ANSI_3), UInt32(cmdKey | shiftKey),
            EventHotKeyID(signature: signature, id: Self.eventID),
            target, UInt32(kEventHotKeyExclusive), &hotKey
        )
    }

    func capture() {
        guard captureProcess == nil else { return }
        hidePreview()

        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/Screenshots", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            log("Could not create screenshot directory: \(error.localizedDescription)")
            return
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "Screenshot \(formatter.string(from: Date()))"
        var url = directory.appendingPathComponent(name + ".png")
        var suffix = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(name) \(suffix).png")
            suffix += 1
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-t", "png", url.path]
        process.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async {
                self?.didCapture(url, status: finished.terminationStatus)
            }
        }
        captureProcess = process
        do {
            try process.run()
        } catch {
            captureProcess = nil
            log("Could not start screenshot: \(error.localizedDescription)")
        }
    }

    private func didCapture(_ url: URL, status: Int32) {
        captureProcess = nil
        guard status == 0, let data = try? Data(contentsOf: url),
              let image = NSImage(data: data), image.isValid else {
            log("Screenshot cancelled or unavailable (status \(status)).")
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
        if let tiff = image.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
        log("Screenshot saved and copied to clipboard.")
        showPreview(image, url: url)
    }

    private func showPreview(_ image: NSImage, url: URL) {
        hidePreview()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let width: CGFloat = 210
        let height: CGFloat = 154
        let frame = CGRect(x: area.maxX - width - 18, y: area.minY + 18, width: width, height: height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none

        let background = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        panel.contentView = background

        let thumbnail = NSButton(image: image, target: self, action: #selector(openPreview))
        thumbnail.frame = CGRect(x: 8, y: 29, width: width - 16, height: height - 37)
        thumbnail.isBordered = false
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        thumbnail.toolTip = "Open screenshot in Preview for editing"
        background.addSubview(thumbnail)

        let label = NSTextField(labelWithString: "Copied · Click to edit")
        label.frame = CGRect(x: 12, y: 7, width: width - 24, height: 15)
        label.font = .systemFont(ofSize: 11)
        label.alignment = .center
        background.addSubview(label)

        previewURL = url
        previewPanel = panel
        panel.orderFrontRegardless()
        let timer = Timer(timeInterval: 7, repeats: false) { [weak self] _ in
            self?.hidePreview()
        }
        previewTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func openPreview() {
        guard let url = previewURL else { return }
        hidePreview()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let preview = URL(fileURLWithPath: "/System/Applications/Preview.app")
        NSWorkspace.shared.open([url], withApplicationAt: preview, configuration: configuration)
    }

    private func hidePreview() {
        previewTimer?.invalidate()
        previewTimer = nil
        previewPanel?.orderOut(nil)
        previewPanel = nil
        previewURL = nil
    }

    func unregister() {
        hidePreview()
        captureProcess?.terminate()
        captureProcess = nil
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }
}
