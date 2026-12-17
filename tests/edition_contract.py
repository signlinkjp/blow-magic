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
# No.030: free is the T-Rex and the dragon is the PRO creature, so the dragon is the option
# that only appears when PRO is on.
'iOS dragon gated':all('if MagicEditionAccess.pro {Text(tr("🐉 ドラゴン")).tag(1)}' in v for v in [s,a]),
'iOS free T-Rex always offered':all('Text(tr("🦖 恐竜")).tag(2)' in v for v in [s,a]),
'Android dragon gated':'if(MagicEditionAccess.pro(this@MainActivity))tr("🐉 ドラゴン")' in k and 'if(!MagicEditionAccess.pro(this)){showProLocked()' in ar,
'Android free T-Rex offered':'listOf(tr("🦖 恐竜")' in k and 'MagicEditionAccess.creature(this,2)' in ar,
'iOS spells gated by index':s.count('MagicEditionAccess.magic(')>=2 and 'MagicEditionAccess.magic(item.offset)' in a,
'Android spells gated by index':'MagicEditionAccess.magic(this@MainActivity,i)' in k and 'MagicEditionAccess.magic(this,i)' in ar,
'iOS MY MAGIC CREATURE gated':'if MagicEditionAccess.custom {' in s,
'Android MY MAGIC CREATURE gated':'if(!MagicEditionAccess.custom(this@MainActivity)){' in k,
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
