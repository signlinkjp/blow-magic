#!/usr/bin/env python3
"""No.041: add the direct hand-control strings (体の向き / 顔の向き switch, 顔の左右 / 顔の上下
sliders and the drag / pinch hint) to all three copies of the 12-language catalog.

The catalog lives in localization/catalog.json and is duplicated verbatim in
ios/BlowMagic/BlowMagicApp.swift and android/.../MainActivity.kt; tests/localization_contract.py
checks that the three agree. Running twice is a no-op.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
TABLE = {
    "体": [
        "体", "Body", "身体", "身體", "몸",
        "Cuerpo", "Corps", "Körper", "Corpo",
        "Corpo", "ลำตัว", "Thân"],
    "顔": [
        "顔", "Face", "脸", "臉", "얼굴",
        "Cara", "Visage", "Gesicht", "Rosto",
        "Viso", "ใบหน้า", "Mặt"],
    "体の向き": [
        "体の向き", "Body direction", "身体朝向", "身體朝向", "몸 방향",
        "Dirección del cuerpo", "Orientation du corps", "Körperrichtung", "Direção do corpo",
        "Direzione del corpo", "ทิศทางลำตัว", "Hướng thân"],
    "顔の向き": [
        "顔の向き", "Face direction", "脸部朝向", "臉部朝向", "얼굴 방향",
        "Dirección de la cara", "Orientation du visage", "Gesichtsrichtung", "Direção do rosto",
        "Direzione del viso", "ทิศทางใบหน้า", "Hướng mặt"],
    "顔の左右": [
        "顔の左右", "Face left/right", "脸部左右", "臉部左右", "얼굴 좌우",
        "Cara izquierda/derecha", "Visage gauche/droite", "Gesicht links/rechts",
        "Rosto esquerda/direita", "Viso destra/sinistra", "ใบหน้าซ้าย/ขวา", "Mặt trái/phải"],
    "顔の上下": [
        "顔の上下", "Face up/down", "脸部上下", "臉部上下", "얼굴 위아래",
        "Cara arriba/abajo", "Visage haut/bas", "Gesicht oben/unten",
        "Rosto cima/baixo", "Viso su/giù", "ใบหน้าขึ้น/ลง", "Mặt lên/xuống"],
    "ドラッグで向き・ピンチで大きさ": [
        "ドラッグで向き・ピンチで大きさ", "Drag to turn, pinch to resize",
        "拖动调整朝向・双指调整大小", "拖曳調整朝向・雙指調整大小",
        "드래그로 방향 조절·핀치로 크기 조절",
        "Arrastra para girar y pellizca para el tamaño",
        "Glissez pour tourner, pincez pour la taille",
        "Ziehen dreht, Kneifen ändert die Größe",
        "Arraste para girar e pince para o tamanho",
        "Trascina per girare, pizzica per la dimensione",
        "ลากเพื่อหมุน หนีบเพื่อปรับขนาด", "Kéo để xoay, chụm để chỉnh cỡ"],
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
