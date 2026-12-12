# No.023 design checklist — BLOW MAGIC!! completion state (after No.023-F)
Design source: `docs/NO023-MAGIC-AND-CUSTOM-CREATURES.md` (sections A–D, Gates, Icon).
Status legend: **DONE** verified here · **PART** partial/prototype · **DEVICE** needs a Mac or
a physical phone · **OPEN** not implemented.

## A — first code pass, six effects both OS
| Item | Status | Note |
|---|---|---|
| Six effects have distinct procedural materials | DONE | one generated body, three dialects (`tools/lab/magic_shader.py`) |
| Fire with volume | PART | turbulent tapered body, hot base, soot, embers; still a billboard, no raymarch |
| Preserve spawn limits / lifetimes / audio / target / snapshot | DONE | emission and capture paths untouched |
| Android register key/rim light entities with scene and release | DONE | from No.023-B/C, untouched |
| iOS linear filtering, explicit min/mag filter | DONE | No.023-C, untouched |
| Native build of both OS | PART | Android debug+release build here; iOS not buildable on Linux |
| Visual comparison of all six | PART | Mesa software A/B images; device capture is DEVICE |

## B — six effects, quality tiers, performance
| Item | Status | Note |
|---|---|---|
| Shared effect IDs 0–5 | DONE | wind 0 … petals 5 in both platforms |
| GPU batch (one instanced draw) | PART | iOS Metal + Android ES3 debug paths, one draw; **debug-gated**, not release |
| A single source of truth for the shader | DONE | No.023-F |
| Breath controls rate/velocity/size/intensity, decay on release | DONE | No.023-B timing, unchanged |
| Quality tiers / automatic downgrade | PART | 60/30 Hz selection by power/thermal/media busy; measured FPS is DEVICE |
| 60 fps target, 30 fps fallback | DEVICE | never measured on hardware |
| 30 s / 10 min sustained, thermal, memory, background/foreground | DEVICE | |
| Recording parity with preview | DEVICE | batch readback path prepared, not compared on device |

## C — two bundled premium characters
| Item | Status | Note |
|---|---|---|
| T. rex + Fire Dragon, framing, jaw rig, idle, blink, contact shadow | DONE | No.022-F + No.023 |
| Replace with user-supplied licensed GLB originals | OPEN | waiting on the user's final models |
| Android continuous render stop (`beginFrame` stall) | PART | bounded 2 s + 2 s fallback added in No.023-D; DEVICE |
| iOS BMC stage vs generic GLB loader distinction | DONE | documented; BMC converter is not a general loader |

## D — local custom character MVP
| Item | Status | Note |
|---|---|---|
| Restricted GLB container/preflight validation | DONE | 30 MiB, single mesh, bounded accessors |
| Static GLB decode (positions, uint32 indices) | DONE | No.023-C |
| Textured GLB (embedded PNG, UV, PBR factors) | PART | decoders + canonical GLB rebuild; **UV parity proven in Mesa** (4 px), native decode is DEVICE |
| File picker / sandbox storage / delete / export | OPEN | not implemented |
| Preview, move/scale/rotate, mouth anchor UI | OPEN | not implemented |
| 2D image character + face puppet | OPEN | later, opt-in |
| Character registry replacing the two hard-coded models | OPEN | descriptor type exists only |
| No upload / no network by default | DONE | Android now has no INTERNET permission at all |

## Gates
| Gate | Status | Note |
|---|---|---|
| Both OS build | PART | Android debug+release OK; iOS DEVICE |
| No.022-F regressions (framing, viewport) | DONE | branch descends from `main`; code intact |
| Six effects × two creatures capture on device | DEVICE | needs phone/CI macOS runner |
| Custom import fixture set (valid/invalid) | DONE | 19 + 13 Swift cases, 23 Kotlin cases |
| Local storage + removal, no unexpected network | PART | network enforced by OS permission removal; storage UI OPEN |
| Performance/quality reviewed on a phone before release | DEVICE | |

## Real features (UI / audio / language / rules / settings)
| Area | Status | Note |
|---|---|---|
| 12 languages (ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi) | DONE | 141 keys; **every `tr("…")` in both apps resolves** (checked this phase) |
| Language selector | DONE | spinner (Android) / settings (iOS) |
| Breath detection on/off + sensitivity | DONE | persisted |
| Face auto-tracking, tap-to-aim, camera switch, display modes | DONE | |
| Photo and video capture (video PRO), silent 15 s | DONE | unchanged |
| AR placement (tap floor), face target selection | DONE | |
| FREE / PRO editions (dinosaur + video in PRO) | DONE | `MagicEditionAccess` |
| Sound effects / BGM | DONE | 15 WAVs now committed under `ios/BlowMagic/audio/` and `res/raw/` (regenerated, SHA-256 matches the kit); previously silent because no file was in the repo. Device listen is DEVICE |
| Haptics on cast | OPEN | not implemented |
| Onboarding / how-to | PART | static text on home (localized) |
| Accessibility labels for controls | PART | most controls labelled; new fire drawing is decorative only |
| App icon binary (fire/bubble/ice lens) | DONE (No.023-K) | `assets/icon/blow-magic-icon-source.jpg` → `tools/lab/build_icon.py`; corners filled, no black wedge |
| Android adaptive icon + iOS mask preview | DONE (No.023-K) | legacy + adaptive layers, `tests/no023k_icon_contract.py` 35/35; preview in `downloads/blow-magic-no023k/icon-android-preview.png`. Device launcher look still DEVICE |

## What this phase could not finish, and why
1. **Device truth** — no Xcode, Metal compiler, Android device/emulator or adb here. Every
   GPU, FPS, thermal, capture-parity and mic-breath claim needs a phone.
2. **True volumetric fire** — billboards can look like smoke; a raymarched volume or a
   flipbook fire atlas is the next real step, and it needs GPU timing to stay within budget.
3. **Custom character UX** — picker, sandbox, anchor editor and registry are a separate
   phase (design D); only the validators and renderer prototypes exist.
