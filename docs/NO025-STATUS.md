# No.025 — camera-freeze fix, flame size, end-to-end audit (2026-12-13)

Base: No.024 `98f86fc` (`feat/blow-magic-quality-boost`, TestFlight 0.5.0 Build 5 shipped from
No.023-K `8ba67bf`). Same branch, no merge, **no TestFlight upload** (one-batch policy), one
`no022-lab` run.

Reported on the device: **the camera froze part-way through a session**; the **T-Rex flame should be
bigger** while the dragon's is right, with a size choice the user can set. Then: audit the whole app
end to end and fix what is broken; and confirm whether a user can bring their own 3D character.

## 1. Why the camera froze

Five separate mechanisms could stop the preview, and all five were present. Live preview is
composited by the render server, so a stopped `AVCaptureSession` does not error — it keeps showing
the last frame, which is exactly the symptom.

| # | Cause in the shipping source | What it did |
| --- | --- | --- |
| 1 | `videoOutput.setSampleBufferDelegate(self, queue: cameraQueue)` **and** `session.startRunning()` / `stopRunning()` on the same serial `cameraQueue` | Both are blocking calls. A start or stop could wait for a frame callback that was itself waiting for the queue — the session never came back and the preview stayed on its last frame. |
| 2 | No observers for `AVCaptureSessionWasInterrupted` / `InterruptionEnded` / `RuntimeError` | A call, Siri, Control Centre, an audio-route change or a media-services reset left `isRunning == true` with no frames, forever, until the screen was left and entered again. |
| 3 | `requestCamera()` removed every input and added the new one **while the session was running** | A running session whose input is swapped can hold the preview on its last frame (this is the classic "switch camera and it freezes"). |
| 4 | Face detection (`VNDetectFaceLandmarksRequest`, up to ~60 ms) ran on the sample-buffer queue | Frame delivery stalled behind Vision; nothing measured it, so a slow Vision pass looked like a frozen camera. |
| 5 | Recording composed a full-size frame, ran Core Image and appended to `AVAssetWriter` **on the main thread at 15 fps** | 40–90 ms per frame on the main thread; the screen stopped responding (and the preview looked stuck) while recording. |

`active`, `cameraToken` and `analysisEnabled` were also read and written from the main queue, the
camera queue and Vision without any lock.

### What No.025 changes (`ios/BlowMagic/Capture.swift`, `MagicScreen.swift`, `MagicAudio.swift`)

1. **One queue per job.** `sessionQueue` configures, starts and stops the session; `frameQueue`
   delivers sample buffers; `visionQueue` runs Vision; `audioQueue` keeps the breath detector. No
   blocking session call can ever wait on the queue that feeds it.
2. **Recovery.** Observers for interruption (and its end), runtime error, `didStartRunning`, and
   `willEnterForegroundNotification` re-request or restart the camera; the interrupted flag stops a
   restart storm while iOS has the camera.
3. **Heartbeat.** Every second, on the session queue: if the app is live, analysis is on, the
   session claims to be running and **no frame has arrived for 2 s**, the session is stopped and
   started again. Three consecutive silent restarts publish 「カメラ利用不可」 instead of pretending.
   This is the net that catches anything the observers miss (thermal trip, media services reset).
4. **Input swap on a stopped session** (`stopRunning` → `beginConfiguration` → swap → `commit` →
   `startRunning`), with the previous input restored if the new one cannot be added.
5. **Vision off the frame path**, with a drop-when-busy flag so passes cannot queue up.
6. **Cross-queue state under one lock** (`stateLock`), including the frame timestamp the heartbeat
   reads.
7. **Capture work off the main thread.** `MagicMedia` composites, renders and appends on one
   `encodeQueue`; `stop()` queues the finish *behind* the frames already pending, so no frame is
   lost and nothing races the writer.
8. **Audio comes back.** A finished audio interruption now clears `MagicAudio`'s mute (it used to
   stay muted until the screen was re-entered — after one phone call, every later cast was silent),
   and the breath engine is restarted on interruption end.

Cost reductions that matter on a phone: the SceneKit stage only plays while a creature is shown,
and the 2-D magic canvas drops to 30 fps when a creature is merely standing there (60 fps is kept
while casting or capturing).

## 2. Flame size

One shared table, `FlameStyle`, on both platforms (`MagicScreen.swift`, `MagicSprites.kt`):

| | 小 | 標準 | 大 |
| --- | --- | --- | --- |
| step | 0.80 | 1.00 | 1.30 |
| 🐉 dragon (×1.00) | 0.80 | **1.00** (unchanged) | 1.30 |
| 🦖 T-Rex (×1.80) | 1.44 | **1.80** (default) | 2.34 |

- The dragon's 標準 is exactly the No.024 plume the user approved.
- The T-Rex's base is 1.80, so its default flame is nearly twice the width and height per puff;
  the same multiplier drives the light-spill glow and the ignition cone, so the whole breath grows
  together instead of the glow drifting away from the flame.
- The picker (「炎の大きさ」小/標準/大) appears next to the cast button in both panel modes
  and only while 炎 is selected; iOS stores it in `@AppStorage("magic.flame")` (default −1 =
  automatic = 標準), Android in `MagicPreferences` (`flame`, same −1 default).
- Labels: 「炎の大きさ」「小」「標準」「大」 in all 12 languages (catalog is now 145 messages).

