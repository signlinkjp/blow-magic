# No.024 — source audit of `feat/blow-magic-no023k-release-candidate` (`8ba67bf`)

Read of every shipping source on the branch (iOS Swift/SceneKit/Metal, Android Kotlin/Filament/
OpenGL ES, the three shader dialects, the GLB→`.bmc` pipeline, the audio set, the tests), then the
changes No.024 makes. Nothing here is a device measurement; each claim names where it comes from.

## What is actually drawn today (the shipping path)

| Layer | iOS | Android | Verdict |
| --- | --- | --- | --- |
| Camera | `AVCaptureVideoPreviewLayer` | CameraX `PreviewView` | fine |
| Creature | SceneKit, PBR materials, 3 directional/ambient lights + 128×64 gradient IBL | Filament, its own IBL | iOS good, IBL thin |
| Magic | SwiftUI `Canvas`, one procedural body per effect, **up to 8 gradient fills per particle per frame** | `Canvas` with the same bodies | **cheap look + CPU heavy** |
| GPU alternatives | stitchable Metal shader + instanced Metal batch, **both debug-gated** | AGSL `RuntimeShader` + GL ES 3 batch, **both debug-gated** | never seen by a user |

The GPU paths are correctly kept behind gates (`tests/no023k_contract.py` pins that), so the
release look is the CPU canvas. That canvas is where the "チープ" impression comes from.

## Findings, in the order they hurt

1. **Fire is a column of separate orange ellipses, and it starts in mid-air.**
   `MagicScreen.swift` / `MainActivity.kt` draw each flame particle as a deep-orange shell + amber
   body + white core + two lobes + two tongues + ember + smoke — 7 `Gradient` objects allocated and
   seven radial/linear gradient fills *per particle per frame*, up to 160 particles. Because every
   particle is a closed ellipse, the puffs never merge; because emission starts at the mouth and
   immediately accelerates upward (`gravity = -95`, speed 260), the newest, faintest particle sits
   at the mouth and the visible mass hangs above it — in `final-ios-dragon.png` the plume floats a
   head-height above the dragon. That is the single most damaging visual defect on the branch.
2. **No light spill.** Nothing is drawn under the particles, so the magic sits on top of the
   camera image as stickers instead of lighting it. The user has asked for 光の照り返し twice.
3. **Allocation churn in the frame loop.** Every particle rebuilds its `Gradient` colour arrays each
   frame (`Gradient(colors:[...])`), on both platforms. On iOS this is the main reason the magic
   canvas cannot hold 60 fps with a cast active; the same shapes could be drawn from cached
   images at a fraction of the cost.
4. **Android AGSL preview never compiled.** `MagicGpuParticles.kt`'s `main()` uses `p` but never
   defines it (`float r=length(p);` at the top of `MAGIC-BODY`) — the shared body expects the
   caller to supply `p`, which the Metal caller does and the AGSL caller does not. The
   `RuntimeShader` constructor throws, `create()` returns null through `runCatching`, and the
   Android GPU preview has been dead code since No.023-F. `tools/lab/es3_lab.py` only compiles the
   *GL ES* dialect, so nothing caught it.
5. **No culling.** Particles that have flown off-screen are still drawn (and on iOS still
   composited into the photo/video frame).
6. **iOS creature lighting is flat.** One 128×64 three-band gradient is the whole environment, the
   key light does not bloom, and the cast light (`650 * power²`) only reaches full strength at full
   breath, so a half-strength cast lights nothing. Nothing on the creature reacts to the effect
   colour except that one omni.
7. **MSAA 2×.** Silhouettes of a 3-D creature over a camera image are the first place aliasing
   shows.
8. **HUD.** Flat `Color.black.opacity(0.78)` rectangles, one teal "selected" colour for six
   different magics, no press feedback. Functional, but not the finish level the user asks for.
9. **iOS mouth projection used model space.** `CreatureStageController.mouthPoint()` projected
   `pose.mouthWorld` directly, but that value is in the creature's model space: the stage places
   the model through `creatureRoot` (normalise + framing) and `feetPoint()` already applies that
   transform. Projecting the bare value put the socket where the creature would stand at the
   origin at scale 1 — for the dragon it fell off screen (so the release fell back to the aim
   point and drew the plume floating above the head), for the T-Rex it landed below and left of
   the jaw. No.024 applies `creatureRoot.simdWorldTransform` before projecting and rejects a
   point outside the depth range.
10. Non-issues confirmed: no shipping source opens a connection (`URLSession`/`HttpURLConnection`/
   sockets absent, manifest still removes INTERNET), no analytics SDK, imported files stay bounded
   and local, the 3 D model cache is a single parse per spec. The GLB→`.bmc` pipeline and the
   shared numeric layer are sound.

## What No.024 changes

1. **Cached, noise-torn particle sprites** (`MagicSprites` on both platforms): one 128 px image per
   effect glow, three flame puffs and one smoke puff, rendered once with CoreGraphics / Android
   `Canvas`. Cost per particle drops from 7 gradient fills to 1 textured quad.
2. **Fire redrawn additively** from those puffs: overlapping puffs accumulate into one turbulent
   plume with a white-hot core and torn tip, plus embers and a late dark smoke puff. The plume is
   anchored at the emission origin by a three-puff ignition cone drawn while casting, so the fire
   visibly leaves the mouth.
3. **Light spill pass**: every particle draws its effect-coloured glow additively beneath the
   bodies, and the origin gets an ignition orb for the five non-fire effects.
4. **Off-screen culling** in the same loop (placement is unchanged, so nothing that was visible
   disappears).
5. **Android AGSL fixed** so the GPU preview compiles and draws `p` from `pos`/`center`/`radius`.
6. **iOS creature finish**: 256×128 environment with a horizon and a warm sun, stronger key with
   bloom, a warm bounce fill, an effect-coloured rim that rises with the cast, MSAA 4×, and a cast
   light that responds from the first breath (`power^1.5`).
7. **HUD**: glass panels with a hairline stroke, per-effect accent colours, press feedback on the
   cast button; Android gets the same six effect accents on its magic buttons.
8. **The mouth fix** above, so the guaranteed starting point of every cast is the measured socket.

Verified locally (no Xcode / no Android SDK on this machine): the shared shader body through
`tools/lab/render_lab.py` (Mesa) and `tools/lab/es3_lab.py`, the three-copy sync check, and every
source contract. The iOS and Android app builds and the real captures are the CI runs recorded at
the end of `NO024-STATUS.md`.
