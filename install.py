"""
Install or validate the portable shortcuts on a macOS account.
Run without arguments to compile, sign and validate both active helpers in a temporary directory.
Use --apply only on the destination Mac. It backs up the affected files and preferences before
replacing the helpers, registering LaunchAgents and merging macOS, Chrome and Rider settings.
Karabiner and VS Code use separate installation steps in README.md.
"""

import argparse
import os
import plistlib
import shutil
import subprocess
import tempfile
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
HOME = Path.home()
LIB = HOME / 'Library'
SUPPORT = LIB / 'Application Support'
PREFS = ROOT / 'Settings/preferences'
GUI = f'gui/{os.getuid()}'


# Pass arguments directly without a shell so paths with spaces stay intact. Treat a nonzero exit as a
# failure unless the caller explicitly marks a refresh step as best-effort.
def run(*args, check=True):
    return subprocess.run(args, check=check)


# Read XML and binary property lists through the same parser. Callers use the decoded keys rather than
# assuming a text encoding or depending on formatting.
def plist(path):
    return plistlib.loads(path.read_bytes())


# Prepare only WindowSwitcher and FinderShortcutMini in a temporary staging area. Derive installed paths
# from the destination account and validate the LaunchAgent label and RunAtLoad setting. Return
# source/destination maps, leaving the live installation untouched.
def build(temp):
    apps = {}
    agents = {}
    for name, label in [('WindowSwitcher', 'window-switcher'),
                        ('FinderShortcutMini', 'finder-shortcut-mini')]:
        source = temp / name
        shutil.copytree(ROOT / 'Source' / name, source)
        identifier = 'com.local.codex.' + label
        agent = plist(ROOT / 'LaunchAgents' / (identifier + '.plist'))
        assert agent['Label'] == identifier and agent['RunAtLoad']
        directory = SUPPORT / 'Codex' / name
        # FinderShortcutMini is a standalone executable with an explicit signing identifier and a log
        # redirected by launchd. WindowSwitcher is an application bundle with Info.plist and must be
        # opened in the background so login does not steal focus.
        if name == 'FinderShortcutMini':
            app = binary = source / name
            signing = ['--identifier', identifier]
            agent['ProgramArguments'] = [str(directory / name)]
            agent['StandardErrorPath'] = str(directory / 'registration.log')
        else:
            signing = []
            app = source / 'WindowSwitcher.app'
            binary = app / 'Contents/MacOS/WindowSwitcher'
            binary.parent.mkdir(parents=True)
            shutil.copy2(source / 'Info.plist', app / 'Contents')
            agent['ProgramArguments'] = ['/usr/bin/open', '-g', str(directory / app.name)]
        # Compile all Swift files for the helper, sign the result locally and verify its signature
        # before installation. A rebuilt binary may require renewed Accessibility and Screen Recording
        # grants. Validate the generated agent with plutil before returning it to the caller.
        run('swiftc', '-O', *sorted(source.glob('*.swift')), '-o', binary)
        run('codesign', '--force', '--sign', '-', *signing, app)
        run('codesign', '--verify', '--strict', app)
        apps[directory / app.name] = app
        config = source / (identifier + '.plist')
        config.write_bytes(plistlib.dumps(agent))
        run('plutil', '-lint', config)
        agents[LIB / 'LaunchAgents' / config.name] = config
    return apps, agents


