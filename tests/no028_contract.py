#!/usr/bin/env python3
"""No.028 source contract: the dragon's colour, the camera paths that froze, the dragon's
framing on its body (No.028-B) and the T-set haptics (No.028-C).

Every check here is a source-level pin, not a device measurement. It exists so the next change
cannot quietly:

  * drop COLOR_0 again (the reason the iOS dragon drew chalk-white while Android drew it red),
  * put the 4 MB BMC decode / geometry build back on the main thread,
  * take the camera pixel buffer back onto the main thread for a Core Image render,
  * leave a stopped AVCaptureSession unrecoverable,
  * or slow the face pass down while a 3D creature is on stage,
  * or put the dragon back in a box that its spread wings decide, leaving it a fifth of the
    screen next to a T. rex that fills it,
  * or let 設定「バイブ」 drift between iOS and Android, lose the switch, or buzz through a
    breath that is already over.

    python3 tests/no028_contract.py
"""
import json
import pathlib
import re
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


def glb_json(path):
    data = (ROOT / path).read_bytes()
    magic, version, length = struct.unpack_from('<III', data, 0)
    assert magic == 0x46546C67, path
    off = 12
    while off < len(data):
        clen, ctype = struct.unpack_from('<II', data, off)
        off += 8
        chunk = data[off:off + clen]
        off += clen
        if ctype == 0x4E4F534A:
            return json.loads(chunk)
    raise AssertionError('no JSON chunk in ' + str(path))


results = []


def check(name, ok, detail=''):
    results.append((name, bool(ok), detail))


capture = read('ios/BlowMagic/Capture.swift')
stage = read('ios/BlowMagic/CreatureStage.swift')
stage_core = read('ios/BlowMagic/CreatureStageCore.swift')
screen = read('ios/BlowMagic/MagicScreen.swift')
model = read('ios/BlowMagic/CreatureLabModel.swift')
lab = read('ios/BlowMagic/CreatureLabScreen.swift')
app = read('ios/BlowMagic/BlowMagicApp.swift')
converter = read('tools/lab/convert_model.py')

# ---------------------------------------------------------------- 1. the dragon's colour
dragon = glb_json('assets/creaturelab/models/fire-dragon.glb')
trex = glb_json('assets/creaturelab/models/trex.glb')

# The colour lives on the four painted parts (scales, plates, membrane, spikes). Horns, claws,
# teeth, tongue and eye carry their colour in the material factor instead, exactly as authored.
tinted_materials = set()
for mesh in dragon['meshes']:
    for primitive in mesh['primitives']:
        if 'COLOR_0' in primitive['attributes']:
            tinted_materials.add(dragon['materials'][primitive.get('material', 0)].get('name'))
check('the bundled dragon paints scales, plates, membrane and spikes with COLOR_0',
      {'Scales', 'Plates', 'Membrane', 'Spike'} <= tinted_materials,
      ', '.join(sorted(tinted_materials)))

trex_colors = any('COLOR_0' in p['attributes'] for m in trex['meshes'] for p in m['primitives'])
check('the T-Rex has no COLOR_0, so its look cannot change', not trex_colors)

check('the BMC writer stores COLOR_0 (version 2) normalized to 0..1',
      "out += b'BMC1' + struct.pack('<I', 2)" in converter
      and "attrs['COLOR_0']" in converter
      and 'f32[4*vc] color' in converter
      # The attribute is normalized UInt16 in the asset; writing the raw integers gave SceneKit
      # colours far outside 0..1 and the painted primitives disappeared from the stage.
      and "color_accessor.get('normalized')" in converter
      and 'value / divisor' in converter)
check('the BMC reader accepts v1 and v2 and reads the colour block',
      'guard version == 1 || version == 2' in model
      and 'version >= 2 ? try c.floats(4 * vertexCount, "colors")' in model
      and 'public let colors: [Float]' in model)
check('both iOS geometry builders attach a .color source',
      stage.count('primitive.vertexColorSource()') == 1
      and lab.count('primitive.vertexColorSource()') == 1
      and 'semantic: .color' in stage)
