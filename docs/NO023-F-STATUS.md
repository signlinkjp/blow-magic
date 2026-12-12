# No.023-F — native build, six-effect quality, batch, textured GLB, weight and security
2026-12-12. Branch `feat/blow-magic-no023f-complete`, based on No.023-E `1fcf7b5`
(which already contains `origin/main` `a574154`, i.e. No.022-F). `main` untouched.

## What this step changed

### Integration safety (No.022-F preserved)
No.023-E was already a descendant of `main`/a574154, so no merge was needed and the
No.022-F fixes are present and unchanged:
- shared 3D framing solver (`ios/BlowMagic/CreatureStage.swift`, `CreatureStageCore.*`)
- iOS bounds now include node transforms (`normaliseMatrix` on `pose.boundsMin/Max`)
- Android `UiHelper.setDesiredSize(w,h)` before `beginFrame` in `CreatureStageView.kt`
`git merge-base --is-ancestor origin/main HEAD` → true.

### One shader body, three native copies
`tools/lab/magic_shader.py` now owns the single six-effect fragment body and emits it into
`MagicParticles.metal` (SwiftUI stitchable + Metal batch), `MagicGpuParticles.kt` (AGSL) and
`MagicBatchRenderer.kt` (OpenGL ES 3.0). `--check` fails if any copy drifts; CI/local runs
call it from `tests/run-no023f.sh`. This removes the hand-copied triplication that No.023-C/E
had to keep in sync by eye.

### Fire volume and six-effect finish
- **Fire**: replaced the flat zig-zag flame with a tapered turbulent body — a hot base, a
  noise-eroded silhouette, a torn tip, a blackbody ramp (soot → deep red → orange → amber →
  white core), rising embers and a soot plume at the end of life. `p.y` points down in all
  three dialects (screen space); that orientation bug is now documented in the source.
- **Wind**: three tapered strands + haze, no hard quad edge.
- **Bubble**: iridescent film, deliberate rim/Fresnel, twin highlights, faint transmission.
- **Ice**: faceted hexagonal body plus six-ray core, branch sparkle, deep-blue gradient.
- **Water**: teardrop with refracted body, hard specular, rim light and a tail streak.
- **Petals**: veined, curled petal with a darker edge and soft silhouette.

### Shipping (release) renderer, not only the debug shader
The Snap/AGSL shader is debug/batch-only, so the fire drawn by the shipping SwiftUI Canvas
(`MagicScreen.swift`) and Android Canvas (`MainActivity.kt`) was rewritten as well: deep-orange
shell, amber body and white-hot base as three nested gradients, two drifting side lobes, two
curved tongues that lean with the sway, ember specks and a soot plume. No emission budget,
lifetime, hit target, camera, capture or AR path changed.

### Shader dialect bug caught by the new ES3 lab
`tools/lab/es3_lab.py` compiles the **exact** vertex/fragment strings taken out of
`MagicBatchRenderer.kt` on a real EGL/GLES 3.2 context. It caught a regression the generator
had introduced: the shared body used `float2/float3`, which is valid in Metal and AGSL but
**not in GLSL ES**, so the Android batch shader would have failed to compile at runtime and
silently fallen back to Canvas. The generator now emits `vec2/vec3` for the ES3 copy only.
After the fix: 144 instances, one draw, all six cells non-empty, premultiplied alpha true
(`es3-metrics.json`, `ES3-shared-frame-composite.png`).

### GPU batch / performance
- **Compile fix (real bug)**: `MagicBatchRenderer.kt` did not compile on the branch —
  `glBufferSubData(GL_ARRAY_BUFFER, items.size*32, instanceBuffer)` passes a `ByteBuffer`
  where an `Int` size is required and uses the wrong offset. Now
  `glBufferSubData(GL_ARRAY_BUFFER, 0, instanceBytes.limit(), instanceBytes)`.
- iOS: one reusable `MTLBuffer` ring instead of allocating an instance buffer every frame.
- Both: `drawCalls` and `lastMilliseconds`/`lastMicros` counters logged in `MAGIC_BATCH_FRAME`
  (`drawcalls=1 cpu_ms=…`).
- One instanced draw covers all particles on both platforms (measured `draw_calls: 1`).

### Textured GLB
`tools/lab/glb_lab.py` builds the restricted fixture (24 vertices, 12 triangles, 320-byte
64x64 asymmetric PNG, metallic .22, roughness .5), decodes it independently and renders it
twice in Mesa GL: glTF UVs (what Android/Filament receives) and `(u, 1-v)` against a
row-flipped upload (what SceneKit sees for a UIImage). Pixel difference: 4 of 576,000
(raster edge) → the two display conventions agree. Committed fixture:
`tests/fixtures/texture-fixture.glb`.

### App weight + security
Measured on this machine, release build:

| Item | Before | After |
|------|--------|-------|
| Unsigned release APK | 74,273,699 B | 41,718,325 B (−43.6%) including the 1.56 MB of sounds below |
| Native ABIs in release | arm64-v8a, armeabi-v7a, x86, x86_64 | arm64-v8a, armeabi-v7a |
| Permissions | CAMERA, RECORD_AUDIO, INTERNET, ACCESS_NETWORK_STATE | CAMERA, RECORD_AUDIO |

