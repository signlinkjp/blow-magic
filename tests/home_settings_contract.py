from pathlib import Path
r=Path(__file__).resolve().parents[1]
app=(r/'ios/BlowMagic/BlowMagicApp.swift').read_text()
live=(r/'ios/BlowMagic/MagicScreen.swift').read_text()
ar=(r/'ios/BlowMagic/ARPlacement.swift').read_text()
main=(r/'android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt').read_text()
world=(r/'android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt').read_text()
manifest=(r/'android/app/src/main/AndroidManifest.xml').read_text()
checks={
'iOS home route':'WindowGroup { MagicHome() }' in app and 'case .ar:DirectARScreen()' in app,
'iOS shared defaults':all('magic.mouth' in x for x in [app,live]),
# No.031: the microphone left the app; neither screen may store or read its switch again.
'iOS has no microphone setting':all('magic.mic' not in x and 'magic.sensitivity' not in x for x in [app,live]),
'iOS camera exits guarded':'guard !capture.media.busy,!arOpening' in live and '.disabled(arMedia.busy)' in ar,
'iOS scrollable controls':'ScrollView { VStack' in live and 'ScrollView { VStack' in ar,
'Android launcher':'android:name=".HomeActivity" android:exported="true"' in manifest and 'android:name=".MainActivity" android:exported="false"' in manifest,
'Android permission signature':'permissions:Array<String>,grantResults:IntArray' in world,
'Android shared preferences':'MagicPreferences.mic(this)' in main and 'MagicPreferences.mic(this)' in world,
'Android permission requested on camera launch':'if(MagicPreferences.mic(this))required.add' in main,
'Android scrollable controls':'val controls=ScrollView(this)' in main and 'val controls=ScrollView(this)' in world,
'Android back guards':all('OnBackPressedCallback(true)' in x and 'if(!media.busy)finish() else if(media.recording)media.stop()' in x for x in [main,world]),
}
for name,ok in checks.items():print(('PASS' if ok else 'FAIL')+' '+name)
assert all(checks.values())
print(f'Home/settings source contracts: {len(checks)} PASS')