check('an all-white colour attribute is skipped (T-Rex geometry untouched)',
      'guard tinted else { return nil }' in stage and 'abs(colors[i] - 1) > 0.002' in stage)

# ---------------------------------------------------------------- 2. no main-thread model build
check('3D creatures are parsed and built off the main thread',
      'DispatchQueue.global(qos: .userInitiated).async' in stage
      and 'let built = CreatureStageController(' in stage
      and 'stageGeneration' in stage)
check('the framing solver no longer reads the view (worker-safe)',
      'let size = stageSize\n        guard size.width > 1, size.height > 1 else { return }' in stage)
check('the bundled creatures are preloaded at launch',
      'CreatureStageAssets.preload()' in app and 'static func preload()' in stage
      and 'lock.lock(); cache[spec.key] = (model, pose); lock.unlock()' in stage)

# ---------------------------------------------------------------- 3. capture off the main thread
check('the camera pixel buffer reaches the capture queue unconverted',
      'func cameraBuffer(maxAge: TimeInterval = 0.5) -> CVPixelBuffer?' in capture
      and 'func ingest(buffer:CVPixelBuffer' in capture
      and 'let source=CIImage(cvPixelBuffer:buffer)' in capture
      and 'capture.media.ingest(buffer:buffer' in screen)
check('the still/video path no longer makes a CGImage on the main thread',
      'capture.cameraImage()' not in screen.split('func step(')[0] or 'cameraBuffer()' in screen)
# No.034: recorded frames come from a dedicated offscreen SCNRenderer at the output size, so the
# on-screen SCNView is never resized or snapshotted while it is being watched (the old
# contentScaleFactor 3→1→3 snapshot toggled the live drawable every recorded frame). The old
# drawable-scale route survives only as the no-Metal fallback.
check('the capture drawable is rendered at the output scale, not the screen scale',
      'SCNRenderer(device:device,options:nil)' in stage
      and 'renderer.scene=scene; renderer.pointOfView=cameraNode' in stage
      and 'renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling2X)' in stage
      and 'private func drawableSnapshot(size: CGSize)' in stage
      and stage.index('if let renderer=offscreenRenderer()') < stage.index('return drawableSnapshot(size: size)')
      and 'sceneView.contentScaleFactor = needed' in stage
      and 'if sceneView.contentScaleFactor != previous { sceneView.contentScaleFactor = previous }' in stage)

# ---------------------------------------------------------------- 4. camera recovery
# No.029 replaced the "running but silent" branch with one watchdog and one policy: a stopped
# session is started, a silent one restarted, and a session that keeps failing is rebuilt.
check('a session that stopped or went silent while wanted is recovered',
      'CameraRecovery.decide(mode:desired, wired:wired, running:session.isRunning, state:&recovery, now:now)' in capture
      and 'private func heartbeat()' in capture
      and 'private func rebuildSession()' in capture)
check('three silent restarts rebuild the session from the device up',
      'private func rebuildSession()' in capture
      and 'session.inputs.forEach { session.removeInput($0) }' in capture
      and 'session.outputs.forEach { session.removeOutput($0) }' in capture)
check('the face pass slows down while a 3D creature is on stage',
      'func setAnalysisRate(_ hz: Double)' in capture
      and 'analysisRate' in capture
      and 'capture.setAnalysisRate(value != 0 ? 6 : 10)' in screen)
check('the render thread does not read UIKit for its viewport',
      'guard stageSize.width > 1, stageSize.height > 1 else { return }' in stage)

# ---------------------------------------------------------------- 5. design-doc invariants kept
check('the T-Rex bounds and framing policy are unchanged',
      'public static let maxWidthFraction = 0.85' in stage_core
      and 'public static let maxHeightFraction = 0.72' in stage_core)

# ---------------------------------------------------------------- 6. the dragon's framing (No.028-B)
kotlin_core = read('android/app/src/main/java/jp/signlink/blowmagic/CreatureStageCore.kt')
kotlin_view = read('android/app/src/main/java/jp/signlink/blowmagic/CreatureStageView.kt')
swift_test = read('tests/stage/main.swift')
kotlin_test = read('tests/CreatureStageTest.kt')


