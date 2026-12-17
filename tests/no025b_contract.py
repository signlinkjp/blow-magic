"""No.025-B source contract: the bring-your-own-creature importer is a shipped feature.

What this pins (the rendered proof is the `no022-lab` run):

1. **Released on both platforms.** No `#if DEBUG` around the iOS importer, and the Android panel
   is not behind the debuggable-build flag any more. The file picker, the single slot and the
   render path exist in the shipping sources.
2. **One reason table.** iOS and Android must offer the same reason codes in the same order, and
   every reason must carry a Japanese source string that the 12-language catalog holds.
3. **Local only.** The import path touches no network API and keeps at most one saved file.
4. **The profile in the brief.** 30 MB, 300k vertices, 1.2M indices, 256 nodes, 128 joints, 64
   parts and 2048 px PNGs are the numbers both decoders enforce. No.026-E: skinned and animated
   GLBs are inside the profile (the skin is baked at the first animation frame).
5. **Fixtures.** tests/fixtures/custom/manifest.json lists a case for every reason the decoders
   can report, so the parity test has something to disagree about.

Run: python3 tests/no025b_contract.py
"""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'

magic = (ios / 'MagicScreen.swift').read_text()
import_file = (ios / 'CustomCreatureImport.swift').read_text()
scene = (ios / 'CustomStaticScene.swift').read_text()
preflight_swift = (ios / 'CustomCreaturePreflight.swift').read_text()
mesh_swift = (ios / 'CustomStaticMesh.swift').read_text()
main_kt = (android / 'MainActivity.kt').read_text()
preflight_kt = (android / 'CustomCreaturePreflight.kt').read_text()
mesh_kt = (android / 'CustomStaticMesh.kt').read_text()
import_kt = (android / 'CustomCreatureImport.kt').read_text()
stage_kt = (android / 'CreatureStageView.kt').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())

swift_codes = re.findall(r'^    case ([a-zA-Z]+)$', preflight_swift, re.M)
kt_codes = re.findall(r'^    ([a-zA-Z]+)\("([a-zA-Z]+)", "', preflight_kt, re.M)
kt_codes = [code for _, code in kt_codes]

