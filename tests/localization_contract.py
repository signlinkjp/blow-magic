import json,re
from pathlib import Path
root=Path(__file__).resolve().parents[1]
data=json.loads((root/'localization/catalog.json').read_text())
assert len(data['codes'])==len(set(data['codes']))==12
assert len(data['names'])==12
for key,values in data['strings'].items():
    assert len(values)==12 and all(isinstance(v,str) and v.strip() for v in values),key
    assert values[0]==key,key
swift=(root/'ios/BlowMagic/BlowMagicApp.swift').read_text()
kotlin=(root/'android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt').read_text()
for key,values in data['strings'].items():
    q=lambda x:json.dumps(x,ensure_ascii=False)
    assert q(key)+': ['+','.join(map(q,values))+']' in swift,key
    assert q(key)+' to listOf('+','.join(map(q,values))+')' in kotlin,key
for p in ['ios/BlowMagic/MagicScreen.swift','ios/BlowMagic/ARPlacement.swift','ios/BlowMagic/Capture.swift','android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt','android/app/src/main/java/jp/signlink/blowmagic/MagicMedia.kt']:
    s=(root/p).read_text()
    for raw in re.findall(r'tr\("((?:\\.|[^"\\])*)"\)',s):
        key=json.loads('"'+raw+'"')
        assert key in data['strings'],(p,key)
assert '@AppStorage("magic.language")' in swift and 'MagicLanguage.save(this@HomeActivity,position)' in kotlin
print(f'Localization catalog: {len(data["strings"])} messages × 12 languages; parity/source references PASS')
