"""No.053 source contract: AR MAGIC!! — Build 37 (imported 3D shown again, never silent).

Device recording of Build 36 (2026-12-25 20:43:18, 36.9 s, 588×1280, 30 fps):
the loading card reached 90% 「シーンを準備中…」 on three separate picks (custom-dragon-2.glb /
custom-dragon-cc0-black.glb), hid after the 0.55 s minimum, and the LIVE screen showed the camera
only: no model, no contact shadow, not even a one-frame flash — and no message (the import note
lives inside the panel, below the 40%-capped scroll fold).

What the frame measurement and the code showed:
  * the import itself succeeds — 72% 「3Dモデルを解析中…」 then 90% can only come from the GLB
    path after `CustomImportRender.scene(mesh)` returned a scene (decode + scene build OK);
  * with those very models the placement is on screen — tests/no053 prints rig.position,
    rig.scale, camera.position and the projected box: Ashwing abovePanel 21.7%…41.3% (x
    29.8%…70.2%), CC0 black abovePanel 13.2%…48.0% (x −0.2%…100%);
  * so the stage never came up on the live view. Build 34 cached the imported `custom-mesh`
    for re-adoption, but the stage took the cached node ITSELF (`removeFromParentNode()`): a
    representable that SwiftUI re-creates around the import resolves the same node and takes it
    away from the stage that was showing it; a representative created just before the import
    also only gets its bounds from the following layout pass, and an import that ends while
    `capture.media.busy` (or whose token is stale) used to drop the result with no message.

Fix (No.053):
  * `customMeshNode(for:)` stays the per-scene cache, but `adoptCustom` now adopts a CLONE
    (`guard let adopted=mesh.clone() as? SCNNode else { return }`): the cached node is never
    gutted, every stage view owns its copy, and a re-adoption is always possible;
  * `configure` registers the live view on the handle (`handle.customView=self`), so the
    importer can reach the stage even when SwiftUI rebuilt the representable;
  * `CreatureStageUIView.placeCustomNow()` / `adoptCustomNow(_:)` (+ forwarders on
    `CreatureStageHandle`) re-solve / re-adopt the imported stage on demand; `didMoveToWindow()`
    re-runs `applyCustomStage()` like `layoutSubviews()` already did;
  * `onMain` 3D success arms a 0.45 s watchdog: `stage.placeCustomNow()` → if the model is on
    screen all is well, otherwise `stage.adoptCustomNow(scene)` and check again; still not on
    screen → `customStageFailed` (「3Dを表示できませんでした」);
  * a failed import, or a dropped one (`capture.media.busy`), sets `customStageFailed` too, and
    MagicScreen shows a top-of-screen orange banner (`customErrorText`: the issue message or
    「3Dを表示できませんでした」) above every layer — never silent again.

Regressions kept: No.040–052 (transparent background, built-in lighting, no white-out, cached
placement, loading meter + 0.55 s dwell, re-adoption cache, panel frame, pinch, long-press move,
mouth-tip nozzle, 40% panel, 👀 40 pt buttons, auto 3/5 s, all-six spell size, 🌐 言語
(Language), custom 1-finger rotate drag, custom mouth ray, mouth marker removed).
"""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()
catalog = (root / 'localization/catalog.json').read_text()

adopt = stage.split('private func adoptCustom(_ custom:SCNScene)', 1)[1].split('private func releaseCustom()', 1)[0]
configure = stage.split('func configure(kind:Int,custom:SCNScene?', 1)[1].split('/// No.053', 1)[0]
layout = stage.split('override func layoutSubviews()', 1)[1].split('// -----', 1)[0]
on_main = magic.split('private func onMain(', 1)[1].split('private var customErrorText', 1)[0]
banner = magic.split('if !customLoading, let banner = customErrorText {', 1)[1].split('}.preferredColorScheme(.dark)', 1)[0]

