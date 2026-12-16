#!/usr/bin/env python3
"""No.028 source contract: the dragon's colour, and the camera paths that froze.

Every check here is a source-level pin, not a device measurement. It exists so the next change
cannot quietly:

  * drop COLOR_0 again (the reason the iOS dragon drew chalk-white while Android drew it red),
  * put the 4 MB BMC decode / geometry build back on the main thread,
  * take the camera pixel buffer back onto the main thread for a Core Image render,
  * leave a stopped AVCaptureSession unrecoverable,
  * or slow the face pass down while a 3D creature is on stage.

    python3 tests/no028_contract.py
"""
import json
import pathlib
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
check('the capture drawable is rendered at the output scale, not the screen scale',
      'sceneView.contentScaleFactor = needed' in stage
      and 'if sceneView.contentScaleFactor != previous { sceneView.contentScaleFactor = previous }' in stage)

# ---------------------------------------------------------------- 4. camera recovery
check('a session that stopped while active is restarted',
      'if !session.isRunning {' in capture
      and 'session stopped while active' in capture)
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

failed = [r for r in results if not r[1]]
for name, ok, detail in results:
    print(('PASS ' if ok else 'FAIL ') + name + (('  [' + detail + ']') if detail else ''))
print('No.028 contract: %d/%d PASS (source level)' % (len(results) - len(failed), len(results)))
sys.exit(1 if failed else 0)
