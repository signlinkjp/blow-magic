#!/usr/bin/env python3
"""No.038: add the VFX 迫力 slider, モデル調整 (size / pitch / yaw) and instant AR placement
strings to all three copies of the 12-language catalog.

The catalog lives in localization/catalog.json and is duplicated verbatim in
ios/BlowMagic/BlowMagicApp.swift and android/.../MainActivity.kt; tests/localization_contract.py
checks that the three agree. Old floor-detection keys stay in the catalog because the Android
prototype still references them; the iOS screens use these new keys. Running twice is a no-op.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
TABLE = {
    "魔法の迫力": [
        "魔法の迫力", "Magic power", "魔法威力", "魔法威力", "마법의 위력",
        "Potencia mágica", "Puissance magique", "Magiekraft", "Força mágica",
        "Potenza magica", "พลังเวทมนตร์", "Sức mạnh phép thuật"],
    "控えめ": [
        "控えめ", "Light", "柔和", "柔和", "은은하게",
        "Suave", "Discret", "Dezent", "Suave",
        "Discreto", "เบาๆ", "Nhẹ nhàng"],
    "MAX": [
        "MAX", "MAX", "MAX", "MAX", "MAX",
        "MAX", "MAX", "MAX", "MAX",
        "MAX", "MAX", "MAX"],
    "モデル調整": [
        "モデル調整", "Model adjust", "模型调整", "模型調整", "모델 조정",
        "Ajustar modelo", "Régler le modèle", "Modell anpassen", "Ajustar modelo",
        "Regola modello", "ปรับโมเดล", "Điều chỉnh mô hình"],
    "上下の向き": [
        "上下の向き", "Tilt up/down", "上下朝向", "上下朝向", "위아래 방향",
        "Inclinación", "Inclinaison", "Neigung", "Inclinação",
        "Inclinazione", "เงย/ก้ม", "Hướng lên/xuống"],
    "左右の向き": [
        "左右の向き", "Turn left/right", "左右朝向", "左右朝向", "좌우 방향",
        "Giro izquierda/derecha", "Rotation gauche/droite", "Drehung links/rechts",
        "Giro esquerda/direita", "Rotazione destra/sinistra", "หันซ้าย/ขวา", "Hướng trái/phải"],
    "ここに置く": [
        "ここに置く", "Place here", "放在这里", "放在這裡", "여기에 배치",
        "Colocar aquí", "Placer ici", "Hier platzieren", "Colocar aqui",
        "Posiziona qui", "วางตรงนี้", "Đặt ở đây"],
    "配置を戻す": [
        "配置を戻す", "Reset placement", "撤销放置", "復原放置", "배치 되돌리기",
        "Restablecer posición", "Annuler le placement", "Platzierung zurücksetzen",
        "Desfazer posição", "Ripristina posizione", "รีเซ็ตตำแหน่ง", "Đặt lại vị trí"],
    "画面をタップして目の前に配置": [
        "画面をタップして目の前に配置", "Tap the screen to place in front of you",
        "点击屏幕放在面前", "點擊螢幕放在面前", "화면을 탭해 눈앞에 배치",
        "Toca la pantalla para colocar delante", "Touchez l’écran pour placer devant vous",
        "Tippe auf den Bildschirm, um vor dir zu platzieren",
        "Toque na tela para colocar à sua frente", "Tocca lo schermo per posizionare davanti",
        "แตะหน้าจอเพื่อวางตรงหน้า", "Chạm màn hình để đặt phía trước"],
    "配置しました。長押しで発射": [
        "配置しました。長押しで発射", "Placed. Hold to cast", "已放置。长按发射",
        "已放置。長按發射", "배치 완료. 길게 눌러 발사",
        "Colocado. Mantén para lanzar", "Placé. Maintenez pour lancer",
        "Platziert. Halten zum Zaubern", "Posicionado. Segure para lançar",
        "Posizionato. Tieni premuto per lanciare", "วางแล้ว กดค้างเพื่อยิง",
        "Đã đặt. Giữ để tung"],
    "タップで配置": [
        "タップで配置", "Tap to place", "点击放置", "點擊放置", "탭으로 배치",
        "Toca para colocar", "Touchez pour placer", "Tippen zum Platzieren",
        "Toque para colocar", "Tocca per posizionare", "แตะเพื่อวาง", "Chạm để đặt"],
    "AR：タップで目の前に配置。大きさ・向き・迫力を調整して魔法を放てます。": [
        "AR：タップで目の前に配置。大きさ・向き・迫力を調整して魔法を放てます。",
        "AR: tap to place it right in front of you. Adjust size, direction and power, then cast.",
        "AR：点击即可放在面前。可调整大小、朝向和威力后施展魔法。",
        "AR：點擊即可放在面前。可調整大小、朝向和威力後施展魔法。",
        "AR: 탭하면 눈앞에 바로 배치됩니다. 크기·방향·위력을 조절한 뒤 마법을 발사하세요.",
        "AR: toca para colocarlo delante de ti. Ajusta tamaño, dirección y potencia y lanza magia.",
        "RA : touchez pour le placer juste devant vous. Réglez taille, direction et puissance, puis lancez.",
        "AR: Tippen platziert die Kreatur direkt vor dir. Größe, Richtung und Kraft einstellen, dann zaubern.",
        "AR: toque para colocá-lo logo à sua frente. Ajuste tamanho, direção e potência e lance magia.",
        "AR: tocca per posizionarlo davanti a te. Regola dimensioni, direzione e potenza, poi lancia.",
        "AR: แตะเพื่อวางตรงหน้า ปรับขนาด ทิศทาง และพลัง แล้วปล่อยเวทมนตร์",
        "AR: chạm để đặt ngay phía trước. Chỉnh kích thước, hướng và sức mạnh rồi tung phép."],
    "タップで目の前に出現。6種類の魔法を放てる": [
        "タップで目の前に出現。6種類の魔法を放てる",
        "Tap to summon it in front of you. Cast all 6 spells.",
        "点击即可出现在面前。可施展6种魔法。",
        "點擊即可出現在面前。可施展6種魔法。",
        "탭하면 눈앞에 등장. 6가지 마법을 발사할 수 있습니다.",
        "Toca para que aparezca delante de ti. Lanza los 6 hechizos.",
        "Touchez pour le faire apparaître devant vous. Lancez les 6 sorts.",
        "Tippen lässt die Kreatur vor dir erscheinen. Alle 6 Zauber wirken.",
        "Toque para fazê-lo aparecer à sua frente. Lance as 6 magias.",
        "Tocca per farlo apparire davanti a te. Lancia le 6 magie.",
        "แตะเพื่อให้ปรากฏตรงหน้า ปล่อยเวทมนตร์ได้ทั้ง 6 ชนิด",
        "Chạm để xuất hiện phía trước. Tung được cả 6 loại phép."],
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
