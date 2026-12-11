#!/usr/bin/env python3
"""Check that the Kotlin and Swift lab rigs carry exactly the same measured values.

The mouth socket and jaw hinge were measured from the GLB files once and copied into both
platforms by hand, so this guard fails if the two drift apart.

    python3 tools/lab/check_parity.py
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KOTLIN = ROOT / 'android/app/src/main/java/jp/signlink/blowmagic/CreatureLabRig.kt'
SWIFT = ROOT / 'ios/BlowMagic/CreatureLabModel.swift'

FIELDS = [
    'upperLipLocalInHead', 'lowerLipLocalInJaw', 'forwardLocalInHead', 'restMouthWorld',
]
SCALARS = ['jawOpenSign', 'maxExtraJawDegrees']


def parse_kotlin(text):
    blocks = {}
    for name in ('TREX', 'FIRE_DRAGON'):
        start = text.index('val %s = CreatureSpec(' % name)
        end = text.index('\n    )', start)
        blocks[name] = text[start:end]
    return blocks


def parse_swift(text):
    blocks = {}
    for key, name in (('trex', 'trex'), ('fire-dragon', 'fireDragon')):
        start = text.index('static let %s = CreatureLabSpec(' % name)
        end = text.index('\n    )', start)
        blocks[key] = text[start:end]
    return blocks


def numbers(block, field):
    match = re.search(field + r'\s*[:=]\s*(floatArrayOf|Vec3)\(([^)]*)\)', block)
    if not match:
        return None
    return [round(float(v.strip().rstrip('f')), 5) for v in match.group(2).split(',') if v.strip()]


def numbers_scalar(block, field):
    match = re.search(field + r'\s*[:=]\s*(-?[0-9.]+)f?', block)
    return None if not match else round(float(match.group(1)), 5)


def main():
    kotlin = parse_kotlin(KOTLIN.read_text())
    swift = parse_swift(SWIFT.read_text())
    pairs = [('TREX', 'trex'), ('FIRE_DRAGON', 'fire-dragon')]
    failures = 0
    for k_name, s_name in pairs:
        for field in FIELDS:
            lhs = numbers(kotlin[k_name], field)
            rhs = numbers(swift[s_name], field)
            if lhs is None or rhs is None:
                print('FAIL %s.%s missing (kotlin=%r swift=%r)' % (k_name, field, lhs, rhs))
                failures += 1
                continue
            if len(lhs) != len(rhs) or any(abs(a - b) > 1e-5 for a, b in zip(lhs, rhs)):
                print('FAIL %s.%s kotlin=%r swift=%r' % (k_name, field, lhs, rhs))
                failures += 1
            else:
                print('PASS %s.%s %r' % (k_name, field, lhs))
        for field in SCALARS:
            lhs = numbers_scalar(kotlin[k_name], field)
            rhs = numbers_scalar(swift[s_name], field)
            if lhs is None or rhs is None or abs(lhs - rhs) > 1e-6:
                print('FAIL %s.%s kotlin=%r swift=%r' % (k_name, field, lhs, rhs))
                failures += 1
            else:
                print('PASS %s.%s %r' % (k_name, field, lhs))
        for name, block in (('kotlin', kotlin[k_name]), ('swift', swift[s_name])):
            jaw = re.search(r'jawBone\s*=\s*"([^"]+)"', block)
            print('INFO %s %s jawBone=%s' % (k_name, name, jaw.group(1) if jaw else '?'))
    print('ALL PARITY CHECKS PASSED' if failures == 0 else '%d PARITY FAILURE(S)' % failures)
    return 0 if failures == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
