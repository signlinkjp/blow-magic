"""No.026-D: the layered volume mix cannot clip on either platform.

Both `MagicAudio` implementations start a one-shot cast sound, a looping wind/fire bed and a
creature roar at the same moment. No.026-C reserved headroom by scaling the cast down when more
than one layer can sound (`layered ? 0.50 : 1` on iOS, `if(layered).50f else 1f` on Android).
This test takes the coefficients out of the two sources, proves they are the same, and then walks
every combination of

    six effects x three creature states (none / dragon / T-Rex) x 101 power steps (0.00..1.00)

so the peak simultaneous gain is known to stay at or below 1.0 at full user volume. It is a
source-level calculation, not a listening test: clipping in the speaker, the DAC or the encoded
file still needs a device.

    python3 tests/no026d_audio.py
"""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
swift = (root / 'ios/BlowMagic/MagicAudio.swift').read_text()
kotlin = (root / 'android/app/src/main/java/jp/signlink/blowmagic/MagicAudio.kt').read_text()

failures = []


def need(name, ok):
    print(('PASS ' if ok else 'FAIL ') + name)
    if not ok:
        failures.append(name)


# ---------------------------------------------------------------- coefficients as written
need('iOS reserves half strength for the layered cast', '(0.4+0.6*power)*(layered ? 0.50 : 1)' in swift)
need('Android reserves half strength for the layered cast', '(.4f+.6f*power)*(if(layered).50f else 1f)' in kotlin)
need('iOS loop bed is a quarter of the breath', 'strength:power*0.25,loop:true' in swift)
need('Android loop bed is a quarter of the breath', 'power*.25f,loop=true' in kotlin)
need('iOS roar is a fixed quarter', 'strength:0.25,cast:true' in swift)
need('Android roar is a fixed quarter', '.25f,cast=true' in kotlin)
need('iOS loop level follows the breath', 'volume*power.audioUnit*0.25' in swift)
need('Android loop level follows the breath', 'v=volume()*(if(power.isFinite())power.coerceIn(0f,1f) else 0f)*.25f' in kotlin)
# No.031: the release cue existed because the microphone picked up the speaker; with no
# microphone there is nothing to feed back, so the cue is gone.
need('iOS has no breath release cue', 'lastCue' not in swift and 'limit:0.30' not in swift)
need('Android still has its release cue (its microphone stays for now)', 'play(casts[selected],.4f+.6f*strength,limit=300' in kotlin)

# the layered decision itself (which effects can stack with a bed and a roar)
need('iOS layered rule covers wind, fire and any creature',
     'let layered = effect==0 || effect==2 || kind>0' in swift)
need('Android layered rule covers wind, fire and any creature',
     'val layered=effect==0||effect==2||kind>0' in kotlin)

# ---------------------------------------------------------------- the walk
CAST = lambda power, layered: (0.4 + 0.6 * power) * (0.50 if layered else 1.0)
LOOP = lambda power: power * 0.25
ROAR = 0.25
CUE = lambda power: 0.4 + 0.6 * power

cases = 0
worst = (0.0, None)
for effect in range(6):
    for kind in range(3):
        layered = effect in (0, 2) or kind > 0
        has_loop = effect in (0, 2)
        for step in range(101):
            power = step / 100.0
            cases += 1
            # No.031: iOS has no release cue any more; the model keeps it for Android, whose
            # microphone is still there, and the ceiling is checked on that side.
            cue = CUE(power)
            if cue > 1.0 + 1e-9:
                failures.append('cue %.3f at effect=%d kind=%d power=%.2f' % (cue, effect, kind, power))
            if power <= 0.10:
                continue  # no cast starts below the join threshold
            active = CAST(power, layered)
            if has_loop:
                active += LOOP(power)
            if kind > 0:
                active += ROAR
            if active > worst[0]:
                worst = (active, (effect, kind, power))
            if active > 1.0 + 1e-9:
                failures.append('peak %.3f at effect=%d kind=%d power=%.2f' % (active, effect, kind, power))

need('every combination of 6 effects x 3 creatures x 101 power steps is covered', cases == 1818)
need('peak simultaneous gain never exceeds 1.0 (worst %.3f at effect=%d kind=%d power=%.2f)'
     % (worst[0], worst[1][0], worst[1][1], worst[1][2]), worst[0] <= 1.0 + 1e-9)
need('the worst case is the layered fire/wind cast with bed and roar, and it lands on the ceiling',
     abs(worst[0] - 1.0) < 1e-9 and worst[1][0] in (0, 2) and worst[1][1] > 0)

print('%d combinations checked' % cases)
if failures:
    print('%d audio mix problems' % len(failures))
    sys.exit(1)
print('No.026-D layered audio mix: 1818 combinations within the 1.0 peak')
