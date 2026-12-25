#!/usr/bin/env python3
"""No.049 (Build 33): add the loading-meter strings to all three copies of the 12-language catalog.

  * ファイルを読み込み中… / 3Dモデルを解析中… / シーンを準備中…  — the phase caption under the
    MY MAGIC CREATURE loading bar;
  * 3Dモデルを準備中… — the small pill while the built-in T-Rex / dragon is built on its worker;
  * 端末内で処理中・外部には送信しません — the safety line under the bar (local only, nothing sent).

The catalog lives in localization/catalog.json and is duplicated verbatim in
ios/BlowMagic/BlowMagicApp.swift and android/.../MainActivity.kt; tests/localization_contract.py
checks that the three agree. Running twice is a no-op.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
TABLE = {
    "ファイルを読み込み中…": [
        "ファイルを読み込み中…", "Reading file…", "正在读取文件…", "正在讀取檔案…",
        "파일을 불러오는 중…", "Leyendo archivo…", "Lecture du fichier…",
        "Datei wird gelesen…", "Lendo arquivo…", "Lettura del file…",
        "กำลังอ่านไฟล์…", "Đang đọc tệp…"],
    "3Dモデルを解析中…": [
        "3Dモデルを解析中…", "Analysing 3D model…", "正在解析3D模型…", "正在解析3D模型…",
        "3D 모델 분석 중…", "Analizando modelo 3D…", "Analyse du modèle 3D…",
        "3D-Modell wird analysiert…", "Analisando modelo 3D…", "Analisi del modello 3D…",
        "กำลังวิเคราะห์โมเดล 3D…", "Đang phân tích mô hình 3D…"],
    "シーンを準備中…": [
        "シーンを準備中…", "Preparing the scene…", "正在准备场景…", "正在準備場景…",
        "장면 준비 중…", "Preparando la escena…", "Préparation de la scène…",
        "Szene wird vorbereitet…", "Preparando a cena…", "Preparazione della scena…",
        "กำลังเตรียมฉาก…", "Đang chuẩn bị cảnh…"],
    "3Dモデルを準備中…": [
        "3Dモデルを準備中…", "Preparing 3D model…", "正在准备3D模型…", "正在準備3D模型…",
        "3D 모델 준비 중…", "Preparando modelo 3D…", "Préparation du modèle 3D…",
        "3D-Modell wird vorbereitet…", "Preparando modelo 3D…", "Preparazione del modello 3D…",
        "กำลังเตรียมโมเดล 3D…", "Đang chuẩn bị mô hình 3D…"],
    "端末内で処理中・外部には送信しません": [
        "端末内で処理中・外部には送信しません", "Processed on this device — nothing is sent out",
        "在本机处理，不会向外部发送", "在本機處理，不會傳送到外部",
        "기기 안에서 처리 · 외부로 전송하지 않습니다",
        "Se procesa en el dispositivo: no se envía nada",
        "Traitement sur l’appareil — rien n’est envoyé",
        "Wird auf dem Gerät verarbeitet – nichts wird gesendet",
        "Processado no aparelho — nada é enviado",
        "Elaborato sul dispositivo: niente viene inviato",
        "ประมวลผลในเครื่อง ไม่มีการส่งออกไปภายนอก",
        "Xử lý trên thiết bị — không gửi ra ngoài"],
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