# Yield only the defaults commands needed for the selected shortcuts. Do not import a complete
# preference domain from the source computer. A per-key merge preserves unrelated settings on the
# destination Mac.
def changes():
    hotkeys = plist(PREFS / 'custom-native-hotkeys.plist')['AppleSymbolicHotKeys']
    # The selected AppleSymbolicHotKeys IDs cover screenshot actions, Show Desktop, Spaces and Apps.
    # Preserve the enabled flag, including entries intentionally disabled to free a conflicting
    # shortcut. Only supply a key tuple when the template contains one.
    for number in '28 29 30 31 36 79 80 81 82 160'.split():
        entry = hotkeys[number]
        enabled = int(entry['enabled'])
        value = ''
        if 'value' in entry:
            params = ','.join(map(str, entry['value']['parameters']))
            value = 'value={type=standard;parameters=(' + params + ');};'
        yield ('com.apple.symbolichotkeys', 'AppleSymbolicHotKeys', '-dict-add',
               number, '{enabled=' + str(enabled) + ';' + value + '}')
    # Chrome uses exact menu titles as keys. F16 and F17 are internal routes for bookmarks, avoiding the
    # global Win + D desktop shortcut. Localized menu titles must match the installed Chrome language.
    chrome = plist(PREFS / 'chrome-menu-shortcuts.plist')['NSUserKeyEquivalents']
    for title, shortcut in chrome.items():
        yield ('com.google.Chrome', 'NSUserKeyEquivalents', '-dict-add', title, shortcut)
    # Configure the built-in New Terminal at Folder service for Ctrl + Shift + T. Finder supplies the
    # selected directory; this does not launch Terminal globally from applications that lack the
    # service.
    service = 'com.apple.Terminal - New Terminal at Folder - newTerminalAtFolder'
    key = plist(PREFS / 'pbs-services.plist')['NSServicesStatus'][service]['key_equivalent']
    yield ('pbs', 'NSServicesStatus', '-dict-add', service, '{key_equivalent="' + key + '";}')
    # Use standard function keys without Fn, enable native writing-direction commands and set the
    # screenshot directory under the current user's home. These changes apply to the account, not just
    # the two helpers.
    yield ('-g', 'com.apple.keyboard.fnState', '-bool', 'true')
    yield ('-g', 'NSAllowsBaseWritingDirectionKeyBindings', '-bool', 'true')
    yield ('com.apple.screencapture', 'location', '-string', str(HOME / 'Pictures/Screenshots'))


# Save the original destinations and preference domains before any changes. The return is implicit: a
# failed copy raises and prevents the caller from starting the installation. Keep the existing directory
# hierarchy to make recovery paths unambiguous.
def backup(targets, commands):
    # Use local wall-clock time with a year-first, zero-padded timestamp so Finder name sorting is
    # chronological. Create the directory exclusively. If two runs share a second, append microseconds
    # rather than overwrite a prior backup.
    now = datetime.now().astimezone()
    stamp = now.strftime('%Y-%m-%d_%H-%M-%S')
    dest = ROOT / 'Backups' / stamp
    try:
        dest.mkdir(mode=0o700, parents=True)
    except FileExistsError:
        dest = dest.with_name(f'{stamp}_{now.microsecond:06d}')
        dest.mkdir(mode=0o700)
    (dest / 'README.txt').write_text(
        f'Created in Mac local time: {now.isoformat(timespec="seconds")}\n'
        'Created before install.py --apply. File paths are relative to the home directory.\n'
        'macOS preference domains are saved as plist files.\n'
        'absent.txt lists destinations that did not exist before installation.\n',
        encoding='utf-8',
    )
    print('Local backup:', dest, flush=True)
    missing = []
    # Copy existing destinations with ditto to preserve bundle structure and metadata. Record missing
    # files instead of inventing an empty backup. During recovery these paths distinguish newly
    # installed files from files that previously existed.
    for path in targets:
        if path.exists():
            copy = dest / path.relative_to(HOME)
            copy.parent.mkdir(parents=True, exist_ok=True)
            run('ditto', path, copy)
        else:
            missing.append(str(path))
    # Export each affected preference domain once. The global domain is addressed as -g. A missing
    # domain is recorded in absent.txt, while a failed export of an existing domain aborts the backup.
    domains = subprocess.check_output(['defaults', 'domains'], text=True).strip().split(', ')
    for domain in sorted({cmd[0] for cmd in commands}):
        if domain == '-g' or domain in domains:
            run('defaults', 'export', domain, dest / (domain + '.plist'))
        else:
            missing.append(domain)
    (dest / 'absent.txt').write_text('\n'.join(missing))