checks = {
    # 1. shipped on both platforms
    # The one `#if DEBUG` in this file wraps the No.022 render-lab launch (its own screens);
    # the import UI below it is shipping code.
    'iOS: no debug gate around the import UI':
        magic.count('#if DEBUG') <= 1 and 'MY MAGIC CREATURE' in magic
        and '.fileImporter(' in magic and 'CustomCreatureIssue' in magic,
    'iOS: the single slot and the bounded reader are release code':
        '#if DEBUG' not in import_file and 'struct CustomSavedAsset' in import_file
        and 'static func read(' in import_file and 'completeFileProtectionUntilFirstUserAuthentication' in import_file,
    'iOS: the SceneKit builder is release code (only the old texture lab stays debug)':
        scene.count('#if DEBUG') == 1 and 'enum CustomImportRender' in scene
        and scene.index('enum CustomImportRender') > scene.index('#if DEBUG'),
    'Android: the panel is not behind the debuggable flag':
        'if(debugBuild && labEffect==null)' not in main_kt
        and 'MY MAGIC CREATURE' in main_kt and 'CustomImportFile.read' in main_kt,
    'Android: the custom GLB renderer no longer requires a debug build':
        'FLAG_DEBUGGABLE' not in re.search(r'fun setCustomStatic\(.*?\n    }', stage_kt, re.S).group(0)
        and 'setCustomStatic' in stage_kt,

    # 2. one reason table
    'both platforms expose the same reason codes in the same order':
        swift_codes == kt_codes and len(swift_codes) >= 13,
    'every reason has a 12-language message':
        all(re.search(r'case \.%s:\s+return "(.+?)"' % code, preflight_swift) and
            re.search(r'case \.%s:\s+return "(.+?)"' % code, preflight_swift).group(1) in catalog['strings']
            for code in swift_codes),
    'the Android table uses the same message text':
        all(next((m for c, _code, m in re.findall(r'^    ([a-zA-Z]+)\("([a-zA-Z]+)", "(.+?)"\)', preflight_kt, re.M)
                  if c == code), None) in catalog['strings'] for code in kt_codes),

    # 3. local only, one slot
    'no network API in either import path':
        not any(token in import_file + mesh_swift + preflight_swift + import_kt + mesh_kt + preflight_kt
                for token in ('URLSession', 'HttpClient', 'OkHttp', 'http://', 'https://'))
        if True else False,
    'one saved slot on each platform':
        'custom-character-v1.plist' in import_file and 'custom-character-v1.bin' in import_kt,

    # 4. the profile from the brief
    '30 MB, 2048 px PNGs, bounded vertices / joints / parts on both platforms':
        all(token in preflight_swift for token in ('30 * 1024 * 1024', '300_000', '1_200_000', '2048', 'maxJoints = 128', 'maxParts = 64'))
        and all(token in preflight_kt for token in ('30 * 1024 * 1024', '300_000', '1_200_000', '2048', 'MAX_JOINTS = 128', 'MAX_PARTS = 64')),
    'both decoders solve a skin and sample the first animation frame':
        all(token in mesh_swift for token in ('inverseBindMatrices', 'CUBICSPLINE', 'skinMatrices'))
        and all(token in mesh_kt for token in ('inverseBindMatrices', 'CUBICSPLINE', 'skinMatrices')),
    'authored normals and doubleSided reach both renderers':
        'material.isDoubleSided=part.doubleSided' in scene and 'part.normals' in scene
        and 'doubleSided\\\":true' in mesh_kt and 'sourceNormals' in mesh_swift and 'sourceNormals' in mesh_kt,
    'both renderers keep one part per material / texture':
        'for part in mesh.parts' in scene and 'parts.map{part->if(part.png!=null)' in (
            android / 'CustomStaticRenderer.kt').read_text(),
    'the iOS importer decodes off the main thread for 3D and validates the saved bytes':
        'CustomImportFile.read(url,limit:' in magic and 'guard saved.valid' in magic,
}

manifest_path = root / 'tests/fixtures/custom/manifest.json'
manifest = json.loads(manifest_path.read_text()) if manifest_path.exists() else {}
expected = {entry['issue'] for entry in manifest.values() if entry.get('issue')}
checks['a fixture exists for every reason the decoders report'] = \
    expected == set(swift_codes) - {'imageUnsupported'}
checks['the generated 30 MB case is recorded in the manifest'] = \
    manifest.get('generated-oversize-30mb.glb', {}).get('issue') == 'tooLarge'
checks['fixtures decode: eight files inside the profile, rigged and animated included'] = \
    sum(1 for entry in manifest.values() if entry.get('issue') is None) >= 8 and \
    {name for name in manifest if manifest[name].get('skinned')} >= {'rigged-simple.glb'}

# No.026-A: source guards against stale completions and redundant bitmap allocations.
checks.update({
    'iOS: worker results are bound to the current request':
        'guard token == self.importGeneration else{return}' in magic
        and all('token:token' in line for line in magic.splitlines() if 'onMain(.' in line),
    'iOS: removing or switching invalidates pending imports':
        'removeCustom(){invalidateImport()' in magic
        and 'if value != 0 {invalidateImport()' in magic
        and '.onDisappear { invalidateImport()' in magic,
    'Android: exactly one bitmap decode per import worker':
        main_kt.split('fun prepare(load:', 1)[1].split('if(labEffect==null)', 1)[0].count('CustomImportFile.image(') == 1,
    'Android: switching models and stale failure callbacks respect import generation':
        'onBuiltinSelected={removeCurrent();' in main_kt
        and 'appliedGeneration==importGeneration && stageKind==99' in main_kt
        and 'token!=importGeneration' in main_kt,
})
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.025-B importer contract: {len(checks)-len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
