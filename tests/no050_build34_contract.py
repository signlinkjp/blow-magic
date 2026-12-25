"""No.050 source contract: AR MAGIC!! — Build 34.

Device feedback on Build 33 (2026-12-25 18:05, ScreenRecording_12-25-2026 18-05-06, 68.4 s):
  (1) the loading meter "never appeared";
  (2) after switching the file the dragon body vanished — only the contact shadow and the white
      mouth ring stayed, magic fired from mid-air;
  (3) the re-imported dragon sat low behind the translucent panel.
And the user's follow-up:
「アップロードしたやつも、既存のドラゴンや恐竜と一緒で、指で直接サイズ変更や、位置変更出来る
 設計にしてください。そうすれば簡単じゃないですか⁇」

Frame measurement of the 18:05 recording (588×1280, 30 fps):
  * The loading card DID render (13.67–13.73 s: 6% → 72% 「3Dモデルを解析中…」) but the Ashwing
    GLB finished in ~0.15 s and the card stayed for 2 frames (67 ms) — invisible to the eye.
    The file picker closes at 13.17 s and the completion lands ~13.6 s (sheet dismissal).
  * First import (13.77 s): the dragon draws for EXACTLY ONE frame (13.767 s) and is gone at
    13.800 s. The white ring and the shadow stay; the anchor keeps projecting from the same spot
    (273, 655) — so the live view kept a valid customScene/anchor while SceneKit no longer drew
    the mesh. Before this import the model had been long-press-moved (◎ 位置を戻す visible at
    13.25 s, liveOffset ≠ 0; gone right at success → liveOffset = .zero). The second import
    (60.1 s → dragon at 60.5 s, liveOffset already 0, ◎ absent) stuck.
  * Root cause: Build 33's adoptCustom() took "custom-mesh" OUT of the importer's preview scene
    on the first adoption (`removeFromParentNode()`). Any later adoption of the same SCNScene —
    the representable rebuilt around the panel/loading-card change, a second configure, a view
    whose stage was reset — searched the preview scene, found no mesh, and ran
    `sceneView.scene=nil; sceneView.isPlaying=false; customScene=nil` (or rebuilt a stage with a
    detached mesh). The ring/handle state (customView, anchor) belonged to the other instance.
  * Placement: with the LIVE settings panel open its top edge sits at 52% of the height, while the
    imported model was framed with feet at groundFraction 0.66 → the whole dragon (Ashwing is
    only ~14% of the height on screen because the solver pulls back for its tail depth) was behind
    the glass (spans 52–66%).

Fixes (custom import path + custom gestures + custom framing; built-in stage and AR untouched):
  1. Loading meter: `loadingMinimumVisible` 0.55 s dwell so a fast import stays readable (a new
     import cancels the pending hide), and the card is the topmost layer (`zIndex(100)`).
  2. adoptCustom is re-adoptable: one cached imported mesh per SCNScene (`adoptedMesh` /
     `customMeshNode(for:)`); the mesh is resolved FIRST and a failed lookup never tears down the
     stage; configure re-adopts whenever the scene changed or the view lost its stage
     (`customScene !== custom || customStage == nil`).
  3. Panel-aware framing: `CustomStagePlacement.Frame` — `standard` (No.029 numbers, 👀 viewing
     mode) and `abovePanel` (feet ≤ 0.50, centred on 0.33 in the clear area). LIVE passes
     `panelOpen: displayMode != 2`; the stage key includes the panel state so toggling 👀 re-frames.
  4. Custom pinch: `MagnificationGesture` now accepts `customScene` (modelScale → applyCustomStage
     → rig scale from the feet via `rigCenterY`), and the custom drag branch ignores the pinch
     finger (`if pinchActive || suppressTap`). 0.40 s 長押し move and surface-tap anchor kept.
Regressions kept: No.040–049 (clean live stage recipe, cached bounds / anchor, clamped mouth,
long-press move, auto anchor, 24 pt marker, loading meter states, …).
"""
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

