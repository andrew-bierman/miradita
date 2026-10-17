#!/usr/bin/env python3
"""Guarded build/test entrypoint. Logs, temporary files and explicit outputs stay on SSD."""
import argparse
import os
from pathlib import Path
import subprocess
from storage_preflight import preflight

ROOT = Path(__file__).resolve().parents[1]


def output_paths(command):
    if not command or Path(command[0]).name not in ('xcodebuild', 'swift'):
        raise ValueError('Use xcodebuild or swift test/build only.')
    flags = ['-derivedDataPath', '-resultBundlePath', '-xctestrun', '--scratch-path', '--cache-path', '-archivePath', '-clonedSourcePackagesDirPath', '-packageCachePath', '-exportPath']
    paths = []
    for flag in flags:
        for i, arg in enumerate(command):
            if arg == flag:
                if i + 1 >= len(command): raise ValueError('Missing output path for ' + flag)
                paths.append(command[i + 1])
    if Path(command[0]).name == 'xcodebuild':
        if 'archive' in command and '-archivePath' not in command:
            raise ValueError('Archives require an explicit SSD -archivePath.')
        if '-exportArchive' in command and not {'-archivePath', '-exportPath'} <= set(command):
            raise ValueError('Archive exports require explicit SSD -archivePath and -exportPath.')
        if '-exportArchive' not in command and '-derivedDataPath' not in command and '-xctestrun' not in command:
            raise ValueError('Pass an explicit SSD -derivedDataPath or -xctestrun.')
        if any(x in command for x in ('test', 'test-without-building')) and '-resultBundlePath' not in command:
            raise ValueError('Tests require an explicit SSD -resultBundlePath.')
        if any(x.split('=', 1)[0] in ('SYMROOT', 'OBJROOT', 'DSTROOT', 'CONFIGURATION_BUILD_DIR', 'CONFIGURATION_TEMP_DIR') for x in command):
            raise ValueError('Custom build-root overrides require separate review; use -derivedDataPath.')
    elif len(command) < 2 or command[1] not in ('test', 'build') or not {'--scratch-path', '--cache-path'} <= set(command):
        raise ValueError('Swift requires explicit SSD --scratch-path and --cache-path.')
    return paths


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--log', required=True, type=Path)
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ['--'] else args.command
    os.chdir(ROOT)
    os.umask(0o077)
    try:
        temp = ROOT / '.build/TemporaryItems'
        preflight([ROOT, args.log, temp, *output_paths(command)])
        temp.mkdir(parents=True, exist_ok=True)
        args.log.parent.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, TMPDIR=str(temp) + '/')
        with args.log.open('x') as log:
            return subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT).returncode
    except (ValueError, OSError) as error:
        parser.exit(2, str(error) + '\n')

if __name__ == '__main__':
    raise SystemExit(main())
