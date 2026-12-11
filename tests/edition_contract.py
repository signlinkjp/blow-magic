from pathlib import Path
r=Path(__file__).resolve().parents[1]
def read(p):return (r/p).read_text()
s=read('ios/BlowMagic/MagicScreen.swift')
a=read('ios/BlowMagic/ARPlacement.swift')
c=read('ios/BlowMagic/Capture.swift')
k=read('android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt')
ar=read('android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt')
m=read('android/app/src/main/java/jp/signlink/blowmagic/MagicMedia.kt')
checks={
'iOS video backend gate':'guard !busy,MagicEditionAccess.video' in c,
'Android video backend gate':'!MagicEditionAccess.video(activity)' in m,
'iOS rex options gated':all('if MagicEditionAccess.pro {Text(tr("🦖 恐竜"))' in v for v in [s,a]),
'Android rex gated':'MagicEditionAccess.creature(this@MainActivity,position+1)' in k and 'MagicEditionAccess.creature(this,2)' in ar,
'Swift release ignores preview':'#if DEBUG' in read('ios/BlowMagic/EditionPolicy.swift'),
'Android release ignores preview':'FLAG_DEBUGGABLE' in read('android/app/src/main/java/jp/signlink/blowmagic/MagicEditionAccess.kt'),
'Hold cancellation':'@GestureState private var pressing=false' in s and '.onChange(of:pressing)' in s and 'HoldCastButton(' in a,
'AR permission callback lifecycle':'guard screenVisible else{return}' in a,
'Android recorder stop':'liveRecorder?.stop()' in k and 'if(token!=generation)return@Thread' in k,
'Android focus loss':all('override fun onWindowFocusChanged' in v for v in [k,ar]),
}
for name,ok in checks.items():print(('PASS' if ok else 'FAIL')+' '+name)
assert all(checks.values())
print(f'Edition and lifecycle source contracts {len(checks)} PASS')
