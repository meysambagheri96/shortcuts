// External .NET Terminal is a local VS Code extension for macOS. It does not launch the application. VS
// Code owns F5 and the .NET debugger. This extension brings the corresponding Terminal window to the
// front and stops that debug session when its terminal session ends.
// The example in Settings/vscode/coreclr-example prepares Terminal before the build. Starting Terminal
// without its default shell prevents a second empty window. The extension must not issue its own open
// command, especially after closing the debug terminal.

const vscode = require('vscode');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const { basename } = require('node:path');
const exec = promisify(execFile);

// Execute AppleScript through osascript without a shell. Pass the application filename as a separate
// argument, so quotes or spaces in a path cannot alter the script. Cap a single automation request at
// four seconds. Return trimmed stdout; failures propagate to the debug-session error handler.
async function terminal(script, ...args) {
    const { stdout } = await exec('/usr/bin/osascript', ['-e', script, ...args], { timeout: 4000 });
    return stdout.trim();
}

// Check that Terminal is running before addressing it. Match a window by the configured program
// basename, unminimize it, raise it and return the selected tab's tty. Empty output means the window is
// not ready yet.
// The first matching title wins. This is ambiguous for concurrent runs with identical filenames or an
// old window with the same title. Once a tty is known, do not repeat the title lookup or reactivate the
// app during polling.
const focusWindow = `on run argv
    if application "Terminal" is not running then return ""
    tell application "Terminal"
        repeat with w in windows
            if name of w contains (item 1 of argv) then
                set miniaturized of w to false
                set index of w to 1
                activate
                return tty of selected tab of w
            end if
        end repeat
    end tell
    return ""
end run`;

// Accept only macOS pseudo-terminal device names. Check the device and then query the processes
// attached to that exact terminal using ps. A missing device or an empty process list means the session
// ended. Other errors must propagate rather than being interpreted as permission to stop the debugger.
// This observes the session, not individual .NET process IDs. A shell that remains open can keep the
// session alive. Avoid querying Terminal's windows after closure because automation can cause macOS to
// open a new shell.
async function hasSession(tty) {
    if (!/^\/dev\/ttys[0-9]+$/.test(tty)) throw new Error('Unexpected terminal identifier');
    try {
        await require('node:fs/promises').access(tty);
        const { stdout } = await exec('/bin/ps', ['-t', tty.slice(5), '-o', 'pid='], { timeout: 3000 });
        return stdout.trim().length > 0;
    } catch (error) {
        if (error.code === 'ENOENT' || (error.code === 1 && !error.stderr)) return false;
        throw error;
    }
}

// VS Code invokes this on debug activation. Register the diagnostic output channel, termination
// listener and tracker factory as disposables owned by the extension context. The map is keyed by VS
// Code session ID, so a stopped run cannot cancel another project's debugger.
function activate(context) {
    const sessions = new Map();
    const log = vscode.window.createOutputChannel('External .NET Terminal');
    context.subscriptions.push(log);
    // When the debugger exits naturally or the user stops it from VS Code, remove the session
    // immediately. A pending asynchronous poll checks the map again before requesting a stop.
    context.subscriptions.push(vscode.debug.onDidTerminateDebugSession(session => {
        sessions.delete(session.id);
    }));
    context.subscriptions.push(vscode.debug.registerDebugAdapterTrackerFactory('coreclr', {
        // Limit the tracker to coreclr launch configurations that explicitly use externalTerminal and
        // name a program. Attach requests and internal or integrated terminals have no external window
        // to control. A configuration that cannot be matched should continue with normal VS Code
        // behavior.
        createDebugAdapterTracker(session) {
            const config = session.configuration;
            if (config.request !== 'launch' || config.console !== 'externalTerminal' || !config.program) return;
            const program = basename(config.program);
            return {
                // The debug adapter may request runInTerminal and later announce a process. Either
                // signal can start the watcher. Register the session before awaiting anything to
                // prevent duplicate watchers. If the automation request fails, report it in Output >
                // External .NET Terminal and release this session's guard.
                onDidSendMessage(message) {
                    const launch = message.type === 'request' && message.command === 'runInTerminal';
                    const started = message.type === 'event' && message.event === 'process';
                    if ((!launch && !started) || sessions.has(session.id)) return;
                    sessions.set(session.id, true);
                    watch(session, program).catch(error => {
                        log.appendLine(error.message);
                        sessions.delete(session.id);
                    });
                }
            };
        }
    }));

    // Allow up to 15 seconds for the external window to appear, checking at 250 ms intervals. If no
    // matching title is found, leave debugging alone. After the first successful focus, monitor only
    // the tty at 700 ms intervals. Closing a tab should not affect another session in the same app.
    async function watch(session, program) {
        const deadline = Date.now() + 15000;
        let tty;
        while (sessions.has(session.id) && Date.now() < deadline) {
            tty = await terminal(focusWindow, program);
            if (tty) break;
            await new Promise(resolve => setTimeout(resolve, 250));
        }
        if (!tty) return;
        log.appendLine('Focused ' + program + ' on ' + tty);
        while (sessions.has(session.id)) {
            await new Promise(resolve => setTimeout(resolve, 700));
            if (!sessions.has(session.id)) return;
            // Check the same session again after the asynchronous process query. The user may have
            // stopped debugging while ps was running. Only request stopDebugging for this specific
            // session after the associated tty has ended.
            if (!(await hasSession(tty)) && sessions.has(session.id)) {
                log.appendLine('Terminal closed. Stopping ' + program);
                await vscode.debug.stopDebugging(session);
                return;
            }
        }
    }
}

module.exports = { activate };
