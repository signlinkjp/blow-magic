# BLOW MAGIC!! — Free kit adoption plan / 素材採用記録

Source: user-supplied `blow-magic-free-kit.zip` (2026-12-07).
ZIP SHA-256: `e0d1964785a786156e8c07c4f4ca9537bd80f68519f273a372980821587d90c5`.
Baseline: No.013 fixed commit 2dcb2af7329cfa3f824c8e0981e1198dc7c14132; native CI 47736451671 succeeded.
This document records adoption decisions. It does NOT claim assets are bundled or app features implemented. The original ZIP must be provided to the implementation environment; it is not uploaded by this documentation commit.

## Verified locally
- Archive: 84 files, 7,819,462 expanded bytes. Ran supplied tools/check_assets.py on extracted kit, exit 0, ALL PASS.
- 24 mono 44.1 kHz 16-bit WAV files, 2,275,734 bytes.
- 12 PNG sprite sheets + JSON and 12 preview GIFs. 11 GLB v2 models, 2 JPEG textures.
- The supplied checker checks formats and dimensions, not perceived sound/visual quality, device runtime, or legal provenance.

## Development order
1. Preserve No.013 success; implement 12-language selection, localized UI/errors/settings and usability as planned.
2. Audio integration: use actual kit WAV files and adapt the provided MagicAudio.swift and MagicAudio.kt, not blind copy. Prefer common event contract for LIVE/AR. Add persisted SFX toggle/volume, respect mute/audio focus and lifecycle, avoid feedback from playback into breath detection. Trigger cast only on actual emission onset, start/stop wind/fire loops on state transitions, rate-limit roar, suppress casts during target loss. Stop and release all sounds on mode switch, pause, interruption. No camera/mic startup on home/settings.
3. Verify sound in physical devices with microphone on/off and touch; speaker feedback, sensitivity, speech/noise, rapid changes, audio routes, permission refusal, interruption/background, memory, silent-mode behavior. Use measured data, not the suggested FFT thresholds as fixed truth. Keep currently saved videos silent unless user approves SFX-only export; never add microphone audio implicitly.
4. Visual quality handoff to Astra: 12 sprite sheets (including charge, magic circle, impacts) are pixel-art references/candidates. Do not replace the existing 3D dragon/T-Rex or realistic direction with them without side-by-side review. Do not bundle GIF previews. GLB models are small decoration assets, not character replacements; validate renderer conversion/compatibility first. Use CC0 ice and rock textures where appropriate.
5. Optional later features (not approved for current scope): face-shape input, hand gesture, pitch-based magic, SFX-only video post-mix, PHOTO/MOVIE MAGIC import. Preserve standard camera/AR and all prior functionality.

## Audio mapping (same order on both platforms)
0 wind: magic_wind_cast / magic_wind_loop
1 bubble: magic_bubble_cast / magic_bubble_pop
2 fire: magic_fire_cast / magic_fire_loop
3 ice: magic_ice_cast / magic_ice_shatter
4 water: magic_water_cast
5 petals: magic_petals_cast
Other: creature_dragon_roar, creature_trex_roar, ui_tap, ui_toggle, ui_switch_camera, ui_error, ui_shutter, rec_start, rec_stop. Charge/impact/ambient and breath tutorial audio only if the corresponding UX exists.

## Rights and release gate
Kit LICENSES.md declares synthesized original audio; Quaternius models CC0; ambientCG textures CC0; pixelfx sheets MIT with license and notice. These are supplied provenance statements, not independent legal verification. Preserve source URLs, full license texts, notices, generator, per-file hashes and asset ledger; confirm upstream licenses/asset correspondence before public distribution. Include pixelfx MIT text/NOTICE in both app distributions if adopted. No cost, no new paid contracts, no store upload without approval.