def swift_number(text, name):
    m = re.search(r'public static let ' + name + r'\s*=\s*(-?[0-9.]+)', text)
    assert m, name
    return float(m.group(1))


def kotlin_number(text, name):
    m = re.search(r'const val ' + name + r'\s*=\s*(-?[0-9.]+)f', text)
    assert m, name
    return float(m.group(1))


for swift_name, kotlin_name in [
    ('dragonFocusMinX', 'DRAGON_FOCUS_MIN_X'), ('dragonFocusMinY', 'DRAGON_FOCUS_MIN_Y'),
    ('dragonFocusMinZ', 'DRAGON_FOCUS_MIN_Z'), ('dragonFocusMaxX', 'DRAGON_FOCUS_MAX_X'),
    ('dragonFocusMaxY', 'DRAGON_FOCUS_MAX_Y'), ('dragonFocusMaxZ', 'DRAGON_FOCUS_MAX_Z'),
    ('dragonMaxWidthFraction', 'DRAGON_MAX_WIDTH_FRACTION'),
    ('dragonMaxHeightFraction', 'DRAGON_MAX_HEIGHT_FRACTION'),
    ('dragonCenterYFraction', 'DRAGON_CENTER_Y_FRACTION'),
]:
    a = swift_number(stage_core, swift_name)
    b = kotlin_number(kotlin_core, kotlin_name)
    check('the dragon guide carries the same %s on iOS and Android' % swift_name,
          abs(a - b) < 1e-6, 'swift=%s kotlin=%s' % (a, b))

focus = dict(
    minx=swift_number(stage_core, 'dragonFocusMinX'), maxx=swift_number(stage_core, 'dragonFocusMaxX'),
    miny=swift_number(stage_core, 'dragonFocusMinY'), maxy=swift_number(stage_core, 'dragonFocusMaxY'),
    minz=swift_number(stage_core, 'dragonFocusMinZ'), maxz=swift_number(stage_core, 'dragonFocusMaxZ'),
)

# The focus box is the body and the head: the measured vertex bounds of the dragon's parts.
body_parts = {'Scales', 'Plates', 'Horn', 'Tooth', 'Tongue', 'Eye', 'Spike'}
wing_parts = {'Membrane'}


def part_bounds(name):
    lo = [1e9, 1e9, 1e9]
    hi = [-1e9, -1e9, -1e9]
    for mesh in dragon['meshes']:
        for primitive in mesh['primitives']:
            if dragon['materials'][primitive.get('material', 0)].get('name') != name:
                continue
            acc = dragon['accessors'][primitive['attributes']['POSITION']]
            for axis in range(3):
                lo[axis] = min(lo[axis], acc['min'][axis])
                hi[axis] = max(hi[axis], acc['max'][axis])
    return lo, hi


scales_lo, scales_hi = part_bounds('Scales')
plates_lo, plates_hi = part_bounds('Plates')
horn_lo, horn_hi = part_bounds('Horn_Dark')
membrane_lo, membrane_hi = part_bounds('Membrane')
spike_lo, spike_hi = part_bounds('Spike')
check('the guide reaches the whole height of the animal (feet to the horn tips)',
      abs(focus['miny'] - scales_lo[1]) < 0.01 and focus['maxy'] >= horn_hi[1] - 0.01,
      'focus y=[%s,%s] horn top=%s' % (focus['miny'], focus['maxy'], horn_hi[1]))
check('the guide holds the belly and the head inside it',
      focus['minx'] <= plates_lo[0] and focus['maxx'] >= plates_hi[0] - 0.01
      and focus['maxz'] >= horn_hi[2] - 0.01 and focus['minz'] >= scales_lo[2] - 1e-6,
      'plates x=[%s,%s] head z max=%s' % (plates_lo[0], plates_hi[0], horn_hi[2]))
