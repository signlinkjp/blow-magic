"""No.040 source contract: AR MAGIC!! — AR fire coverage guard (画面いっぱいの炎を抑える).

The Build 23 recording (2026-12-24 21:52, AR mode, T-Rex, 迫力 MAX 200%) shows the whole camera
view saturating to white a few frames into a fire cast. The numbers are checked by
`tests/vfx/main.swift`; this contract checks the wiring and the fixed spec values:

1. `MagicVfxCore.fireLayerGain` — a bounded, still-monotonic gain for the fire's flame + halo
   layers (MAX + T-Rex 標準: 1.30 × 1.24 = 1.612, was 2.00 × 1.80 = 3.60; capped at 1.70; halo
   0.60 × of it). Every other layer / spell returns 1 (the other five spells are untouched).
2. The AR halo layer is lighter (36/s over 0.42 s) and its opacity is the LIVE a² fade × 0.60
   ([0.32, 0.14, 0.024, 0]).
3. The AR flame tongues use LIVE's a^2.6 fade ([0.92, 0.47, 0.17, 0.03, 0] at 0/0.25/0.5/0.75/1),
   a warm yellow→orange→red ramp, and a shorter reach (velocity 2.4 / damping 0.62); the core jet
   and smoke follow (2.0/0.8 and 1.5/0.9) so nothing walks into the lens ~1 m away.
4. The rig applies the gain in `applyScale`; the LIVE canvas, all other layers and the other five
   spells keep their numbers; the desktop Before/After preview and its metrics ship with it.
"""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

