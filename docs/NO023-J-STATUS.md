# No.023-J — 2026-12-12
Base: No.023-I 735faabe3c2f568054eb03a54e0980d4fc085b03. Main remains 934fc2f6682284631799505d489aa546e0e59c98.
## Implemented
- iOS internal/debug AR: independent CreatureLabPose with existing bundled detailed skinned model and PBR materials, root normalization/orientation, world anchor attachment, animated bone transforms and breath-driven jaw, magic light, mouth position projected into AR model-local coordinates. Legacy procedural AR mesh remains fallback; release behavior unchanged except when existing internal metrics build flag is set.
- iOS WorldMagicCore accepts an optional rig mouth position for emission.
- Android AR: six distinct procedural point-sprite fragment effects, with per-particle effect/phase/age varying. Existing GLES point batch and AR procedural creatures retained; high-detail Filament AR integration is NOT done. Exact fragment retained as tools/lab/no023j-ar-point.frag.
- No.023-I floor retry, adjacent probes and scale policy retained: dragon base .75 vs old .45, slider .5–3; native floor hit rate not measured.
## Actual verification
- Exact Android fragment blob 8f579c9a6706a44f757efd7494a68f1981974fde (SHA256 162577173a98494ecf1c06c7c3dacb061d01dc1d287b2885b16e26685b3d2222) compiled and linked with reference point vertex shader on Mesa llvmpipe OpenGL ES 3.2. One draw, 144 particles (24/effect), six nonblank cells, no GL error. This is software rendering, not the native application, not a measured mobile GPU speed or visual quality qualification.
- Previous No.023-H image layout tests re-executed Swift 14/14 and Kotlin 14/14; No.023-I AR policy tests Swift 15/15 and Kotlin 15/15. Total 58/58 existing numeric tests. No new native tests.
## Release gates still open
- Xcode/Android SDK/adb and physical devices unavailable; no new native builds or CI dispatch. TestFlight 0.5.0 Build 4 remains prior G upload. No Build 5 uploaded/reserved.
- Verify internal iOS AR rig attachment, scale, orientation, mouth alignment, texture/lighting, capture, floor placement and tracking recovery; Android native shader compile/point rendering and ARCore floor placement. Integrate high-detail Android AR separately.
- Validate debug custom GLB/image picker, anchors, local save/reload/delete, real photo/video, malformed inputs and GPU batch with thermal/fallback. Product GPU flag unchanged; not qualified. No new final premium dragon/dinosaur models.
- Before next TestFlight use pinned J branch, run native workflow(s), review screenshots/video and real device acceptance; only then merge/distribute. No additional paid service or main merge.
## Handoff
Separate ZIP contains status, exact recovery commit, reconstruction commands, verified fragment/render evidence, existing numeric tests, previously supplied official icon pack and previous render evidence. Full source must be fetched from GitHub; local network DNS blocked archive/clone. Do not mistake evidence ZIP for standalone complete source or native app.
