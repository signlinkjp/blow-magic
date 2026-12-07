#!/usr/bin/env python3
"""Print the UDID of the newest available iPhone simulator runtime on this Mac."""
import json
import subprocess


def main():
    raw = subprocess.run(['xcrun', 'simctl', 'list', 'devices', 'available', '--json'],
                         check=True, capture_output=True, text=True).stdout
    devices = json.loads(raw)['devices']
    for runtime in sorted(devices, reverse=True):
        if 'iOS' not in runtime:
            continue
        for device in devices[runtime]:
            if device.get('isAvailable') and device['name'].startswith('iPhone'):
                print(device['udid'])
                return
    raise SystemExit('no available iPhone simulator')


if __name__ == '__main__':
    main()
