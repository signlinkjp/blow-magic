# No.024 — quality boost, 2026-12-13

Base: No.023-K `8ba67bf` (`feat/blow-magic-no023k-release-candidate`, TestFlight 0.5.0 Build 5).
Work branch: `feat/blow-magic-quality-boost`. main untouched, no merge, **no TestFlight upload**
(the one-batch build policy).

The audit that led here is `NO024-AUDIT.md`; this file records what was built and how it was
checked.

## What changed

| Area | Before | After |
| --- | --- | --- |
| Flame body | 7 gradient fills per particle per frame, per-particle `Gradient` allocs | one cached 128 px noise-torn sprite, additive, `a^2.6` falloff |
| Flame root | started in mid-air above the mouth | three-puff ignition cone drawn at the emission origin while casting |
| Light spill | none | additive effect-coloured glow under every particle + an ignition orb at the origin for the five non-fire effects |
| Off-screen particles | drawn (and composited into photos) | culled before any drawing work |
| Android GPU preview | never compiled (AGSL body had no `p`) | compiles and draws |
| iOS creature | 128×64 3-band IBL, no bloom headroom, cast light `650·p²` | 256×128 environment with horizon + sun, warm bounce fill, effect-tinted rim light that rises with the cast, MSAA 4×, cast light `760·p^1.5`, bloom threshold 0.72 |
| HUD | flat black rectangles, one teal "selected" | glass panels with hairline stroke, per-effect accent tile, cast button with gradient, shadow and press scale |

Files: `ios/BlowMagic/MagicScreen.swift` (sprites, canvas draw, HUD), `ios/BlowMagic/CreatureStage.swift`
(lighting, environment, camera), `android/.../MagicSprites.kt` (new), `android/.../MainActivity.kt`
(draw path), `android/.../MagicGpuParticles.kt` (AGSL fix), `tests/no024_contract.py`,
`tests/run-no024.sh`, `tools/lab/no024_sprites.py`, `docs/NO024-AUDIT.md`.

Both sprite generators are per-pixel (`makeImage` / `makeBitmap` over the same constants) rather
than drawn with each platform's gradients, so iOS and Android cannot drift apart. Tuning was done
on the desktop sketch in `tools/lab/no024_sprites.py` before any CI time was spent.

## Local verification on this machine (no Xcode, no Android SDK)

| Check | Result |
| --- | --- |
| `tests/run-no023f.sh` (shader copies, Mesa six-effect render, ES3 shader, GLB UV, No.023-B/C/D Swift+Kotlin) | ALL PASS |
| `tests/run-no023k.sh` (H/I/K numeric, release-candidate 22, icon 35) | ALL PASS |
| `tests/no022b_contract.py` / `performance_contract.py` / `localization_contract.py` / edition / home / AR capture / dev metrics | PASS (39 / 23 / 141 messages × 12 / 10 / 10 / 12) |
| `tests/no024_contract.py` | 25/25 PASS |
| `swift-parse` of every `ios/BlowMagic/*.swift` | no syntax diagnostics |
| `tools/lab/no024_sprites.py` | sprite sheet + flame sketch written |

`tests/no022c_bmc.py` needs the converted `.bmc` models, which are generated in CI
(`tools/lab/convert_model.py`); it fails here for that reason only and did so before this branch.

Not verified locally: the iOS and Android builds, and how the new flame looks on a device. Those
are the CI run below.

## CI

_(filled in after the run)_