### Sound effects were silently missing — now shipped
Both apps referenced 15 `wav` effects (`magic_*_cast`, `magic_fire/wind_loop`,
`creature_*_roar`, `ui_*`, `rec_*`) from `ios/BlowMagic/audio/` and `res/raw/`, but no audio
file was in the repository, so every cue was a guarded no-op (silent app).
`tools/prepare_kit_audio.py` regenerated all 15 from the user-supplied free-kit synthesis
script and **every output matched the recorded SHA-256 byte-for-byte** (numpy 2.5.4):

```
PASS magic_wind_cast 0cde4744…384   PASS magic_fire_cast 51c144ee…49f
PASS magic_bubble_cast 0f3d5b42…605 PASS magic_ice_cast 80f41cde…5fb
PASS magic_water_cast b101b069…ffe  PASS magic_petals_cast 1cb851e8…144
PASS magic_fire_loop 2bddd608…ac1   PASS magic_wind_loop 8450312e…9cf
PASS creature_dragon_roar d4c5669c…7e3  PASS creature_trex_roar 99ea996f…90a
PASS ui_shutter ff40cf0c…110  PASS rec_start 3f08bb4b…446  PASS rec_stop 1f42a1db…5f0
PASS ui_switch_camera f69300a2…ce73  PASS ui_tap 6e78cee0…530
```

1.56 MB per platform. The 15 files are inside both the debug and release APK
(`res/raw/…wav`) and the iOS `audio` folder is already a resource of the Xcode target.
Rights: `FREE-KIT-AUDIO.md` (user-provided kit, synthesized, commercial use and
redistribution permitted). Playback quality still needs a device listen.

- `abiFilters` for release only (debug keeps x86/x86_64 for the emulator labs).
- `INTERNET`/`ACCESS_NETWORK_STATE` were merged in by libraries (MLKit bundling), not used:
  no `URLSession`, `HttpURLConnection`, OkHttp, socket or WebView anywhere in `ios/` or
  `android/app/src`; no analytics SDK. MLKit face detection ships its models in
  `assets/models_bundled` (4.3 MB). They are now removed with `tools:node="remove"` so the OS
  enforces "no unexpected network transmission".
- iOS stays without ATS exceptions; usage strings for camera/mic/photo library are present.
- Remaining weight: `assets/models` 8.0 MB of GLBs, `classes.dex` 12.6 MB (ARCore + Filament +
  MLKit), `libface_detector_v2_jni` 8.5 MB per ABI. Options for later: unbundled MLKit model,
  mesh/texture compression, per-ABI App Bundle — all need device/GPU validation first.

## Verification actually executed here
- `python3 tools/lab/magic_shader.py --check` → **3/3 copies in sync**.
- `python3 tools/lab/render_lab.py` → 144 instances, one draw, all six cells non-empty,
  premultiplied alpha true. Mesa **llvmpipe software**: median 3.988 ms (E) → 5.155 ms (F)
  for 144 instances at 960x600; p95 4.322 → 5.435 ms. **Not phone FPS** — the extra noise has
  a real software cost and must be measured on device.
- `python3 tools/lab/glb_lab.py` → UV-convention parity (4 px), warm-face pixel check, fixture
  regenerated byte-identically (1828 B).
- `python3 tools/lab/es3_lab.py` → shipping ES3 strings compile on GLES 3.2, six cells,
  premultiplied alpha.
- Swift contracts: 24/24 (No.023-B), 19/19 (No.023-C), 13/13 (material/texture).
- Kotlin contracts: 23/23.
- Android `assembleDebug` and `assembleRelease` (offline, `-x lintVital*` because the lint
  artifact is not cached) both **BUILD SUCCESSFUL**; `testDebugUnitTest` **PASS** (no failures).
- `aapt2 dump permissions` on both APKs.
- All source contracts: `ar_capture` 12, `dev_metrics`, `edition` 10, `home_settings` 10,
  `localization` 141×12, `no022b` 39, `performance` 23 — PASS. Three checks in `no022b` and
  `performance` had drifted from the No.023-B code (`stage.setPower` guard, `labFixture`
  guard, 60 Hz timeline); they were updated to the current intent, not weakened.

## Not verified here (hardware / macOS gates)
- No Xcode, Metal compiler, Android device/emulator or adb on this machine: Metal and Filament
  runtime, AGSL compile at runtime, real GPU timing/thermal/battery, 30 s continuous 3D, photo
  and video capture parity, and the Android `beginFrame` stall recovery remain device work.
- Screenshots in `downloads/blow-magic-no023f/` are Mesa software renders of the generated
  shader body, clearly not device captures.
- The fire is still a billboard approximation. True volumetrics (raymarched 3D noise or a
  flipbook/atlas fire with depth sorting) remain the honest next gate for "realism".

## How to reproduce
```
bash tests/run-no023f.sh                     # shader sync, render, GLB parity, B/C/D contracts
gradle -p android --offline assembleDebug testDebugUnitTest
gradle -p android --offline assembleRelease -x lintVitalAnalyzeRelease -x lintVitalReportRelease -x lintVitalRelease
```
