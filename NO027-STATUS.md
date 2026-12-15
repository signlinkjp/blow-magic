# BLOW MAGIC!! No.027 — importer hardening and release gates

Base: main 904af4b3693070a0f9c743fc947e302b33497f18 (No.026-E2, Build 8).
Isolated branch; do not merge or distribute until verification.

## Implemented
- Both static GLB decoders: check accessor indices before array/list access; preserve malformed reason.
- Both decoders: validate complete accessor span against its own bufferView using division before multiplication (Android Int overflow protection).
- Shared fixture generator: invalid POSITION, NORMAL, indices and WEIGHTS_0 references, cross-view span, overflowing stride/count. Expected malformed.
- No modifications to bundled character assets, six magic effects, camera, capture, audio, purchases or shipping workflow.

## Verification gates (not yet executed in this session)
1. `bash tests/run-no025b.sh` (regenerate fixtures, both decoders, parity, contracts).
2. Existing core, stage, AR, localization and capture tests; verify valid models including previous saved slot.
3. Dispatch existing No.022-E real render workflow on this branch. Compare app-rendered frames with Build 8 baseline. Do not edit workflows merely to trigger CI.
4. On physical iPhone and Android: import valid/invalid GLBs, save/restore, breath and touch modes, six effects, AR pinch/rotate/relocate, photo/video save and share. Verify old installation data.
5. After PASS, review and merge; only then signed TestFlight build. No distribution or main merge in current change.

## Remaining development, separate changes
- No.027-B: custom GLB animation playback using native/GPU skinning; keep static first-frame fallback and preserve original assets.
- No.027-C: imported characters in AR, with local transforms/anchors and world tracking; enforce existing limits and test device memory.
- No.027-D: capture/share and breath detection physical-device verification, audio and six-effects regression, frame time and memory measurements.
- No.027-E: edition/price decision, store metadata and release readiness after device tests.

Known limitation from NO026E-STATUS.md: imported models only render in LIVE MAGIC; the first animation pose is static. The iOS imported-model visual proof and physical-device tests remain open. No local clone was available in this session, and the current connector cannot dispatch workflows. Test results for this branch are pending.
