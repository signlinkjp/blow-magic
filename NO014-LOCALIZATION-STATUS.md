# No.014 localization and usability
Base 2dcb2af7329cfa3f824c8e0981e1198dc7c14132, both OS builds passed (run 47736451671).
- Languages: Japanese, English, Simplified Chinese, Traditional Chinese, Korean, Spanish, French, German, Portuguese, Italian, Thai, Vietnamese. Same proposed set as IAI!!. Default Japanese, explicit selection stored locally.
- 131 canonical/alias message rows, 12 translations each. Common catalog in localization/catalog.json, mirrored into Swift and Kotlin. Home, settings, LIVE and AR camera, magic labels, capture status and errors. Native OS permission dialogs follow system locale; app-language switch does not change them. No professional native-speaker review yet.
- UI: wrapping Android buttons, minimum height, localized magic labels, prevent parent scroll stealing held casting gesture on Android. Device layout, accessibility, camera lifecycle, language persistence and translation quality require real device checks.
- Preserved No.013 camera functionality, silent capture limits, free-kit adoption plan (asset integration next). No payment or store submission. No main changes.
- Existing CI and new catalog parity/source check; build success must be confirmed separately.