check('the guide leaves the wing tips out (they are the reason the body looked small)',
      membrane_hi[0] > focus['maxx'] + 1.0,
      'membrane x max=%s focus x max=%s' % (membrane_hi[0], focus['maxx']))
check('the guide leaves the tail out', spike_lo[2] < focus['minz'] - 1.0,
      'spike z min=%s focus z min=%s' % (spike_lo[2], focus['minz]'] if False else focus['minz']))

check('the iOS stage frames the dragon with its guide and the T-Rex with the whole silhouette',
      'guide: CreatureStageCore.FramingGuide.forCreature(spec.key)' in stage
      and 'public static func forCreature(_ key: String) -> FramingGuide' in stage_core
      and 'key == "fire-dragon" ? .dragon : .whole' in stage_core)
check('the Android stage does the same',
      'if (kind == DRAGON) CreatureStageCore.FramingGuide.DRAGON' in kotlin_view
      and 'fun forCreature(key: String)' in kotlin_core)
check('a focused fit is never smaller than the shipped whole-silhouette fit (iPad, landscape)',
      'return focusedBody > wholeBody ? focused : whole' in stage_core
      and 'return if (focusedBody > wholeBody) focused else whole' in kotlin_core)
dragon_height = swift_number(stage_core, 'dragonMaxHeightFraction')
check('the dragon body box takes 33-34% of the screen height (No.028-D pull-back)',
      0.33 - 1e-6 <= dragon_height <= 0.34 + 1e-6, 'dragonMaxHeightFraction=%s' % dragon_height)
check('both desktop tests pin the growth to the 1.7-1.85x of the pull-back (33-34% body)',
      'grow >= wanted && grow <= 1.85' in swift_test and 'grow <= 1.85f' in kotlin_test
      and 'grow >= (if (portraitPhone) 1.7f else 1.0f)' in kotlin_test
      and 'dragon body is 33-34%' in swift_test and 'dragon body is 33-34%' in kotlin_test)
check('both desktop tests pin the T-Rex to the framing it shipped with',
      'T. rex framing is unchanged' in swift_test and 'T. rex framing is unchanged' in kotlin_test)

# ---------------------------------------------------------------- 7. haptics (No.028-C)
haptics_swift = read('ios/BlowMagic/MagicHaptics.swift')
haptics_kotlin = read('android/app/src/main/java/jp/signlink/blowmagic/MagicHaptics.kt')
media_kotlin = read('android/app/src/main/java/jp/signlink/blowmagic/MagicMedia.kt')
main_kotlin = read('android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt')

EVENTS = ['CAST_START', 'CAST_PEAK', 'CAST_END', 'MAGIC_SELECT', 'CAMERA_SWITCH',
          'CREATURE_TOGGLE', 'PANEL_TOGGLE', 'CAPTURE_SHUTTER', 'RECORD_START',
          'RECORD_STOP', 'SAVED', 'FAILED']
for event in EVENTS:
    camel = ''.join(part.capitalize() if i else part.lower() for i, part in enumerate(event.split('_')))
    check('the haptic cue for %s exists on both platforms' % event,
          ('case %s' % camel) in haptics_swift and ('Event.%s' % event) in haptics_kotlin)

def cue_values(text, pattern):
    return sorted((float(m.group(1)), float(m.group(2)), float(m.group(3)))
                  for m in re.finditer(pattern, text))

swift_cues = cue_values(haptics_swift, r'Cue\(kind: \.\w+, intensity: ([0-9.]+), sharpness: ([0-9.]+), duration: ([0-9.]+)\)')
kotlin_cues = sorted((float(m.group(1).rstrip('f')), float(m.group(2).rstrip('f')), float(m.group(3).rstrip('f')))
                     for m in re.finditer(r'Cue\(Cue\.Kind\.\w+, ([0-9.]+f?), ([0-9.]+f?), ([0-9.]+f?)\)', haptics_kotlin))
check('every haptic cue has the same numbers on iOS and Android', swift_cues == kotlin_cues,
      'swift=%s kotlin=%s' % (len(swift_cues), len(kotlin_cues)))

