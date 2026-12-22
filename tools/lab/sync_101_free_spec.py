#!/usr/bin/env python3
"""1.0.1 free/PRO spec: every spell and both creatures are free; PRO is only the external
data import (MY MAGIC CREATURE).

Rewrites the 12-language catalog in `localization/catalog.json` and regenerates the two
embedded copies (Swift in `ios/BlowMagic/BlowMagicApp.swift`, Kotlin in
`android/.../MainActivity.kt`) exactly the way `sync_pro_catalog.py` does, so
`tests/localization_contract.py` keeps the three copies in agreement. Running it twice is
a no-op.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
NEW = {
    "無料版：恐竜・ドラゴン・全6魔法・通常/ARカメラ・写真と動画（音声付き）": [
        "無料版：恐竜・ドラゴン・全6魔法・通常/ARカメラ・写真と動画（音声付き）",
        "Free: T-Rex, dragon, all six spells, live & AR camera, photos and videos (with sound)",
        "免费版：恐龙、龙、全部6种魔法、普通/AR相机、照片和视频（带声音）",
        "免費版：恐龍、龍、全部6種魔法、一般/AR相機、照片和影片（有聲音）",
        "무료: 공룡, 드래곤, 마법 6종, 일반/AR 카메라, 사진·영상(소리 포함)",
        "Gratis: T-Rex, dragón, las seis magias, cámara y RA, fotos y vídeos (con sonido)",
        "Gratuit : T-Rex, dragon, les six sorts, caméra et RA, photos et vidéos (avec son)",
        "Kostenlos: T-Rex, Drache, alle sechs Zauber, Kamera und AR, Fotos und Videos (mit Ton)",
        "Grátis: T-Rex, dragão, as seis magias, câmera e AR, fotos e vídeos (com som)",
        "Gratis: T-Rex, drago, tutte e sei le magie, fotocamera e AR, foto e video (con audio)",
        "ฟรี: ไดโนเสาร์ มังกร เวททั้ง 6 กล้องปกติ/AR ภาพและวิดีโอ (มีเสียง)",
        "Miễn phí: khủng long, rồng, 6 phép, camera thường/AR, ảnh và video (có tiếng)"],
    "PRO：外部データ読み込み（MY MAGIC CREATURE）": [
        "PRO：外部データ読み込み（MY MAGIC CREATURE）",
        "PRO: external data import (MY MAGIC CREATURE)",
        "PRO：导入外部数据（MY MAGIC CREATURE）",
        "PRO：匯入外部資料（MY MAGIC CREATURE）",
        "PRO: 외부 데이터 불러오기(MY MAGIC CREATURE)",
        "PRO: importar datos externos (MY MAGIC CREATURE)",
        "PRO : importer des données externes (MY MAGIC CREATURE)",
        "PRO: externe Daten importieren (MY MAGIC CREATURE)",
        "PRO: importar dados externos (MY MAGIC CREATURE)",
        "PRO: importa dati esterni (MY MAGIC CREATURE)",
        "PRO: นำเข้าข้อมูลภายนอก (MY MAGIC CREATURE)",
        "PRO: nhập dữ liệu bên ngoài (MY MAGIC CREATURE)"],
    "無料版では、恐竜とドラゴン、全6種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。PROでは、手持ちのGLBや画像を読み込んで魔法を放たせられます。": [
        "無料版では、恐竜とドラゴン、全6種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。PROでは、手持ちのGLBや画像を読み込んで魔法を放たせられます。",
        "The free app includes the T-Rex, the dragon, all six spells, the live and AR cameras, and saving photos and videos. With PRO, load your own GLB or image and let it cast magic.",
        "免费版包含恐龙、龙、全部6种魔法、普通/AR相机以及照片和视频保存。PRO 可导入自己的GLB或图片，让它放出魔法。",
        "免費版包含恐龍、龍、全部6種魔法、一般/AR相機以及照片和影片儲存。PRO 可匯入自己的GLB或圖片，讓它放出魔法。",
        "무료 버전에는 공룡, 드래곤, 마법 6종, 일반/AR 카메라, 사진·영상 저장이 포함됩니다. PRO에서는 가지고 있는 GLB나 이미지를 불러와 마법을 쏘게 할 수 있습니다.",
        "La versión gratis incluye el T-Rex, el dragón, las seis magias, cámara normal y RA, y guardar fotos y vídeos. Con PRO, carga tu GLB o imagen y haz que lance magia.",
        "La version gratuite comprend le T-Rex, le dragon, les six sorts, la caméra et la RA, et l’enregistrement des photos et vidéos. Avec PRO, chargez votre GLB ou image et faites-lui lancer un sort.",
        "Die kostenlose App enthält den T-Rex, den Drachen, alle sechs Zauber, Kamera und AR sowie Speichern von Fotos und Videos. Mit PRO lädst du dein GLB oder Bild und lässt es Magie schießen.",
        "A versão grátis inclui o T-Rex, o dragão, as seis magias, câmera normal e AR, e salvar fotos e vídeos. Com o PRO, carregue seu GLB ou imagem e faça-a lançar magia.",
        "La versione gratuita include il T-Rex, il drago, tutte e sei le magie, fotocamera e AR, e il salvataggio di foto e video. Con PRO, carica il tuo GLB o immagine e fallo lanciare magie.",
        "เวอร์ชันฟรีมีไดโนเสาร์ มังกร เวททั้ง 6 กล้องปกติ/AR และการบันทึกภาพและวิดีโอ PRO โหลด GLB หรือภาพของคุณแล้วให้พ่นเวทได้",
        "Bản miễn phí có khủng long, rồng, 6 phép, camera thường/AR và lưu ảnh, video. Với PRO, tải GLB hoặc ảnh của bạn và để nó phun phép."],
}

# Strings that only described the old free/pro split (three spells, dragon as PRO,
# "all six spells" / "dragon" as PRO benefits, Android's stale early-access text).
REMOVE = {
    "無料版：6種類の魔法・通常カメラ・ドラゴンAR・写真保存",
    "PRO：無料版の全機能＋恐竜・動画保存",
    "無料版：恐竜・魔法3種（泡・炎・花）・通常/ARカメラ・写真と動画",
    "PRO：ドラゴン・全6魔法・MY MAGIC CREATURE",
    "無料版では、恐竜と3種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。",
    "ARでも通常カメラでも、火を吹くドラゴンを召喚できます。",
    "全6種類の魔法",
    "泡・炎・花に加えて、風・氷・水が使えます。",
}


def q(text: str) -> str:
    return json.dumps(text, ensure_ascii=False)


def main() -> None:
    for key, values in NEW.items():
        assert len(values) == 12, key
        assert values[0] == key, key
        assert all(v.strip() for v in values), key

    catalog_path = ROOT / "localization/catalog.json"
    catalog = json.loads(catalog_path.read_text())
    strings = catalog["strings"]
    for key in REMOVE:
        strings.pop(key, None)
    for key, values in NEW.items():
        strings[key] = values
    catalog["strings"] = strings
    catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")

    swift_path = ROOT / "ios/BlowMagic/BlowMagicApp.swift"
    swift = swift_path.read_text()
    marker = "    static let catalog:[String:[String]] = [\n"
    start = swift.index(marker) + len(marker)
    end = swift.index("\n    ]\n", start)
    body = "".join("        " + q(k) + ": [" + ",".join(q(v) for v in vals) + "],\n"
                   for k, vals in strings.items())
    swift_path.write_text(swift[:start] + body + swift[end + 1:])

    kotlin_path = ROOT / "android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt"
    kotlin = kotlin_path.read_text()
    kmarker = "    val catalog=mapOf(\n"
    kstart = kotlin.index(kmarker) + len(kmarker)
    kend = kotlin.index("\n    )\n", kstart)
    kbody = "".join("        " + q(k) + " to listOf(" + ",".join(q(v) for v in vals) + "),\n"
                    for k, vals in strings.items())
    kotlin_path.write_text(kotlin[:kstart] + kbody + kotlin[kend + 1:])

    print(f"catalog: {len(strings)} messages; swift and kotlin copies rewritten")


if __name__ == "__main__":
    main()