checks = {
    # ---------------------------------------------------------------- 1. adoption cannot gut a live stage
    'adopt: the cached node is cloned — the preview scene / cache keeps its node': (
        'guard let mesh=Self.customMeshNode(for:custom) else { return }' in adopt
        and 'guard let adopted=mesh.clone() as? SCNNode else { return }' in adopt
        and 'rig.addChildNode(adopted)' in adopt
        and 'customRig=rig;customMesh=adopted' in adopt
        and 'mesh.removeFromParentNode()' not in stage
        and 'rig.addChildNode(mesh)' not in stage
    ),
    'adopt: the clone starts at identity so the solver measures the raw model bounds': (
        'adopted.eulerAngles=SCNVector3Zero' in adopt
        and 'adopted.scale=SCNVector3(1,1,1)' in adopt
        and 'adopted.position=SCNVector3Zero' in adopt
    ),
    'adopt: a missing mesh still never tears a working stage down (No.050 kept)': (
        'sceneView.scene=nil' not in adopt and 'sceneView.isPlaying=false' not in adopt
        and 'customScene=nil' not in adopt
    ),
    'the per-scene cache (No.050) is unchanged': (
        'private static var adoptedMesh:(scene:SCNScene,mesh:SCNNode)?' in stage
        and 'if let hit=adoptedMesh,hit.scene === custom { return hit.mesh }' in stage
        and 'adoptedMesh=(scene:custom,mesh:mesh)' in stage
    ),

    # ---------------------------------------------------------------- 2. the live view is reachable & re-places
    'configure registers the live stage view on the handle (not only after an adoption)': (
        'handle.customView=self' in configure
        and configure.index('handle.customView=self') < configure.index('if let custom {')
    ),
    'layoutSubviews and didMoveToWindow both re-run the placement (a fresh view is placed once sized)': (
        'if customScene != nil { applyCustomStage() }' in layout
        and 'override func didMoveToWindow()' in stage
        and 'if window != nil, customScene != nil { applyCustomStage() }' in stage
    ),
    'placeCustomNow(): re-solves the stage on demand and reports whether the model is on screen': (
        '@discardableResult func placeCustomNow()->Bool' in stage
        and 'guard customScene != nil, customStage != nil, bounds.width>1, bounds.height>1 else { return false }' in stage
        and 'return customHasBounds && sceneView.scene != nil' in stage
    ),
    'adoptCustomNow(): hands the scene to a re-created view (idempotent) and places it': (
        'func adoptCustomNow(_ scene:SCNScene)' in stage
        and 'if customScene !== scene || customStage == nil { adoptCustom(scene) }' in stage
    ),
    'the handle forwards both hooks to its stage view': (
        '@discardableResult func placeCustomNow()->Bool { customView?.placeCustomNow() ?? false }' in stage
        and 'func adoptCustomNow(_ scene:SCNScene) { customView?.adoptCustomNow(scene) }' in stage
    ),
    'configure still re-adopts a changed scene or a view without a stage (No.050 kept)': (
        'if customScene !== custom || customStage == nil { adoptCustom(custom) }' in configure
    ),

    # ---------------------------------------------------------------- 3. the importer watchdog
    'a 3D import arms a 0.45 s watchdog instead of trusting one SwiftUI update': (
        'DispatchQueue.main.asyncAfter(deadline:.now()+0.45)' in on_main
        and 'guard self.customScene === scene else{return}' in on_main
        and 'if self.stage.placeCustomNow() { self.customStageFailed=false;return }' in on_main
        and 'self.stage.adoptCustomNow(scene)' in on_main
        and 'if !self.stage.placeCustomNow() { self.customStageFailed=true }' in on_main
    ),
    'a dropped import (capture busy) is no longer silent': (
        'guard !self.capture.media.busy else{self.customMessage="";self.finishLoading();self.customStageFailed=true;return}' in on_main
    ),
    'customStageFailed is cleared by a new import, a successful import and the screen reset': (
        '@State private var customStageFailed=false' in magic
        and 'customIssue=nil;customStageFailed=false;customMessage=tr("読み込み中…")' in magic
        and 'self.customStageFailed=false' in on_main
        and 'customStageFailed=false' in magic.split('private func invalidateImport()', 1)[1].split('private func beginImport()', 1)[0]
        and 'customStageFailed=false;customMessage=tr("取り除きました")' in magic
    ),

    # ---------------------------------------------------------------- 4. visible error on screen
    'the import error is shown at the top of the LIVE screen (not only below the panel fold)': (
        'if !customLoading, let banner = customErrorText {' in magic
        and 'private var customErrorText:String? {' in magic
        and 'if let issue=customIssue { return tr(issue.message) }' in magic
        and 'if customStageFailed { return tr("3Dを表示できませんでした") }' in magic
        and '.padding(.top,84)' in banner
        and '.zIndex(110)' in banner
        and '.allowsHitTesting(false)' in banner
        and 'Color.orange.opacity(0.95)' in banner
    ),
    'the stage-failure message exists in the 12-language catalog': (
        '"3Dを表示できませんでした"' in catalog
    ),
    'the panel note (customCreatureNote) is untouched and still present': (
        'if let issue=customIssue { customCreatureNote(tr(issue.message),tint:.orange) }' in magic
        and 'if !customMessage.isEmpty { customCreatureNote(customMessage,tint:.white) }' in magic
    ),

    # ---------------------------------------------------------------- 5. nothing regressed, wiring, build
    'No.052 ring removal and No.051 mouth ray are untouched': (
        'showAnchor' not in magic
        and 'customMouthPoint' not in magic
        and 'func customMouthRay()->(point: CGPoint,direction: CGPoint)?' in stage
        and 'castAxis = customImage != nil ? nil : axis' in magic
    ),
    'No.050 loading dwell / panel frame / pinch kept': (
        'static let loadingMinimumVisible:Double = 0.55' in magic
        and 'panelOpen:displayMode != 2' in magic
        and 'frame:customPanelOpen ? CustomStagePlacement.abovePanel : CustomStagePlacement.standard' in stage
    ),
    'No.053 placement probe and contract are wired into run-no007.sh': (
        'tests/no053/main.swift' in run_no007 and 'python3 tests/no053_build37_contract.py' in run_no007
    ),
    'Build 37 version bump (1.0.3 / CURRENT_PROJECT_VERSION 37 in project.yml and pbxproj)': (
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '37'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 37') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2
    ),
    'NO053-STATUS.md records the 20:43 recording measurement and the root cause': (
        (root / 'NO053-STATUS.md').exists()
        and '20:43' in (root / 'NO053-STATUS.md').read_text()
        and 'bounds' in (root / 'NO053-STATUS.md').read_text()
    ),
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.053 Build 37 (imported 3D shown again — clone adoption / layout re-placement / watchdog / visible error) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