for swift_name, kotlin_name in [('startPower', 'START_POWER'), ('releasePower', 'RELEASE_POWER'),
                                ('peakPower', 'PEAK_POWER'), ('retriggerSeconds', 'RETRIGGER_SECONDS')]:
    a = float(re.search(r'public static let ' + swift_name + r'\s*=\s*([0-9.]+)', haptics_swift).group(1))
    b = kotlin_number(haptics_kotlin, kotlin_name)
    check('the cast thresholds match (%s)' % swift_name, abs(a - b) < 1e-6, 'swift=%s kotlin=%s' % (a, b))

check('the cast is an edge, not a continuous buzz (start, peak once, release)',
      'if active && !casting {' in haptics_swift and '} else if active && !peaked && p >= peakPower {' in haptics_swift
      and '} else if !active && casting {' in haptics_swift
      and 'if (active && !casting) {' in haptics_kotlin and '} else if (active && !peaked && p >= PEAK_POWER) {' in haptics_kotlin
      and '} else if (!active && casting) {' in haptics_kotlin)

check('the 設定「バイブ」 switch exists on both platforms and is remembered',
      '@AppStorage("magic.haptic") private var haptic=true' in app
      and 'Toggle(tr("バイブ"),isOn:$haptic)' in app
      and 'prefs.getBoolean("haptic",true)' in main_kotlin
      and 'text=tr("バイブ")' in main_kotlin
      and 'MagicPreferences.store(app).getBoolean("haptic", true)' in haptics_kotlin)
check('turning 操作設定 back to its first values turns バイブ back on',
      'haptic=true' in app and 'putBoolean("haptic",true)' in main_kotlin)
check('the switch explains itself when the phone is on silent',
      '端末が振動しない設定のときは振動しません。' in app and '端末が振動しない設定のときは振動しません。' in main_kotlin)
for key in ['バイブ', '端末が振動しない設定のときは振動しません。']:
    check('the 12-language catalog carries 「%s」' % key,
          key in json.loads(read('localization/catalog.json'))['strings'])

check('iOS buzzes from the same frame tick that drives the magic',
      'capture.haptics.update(power:' in screen and 'let haptics=MagicHaptics()' in capture)
check('Android buzzes from the same frame callback',
      'haptics.update(if(ready)power else 0f,touch && ready,live)' in main_kotlin)
check('the main operations buzz: magic, camera, 3D, panel',
      'capture.haptics.play(.magicSelect)' in screen and 'capture.haptics.play(.cameraSwitch)' in screen
      and 'capture.haptics.play(.creatureToggle)' in screen and 'capture.haptics.play(.panelToggle)' in screen
      and 'HapticCore.Event.MAGIC_SELECT' in main_kotlin and 'HapticCore.Event.CAMERA_SWITCH' in main_kotlin
      and 'HapticCore.Event.CREATURE_TOGGLE' in main_kotlin)
check('the capture, recording and save outcomes buzz (both platforms)',
      'haptics.play(sound:name)' in capture and 'onHaptic?(.failed)' in capture and 'onHaptic?(.saved)' in capture
      and 'haptics.playSound(it)' in main_kotlin and 'HapticCore.Event.SAVED' in media_kotlin
      and 'HapticCore.Event.FAILED' in media_kotlin)
check('the sound names translate to the same haptic on both platforms',
      '"ui_shutter": return .captureShutter' in haptics_swift
      and '"ui_shutter" -> Event.CAPTURE_SHUTTER' in haptics_kotlin
      and '"rec_start": return .recordStart' in haptics_swift
      and '"rec_start" -> Event.RECORD_START' in haptics_kotlin)


failed = [r for r in results if not r[1]]
for name, ok, detail in results:
    print(('PASS ' if ok else 'FAIL ') + name + (('  [' + detail + ']') if detail else ''))
print('No.028 contract: %d/%d PASS (source level)' % (len(results) - len(failed), len(results)))
sys.exit(1 if failed else 0)
