#!/usr/bin/env python3
"""Check that the No.022-B stage layer is identical on Android and iOS.

Everything the creature does in the shipping AR screen (breath -> jaw, gaze, blink, the settle
back to idle, the camera and the creature's placement) is written twice, once in Kotlin and once
in Swift, by hand. This guard fails when the two drift apart:

  * the shared constants are read out of both sources and compared,
  * the deterministic performance digest from each platform's test is compared.

    python3 tools/lab/check_stage_parity.py            (runs nothing, reads the saved results)
    python3 tools/lab/check_stage_parity.py K S        (explicit result files)
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KOTLIN = ROOT / 'android/app/src/main/java/jp/signlink/blowmagic/CreatureStageCore.kt'
SWIFT = ROOT / 'ios/BlowMagic/CreatureStageCore.swift'

# name in Kotlin, name in Swift, how to compare
SCALARS = [
    ('MAX_HEAD_YAW', 'maxHeadYaw'),
    ('MAX_HEAD_PITCH', 'maxHeadPitch'),
    ('NECK_SHARE', 'neckShare'),
    ('POWER_ATTACK', 'powerAttack'),
    ('POWER_RELEASE', 'powerRelease'),
    ('SETTLE_SECONDS', 'settleSeconds'),
    ('BLINK_PERIOD_SECONDS', 'blinkPeriodSeconds'),
    ('BLINK_OPEN_SECONDS', 'blinkOpenSeconds'),
    ('IDLE_GAZE_YAW', 'idleGazeYaw'),
    ('IDLE_GAZE_PITCH', 'idleGazePitch'),
    # framing: the fit is solved from these, so a drift changes how the creature is cropped
    ('MAX_WIDTH_FRACTION', 'maxWidthFraction'),
    ('MAX_HEIGHT_FRACTION', 'maxHeightFraction'),
    ('CENTER_Y_FRACTION', 'centerYFraction'),
    ('TOP_MIN_FRACTION', 'topMinFraction'),
    ('BOTTOM_MAX_FRACTION', 'bottomMaxFraction'),
    ('MIN_CAMERA_DISTANCE', 'minCameraDistance'),
    ('MAX_CAMERA_DISTANCE', 'maxCameraDistance'),
    # No.028-B: the dragon is framed on its body and head; these four decide how large it shows
    ('DRAGON_FOCUS_MIN_X', 'dragonFocusMinX'),
    ('DRAGON_FOCUS_MIN_Z', 'dragonFocusMinZ'),
    ('DRAGON_FOCUS_MAX_X', 'dragonFocusMaxX'),
    ('DRAGON_FOCUS_MAX_Y', 'dragonFocusMaxY'),
    ('DRAGON_FOCUS_MAX_Z', 'dragonFocusMaxZ'),
    ('DRAGON_MAX_WIDTH_FRACTION', 'dragonMaxWidthFraction'),
    ('DRAGON_MAX_HEIGHT_FRACTION', 'dragonMaxHeightFraction'),
    ('DRAGON_CENTER_Y_FRACTION', 'dragonCenterYFraction'),
]
CAMERA = [
    ('yawDegrees', '22'), ('pitchDegrees', '8'), ('distance', '4.2'),
    ('targetY', '0.54'), ('fovDegrees', '42'), ('near', '0.05'), ('far', '40'),
]
FRAME = [('sizeScale', '1'), ('offsetX', '0'), ('facingYawDegrees', '22')]


def kotlin_scalar(text, name):
    match = re.search(r'const val ' + name + r'\s*=\s*(-?[0-9.]+)f?', text)
    return None if not match else float(match.group(1))


def swift_scalar(text, name):
    match = re.search(r'static let ' + name + r'\s*=\s*(-?[0-9.]+)', text)
    return None if not match else float(match.group(1))


def digest(path):
    if not path.exists():
        return None
    match = re.search(r'stage-digest=(-?[0-9.]+)', path.read_text())
    return None if not match else float(match.group(1))


def main(argv):
    kotlin = KOTLIN.read_text()
    swift = SWIFT.read_text()
    failures = 0

    for k_name, s_name in SCALARS:
        lhs, rhs = kotlin_scalar(kotlin, k_name), swift_scalar(swift, s_name)
        if lhs is None or rhs is None or abs(lhs - rhs) > 1e-6:
            print('FAIL %s kotlin=%r swift=%r' % (k_name, lhs, rhs))
            failures += 1
        else:
            print('PASS %s = %s' % (k_name, lhs))

    for name, _ in CAMERA:
        # the Kotlin data class and the Swift struct must carry the same default
        lhs = re.search(r'val ' + name + r':\s*Float\s*=\s*(-?[0-9.]+)f', kotlin)
        rhs = re.search(r'public var ' + name + r':\s*Double\s*=\s*(-?[0-9.]+)', swift)
        a = None if not lhs else float(lhs.group(1))
        b = None if not rhs else float(rhs.group(1))
        if a is None or b is None or abs(a - b) > 1e-6:
            print('FAIL camera.%s kotlin=%r swift=%r' % (name, a, b))
            failures += 1
        else:
            print('PASS camera.%s = %s' % (name, a))

    for name, _ in FRAME:
        lhs = re.search(r'val ' + name + r':\s*Float\s*=\s*(-?[0-9.]+)f', kotlin)
        rhs = re.search(r'public var ' + name + r':\s*Double\s*=\s*(-?[0-9.]+)', swift)
        a = None if not lhs else float(lhs.group(1))
        b = None if not rhs else float(rhs.group(1))
        if a is None or b is None or abs(a - b) > 1e-6:
            print('FAIL frame.%s kotlin=%r swift=%r' % (name, a, b))
            failures += 1
        else:
            print('PASS frame.%s = %s' % (name, a))

    if len(argv) >= 3:
        k_path, s_path = Path(argv[1]), Path(argv[2])
    else:
        k_path = ROOT / 'tests/no022b-stage-kotlin.txt'
        s_path = ROOT / 'tests/no022b-stage-swift.txt'
    kd, sd = digest(k_path), digest(s_path)
    if kd is None or sd is None:
        print('SKIP performance digest (missing %s / %s)' % (k_path.name, s_path.name))
    elif abs(kd - sd) > max(0.5, abs(kd) * 1e-5):
        print('FAIL performance digest kotlin=%.3f swift=%.3f' % (kd, sd))
        failures += 1
    else:
        print('PASS performance digest kotlin=%.3f swift=%.3f' % (kd, sd))

    print('ALL STAGE PARITY CHECKS PASSED' if failures == 0 else '%d STAGE PARITY FAILURE(S)' % failures)
    return 0 if failures == 0 else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
