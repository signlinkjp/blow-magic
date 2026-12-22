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
# 1.0.1: every spell and both creatures are free, so the dragon appears without any PRO
# branch on either platform.
'iOS dragon offered free':all('Text(tr("🐉 ドラゴン")).tag(1)' in v and '🐉 ドラゴン")+" PRO"' not in v for v in [s,a]),
'iOS free T-Rex always offered':all('Text(tr("🦖 恐竜")).tag(2)' in v for v in [s,a]),
'Android dragon offered free':'listOf(tr("🦖 恐竜"),tr("🐉 ドラゴン"))' in k and 'button(tr("🐉 ドラゴン"))' in ar and 'if(position==1 && !MagicEditionAccess.pro(this@MainActivity))' not in k and 'if(!MagicEditionAccess.pro(this)){showProLocked()' not in ar,
'Android free T-Rex offered':'listOf(tr("🦖 恐竜")' in k and 'MagicEditionAccess.creature(this,2)' in ar,
'free six spells policy':'static let freeMagics:[Int] = [0,1,2,3,4,5]' in read('ios/BlowMagic/EditionPolicy.swift') and 'val freeMagics=listOf(0,1,2,3,4,5)' in read('android/app/src/main/java/jp/signlink/blowmagic/EditionPolicy.kt'),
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