core = (ios / 'MagicVfxCore.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
placement = (ios / 'CustomStagePlacement.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()
harness = (root / 'tests/no050/main.swift').read_text()

adopt = stage.split('private func adoptCustom(_ custom:SCNScene)', 1)[1].split('private func releaseCustom()', 1)[0]
mesh_cache = stage.split('private static var adoptedMesh', 1)[1].split('private func adoptCustom', 1)[0]
configure = stage.split('func configure(kind:Int,custom:SCNScene?', 1)[1].split('/// No.049: 長押しドラッグ offset of the imported model', 1)[0]
apply_stage = stage.split('private func applyCustomStage()', 1)[1].split('private func applyAnchorWorld()', 1)[0]
custom_adjust = stage.split('private func applyCustomAdjust()', 1)[1].split('/// No.044: 自動モード pose', 1)[0]
finish = magic.split('private func finishLoading()', 1)[1].split('// No.025-B:', 1)[0]
begin = magic.split('private func beginImport()->UUID', 1)[1].split('private func importURL', 1)[0]
card = magic.split('if customLoading {', 1)[1].split('}.preferredColorScheme(.dark)', 1)[0]

checks = {
    # ---------------------------------------------------------------- 1. 読み込み中メーター
    'loading meter: minimum-visible dwell so a 0.15 s import stays readable':
        'static let loadingMinimumVisible:Double = 0.55' in magic
        and '@State private var customLoadShownAt:Double=0' in magic
        and '@State private var customLoadHideWork:DispatchWorkItem?' in magic
        and 'customLoadShownAt=ProcessInfo.processInfo.systemUptime' in begin
        and 'customLoadHideWork?.cancel();customLoadHideWork=nil' in begin
        and 'let elapsed=ProcessInfo.processInfo.systemUptime-customLoadShownAt' in finish
        and 'let hold=max(0,MagicScreen.loadingMinimumVisible-elapsed)' in finish
        and 'DispatchQueue.main.asyncAfter(deadline:.now()+hold,execute:work)' in finish
        and 'customLoading=false;customLoadProgress=0' in finish,
    'loading meter: still cleared at once when nothing is showing':
        'if customLoading,hold>0.001 {' in finish
        and finish.rstrip().endswith('customLoadProgress = 0\n    }'),
    'loading meter: topmost layer of the LIVE screen (zIndex 100) and non-blocking':
        '.zIndex(100)' in card
        and '.allowsHitTesting(false)' in card
        and 'ProgressView(value: min(1,max(0,customLoadProgress))).tint(.orange)' in card,
    'loading meter: progress plumbing kept from No.049':
        'customLoading=true;customLoadProgress=0.06' in magic
        and 'loadProgress(token,0.32)' in magic and 'loadProgress(token,0.45)' in magic
        and 'loadProgress(token,0.72)' in magic and 'loadProgress(token,0.90)' in magic
        and 'importGeneration=UUID()\n        finishLoading()' in magic,

    # ---------------------------------------------------------------- 2. 2回目以降でも本体が消えない
    'adopt: the imported mesh is cached per SCNScene so a re-adoption always finds it':
        'private static var adoptedMesh:(scene:SCNScene,mesh:SCNNode)?' in stage
        and 'private static func customMeshNode(for custom:SCNScene)->SCNNode?' in stage
        and 'if let hit=adoptedMesh,hit.scene === custom { return hit.mesh }' in mesh_cache
        and 'guard let mesh=custom.rootNode.childNode(withName:"custom-mesh",recursively:true) else { return nil }' in mesh_cache
        and 'adoptedMesh=(scene:custom,mesh:mesh)' in mesh_cache,
    'adopt: mesh resolved FIRST and a lookup miss never tears the stage down':
        'guard let mesh=Self.customMeshNode(for:custom) else { return }' in adopt
        and adopt.split('guard let mesh=Self.customMeshNode(for:custom)', 1)[0].count('customScene=') == 0
        and 'sceneView.scene=nil' not in adopt
        and 'sceneView.isPlaying=false' not in adopt
        and 'customScene=nil' not in adopt,
    'configure: re-adopts when the scene changed or the view has no stage yet':
        'if customScene !== custom || customStage == nil { adoptCustom(custom) }' in configure
        and 'if customScene !== custom { adoptCustom(custom) }' not in configure,
    'the cached mesh is copied onto the new rig so no stage view can empty another (No.053)':
        'guard let adopted=mesh.clone() as? SCNNode else { return }' in adopt and 'rig.addChildNode(adopted)' in adopt
        and 'customRig=rig;customMesh=adopted' in adopt,

    # ---------------------------------------------------------------- 3. パネル展開時の配置
    'placement: panel frame constants (feet ≤ 0.50 over the 52% panel edge, centre 0.33)':
        'static let panelFeetMaxFraction = 0.50' in placement
        and 'static let panelCenterFraction = 0.33' in placement
        and 'static let panelHeightFraction = 0.34' in placement
        and 'static let groundFraction = 0.66' in placement
        and 'static let heightFraction = 0.50' in placement,
    'placement: Frame type + standard / abovePanel presets, default solve = standard (No.029 kept)':
        'struct Frame: Equatable {' in placement
        and 'static let standard = Frame(heightFraction: heightFraction, groundFraction: groundFraction)' in placement
        and 'static let abovePanel = Frame(heightFraction: panelHeightFraction,' in placement
        and 'centerFraction: panelCenterFraction)' in placement
        and 'frame: Frame = CustomStagePlacement.standard) -> Result? {' in placement
        and 'var distance = 0.5 / (tanHalf * frame.heightFraction)' in placement
        and 'let screenHeight = 1 / (2 * halfHeight)' in placement
        and 'feet = min(frame.groundFraction, center + screenHeight / 2)' in placement,
    'placement: feet-anchored 大きさ (pinch resizes from the feet, shadow stays under them)':
        'static func rigCenterY(feetY: Double, modelScale: Double) -> Double {' in placement
        and 'feetY + 0.5 * modelScale' in placement
        and 'customRigY=CustomStagePlacement.rigCenterY(feetY:placed.feetY,modelScale:modelScaleValue);customFeetY=placed.feetY;customCameraDistance=placed.cameraDistance;customFovDegrees=placed.fovDegrees' in apply_stage
        and 'rig.position=SCNVector3(0,Float(customRigY),0)' in apply_stage
        and 'rig.position=SCNVector3(Float(world.x),Float(customRigY)+Float(world.y),Float(world.z))' in custom_adjust,
    'stage: panel state chooses the frame and is part of the placement key':
        'private var customPanelOpen=false' in stage
        and 'customPanelOpen=panelOpen' in configure
        and '|\\(customPanelOpen ? "panel" : "clear")' in apply_stage
        and 'frame:customPanelOpen ? CustomStagePlacement.abovePanel : CustomStagePlacement.standard) else{return}' in apply_stage,
    'LIVE passes the panel state: full / compact panel = abovePanel, 👀 viewing = standard':
        'var panelOpen:Bool=false' in stage
        and 'panelOpen:displayMode != 2).ignoresSafeArea().allowsHitTesting(false)' in magic,

    # ---------------------------------------------------------------- 4. カスタムキャラのピンチ + 長押し + タップ
    'pinch: the imported model is resized by two fingers like the built-in dragon / T-Rex':
        'guard customImage == nil,(creature != 0 || customScene != nil),!capture.media.busy else{ return }' in magic
        and 'guard customScene == nil,customImage == nil,creature != 0,!capture.media.busy else{ return }' not in magic
        and 'pinchStartScale=modelScale;cancelLongPress()' in magic
        and 'modelScale=MagicModelAdjust.liveScale(pinchStartScale*Double(value))' in magic
        and 'guard !liveMoving else { return }' in magic,
    'pinch: the pinch finger cannot scrub the mouth anchor or arm the 長押し (custom branch)':
        'if pinchActive || suppressTap { suppressTap=true; return }' in magic
        and magic.count('if pinchActive || suppressTap { suppressTap=true; return }') >= 2,
    'custom 長押し移動 + surface-tap anchor kept exactly as No.049':
        'liveTranslation = value.translation\n                        if liveMoving {' in magic
        and 'if hypot(tx,ty) > LiveStageMove.dragThresholdPoints {' in magic
        and '} else if !capture.media.busy {\n                            armLongPress()' in magic
        and 'let anchor=stage.customAnchor(at:value.location){\n                            customXYZ=anchor' in magic
        and 'guard longPressWork == nil, !liveDragging, !pinchActive, !suppressTap, creature != 0 || customScene != nil else { return }' in magic,
    'custom pinch reaches the rig: modelScaleValue is in the placement key (re-solve + re-anchor)':
        'let key="\\(Int(bounds.width.rounded()))x\\(Int(bounds.height.rounded()))|\\(modelScaleValue)|\\(modelPitchValue)|\\(modelYawValue)|\\(customYawValue)|\\(customPanelOpen ? "panel" : "clear")"' in apply_stage
        and 'customBaseScale=placed.scale*modelScaleValue' in apply_stage
        and 'rig.scale=SCNVector3(Float(customBaseScale)' in apply_stage
        and 'applyAnchorWorld()' in custom_adjust,

    # ---------------------------------------------------------------- 5. 先祖返りゼロ (No.048 / No.049)
    'No.048 clean live stage untouched (fresh SCNScene, nil background, built-in lights, bloom/SSAO)':
        'let stage=SCNScene()' in adopt and 'stage.background.contents=nil' in adopt
        and 'stage.lightingEnvironment.intensity=1.45' in adopt
        and 'keyLight.intensity=1950' in adopt and 'rimLight.intensity=820' in adopt
        and 'bounceLight.intensity=320' in adopt and 'ambientLight.intensity=175' in adopt
        and 'cam.wantsExposureAdaptation=false' in adopt
        and 'cam.bloomIntensity=0.38;cam.bloomThreshold=0.82;cam.bloomBlurRadius=10' in adopt
        and 'cam.screenSpaceAmbientOcclusionIntensity=0.72' in adopt
        and 'sceneView.backgroundColor = .clear' in adopt and 'sceneView.isOpaque = false' in adopt
        and 'camera.position=SCNVector3(0,0,Float(placed.cameraDistance))' in apply_stage
        and 'shadow.position=SCNVector3(0,Float(placed.feetY),0)' in apply_stage
        and stage.count('CustomStaticScene.bounds(of:') == 1,
    'No.049 mouth anchor + marker + built-in paths untouched':
        'mesh.convertPosition(local,to:nil)' in stage
        and 'anchorKey != customAnchorKey' in stage
        and 'sceneView.hitTest(point,options:[SCNHitTestOption.searchMode:SCNHitTestSearchMode.all.rawValue])' in stage
        and 'return CGPoint(x:min(bounds.width,max(0,CGFloat(p.x))),y:min(bounds.height,max(0,CGFloat(p.y))))' in stage
        and 'let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil' in magic
        and 'if creature != 0 && !stage.ready {' in magic,
    'No.049 setStageOffset / LiveStageMove on the custom rig untouched':
        'let world=LiveStageMove.worldOffset(offsetX: stageOffsetX, offsetY: stageOffsetY,' in custom_adjust
        and 'cameraYawDegrees: 0, cameraPitchDegrees: 0,' in custom_adjust
        and 'cameraDistance: customCameraDistance, fovDegrees: customFovDegrees,' in custom_adjust
        and 'shadow.position=SCNVector3(Float(world.x),Float(customFeetY)+Float(world.y),Float(world.z))' in custom_adjust
        and 'customView?.setStageOffset(x: stageOffsetX, y: stageOffsetY)' in stage,
    'No.045 40% panel / No.046 long-press / pinch on built-ins untouched':
        'static let maxHeightFactor: Double = 0.40' in core
        and 'static let longPressSeconds: Double = 0.40' in core
        and 'static let glassOpacity: Double = 0.70' in core
        and 'Text(tr("長押しドラッグで位置を移動"))' in magic,

    # ---------------------------------------------------------------- 6. harness + wiring + build
    'No.050 placement harness is compiled and run by run-no007.sh with its own checks':
        'tests/no050/main.swift' in run_no007
        and 'python3 tests/no050_build34_contract.py' in run_no007
        and 'D.solve(lo: tallLo, hi: tallHi, viewWidth: 390, viewHeight: 844, frame: D.abovePanel)' in harness
        and 'D.rigCenterY(feetY: -0.65, modelScale: 2.0)' in harness
        and 'D.screenFractions(aboveAsh, viewHeight: 1280)' in harness,
    'Build 37 version bump (1.0.3 / CURRENT_PROJECT_VERSION 37 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '37'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 37') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.050 Build 34 (読み込み中メーター最小表示 / 再取り込みで本体が消える修正 / パネル上フレーム / ピンチ) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
