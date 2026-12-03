import argparse
import json
import sys

parser = argparse.ArgumentParser()
parser.add_argument('--promax', action='store_true')
options = parser.parse_args()
candidates = []
for runtime, devices in json.load(sys.stdin)['devices'].items():
    if 'iOS-' not in runtime:
        continue
    version = tuple(int(part) for part in runtime.rsplit('iOS-', 1)[-1].split('-') if part.isdigit())
    for device in devices:
        if device.get('isAvailable') and device['name'].startswith('iPhone'):
            rank = (version, options.promax and 'Pro Max' in device['name'])
            candidates.append((rank, device))
if not candidates:
    sys.exit('No available iPhone simulator.')
_, selected = max(candidates, key=lambda candidate: candidate[0])
print(selected['name'], file=sys.stderr)
print(selected['udid'])
