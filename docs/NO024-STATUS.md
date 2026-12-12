# No.024 — quality boost, 2026-12-13

Base: No.023-K `8ba67bf` (`feat/blow-magic-no023k-release-candidate`, TestFlight 0.5.0 Build 5).
Work branch: `feat/blow-magic-quality-boost` (`88b71cc`, 3 commits). main untouched, no merge, no PR,
**no TestFlight upload** (the one-batch build policy).

The audit that led here is `NO024-AUDIT.md`; this file records what was built and how it was checked.

## What changed

| Area | Before | After |
| --- | --- | --- |
| Flame body | 7 gradient fills per particle per frame + a `Gradient` allocation per particle | one cached 128 px noise-torn sprite, additive, `a^2.6` falloff |
| Flame root | started in mid-air (iOS: model-space mouth projection) | projected mouth socket (placed through `creatureRoot`) + a three-puff ignition cone while casting |
| Light spill | none | additive effect-coloured glow under every particle, plus an ignition orb at the origin for the five non-fire effects |
| Off-screen particles | drawn (and composited into photos) | culled before any drawing work |
| iOS creature | 128×64 3-band IBL, cast light `650·p²` to 1.8 units | 256×128 environment with horizon + sun + sky fill, warm bounce fill, effect-tinted rim that rises with the cast, cast light `520·p^1.5` to 0.60 units, MSAA 4×, bloom 0.42/0.80 |
| Android GPU preview | never compiled (the AGSL body had no `p`) | compiles and draws |
| HUD | flat black rectangles, one teal "selected" | iOS glass panels with hairline stroke, per-effect accent tile, cast button with gradient/shadow/press scale; Android magic buttons take the same six accent colours |

Files: `ios/BlowMagic/MagicScreen.swift`, `ios/BlowMagic/CreatureStage.swift`,
`android/.../MagicSprites.kt` (new), `android/.../MainActivity.kt`,
`android/.../MagicGpuParticles.kt`, `tests/no024_contract.py`, `tests/run-no024.sh`,
`tools/lab/no024_sprites.py`, `docs/NO024-AUDIT.md`.

Both sprite generators are per-pixel (`makeImage` / `makeBitmap` over the same constants) instead of
each platform's gradients, so iOS and Android cannot drift apart. Tuning happened on the desktop
sketch (`tools/lab/no024_sprites.py`) before CI time was spent.

## The three defects found after the first CI capture

1. `CreatureStageController.mouthPoint()` projected `pose.mouthWorld` (model space) without the
   `creatureRoot` transform that `feetPoint()` already applies. For the dragon the projection fell
   out of range, so the cast fell back to the aim point and the plume floated above the head — the
   defect the user had been describing. It now places the socket with `creatureRoot.simdWorldTransform`
   and rejects depth outside 0…1.
2. The first lighting pass overshot (`760·p^1.5`, rim tint 0.60, bloom 0.72): the T-Rex became an
   orange statue. Cast light is now `520·p^1.5` with a 0.60-unit falloff and the rim tint is capped
   at 0.35, so the jaw and claws catch the magic and the skin keeps its colour.
3. The flame's growth factor dropped from `1+f*1.9` to `1+f*1.0`, so the plume stays a plume instead
   of growing into a column of discs. If it should read thicker on a phone, the one constant to
   change is the flare in `case .fire` (both platforms) — the desktop sketch in
   `tools/lab/no024_sprites.py` shows the result without a CI run.

## Local verification on this machine (no Xcode, no Android SDK)

| Check | Result |
| --- | --- |
| `tests/run-no023f.sh` (shader copies, Mesa six-effect render, ES3 shader, GLB UV, No.023-B/C/D Swift+Kotlin) | ALL PASS |
| `tests/run-no023k.sh` (H/I/K numeric, release-candidate 22, icon 35) | ALL PASS |
| `tests/no022b_contract.py` / `performance_contract.py` / `localization_contract.py` / edition / home / AR capture / dev metrics | PASS (39 / 23 / 141 messages × 12 / 10 / 10 / 12) |
| `tests/no024_contract.py` | 25/25 PASS |
| `swift-parse` of every `ios/BlowMagic/*.swift` | no syntax diagnostics |
| `tools/lab/no024_sprites.py` | sprite sheet + flame sketch |

`tests/no022c_bmc.py` needs the converted `.bmc` models, which CI generates
(`tools/lab/convert_model.py`); it fails here for that reason only, as it did before this branch.

## CI (GitHub Actions, public repo; nothing uploaded)

| Run | Ref | Result |
| --- | --- | --- |
| [49009149687](https://github.com/signlinkjp/blow-magic/actions/runs/49009149687) `no022-lab` | `7cd1543` | success both jobs — first capture exposed the mouth-projection bug |
| [49011516709](https://github.com/signlinkjp/blow-magic/actions/runs/49011516709) `no022-lab` | `9eab32c` | success both jobs — mouth fixed, cast light still too strong |
| [49014788735](https://github.com/signlinkjp/blow-magic/actions/runs/49014788735) `no022-lab` | `88b71cc` | **success both jobs — final captures below** |

Each run built the Debug simulator app, ran `assembleDebug` + `testDebugUnitTest` (20/20), the
No.022-B contract (39), captured the shipping screen on both OS, recorded the video, and built the
unsigned device app. Screenshots and the before/after sheet are in
`downloads/blow-magic-quality-boost/`.

## Still open (not claimed as done)

- **Nothing was measured on a phone.** The simulator/emulator capture proves the drawing path and
  the mouth anchor, not frame cost. The GPU batch renderers stay debug-gated as No.023-K decided;
  and the sprite path is cheaper per particle (1 quad vs 7 gradient fills) but was not profiled.
- **The Android emulator cannot run Filament past its first frames** (unchanged from No.023-K), so
  the Android captures show the software creature fallback.
- **Not rebuilt:** the AR screens (`ARPlacement*`, `WorldMagicCore`) keep the No.023-J/K look. The
  same sprite treatment would apply there, but their capture path copies only the GL surface, so it
  needs its own verification.
- **TestFlight:** unchanged at 0.5.0 (5); this branch has no version bump and no upload. Merge,
  build number and upload are the user's call under the one-batch policy.
