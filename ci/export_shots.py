import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

LANGUAGES = ('en', 'zh-Hans', 'zh-Hant', 'ja')
SCREENS = ('01-home', '02-batch', '03-styles', '04-date', '05-result')
EXPECTED = {f'store-{language}-{screen}' for language in LANGUAGES for screen in SCREENS}
EXPECTED.add('paid-01-paywall')
SHOT = re.compile(r'(?:' + '|'.join(sorted(EXPECTED)) + r')(?=[_.\s]|$)')
PNG_SIGNATURE = b'\x89PNG\r\n\x1a\n'


def export_manifest(source: Path, destination: Path) -> set[str]:
    manifest = json.loads((source / 'manifest.json').read_text(encoding='utf-8'))
    files = {}
    for test in manifest:
        for attachment in test.get('attachments', []):
            match = SHOT.search(attachment.get('suggestedHumanReadableName', ''))
            if not match:
                continue
            name = match.group()
            if name in files:
                raise ValueError(f'Duplicate attachment: {name}')
            path = source / attachment['exportedFileName']
            with path.open('rb') as stream:
                if stream.read(8) != PNG_SIGNATURE:
                    raise ValueError(f'Expected a PNG: {name}')
            files[name] = path
    if missing := EXPECTED - files.keys():
        raise ValueError(f'Missing attachments: {sorted(missing)}')
    destination.mkdir(parents=True, exist_ok=True)
    for name, path in files.items():
        shutil.copy2(path, destination / f'{name}.png')
    return set(files)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit('Usage: export_shots.py <result.xcresult> <output-directory>')
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments',
                        '--path', sys.argv[1], '--output-path', folder], check=True)
        names = export_manifest(Path(folder), Path(sys.argv[2]))
    print(f'Exported {len(names)} named screenshots')
