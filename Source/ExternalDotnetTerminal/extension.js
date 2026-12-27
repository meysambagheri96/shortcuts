const vscode = require('vscode');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const { basename } = require('node:path');
const exec = promisify(execFile);

async function terminal(script, ...args) {
    const { stdout } = await exec('/usr/bin/osascript', ['-e', script, ...args], { timeout: 4000 });
    return stdout.trim();
}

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

function activate(context) {
    const sessions = new Map();
    const log = vscode.window.createOutputChannel('External .NET Terminal');
    context.subscriptions.push(log);
    context.subscriptions.push(vscode.debug.onDidTerminateDebugSession(session => {
        sessions.delete(session.id);
    }));
    context.subscriptions.push(vscode.debug.registerDebugAdapterTrackerFactory('coreclr', {
        createDebugAdapterTracker(session) {
            const config = session.configuration;
            if (config.request !== 'launch' || config.console !== 'externalTerminal' || !config.program) return;
            const program = basename(config.program);
            return {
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
            if (!(await hasSession(tty)) && sessions.has(session.id)) {
                log.appendLine('Terminal closed. Stopping ' + program);
                await vscode.debug.stopDebugging(session);
                return;
            }
        }
    }
}

module.exports = { activate };
