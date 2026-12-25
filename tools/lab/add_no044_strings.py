#!/usr/bin/env python3
"""No.044: add the 自動モード (auto mode / cast timing) + bold モデル調整 header strings to all
three copies of the 12-language catalog.

The catalog lives in localization/catalog.json and is duplicated verbatim in
ios/BlowMagic/BlowMagicApp.swift and android/.../MainActivity.kt; tests/localization_contract.py
checks that the three agree. Running twice is a no-op.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
TABLE = {
    "自動モード": [
        "自動モード", "Auto mode", "自动模式", "自動模式", "자동 모드",
        "Modo automático", "Mode auto", "Auto-Modus", "Modo automático",
        "Modalità automatica", "โหมดอัตโนมัติ", "Chế độ tự động"],
    "手動モード": [
        "手動モード", "Manual mode", "手动模式", "手動模式", "수동 모드",
        "Modo manual", "Mode manuel", "Manueller Modus", "Modo manual",
        "Modalità manuale", "โหมดแมนนวล", "Chế độ thủ công"],
    "手動": [
        "手動", "Manual", "手动", "手動", "수동",
        "Manual", "Manuel", "Manuell", "Manual",
        "Manuale", "แมนนวล", "Thủ công"],
    "3秒ごと": [
        "3秒ごと", "Every 3 s", "每3秒", "每3秒", "3초마다",
        "Cada 3 s", "Toutes les 3 s", "Alle 3 s", "A cada 3 s",
        "Ogni 3 s", "ทุก 3 วิ", "Mỗi 3 giây"],
    "5秒ごと": [
        "5秒ごと", "Every 5 s", "每5秒", "每5秒", "5초마다",
        "Cada 5 s", "Toutes les 5 s", "Alle 5 s", "A cada 5 s",
        "Ogni 5 s", "ทุก 5 วิ", "Mỗi 5 giây"],
    "魔法のタイミング": [
        "魔法のタイミング", "Cast timing", "施法时机", "施法時機", "마법 타이밍",
        "Momento del lanzamiento", "Moment du lancer", "Zauber-Timing", "Momento do lançamento",
        "Momento del lancio", "จังหวะปล่อยเวท", "Thời điểm tung phép"],
    "自動で首を動かし、選んだ間隔で魔法を放ちます": [
        "自動で首を動かし、選んだ間隔で魔法を放ちます",
        "The creature moves on its own and casts at the interval you choose.",
        "自动摆动头部，按所选间隔施放魔法。",
        "自動擺動頭部，按所選間隔施放魔法。",
        "자동으로 고개를 움직이며 선택한 간격마다 마법을 발사합니다.",
        "La criatura mueve la cabeza sola y lanza magia al intervalo elegido.",
        "La créature bouge la tête toute seule et lance un sort à l’intervalle choisi.",
        "Die Kreatur bewegt den Kopf von selbst und zaubert im gewählten Intervall.",
        "A criatura move a cabeça sozinha e lança magia no intervalo escolhido.",
        "La creatura muove la testa da sola e lancia magie all’intervallo scelto.",
        "ตัวละครขยับหัวเองและปล่อยเวทตามช่วงเวลาที่เลือก",
        "Nhân vật tự động lắc đầu và tung phép theo khoảng thời gian đã chọn."],
    "タップで開く": [
        "タップで開く", "Tap to open", "点击打开", "點擊開啟", "탭하여 펼치기",
        "Toca para abrir", "Touchez pour ouvrir", "Tippen zum Öffnen", "Toque para abrir",
        "Tocca per aprire", "แตะเพื่อเปิด", "Chạm để mở"],
    "魔法の大きさ": [
        "魔法の大きさ", "Spell size", "魔法大小", "魔法大小", "마법 크기",
        "Tamaño de la magia", "Taille du sort", "Zaubergröße", "Tamanho da magia",
        "Dimensione magia", "ขนาดเวทมนตร์", "Cỡ phép"],
}


def q(value: str) -> str:
    return json.dumps(value, ensure_ascii=False)


def main() -> None:
    catalog_path = ROOT / "localization/catalog.json"
    catalog = json.loads(catalog_path.read_text())
    strings = catalog["strings"]
    added = 0
    for key, values in TABLE.items():
        assert len(values) == 12, key
        assert values[0] == key, key
        if key in strings:
            continue
        strings[key] = values
        added += 1
    catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")

    swift_path = ROOT / "ios/BlowMagic/BlowMagicApp.swift"
    swift = swift_path.read_text()
    swift_lines = []
    for key, values in TABLE.items():
        entry = "        " + q(key) + ": [" + ",".join(q(v) for v in values) + "],\n"
        if entry not in swift:
            swift_lines.append(entry)
    if swift_lines:
        marker = "    static let catalog:[String:[String]] = [\n"
        index = swift.index(marker) + len(marker)
        swift = swift[:index] + "".join(swift_lines) + swift[index:]
        swift_path.write_text(swift)

    kotlin_path = ROOT / "android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt"
    kotlin = kotlin_path.read_text()
    kotlin_lines = []
    for key, values in TABLE.items():
        entry = "        " + q(key) + " to listOf(" + ",".join(q(v) for v in values) + "),\n"
        if entry not in kotlin:
            kotlin_lines.append(entry)
    if kotlin_lines:
        marker = "    val catalog=mapOf(\n"
        index = kotlin.index(marker) + len(marker)
        kotlin = kotlin[:index] + "".join(kotlin_lines) + kotlin[index:]
        kotlin_path.write_text(kotlin)

    print(f"catalog: {added} new messages, {len(strings)} total; swift +{len(swift_lines)}; kotlin +{len(kotlin_lines)}")


if __name__ == "__main__":
    main()
