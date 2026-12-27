// Legacy FinderShortcut entry point. This version intercepts editing shortcuts and Command + V itself. It
// is retained for recovery, and install.py disables its LaunchAgent when installing the current Mini.
// The Carbon handler owns Win + E and Win + Shift + 3. The editing tap handles contextual keyboard and
// mouse shortcuts, and the Dock observer is deliberately listen-only. To add a global hotkey, choose a
// unique event ID and update dispatch, registration and cleanup together. Do not add a competing
// registration for a shortcut already owned by Karabiner or macOS.

import AppKit
import Carbon
import Foundation

private let finderHotKey = EventHotKeyID(signature: 0x46494E44, id: 1)
private var screenshotLauncher: ScreenshotLauncher?

// Write startup and registration diagnostics to stderr. The installed LaunchAgent redirects this stream to
// registration.log, which is the first place to check for a hotkey conflict or missing permission.
private func log(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

// Open the current user’s home directory through NSWorkspace. This is the common path for Win + E and the
// --open command-line mode. Return the result so the service can report failure and the one-shot process
// can return an appropriate exit code.
private func openFinder() -> Bool {
    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
}

if CommandLine.arguments.dropFirst().first == "--open" {
    exit(openFinder() ? EXIT_SUCCESS : EXIT_FAILURE)
}

// Use an accessory application so the service can run an AppKit event loop without a Dock icon.
// The --open branch returns before this point and never competes for the registered hotkeys.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

var eventType = EventTypeSpec(
    eventClass: OSType(kEventClassKeyboard),
    eventKind: UInt32(kEventHotKeyPressed)
)
var eventHandler: EventHandlerRef?
let eventTarget = GetApplicationEventTarget()
// Install one Carbon dispatcher for the shared signature. Filter unrelated events before looking at
// the ID, since the ID is unique only within this service. The screenshot object is optional until
// its registration succeeds, so an unavailable screenshot action must not affect Win + E.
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

// Register the Finder command only after its handler is ready. A registration failure is fatal
// because a second copy of this service may already own the shortcut.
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
// The Dock observer and the activation observer share the same restorer. A deliberate minimize
// must cancel a pending reopen scheduled by the preceding application activation.
let restorer = AppSwitchWindowRestorer()
restorer.start()
log("Application-window restoration enabled.")
if let eventTarget {
    let screenshot = ScreenshotLauncher(signature: finderHotKey.signature, target: eventTarget)
    screenshotLauncher = screenshot
    let screenshotStatus = screenshot.register()
    if screenshotStatus == noErr {
        log("Command-Shift-3 registered for screenshot copy and preview.")
    } else {
        log("Unable to register Command-Shift-3: \(screenshotStatus)")
    }
}
let launcher = ClipboardLauncher()
let editingShortcuts = EditingShortcuts(clipboardLauncher: launcher)
DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
    launcher.requestConsent()
}
editingShortcuts.start()
let dockClickToggle = DockClickToggle(restorer: restorer)
dockClickToggle.start()
// Retain the observers until AppKit exits. Their C callbacks use unretained references, so releasing
// them during the event loop could leave dangling context pointers. Remove registrations on exit.
withExtendedLifetime((restorer, editingShortcuts, dockClickToggle)) { app.run() }
dockClickToggle.stop()
editingShortcuts.stop()
screenshotLauncher?.unregister()
if let hotKey { UnregisterEventHotKey(hotKey) }
if let eventHandler { RemoveEventHandler(eventHandler) }
