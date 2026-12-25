import AppKit
import Carbon
import Foundation

private let finderHotKey = EventHotKeyID(signature: 0x46494E44, id: 1)
private var clipboardLauncher: ClipboardLauncher?
private var screenshotLauncher: ScreenshotLauncher?

private func log(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

private func openFinder() -> Bool {
    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
}

if CommandLine.arguments.dropFirst().first == "--open" {
    exit(openFinder() ? EXIT_SUCCESS : EXIT_FAILURE)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

var eventType = EventTypeSpec(
    eventClass: OSType(kEventClassKeyboard),
    eventKind: UInt32(kEventHotKeyPressed)
)
var eventHandler: EventHandlerRef?
let eventTarget = GetApplicationEventTarget()
let handlerStatus = InstallEventHandler(eventTarget, { _, event, _ in
    guard let event else { return OSStatus(eventNotHandledErr) }
    var received = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &received
    )
    guard status == noErr, received.signature == finderHotKey.signature else {
        return OSStatus(eventNotHandledErr)
    }
    switch received.id {
    case finderHotKey.id:
        if !openFinder() { log("Finder could not open the Home folder.") }
    case ClipboardLauncher.eventID:
        clipboardLauncher?.open()
    case ScreenshotLauncher.eventID:
        screenshotLauncher?.capture()
    default:
        return OSStatus(eventNotHandledErr)
    }
    return noErr
}, 1, &eventType, nil, &eventHandler)

guard handlerStatus == noErr else {
    log("Unable to install the Finder shortcut handler: \(handlerStatus)")
    exit(EXIT_FAILURE)
}

var hotKey: EventHotKeyRef?
let registrationStatus = RegisterEventHotKey(
    UInt32(kVK_ANSI_E), UInt32(cmdKey), finderHotKey, eventTarget,
    UInt32(kEventHotKeyExclusive), &hotKey
)
guard registrationStatus == noErr else {
    log("Unable to register Command-E: \(registrationStatus)")
    exit(EXIT_FAILURE)
}

log("Command-E registered for Finder.")
let restorer = AppSwitchWindowRestorer()
restorer.start()
log("Application-window restoration enabled.")
if let eventTarget {
    let launcher = ClipboardLauncher(signature: finderHotKey.signature, target: eventTarget)
    clipboardLauncher = launcher
    let clipboardStatus = launcher.register()
    if clipboardStatus == noErr {
        log("Command-4 registered for Spotlight Clipboard History.")
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
            launcher.requestConsent()
        }
    } else {
        log("Unable to register Command-4: \(clipboardStatus)")
    }
    let screenshot = ScreenshotLauncher(signature: finderHotKey.signature, target: eventTarget)
    screenshotLauncher = screenshot
    let screenshotStatus = screenshot.register()
    if screenshotStatus == noErr {
        log("Command-Shift-3 registered for screenshot copy and preview.")
    } else {
        log("Unable to register Command-Shift-3: \(screenshotStatus)")
    }
}
let editingShortcuts = EditingShortcuts()
editingShortcuts.start()
let dockClickToggle = DockClickToggle(restorer: restorer)
dockClickToggle.start()
withExtendedLifetime((restorer, editingShortcuts, dockClickToggle)) { app.run() }
dockClickToggle.stop()
editingShortcuts.stop()
clipboardLauncher?.unregister()
screenshotLauncher?.unregister()
if let hotKey { UnregisterEventHotKey(hotKey) }
if let eventHandler { RemoveEventHandler(eventHandler) }
