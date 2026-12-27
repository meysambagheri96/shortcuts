"""Run without arguments to build and check. Use --apply on the destination Mac."""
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


def run(*args, check=True):
    return subprocess.run(args, check=check)


def plist(path):
    return plistlib.loads(path.read_bytes())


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
        run('swiftc', '-O', *sorted(source.glob('*.swift')), '-o', binary)
        run('codesign', '--force', '--sign', '-', *signing, app)
        run('codesign', '--verify', '--strict', app)
        apps[directory / app.name] = app
        config = source / (identifier + '.plist')
        config.write_bytes(plistlib.dumps(agent))
        run('plutil', '-lint', config)
        agents[LIB / 'LaunchAgents' / config.name] = config
    return apps, agents


def changes():
    hotkeys = plist(PREFS / 'custom-native-hotkeys.plist')['AppleSymbolicHotKeys']
    for number in '28 29 30 31 36 79 80 81 82 160'.split():
        entry = hotkeys[number]
        enabled = int(entry['enabled'])
        value = ''
        if 'value' in entry:
            params = ','.join(map(str, entry['value']['parameters']))
            value = 'value={type=standard;parameters=(' + params + ');};'
        yield ('com.apple.symbolichotkeys', 'AppleSymbolicHotKeys', '-dict-add',
               number, '{enabled=' + str(enabled) + ';' + value + '}')
    chrome = plist(PREFS / 'chrome-menu-shortcuts.plist')['NSUserKeyEquivalents']
    for title, shortcut in chrome.items():
        yield ('com.google.Chrome', 'NSUserKeyEquivalents', '-dict-add', title, shortcut)
    service = 'com.apple.Terminal - New Terminal at Folder - newTerminalAtFolder'
    key = plist(PREFS / 'pbs-services.plist')['NSServicesStatus'][service]['key_equivalent']
    yield ('pbs', 'NSServicesStatus', '-dict-add', service, '{key_equivalent="' + key + '";}')
    yield ('-g', 'com.apple.keyboard.fnState', '-bool', 'true')
    yield ('-g', 'NSAllowsBaseWritingDirectionKeyBindings', '-bool', 'true')
    yield ('com.apple.screencapture', 'location', '-string', str(HOME / 'Pictures/Screenshots'))


def backup(targets, commands):
    dest = ROOT / 'Backups' / ('before-' + datetime.now().strftime('%Y%m%d-%H%M%S'))
    dest.mkdir(mode=0o700)
    print('Local backup:', dest, flush=True)
    missing = []
    for path in targets:
        if path.exists():
            copy = dest / path.relative_to(HOME)
            copy.parent.mkdir(parents=True, exist_ok=True)
            run('ditto', path, copy)
        else:
            missing.append(str(path))
    domains = subprocess.check_output(['defaults', 'domains'], text=True).strip().split(', ')
    for domain in sorted({cmd[0] for cmd in commands}):
        if domain == '-g' or domain in domains:
            run('defaults', 'export', domain, dest / (domain + '.plist'))
        else:
            missing.append(domain)
    (dest / 'absent.txt').write_text('\n'.join(missing))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--apply', action='store_true')
    parser.add_argument('--rider', type=Path, help='Existing Rider configuration directory')
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error('Use the regular logged-in user, without sudo.')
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
        for app in ('Google Chrome', 'rider', 'FinderShortcut', 'FinderShortcutMini', 'WindowSwitcher'):
            if subprocess.run(['pgrep', '-x', app], stdout=subprocess.DEVNULL).returncode == 0:
                parser.error('Close before installation: ' + app)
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
        for path, src in {**apps, **files, **agents}.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            if path.is_dir() and path in apps:
                shutil.rmtree(path)
            run('ditto', src, path)
        (HOME / 'Pictures/Screenshots').mkdir(parents=True, exist_ok=True)
        for cmd in commands:
            run('defaults', 'write', *cmd)
        for path in agents:
            run('launchctl', 'enable', GUI + '/' + path.stem)
            run('launchctl', 'bootstrap', GUI, path)
        for action in ('-flush', '-update'):
            run('/System/Library/CoreServices/pbs', action, check=False)
        refresh = Path('/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings')
        if refresh.exists():
            run(refresh, '-u', check=False)
        print('Grant Accessibility and Screen Recording to WindowSwitcher and FinderShortcutMini. Reopen Chrome and Rider.')


if __name__ == '__main__':
    main()
