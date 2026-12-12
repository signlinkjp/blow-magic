# No.023-K — 2026-12-12

Base: No.023-J `af3711dd5b0985bc1cbe4d6f2f3a48e6cada9b87` (`feat/blow-magic-no023j-ar-quality`),
itself on main `934fc2f6682284631799505d489aa546e0e59c98` (No.023-G = TestFlight 0.5.0 Build 4).
Work branch: `feat/blow-magic-no023k-release-candidate`. main untouched, no merge, no upload.

## What K actually changes

- **AR shader isolation (Android, shipping path).** No.023-J wrapped the camera, creature and
  particle programs in a single `try`. One driver rejecting the new six-effect point fragment
  would therefore have taken the whole AR view down (camera included). Each program now compiles
  on its own: the camera program stays required, a missing creature program only hides the
  creature, and a rejected particle shader falls back to the pre-No.023-J sprite. The fallback
  path is exercised in `tools/lab/verify_ar_points.py` with a deliberately broken fragment.
- **Android stage: an empty stall now shows the creature (not a hole).** On the CI emulator
  Filament stops accepting frames about a second after its first one. No.023-G keeps the last
  presented frame — correct when a real frame exists, empty when the stall starts before the
  creature ever appeared, which is what the captures showed (magic and a shadow, no creature).
  The stall path now samples the drawn buffer once; if it is empty and fewer than three frames
  were drawn, the view hides itself and `onRenderStall` hands the screen to the existing software
  creature. A frame that did render is still kept, so a real device that stalls mid-session is
  unaffected. Verified in run 48982620349: `STAGE_STALL_FALLBACK … hidden=true` is logged and the
  dragon is visible again in `downloads/blow-magic-no023k/final-android-dragon-fallback.png`.
- **One definition of the floor probes.** The four adjacent search points (and their order) now
  live in `ARPlacementPolicy.neighbors` on both platforms and are used by both AR screens, so
  iOS and Android search the same places in the same sequence. 12+12 numeric checks cover the
  order, the radius, symmetry and the rejection of non-finite input.
- **Launcher icon (user request, 2026-12-12).** `tools/lab/build_icon.py` rebuilds every size from
  `assets/icon/blow-magic-icon-source.jpg`: the black cut-away corners of the supplied artwork are
  detected, filled from the surrounding artwork and blended, so no black wedge can survive inside
  the iOS mask (border-connected black: 0.0 %). iOS `icon-1024.png` is 1024x1024 RGB with no alpha.
  Android gains a launcher icon for the first time: legacy `ic_launcher`/`ic_launcher_round` for five
  densities plus an adaptive icon whose foreground is opaque inside the 72 dp masked area and
  fades into a blurred full-bleed background (no square seam with a circular or squircle mask).
  `AndroidManifest.xml` now declares `android:icon` and `android:roundIcon`. 35 icon contracts PASS.
- **Contracts repaired.** No.023-J broke four strings in the existing suites without noticing:
  `no022b_contract.py` (Android mouth origin, iOS shipping stage call, iOS capture composite) and
  `performance_contract.py` (iOS timer stop on clear). They now assert the new intent rather than
  the old text; both suites are green again (39 and 23 checks).
- **Release-candidate contract** `tests/no023k_contract.py` (21 checks) pins the gates: high-detail
  iOS AR and both GPU batch renderers stay debug-only, the AR size policy is shared (dragon 0.75,
  trex 0.45, slider to 3x), no shipping source opens a connection, the manifest keeps removing
  INTERNET/ACCESS_NETWORK_STATE, and the debug-only importer/storage paths stay debug-only.

## Verification actually executed (this machine)

| Check | Result |
| --- | --- |
| Shared numeric tests (H layout 14+14, I policy 15+15, K probes 12+12) | 82/82 PASS |
| `tests/no023k_contract.py` | 21/21 PASS (source level) |
| `tests/no023k_icon_contract.py` | 35/35 PASS |
| `no022b_contract.py` / `performance_contract.py` | 39 / 23 PASS |
| Android `assembleDebug` (Gradle 8.9, SDK 35, offline) | BUILD SUCCESSFUL |
| Android `testDebugUnitTest` | 20/20 PASS (CreatureLabRig 9, CreatureStageCore 11) |
| Shipping AR fragment extracted from `ARPlacementActivity.kt` on Mesa llvmpipe GLES 2.0 | compiles, links, six effects non-blank (9303 / 27547 / 13961 / 13558 / 21592 / 17562 px), legacy fallback links, broken fragment rejected |
| Launcher icon inside the built APK | 22 icon resources present (`res/mipmap-*/ic_launcher*`) |

Evidence written to `downloads/blow-magic-no023k/`: `no023k-ar-six-effects.png`, the six
`no023k-ar-effect-*.png` renders, `no023k-ar-shader-metrics.json`, `icon-android-preview.png`
(launcher composite under a 72 dp circle and squircle mask) and the corner crops.

## CI on this branch (GitHub Actions, public repo; nothing uploaded)