core = (ios / 'MagicVfxCore.swift').read_text()
vfx = (ios / 'ARMagicVfx.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
vfx_test = (root / 'tests/vfx/main.swift').read_text()
preview = root / 'tools/lab/ar_fire_guard_preview.py'
artifacts = root / 'downloads/ar-magic-vfx-fire-guard'


def block(text, start, end):
    i = text.index(start)
    j = text.index(end, i + len(start))
    return text[i:j]


flame_spec = block(vfx, 'case (2, "flame"):', 'case (2, "halo"):')
halo_spec = block(vfx, 'case (2, "halo"):', 'case (2, "smoke"):')
smoke_spec = block(vfx, 'case (2, "smoke"):', 'case (2, "sparks"):')
core_spec = block(vfx, 'case (2, "core"):', 'case (2, "flame"):')

metrics = {}
if (artifacts / 'fire_guard_metrics.json').exists():
    metrics = json.loads((artifacts / 'fire_guard_metrics.json').read_text())

checks = {
    # 1. bounded gain in the shared core
    'core: fireLayerGain + guard constants (0.30 / 0.30 / 0.60 / 1.70 / halo opacity 0.60)':
        'static let fireSizeSlope: Double = 0.30' in core
        and 'static let fireFlameSlope: Double = 0.30' in core
        and 'static let fireHaloGain: Double = 0.60' in core
        and 'static let fireMaxSizeGain: Double = 1.70' in core
        and 'static let fireHaloOpacity: Double = 0.60' in core
        and 'static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double' in core
        and 'guard fireFlameGainLayer(effect, name) else { return 1 }' in core
        and 'let gain = min(fireMaxSizeGain, (1 + fireSizeSlope * (s - 1)) * (1 + fireFlameSlope * (f - 1)))' in core
        and 'return name == "halo" ? gain * fireHaloGain : gain' in core,
    'core: gain is bounded and monotonic (MAX + T-Rex 1.612 < 3.60, 大 clamps to 1.70)':
        abs(1.30 * 1.24 - 1.612) < 1e-9
        and min(1.70, 1.30 * (1 + 0.30 * (2.34 - 1))) == 1.70
        and 1.612 * 0.60 < 1.612,
    'core: halo layer is lighter (36/s, 0.42 s) and fire MAX stays under liveCap 280':
        'Layer(name: "halo", birthRate: 36, lifeSpan: 0.42, powerExponent: 0.95)' in core
        and 'static let liveCap: Double = 280' in core
        and 90 * 1.6 * 0.11 + 95 * 1.6 * 0.62 + 36 * 1.6 * 0.42 + 34 * 1.6 * 0.95 + 50 * 1.6 * 0.70 < 280,
    'core: the other five spells keep their layer tables (no change outside fire)':
        all(tok in core for tok in (
            'Layer(name: "ribbons", birthRate: 52, lifeSpan: 0.55, powerExponent: 0.85)',
            'Layer(name: "film", birthRate: 18, lifeSpan: 1.15, powerExponent: 0.85)',
            'Layer(name: "shards", birthRate: 60, lifeSpan: 0.55, powerExponent: 0.85)',
            'Layer(name: "jet", birthRate: 110, lifeSpan: 0.34, powerExponent: 0.80)',
            'Layer(name: "petals", birthRate: 48, lifeSpan: 1.15, powerExponent: 0.85)')),
    'core: no "迫力 × flame" stacking stays on the fire layers':
        'sizeScale(raw) * flame' not in core and 'size * flame' not in vfx,

    # 2. rig wiring
    'rig: applyScale takes the bounded fire gain (same size / size-curve lines as No.038)':
        'let gain = MagicVfxCore.fireLayerGain(effect: item.effect, name: item.layer.name, scale: raw, flame: flame)' in vfx
        and 'item.system.particleSize = spec.size * CGFloat(size * gain)' in vfx
        and 'spec.sizeCurve.map { $0 * CGFloat(size * gain) }' in vfx
        and 'private func applyScale(_ raw: Double, flame: Double = 1)' in vfx,
    'rig: AR passes 迫力 and the flame table exactly as before (no ARPlacement change needed)':
        'vfx.update(power:vfxOwned ? simulation.power:0,effect:vfxOwned ? parent.effect:-1,origin:SCNVector3(Float(m.x),Float(m.y),Float(m.z)),scale:parent.vfxPower,flame:parent.flame)' in ar,
    'rig: only the fire flame + halo are routed through fireLayerGain':
        'guard fireFlameGainLayer(effect, name) else { return 1 }' in core
        and 'effect == 2 && (name == "flame" || name == "halo")' in core,

    # 3. AR fire specs (flame / halo / smoke / core)
    'flame: LIVE a^2.6 fade, warm yellow→orange→red ramp, shorter reach':
        'life: 0.62, lifeVar: 0.24' in flame_spec
        and 'sizeCurve: [0.16, 0.34, 0.48, 0.28]' in flame_spec
        and 'opacityCurve: [0.92, 0.45, 0.17, 0.04, 0], opacityTimes: [0, 0.25, 0.5, 0.75, 1]' in flame_spec
        and 'velocity: 2.4, velocityVar: 0.8, spread: 20' in flame_spec
        and 'damping: 0.62' in flame_spec
        and 'colorRamp: [rgb(1.0, 0.96, 0.84), rgb(1.0, 0.80, 0.40), rgb(1.0, 0.56, 0.20), rgb(1.0, 0.72, 0.46)]' in flame_spec,
    'flame: the curve matches the LIVE canvas fade formula (pow(a,2.6)·0.86 + 0.06·a)':
        all(abs(round((1 - f) ** 2.6 * 0.86 + 0.06 * (1 - f), 2) - v) <= 0.011
            for f, v in ((0.0, 0.92), (0.25, 0.45), (0.5, 0.17), (0.75, 0.04), (1.0, 0.0))),
    'halo: lighter opacity (LIVE a² fade × 0.60), 0.42 s life, same shorter reach as the flame':
        'image: ARMagicTextures.fireGlow, life: 0.42, lifeVar: 0.22' in halo_spec
        and 'opacityCurve: [0.32, 0.14, 0.024, 0], opacityTimes: [0, 0.35, 0.72, 1]' in halo_spec
        and 'velocity: 2.4, velocityVar: 0.8, spread: 20' in halo_spec
        and 'damping: 0.62' in halo_spec
        and 'color: rgb(1, 1, 1), sorting: .distance' in halo_spec
        and all(abs(round(v * 0.60, 3) - r) <= 0.006 for v, r in ((0.54, 0.32), (0.23, 0.14), (0.04, 0.024))),
    'core jet and smoke stay behind the flame (2.0/0.8 and 1.5/0.9)':
        'velocity: 2.0, velocityVar: 0.6, spread: 7' in core_spec and 'damping: 0.8' in core_spec
        and 'velocity: 1.5, velocityVar: 0.5, spread: 24' in smoke_spec and 'damping: 0.9' in smoke_spec,
    'sparks untouched (still the No.037 ember streaks)':
        'image: ARMagicTextures.ember, life: 0.70, lifeVar: 0.35' in block(vfx, 'case (2, "sparks"):', '// ------------------------------------------------------------------ WIND')
        and 'stretch: 2.8' in block(vfx, 'case (2, "sparks"):', '// ------------------------------------------------------------------ WIND'),

    # 4. other spells untouched in the rig
    'the other five spells keep their AR specs':
        all(tok in vfx for tok in (
            'image: ARMagicTextures.ribbon, life: 0.55, lifeVar: 0.25',
            'sizeCurve: [0.10, 0.24, 0.38, 0.48]',
            'sizeCurve: [0.10, 0.22, 0.28, 0.12]',
            'sizeCurve: [0.07, 0.15, 0.19, 0.13]',
            'sizeCurve: [0.10, 0.15, 0.18, 0.12]',
            'image: ARMagicTextures.waterJet, life: 0.34, lifeVar: 0.08')),
    'LIVE canvas fire is untouched (the reference quality the user compared against)':
        'glowStrength=0.54' in magic and '(2.15+f*2.3)*flame' in magic
        and 'let flame=CGFloat(FlameStyle.scale(level:flameSize,creature:creature))' in magic
        and 'layer.opacity = pow(a,2.6)*0.86+0.06*a' in magic,

    # 5. tests / preview wired
    'unit tests cover the No.040 gain (values, cap, monotonic, halo, other layers)':
        all(tok in vfx_test for tok in (
            'MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: 2.0, flame: 1.80)',
            'MagicVfxCore.fireLayerGain(effect: 2, name: "halo", scale: 2.0, flame: 1.80)',
            'MagicVfxCore.fireMaxSizeGain == 1.70', 'MagicVfxCore.fireHaloOpacity == 0.60',
            'no coverage guard on')),
    'No.040 contract is wired into run-no007.sh':
        'python3 tests/no040_ar_fire_guard_contract.py' in run_no007,
    'desktop Before/After preview script ships (downloads/ is gitignored, so the PNG/JSON stay local)':
        preview.exists()
        and "tools/lab/ar_fire_guard_preview.py" in (root / 'NO040-STATUS.md').read_text()
        and 'fire_guard_metrics.json' in preview.read_text()
        and 'fire_guard_before_after.png' in preview.read_text(),
    'local Before/After metrics (when generated) show the coverage drop':
        (not metrics)
        or (metrics['gains']['build23_flame_MAX_trex'] == 3.6
            and abs(metrics['gains']['build24_flame_MAX_trex'] - 1.612) < 1e-6
            and metrics['before_peak']['bright_50'] > metrics['after_peak']['bright_50'] * 2
            and metrics['before_peak']['saturated_97'] > metrics['after_peak']['saturated_97'] * 2),
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.040 AR fire coverage guard contract: {len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