The desktop sketch `tools/lab/no025_flame.py` draws all six combinations with the shipping maths
(`downloads/blow-magic-quality-boost-v2/local/no025-flame-sizes.png`).

## 3. End-to-end audit

Fixed beyond the camera work:

| Area | Finding | Fix |
| --- | --- | --- |
| Audio | `interrupted` was only cleared by `stop()`, so one interruption muted the app for the rest of the screen | cleared on `.ended`; breath engine restarted |
| 3-D stage | `SCNView.isPlaying` stayed true with no scene | playing gated to a shown creature/custom model |
| Main loop | 60 fps canvas whenever a creature was on, even idle | 30 fps unless casting/capturing |
| Android camera | every switch and every `onStart` unbound and re-created the CameraX controller | the bound controller is reused and switched by `cameraSelector`; full rebind only when it is not bound |
| Android HUD | no flame control | 小/標準/大 row shown with 炎, saved in `SharedPreferences` |

Confirmed not broken: no shipping source opens a connection (`URLSession` / `HttpURLConnection` /
sockets absent, `INTERNET` and `ACCESS_NETWORK_STATE` still removed by manifest merger), all 15
sound effects are present and mapped, one local asset store with bounded reads, Photos add-only.

Known and **not** fixed here (each needs a decision or a device):

- **The bring-your-own-creature importer is a debug-only lab.** `CustomImportLab`,
  `CustomSavedAsset` and the 「MY MAGIC CREATURE」 panel are inside `#if DEBUG`, so the TestFlight
  build the user tested has no way to import anything. Its GLB support is also a narrow static
  profile (one mesh, POSITION/NORMAL/TEXCOORD_0 + indices, one PNG ≤2048², ≤30 MiB) — no rig, no
  animation, no multi-mesh scenes. Shipping it needs a release-gated UI, the 12-language strings
  and the fixture set from `NO023-MAGIC-AND-CUSTOM-CREATURES.md`.
- The first 3-D toggle parses the `.bmc` and builds `SCNGeometry` on the main thread (a visible
  hitch of a few hundred ms). Moving it off-main changes SceneKit setup order; not changed without
  a phone to verify.
- The recorded frame still needs `SCNView.snapshot()` per captured frame. It is now off the main
  thread, but replacing it with an identically-timed `SCNRenderer` render needs device profiling.
- Android's Filament stage still stops after ~1.2 s **on the emulator** (No.022-E); unverified on
  hardware.
- AR mode's flame is a 3-D particle system (`WorldMagicCore`) and does not take the new size.
- `EnhancedBreathDetector`'s autocorrelation is O(n × lags) at 48 kHz — correct but heavy; a battery
  cost, not a freeze.

## 4. Local verification (no Xcode, no Android SDK on this machine)

| Check | Result |
| --- | --- |
| `tests/no025_contract.py` (flame table/UI/persistence/12 languages, camera recovery, capture off-main, audio, debug gates) | **27/27 PASS** |
| every other Python contract (`no022b`, `no023k`, `no023k_icon`, `no024`, `performance`, `localization` 145×12, `edition`, `home_settings`, `ar_capture`, `dev_metrics`) | PASS |
| `swift-frontend -parse` of every `ios/BlowMagic/*.swift` | no syntax diagnostics |
| `tools/lab/no025_flame.py` | six-cell flame size sketch |
| `tests/no022c_bmc.py` | still needs the CI-generated `.bmc` (unchanged) |

The Kotlin compiler and Xcode are not on this machine, so the app builds and the real captures are
the CI run below.

## 5. CI (`no022-lab`)

| Run | Commit | Result |
| --- | --- | --- |
| [49019271625](https://github.com/signlinkjp/blow-magic/actions/runs/49019271625) | `d2f95f8` | **iOS: success** — simulator build, three captures + video (gate 4/4), unsigned device build. **Android: build failed** on one extra `}` left in the HUD edit (677 cascaded Kotlin errors, no captures). |
| [49021305056](https://github.com/signlinkjp/blow-magic/actions/runs/49021305056) | `3c7a477` | **success, both jobs** — Android: APK, 20/20 unit tests, source contracts, emulator captures 3/3 + both videos (gate PASS). iOS: simulator build, three captures + video (gate 4/4), unsigned device build. |

Captures, logs and both before/after sheets are in `downloads/blow-magic-quality-boost-v2/`
(`ios/`, `android/`, `no025-before-after-ios.png`, `no025-before-after-android.png`,
`local/no025-flame-sizes.png`).

The captures show, on both OS:

- the T-Rex flame is a real plume rising out of the mouth, roughly twice the previous width and
  height (No.024 showed little more than the jaw glow);
- the dragon flame is unchanged, as asked;
- the iOS HUD carries 「炎の大きさ 小・標準・大」 above the cast button with 標準 selected.
- the simulator log records `Capture: recovering the camera after runtime error` once per launch —
  the new runtime-error observer runs in a real app process (the simulator has no camera, so it
  posts `AVFoundationErrorDomain -11800`) and recovers without a loop.

Pushing `3c7a477` needed a second dispatch because the first run was spent on that brace; the
workflow file itself is unchanged in both runs.

## 6. Still open

- Nothing was measured on a phone: the captures prove the drawing path, the flame size and the new
  HUD, not frame cost or the freeze itself (which needs the interrupt/heartbeat paths to be
  exercised by a real interruption).
- TestFlight: unchanged at 0.5.0 (5). Version bump, merge and upload are the user's call.