| Run | Ref | Result |
| --- | --- | --- |
| 48978745980 `no022-lab` (Debug build + real captures, iOS simulator and Android emulator) | this branch | **success** both jobs |
| 48978766573 `ios-testflight` (signing `none`, upload `no`, internal beta conditions) | this branch | **ARCHIVE SUCCEEDED**, archive + Info.plist verified |
| 48982620349 `no022-lab` re-run after the stall fix | this branch | **success** both jobs; Android capture now shows the software creature |

- The iOS simulator build is the Debug configuration, so it compiles the DEBUG-gated high-detail
  AR path (`ARPlacement` world creature, `CreatureStage` world mode). The unsigned archive ran
  with `swift_conditions=BLOWMAGIC_INTERNAL_METRICS BLOWMAGIC_INTERNAL_BETA`, which also compiles
  that path in an archive build, and still produced a verified archive.
- Real captures (shipping screen, both OS) from the final run: `downloads/blow-magic-no023k/ci3/`
  (copies: `final-ios-trex-fire.png`, `final-ios-dragon.png`, `final-android-trex-fire.png`,
  `final-android-dragon-fallback.png`, `final-android-idle.png`). Earlier runs are under `ci/`
  and `ci2/`. iOS
  `02-stage-trex-cast.png` shows the detailed T-Rex with the six-effect fire at the mouth,
  `03-stage-dragon-cast.png` the dragon; Android emulator captures pass the workflow's
  non-blank/video gate. Android unit tests 20/20 and `no022b_contract` 39 PASS inside CI too.
- The archive reports `marketing_version=0.5.0`, `build_number=1` (workflow default, **not
  uploaded**). Last TestFlight upload is still 0.5.0 (4) from run 48968626245 on main.
- Pixel comparison of the icon inside the built `.app` is not decoded here (Apple writes the
  catalog icons as CgBI PNGs, which PIL cannot read); the archive was built from commit
  `ca8b309`, whose only icon source is the new artwork, and `AppIcon60x60@2x.png` is present in
  the bundle.

## Release checklist pass (`notes/app-release-checklist.md`, 2026-12-08)

**Lightweight.** Release APK (unsigned, offline, lint task offline-uncached) = **40.6 MB**: native
libraries 24.5 MB (`arm64-v8a` 14.5 + `armeabi-v7a` 10.0), assets 8.9 MB (creature models 5.3,
bundled MLKit models 3.7), dex 3.6, res 2.7. The launcher icon set adds < 40 KB. Nothing was made
smaller this phase because nothing in the artwork pipeline regressed: the iOS icon (1617 KB PNG at
1024) and the audio (15 WAVs, 1.5 MB) are unchanged from J. **The one real win available is an AAB
with ABI splits** (or dropping `armeabi-v7a`): a single-ABI download is ~26 MB instead of 40.6 MB.
That is a Play-console decision, not an iOS one, so K only records it.

**External communication / security.**
- No shipping source opens a connection (`URLSession`, `HttpURLConnection`, OkHttp, sockets: none);
  `AndroidManifest.xml` still removes `INTERNET` and `ACCESS_NETWORK_STATE`, so the OS enforces it.
- No analytics, crash-reporting or ad SDK in the Gradle build.
- iOS `PrivacyInfo.xcprivacy`: no tracking, no tracking domains, no collected data types; only
  UserDefaults (CA92.1) and system boot time (C617.1) reasons. Camera/mic/photo-add usage strings
  are present and user-facing.
- Imported content stays local and bounded: 15 MB images / 30 MB GLB, 4096 px source and 2048 px
  decoded limits, one atomic slot in Application Support / noBackupFilesDir, no retained provider
  URL, no upload. All import UI is debug-only.
- No contact address is embedded in the app (store listing only), so the `t.maks.ts@gmail.com`
  rule is unaffected by this branch.

## Still open (not claimed as done)

- **iOS native build of this branch** is the CI run, not a local result: this machine has no Xcode.
  The J/K Swift changes compile only if that run succeeds; nothing here replaces it.
- **High-detail AR on a phone.** iOS uses the detailed skinned creature only in Debug builds
  (`BLOWMAGIC_INTERNAL_METRICS` is not defined by the project); Android AR still draws the
  procedural creature. ARCore + Filament high-detail integration remains a separate stage: the AR
  capture path copies only the GL surface (`PixelCopy.request(surface, …)`), so an overlaid
  Filament view would appear in the preview but be missing from saved photos and videos.
- **GPU batch** (six-effect composite) stays debug-gated on both platforms until a device measures
  frame cost, readback and thermal fallback. K kept that gate; enabling it is a one-line change
  and should be a deliberate, device-tested decision.
- **Floor recognition rate, 30 s/10 min stability, real photos/videos, imported GLB/PNG on a phone**
  are unchanged from J: still unmeasured.
- **Build 5 does not exist.** Current TestFlight build remains 0.5.0 (4). App Store marketing
  version in the Xcode project is still 0.5.0 / 4.
