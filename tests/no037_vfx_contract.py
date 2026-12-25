"""No.037 source contract: the AR fire / wind / water effect refresh.

Source-level invariants (the rendered look is the device check, the numbers are the desktop
simulation in tools/lab/ar_vfx_preview.py and tests/vfx/main.swift):

1. fire, wind and water are drawn by the layered SceneKit rig (ARMagicVfxRig) and no longer by
   the old sphere nodes; bubble, ice and petals keep the sphere path untouched;
2. the four particle layers per effect exist with the documented names and match the shared
   layer table in MagicVfxCore.swift;
3. the rig runs in local space, stretches velocity-aligned sprites, uses additive + alpha blend
   layers and procedural textures generated at runtime (no bundled art);
4. the mouth light is the bounded, pulsing MagicVfxCore.mouthGlow table in both the AR world mode
   and the LIVE stage mode — the old `650*power*power` / `520 * pow(power, 1.5)` omni light that
   caused the T-Rex "zebra" blow-out is gone;
5. the new Swift files are part of the Xcode target (project.pbxproj), and the desktop core test
   + the preview script ship with them.

Run: python3 tests/no037_vfx_contract.py
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

core = (ios / 'MagicVfxCore.swift').read_text()
vfx = (ios / 'ARMagicVfx.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
preview = (root / 'tools/lab/ar_vfx_preview.py')

# 1. shared layer table
layer_re = re.compile(r'Layer\(name: "(\w+)", birthRate: ([\d.]+), lifeSpan: ([\d.]+), powerExponent: ([\d.]+)\)')
upstream = [(m.group(1), float(m.group(2)), float(m.group(3)), float(m.group(4))) for m in layer_re.finditer(core)]
expected_layers = {
    0: ['ribbons', 'rings', 'mist', 'debris'],
    1: ['film', 'globules', 'glints', 'mist'],
    2: ['core', 'flame', 'halo', 'smoke', 'sparks'],
    3: ['shards', 'core', 'snow', 'mist'],
    4: ['jet', 'foam', 'droplets', 'mist'],
    5: ['petals', 'ribbons', 'sparkles', 'mist'],
}
TABLES = {0: 'windLayers', 1: 'bubbleLayers', 2: 'fireLayers', 3: 'iceLayers', 4: 'waterLayers', 5: 'petalsLayers'}
def table(effect):
    name = TABLES[effect]
    body = core[core.index('static let ' + name):]
    body = body[body.index('= ['):]
    body = body[:body.index(']')]
    return [m.group(1) for m in layer_re.finditer(body)]

# 2. rig layer cases
spec_names = {}
for eff, name in re.findall(r'case \((\d), "(\w+)"\):', vfx):
    spec_names.setdefault(int(eff), []).append(name)

# 3. mouth glow bounds from the source
max_glow = float(re.search(r'maxGlowIntensity: Double = ([\d.]+)', core).group(1))
live_cap = float(re.search(r'liveCap: Double = ([\d.]+)', core).group(1))

live_peak = 0.0
for eff, layers in expected_layers.items():
    body = core[core.index('static let %s' % TABLES[eff]):]
    body = body[body.index('= ['):]
    body = body[:body.index(']')]
    rows = layer_re.findall(body)
    live_peak = max(live_peak, sum(float(r[1]) * float(r[2]) for r in rows))

checks = {
    # 1. the rig owns all six effects (No.038), with the sphere path kept only as a fallback
    'core handles all six spells':
        'static let effects: [Int] = [0, 1, 2, 3, 4, 5]' in core
        and 'static func handles(_ effect: Int) -> Bool { (0...5).contains(effect) }' in core,
    'ARPlacement builds the rig and feeds it the mouth point':
        'let vfxOwned=MagicVfxCore.handles(parent.effect)' in ar
        and 'let rig=ARMagicVfxRig();rig.attach(to:content);magicVfx=rig' in ar
        and 'vfx.update(power:vfxOwned ? simulation.power:0,effect:vfxOwned ? parent.effect:-1,origin:SCNVector3(Float(m.x),Float(m.y),Float(m.z)),scale:parent.vfxPower,flame:parent.flame)' in ar,
    'ARPlacement keeps the sphere path as a fallback':
        'if !vfxOwned { for p in simulation.particles {' in ar
        and 'particleShapes[p.effect]=sphere' in ar
        and 'particlePool.popLast() ?? SCNNode()' in ar and 'particlePool.count<96' in ar,
    'the rig is dropped with the content node (kind switch and clear)':
        ar.count('magicVfx=nil') >= 3,
    'textures warm off the main thread':
        'DispatchQueue.global(qos:.userInitiated).async{ARMagicTextures.warm()}' in ar,
    'rig emits in the content node local space':
        'system.isLocal = true' in vfx
        and 'func update(power raw: Double, effect: Int, origin: SCNVector3, scale rawScale: Double = MagicVfxCore.scaleStandard, flame rawFlame: Double = 1)' in vfx
        and 'mouth.position = origin' in vfx,
    'a new magic resets the old layers':
        'item.system.reset()' in vfx and 'item.system.birthRate = 0' in vfx
        and 'isEmitting' not in vfx,

    # 2. layers match the shared table
    'four layer cases per handled effect (fire has the No.039 halo), names match the shared table':
        all(table(e) == expected_layers[e] == spec_names.get(e) for e in expected_layers)
        and len(upstream) == 25,
    'every layer case returns a system spec':
        vfx.count('ARMagicLayerSpec(') >= 25,

    # 3. SceneKit particle configuration
    'SCNParticleSystem layers with the required features':
        all(token in vfx for token in (
            'SCNParticleSystem()', 'system.stretchFactor = s.stretch', 'system.propertyControllers = controllers',
            'system.particleImage = image', 'system.birthRate = cg',
            'controllers[.opacity] = curve(s.opacityCurve, s.opacityTimes)',
            'controllers[.size] = curve(s.sizeCurve, nil)', 'controllers[.color] = colorCurve(ramp, s.colorTimes)',
        )),
    'all three blend treatments ship':
        'blend: .additive' in vfx and 'blend: .alpha' in vfx and 'orientation: .billboardViewAligned' in vfx,
    'procedural textures generated per pixel (no bundled art)':
        all(token in vfx for token in (
            'makeFlame(seed:', 'makeCoreJet()', 'makeSmoke(seed:', 'makeEmber()', 'makeRibbon(seed:',
            'makeRing(seed:', 'makeMist(seed:', 'makeFoam(seed:', 'makeWaterJet()', 'makeDroplet()', 'makeLeaf()',
            'CGImageAlphaInfo.premultipliedLast.rawValue',
        )),
    'procedural sprite maths is not a plain round gradient':
        'let bulge = sin(Double.pi * clamp01(0.22 + 0.78 * v))' in vfx
        and 'let torn = 0.55 + 0.45 * fbm(px * 6.0 + seed * 3.0, py * 5.0 + seed * 1.9)' in vfx
        and 'let spiral = 0.55 + 0.45 * sin(3.0 * ang + 15.0 * r + seed)' in vfx
        and 'let bubbles = smooth(0.42, 0.72, n)' in vfx,
    'fire layers carry core, flame, smoke and sparks settings':
        all(token in vfx for token in (
            'case (2, "core"):', 'case (2, "flame"):', 'case (2, "smoke"):', 'case (2, "sparks"):',
            'acceleration: v3(0.2, 1.5, 0)', 'acceleration: v3(0.25, 1.5, 0)', 'damping: 0.9',
            'direction: v3(1, 0.30, 0)', 'stretch: 2.8',
            # LIVE textures supply heat colors. Smoke begins after 42% of its life.
            'MagicSprites.firePuff(3.1) ?? makeFlame',
            'MagicSprites.smoke ?? makeSmoke',
            'opacityCurve: [0, 0, 0.072, 0], opacityTimes: [0, 0.42, 0.71, 1]',
            'colorRamp: [rgb(1.0, 0.96, 0.84), rgb(1.0, 0.80, 0.40), rgb(1.0, 0.56, 0.20), rgb(1.0, 0.72, 0.46)]',
        )),
    'wind layers carry streaks, rings, mist and debris settings':
        all(token in vfx for token in (
            'case (0, "ribbons"):', 'case (0, "rings"):', 'case (0, "mist"):', 'case (0, "debris"):',
            'stretch: 5.2', 'velocity: 4.2', 'spin: 240', 'sizeCurve: [0.10, 0.36, 0.62, 0.74]',
            'spin: 360, spinVar: 300', 'orientation: .billboardViewAligned',
        )),
    'water layers carry jet, foam, gravity droplets and mist settings':
        all(token in vfx for token in (
            'case (4, "jet"):', 'case (4, "foam"):', 'case (4, "droplets"):', 'case (4, "mist"):',
            'stretch: 4.8', 'acceleration: v3(0.15, -3.2, 0)', 'acceleration: v3(0.1, -1.2, 0)',
            'colorRamp: [rgb(0.95, 0.99, 1.0), rgb(0.55, 0.85, 1.0), rgb(0.12, 0.50, 0.92), rgb(0.05, 0.30, 0.72)]',
        )),

    # 4. bounded mouth light replaces the clipping omni
    'the old clipping omni values are gone':
        'magicLight.light?.intensity=CGFloat(650' not in stage
        and 'magicLight.light?.color=Self.magicColors' not in stage
        and '520 * pow(state.power, 1.5)' not in stage,
    'AR world mouth light uses the shared bounded glow table':
        'let glow=MagicVfxCore.mouthGlow(effect:effect,power:power,time:time,scale:vfxScale)' in stage
        and 'magicLight.light?.intensity=CGFloat(glow.intensity)' in stage
        and 'light.attenuationStartDistance=0.08;light.attenuationEndDistance=1.4;light.attenuationFalloffExponent=2' in stage,
    'LIVE stage mouth light uses the same table and keeps the smoothing':
        'let glow = MagicVfxCore.mouthGlow(effect: activeEffect, power: state.power, time: seconds)' in stage
        and 'magicIntensity += (targetIntensity-magicIntensity)*blend' in stage,
    'glow is capped well below the old 650':
        0 < max_glow <= 650 * 0.15,
    'steady-state live sprites stay under the cap':
        live_peak <= live_cap and live_cap <= 280,

    # 5. project, tests and preview ship
    'Xcode project lists both new Swift files':
        'path = ARMagicVfx.swift' in pbx and 'path = MagicVfxCore.swift' in pbx
        and '12000000000000000000002C' in pbx and '12000000000000000000002D' in pbx,
    'the Sources build phase compiles both files':
        bool(re.search(r'PBXSourcesBuildPhase;.*12000000000000000000002C, 12000000000000000000002D, \)', pbx, re.S)),
    'desktop core test is wired into run-no007.sh':
        'MagicVfxCore.swift tests/vfx/main.swift' in run_no007
        and 'python3 tests/no037_vfx_contract.py' in run_no007,
    'desktop preview script exists and covers the three No.037 effects':
        preview.exists() and all(v in preview.read_text() for v in ('fire', 'wind', 'water')),
}

for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
failed = [name for name, ok in checks.items() if not ok]
print('No.037 AR VFX contract: %d/%d PASS (source level)' % (len(checks) - len(failed), len(checks)))
if failed:
    print('failed: ' + ', '.join(failed))
    sys.exit(1)