# The default path is a dry run. Validate the user and chosen Rider profile, build the helpers and stop
# after validation unless --apply is explicit. Do not run as root because paths, login agents and
# preferences belong to the current GUI user.
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--apply', action='store_true')
    parser.add_argument('--rider', type=Path, help='Existing Rider configuration directory')
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error('Use the regular logged-in user, without sudo.')
    # Use a single detected Rider profile automatically. When several versions coexist, require --rider
    # for installation to avoid replacing a keymap in the wrong version. With no Rider profile, skip its
    # settings.
    profiles = sorted((SUPPORT / 'JetBrains').glob('Rider20*'))
    rider = args.rider or (profiles[0] if len(profiles) == 1 else None)
    if rider and rider not in profiles:
        parser.error('Choose an existing Rider profile.')
    if len(profiles) > 1 and not rider:
        print('Multiple Rider profiles. Specify --rider:', *profiles)
        if args.apply:
            return parser.error('Choose a Rider profile.')
    files = {}
    if rider:
        base = ROOT / 'Settings/rider'
        files = {rider / p.relative_to(base): p for p in base.rglob('*.xml')}
    commands = list(changes())
    print('Rider:', rider, 'Preferences:', len(commands))
    with tempfile.TemporaryDirectory() as temp:
        apps, agents = build(Path(temp))
        if not args.apply:
            print('Build, signatures and agent checks passed. No installation.')
            return
        # Stop before making changes if a relevant process is running. Chrome and Rider can write cached
        # preferences on exit, and a running helper can retain old registrations or keep an application
        # bundle in use.
        for app in ('Google Chrome', 'rider', 'FinderShortcut', 'FinderShortcutMini', 'WindowSwitcher'):
            if subprocess.run(['pgrep', '-x', app], stdout=subprocess.DEVNULL).returncode == 0:
                parser.error('Close before installation: ' + app)
        # Back up the legacy FinderShortcut agent too. Disable it before loading Mini because both
        # versions claim some of the same exclusive hotkeys. Leave the legacy executable available for
        # recovery.
        finder = LIB / 'LaunchAgents/com.local.codex.finder-shortcut.plist'
        backup([*apps, *agents, *files, finder], commands)
        if finder.exists():
            label = GUI + '/' + finder.stem
            run('launchctl', 'disable', label)
            if subprocess.run(['launchctl', 'print', label], capture_output=True).returncode == 0:
                run('launchctl', 'bootout', label)
        for path in agents:
            label = GUI + '/' + path.stem
            if subprocess.run(['launchctl', 'print', label], capture_output=True).returncode == 0:
                run('launchctl', 'bootout', label)
        # After unloading existing agents, replace the helper binaries, Rider files and generated
        # agents. Remove an old application bundle instead of merging it so obsolete resources and
        # signature files do not survive. Apply preferences only after the new destinations exist.
        for path, src in {**apps, **files, **agents}.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            if path.is_dir() and path in apps:
                shutil.rmtree(path)
            run('ditto', src, path)
        (HOME / 'Pictures/Screenshots').mkdir(parents=True, exist_ok=True)
        for cmd in commands:
            run('defaults', 'write', *cmd)
        for path in agents:
            # Enable and bootstrap each agent in the current GUI domain. RunAtLoad starts the service
            # now and at future logins. Accessibility and Screen Recording permissions still require the
            # user's approval.
            run('launchctl', 'enable', GUI + '/' + path.stem)
            run('launchctl', 'bootstrap', GUI, path)
        # Refresh the Services cache and, where available, ask macOS to reload shortcut settings. These
        # are best-effort refreshes. Chrome and Rider still need to be reopened to read their changed
        # configuration.
        for action in ('-flush', '-update'):
            run('/System/Library/CoreServices/pbs', action, check=False)
        refresh = Path('/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings')
        if refresh.exists():
            run(refresh, '-u', check=False)
        print('Grant Accessibility and Screen Recording to WindowSwitcher and FinderShortcutMini. Reopen Chrome and Rider.')


if __name__ == '__main__':
    main()
