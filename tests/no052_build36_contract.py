"""No.052 source contract: AR MAGIC!! — Build 36 (ship build).

Device feedback on Build 35 (2026-12-25 20:06, ScreenRecording_12-25-2026 20-06-31, 19.0 s, 588×1280):
「多分真ん中の丸消して、今までの分先祖返りなければ、出荷出来ます。」

Frame measurement of the 20:06 recording (ffmpeg 1fps + 1s frames, 588×1280):
  * The imported 3D dragon is on screen with the LIVE panel open (通常カメラ). On the dragon's
    snout sits the mouth marker: a white 24 pt ring + warm (yellow) centre dot + faint pulsing
    halo — visible at 0.5–8 s in the 通常 (panel open) view (measured ring centre (392, 485) at
    3.0 s, on the snout), in the 👀 view (displayMode == 2, 11–17 s: ring centre (430, 493) at
    11.0 s, (215, 466) at 12 s), and while the video was being recorded (red record dot 11–17 s).
  * The ring is `MagicParticles.draw` -> `if showAnchor && power<=0.025` -> custom3D branch:
    halo `18+pulse*3`, `24×24` white ring lineWidth 2.5, 5 pt warm dot `(1, 0.82, 0.35)`.
    The custom image branch drew a 16 pt hairline ring. The Canvas passed
    `showAnchor:!capture.media.busy`, so the ring showed in 通常 and 👀 and during recording.
  * Flame cast at 8 s / 18 s still leaves from the anchor; tap-to-set-mouth worked in Build 35.

Fix (No.052, Live canvas only; nothing else changed):
  * The mouth marker block is REMOVED from `MagicParticles.draw` (both the imported-3D ring/halo/
    dot and the imported-image 16 pt ring). The `showAnchor` parameter and the per-tick
    `customMouthPoint` @State that only the ring read are removed with it.
  * The mouth anchor itself is untouched: the per-tick projection in `step`
    (`let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil`) once per tick, the
    plain-tap anchor setter (`stage.customAnchor(at:) -> customXYZ`), the imported-image anchor
    drag (`CustomImageLayout.uv -> customAnchor`), the import-time snout anchor, the custom mouth
    ray (`customMouthRay`) and the fire ignition from the anchor are all the same as Build 35.
  * Because the LIVE preview Canvas, the 👀 view and the encoder Canvas all call the one
    `draw(...)`, no mode (通常 / 👀 / 撮影中 / video frame) draws a circle on the creature.

Regressions kept: No.040–051 (transparent background, built-in lighting, no white-out, cached
placement, loading meter, re-adoption fix, panel frame, pinch, long-press move, mouth-tip nozzle,
40% panel, 👀 40 pt buttons, auto 3/5 s, all-six spell size, 🌐 言語 (Language), custom 1-finger
rotate drag, custom mouth ray, custom pinch, custom tap anchor).
"""
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
core = (ios / 'MagicVfxCore.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
no048 = (root / 'tests/no048_build32_contract.py').read_text()
no049 = (root / 'tests/no049_build33_contract.py').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()
all_swift = {p.name: p.read_text() for p in sorted(ios.glob('*.swift'))}

draw_fn = magic.split('func draw(_ ctx:GraphicsContext', 1)[1].split('var body: some View', 1)[0]
on_ended = magic.split('.onEnded { value in', 1)[1].split('}).simultaneousGesture(MagnificationGesture()', 1)[0]
apply_fire = magic.split('if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}', 1)[1].split('if let r=customRect(size)', 1)[0]

RING_SIGNATURES = [
    'let halo:CGFloat=18+pulse*3',
    'x:p.x-12,y:p.y-12,width:24,height:24',
    'x:p.x-2.5,y:p.y-2.5,width:5,height:5',
    'red:1,green:0.82,blue:0.35',
    'x:p.x-8,y:p.y-8,width:16,height:16',
    'showAnchor',
    'customMouthPoint',
]

checks = {
    # ---------------------------------------------------------------- 1. the ring is gone (all views)
    'the mouth marker ring/halo/dot code is gone from MagicScreen.swift (3D and image rings)': (
        all(sig not in magic for sig in RING_SIGNATURES)
        and 'if showAnchor && power<=0.025' not in magic
        and 'let p:CGPoint? = custom3D ? customMouthPoint : customRect(size)' not in magic
    ),
    'no iOS source file draws the mouth marker ring again': all(
        all(sig not in text for sig in RING_SIGNATURES) for text in all_swift.values()
    ),
    'draw() has no anchored circle stroke left (effect sprites still draw their own ellipses)': (
        'stroke(Path(ellipseIn:CGRect(x:p.x' not in draw_fn
        and 'ellipseIn' in draw_fn
        and 'let pulse=CGFloat(0.5+0.5*sin' not in magic
    ),
    'draw() signature and both call sites are marker-free (preview Canvas, 👀 view, encoder Canvas)': (
        'func draw(_ ctx:GraphicsContext,size:CGSize,now:Date,gpuPreview:Bool=false,batch:UIImage?=nil) {' in magic
        and magic.count('draw(ctx,size:size') == 2
        and 'Canvas { ctx,size in draw(ctx,size:size,now:timeline.date' in magic
        and 'batch:batchFrame) }.onChange(of:timeline.date)' in magic
        and 'Canvas { ctx,size in draw(ctx,size:size,now:date,batch:frame) }' in magic
    ),
    'no marker can appear in a captured photo or video: the encoder Canvas is the same marker-free draw': (
        'let renderer=ImageRenderer(content:Canvas { ctx,size in draw(ctx,size:size,now:date,batch:frame) }' in magic
        and 'showAnchor' not in magic
        and 'capture.media.ingest(buffer:buffer,viewSize:geo.size,now:now)' in magic
    ),
    'the 👀 view (displayMode == 2) shares the same single draw (no separate ring overlay)': (
        'if displayMode == 2 {' in magic
        and 'ViewingModeControls(held:$touch,' in magic
        and magic.count('func draw(') == 1
    ),

    # ---------------------------------------------------------------- 2. tap-to-set-mouth still works
    'custom 3D plain tap still sets the mouth anchor on release (customXYZ)': (
        'let anchor=stage.customAnchor(at:value.location)' in on_ended
        and 'customXYZ=anchor' in on_ended
        and 'if !didManipulate,travel <= LiveStageMove.dragThresholdPoints,!capture.media.busy,' in on_ended
    ),
    'imported image drag still sets its anchor (CustomImageLayout.uv -> customAnchor)': (
        'let uv=CustomImageLayout.uv(r,x:Double(value.location.x),y:Double(value.location.y)){customAnchor=CGPoint(x:uv[0],y:uv[1])}' in magic
    ),
    'import still starts with the model own snout/mouth anchor when it has one': (
        'let mouth=mesh.mouthAnchor ?? anchor' in magic
        and 'self.customImage=nil;self.customScene=scene;self.customXYZ=anchor;self.customYaw=yaw' in magic
    ),

    # ---------------------------------------------------------------- 3. cast start unchanged
    'the per-tick mouth projection stays (one stage.mouthPoint() per tick) and feeds the cast start': (
        'let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil' in magic
        and magic.count('stage.mouthPoint()') == 1
        and 'let sourceReady = !custom3D || customSource != nil' in magic
        and 'if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}' in magic
    ),
    'custom mouth ray + fire nozzle from the anchor are untouched (No.051)': (
        'func customMouthRay()->(point: CGPoint,direction: CGPoint)?' in stage
        and 'if custom3D,customSource != nil,let ray=stage.mouthRay() {' in apply_fire
        and 'axis=ray.direction' in apply_fire
        and 'let pushed=FireNozzle.push(originX: Double(ray.point.x), originY: Double(ray.point.y),' in apply_fire
        and 'start=CGPoint(x: pushed.x, y: pushed.y)' in apply_fire
        and 'castAxis = customImage != nil ? nil : axis' in magic
    ),

    # ---------------------------------------------------------------- 4. regressions (spot checks)
    'No.051 custom rotate drag / pinch / long-press are untouched': (
        'if !liveDragging {\n                                liveDragging=true\n                                dragStartYaw=modelYaw;dragStartPitch=modelPitch\n                            }' in magic
        and 'modelYaw=MagicModelAdjust.dragYaw(startYawDeg:dragStartYaw,deltaX:tx)' in magic
        and 'modelScale=MagicModelAdjust.liveScale(pinchStartScale*Double(value))' in magic
        and '} else if !capture.media.busy {\n                            armLongPress()' in magic
        and magic.count('let moved = LiveStageMove.offset(startX: Double(moveStartOffset.x), startY: Double(moveStartOffset.y),') == 2
    ),
    'No.045/046/050 UI and loading meter untouched': (
        'if customLoading {' in magic
        and 'ProgressView(value: min(1,max(0,customLoadProgress))).tint(.orange)' in magic
        and 'if displayMode == 2 {' in magic
        and 'HoldCastButton(label:tr("魔法を放つ")' in magic
        and '🌐' in (ios / 'BlowMagicApp.swift').read_text()
    ),

    # ---------------------------------------------------------------- 5. wiring + build
    'No.052 contract is wired into run-no007.sh': 'python3 tests/no052_build36_contract.py' in run_no007,
    'prior contracts were updated on purpose for No.052 (ring assertions replaced, not silently dropped)': (
        'No.052' in no048 and "'customMouthPoint' not in magic" in no048
        and 'No.052' in no049 and 'the mouth marker reads at a glance' not in no049
        and "'let halo:CGFloat=18+pulse*3' not in magic" in no049
    ),
    'Build 37 version bump (1.0.3 / CURRENT_PROJECT_VERSION 37 in project.yml and pbxproj)': (
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '37'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 37') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2
    ),
    'NO052-STATUS.md records the 20:06 recording measurement and the ring removal': (
        (root / 'NO052-STATUS.md').exists()
        and '20:06' in (root / 'NO052-STATUS.md').read_text()
        and '真ん中' in (root / 'NO052-STATUS.md').read_text()
    ),
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.052 Build 36 (口マーカーの丸を撤去・タップ口指定と発射は維持) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
