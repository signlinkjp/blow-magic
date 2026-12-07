#!/usr/bin/env python3
"""Assert the No.022 debug APK carries what the lab needs and nothing it must not.

    python3 tools/lab/verify_apk.py android/app/build/outputs/apk/debug/app-debug.apk
"""
import sys
import zipfile

REQUIRED = [
    'assets/models/trex.glb',
    'assets/models/fire-dragon.glb',
    'assets/models/lab-set.glb',
]
FORBIDDEN = ['ashwing']


def main(path):
    z = zipfile.ZipFile(path)
    names = z.namelist()
    wav = [n for n in names if n.startswith('res/raw/') and n.endswith('.wav')]
    if len(wav) != 15:
        raise SystemExit('expected 15 kit sounds, found %d' % len(wav))
    for required in REQUIRED:
        if required not in names:
            raise SystemExit('missing %s in %s' % (required, path))
    bad = [n for n in names if any(f in n.lower() for f in FORBIDDEN)]
    if bad:
        raise SystemExit('re-distribution-restricted asset packaged: %r' % bad)
    dex = [n for n in names if n.startswith('classes') and n.endswith('.dex')]
    found = False
    for name in dex:
        if b'CreatureLabActivity' in z.read(name):
            found = True
            break
    if not found:
        raise SystemExit('CreatureLabActivity is not in the debug APK dex')
    print('APK_OK sounds=%d models=%s dex=%d size=%d' % (
        len(wav), ','.join(REQUIRED), len(dex), len(open(path, 'rb').read())))


if __name__ == '__main__':
    main(sys.argv[1])
