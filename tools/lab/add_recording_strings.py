#!/usr/bin/env python3
"""No.032 (ported from No.027): add the iOS recorded-audio strings to all three copies of the
12-language catalog.

The catalog lives in localization/catalog.json and is duplicated verbatim in
ios/BlowMagic/BlowMagicApp.swift and android/.../MainActivity.kt; tests/localization_contract.py
checks that the three agree. The Android UI still records silent video, so its old "無音" keys
stay in the catalog; the iOS screens use these new keys instead. Running this twice is a no-op.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
TABLE = {
    "● 録画中（最大15秒）": [
        "● 録画中（最大15秒）", "● Recording (15 s max)", "● 录像中（最长15秒）",
        "● 錄影中（最長15秒）", "● 녹화 중 (최대 15초)", "● Grabando (15 s máx.)",
        "● Enregistrement (15 s max)", "● Aufnahme (max. 15 s)",
        "● Gravando (15 s máx.)", "● Registrazione (max 15 s)",
        "● กำลังบันทึก (สูงสุด 15 วิ)", "● Đang quay (tối đa 15 giây)"],
    "最大15秒・音声つき": [
        "最大15秒・音声つき", "Up to 15 s · with sound", "最长15秒・带声音",
        "最長15秒・有聲音", "최대 15초 · 소리 포함", "Hasta 15 s · con sonido",
        "15 s max · avec son", "Max. 15 s · mit Ton",
        "Até 15 s · com som", "Max 15 s · con audio",
        "สูงสุด 15 วิ · มีเสียง", "Tối đa 15 giây · có tiếng"],
    "撮影：写真または動画ボタン。動画は最大15秒で、効果音とマイクの音声を収録します。": [
        "撮影：写真または動画ボタン。動画は最大15秒で、効果音とマイクの音声を収録します。",
        "Capture: use the photo or video button. Videos are up to 15 seconds and record the sound effects and microphone audio.",
        "拍摄：使用照片或视频按钮。视频最长15秒，并收录音效和麦克风声音。",
        "拍攝：使用照片或影片按鈕。影片最長15秒，並收錄音效與麥克風聲音。",
        "촬영: 사진 또는 영상 버튼. 영상은 최대 15초이며 효과음과 마이크 소리가 함께 녹음됩니다.",
        "Captura: usa foto o vídeo. Los vídeos duran hasta 15 s y graban los efectos de sonido y el audio del micrófono.",
        "Capture : bouton photo ou vidéo. Les vidéos durent jusqu’à 15 s et enregistrent les effets sonores et le son du micro.",
        "Aufnahme: Foto- oder Videotaste. Videos bis 15 s mit Soundeffekten und Mikrofonton.",
        "Captura: use foto ou vídeo. Os vídeos têm até 15 s e gravam os efeitos sonoros e o áudio do microfone.",
        "Ripresa: pulsante foto o video. I video durano fino a 15 s e registrano gli effetti sonori e l’audio del microfono.",
        "ถ่ายภาพหรือวิดีโอด้วยปุ่ม วิดีโอสูงสุด 15 วินาที พร้อมเสียงเอฟเฟกต์และเสียงไมค์",
        "Chụp ảnh hoặc quay video bằng nút. Video tối đa 15 giây, ghi lại hiệu ứng âm thanh và tiếng mic."],
    "カメラは魔法の表示と顔の位置の検出に、マイクは魔法動画の撮影時に周囲の音や声を録音するために使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。録画中は効果音とマイクの音声を動画に収録します。録画していないときのマイク音声は保存しません。撮影した作品は操作したときだけ保存します。": [
        "カメラは魔法の表示と顔の位置の検出に、マイクは魔法動画の撮影時に周囲の音や声を録音するために使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。録画中は効果音とマイクの音声を動画に収録します。録画していないときのマイク音声は保存しません。撮影した作品は操作したときだけ保存します。",
        "The camera shows the magic and finds the face position, and the microphone records surrounding sound and voice while you record a magic video. Face positions are processed on device, not used to identify people. While recording, the sound effects and microphone audio are stored in the video. Microphone audio is not saved at other times. Captures are saved only when requested.",
        "相机用于显示魔法和检测人脸位置，麦克风用于在拍摄魔法视频时录制周围的声音和语音。人脸位置在设备内处理，不用于身份识别。录像时会将音效和麦克风声音收录到视频中。非录像时不保存麦克风声音。仅按操作保存作品。",
        "相機用於顯示魔法與偵測人臉位置，麥克風用於在拍攝魔法影片時錄製周圍的聲音與語音。人臉位置在裝置內處理，不用於身分識別。錄影時會將音效與麥克風聲音收錄到影片中。非錄影時不儲存麥克風聲音。僅依操作儲存作品。",
        "카메라는 마법 표시와 얼굴 위치 감지에, 마이크는 마법 영상 촬영 시 주변 소리와 목소리를 녹음하는 데 사용됩니다. 얼굴 위치는 기기 안에서 처리하며 개인 식별에 사용하지 않습니다. 녹화 중에는 효과음과 마이크 소리가 영상에 함께 저장됩니다. 녹화 중이 아닐 때는 마이크 음성을 저장하지 않습니다. 촬영물은 사용자가 요청할 때만 저장됩니다.",
        "La cámara muestra la magia y detecta la posición del rostro, y el micrófono graba el sonido y la voz del entorno al grabar un vídeo mágico. La posición del rostro se procesa en el dispositivo, sin identificar personas. Durante la grabación se guardan en el vídeo los efectos de sonido y el audio del micrófono. Fuera de la grabación no se guarda el audio del micrófono. Las capturas solo se guardan cuando se solicitan.",
        "La caméra affiche la magie et repère la position du visage, et le micro enregistre les sons et les voix autour de vous pendant l’enregistrement d’une vidéo magique. Les positions des visages sont traitées sur l’appareil, sans identifier les personnes. Pendant l’enregistrement, les effets sonores et le son du micro sont enregistrés dans la vidéo. Hors enregistrement, le son du micro n’est pas conservé. Les captures ne sont enregistrées que sur demande.",
        "Die Kamera zeigt die Magie und findet die Gesichtsposition, und das Mikrofon nimmt beim Aufnehmen eines Magie-Videos Geräusche und Stimmen aus der Umgebung auf. Gesichtspositionen werden lokal verarbeitet, nicht zur Identifizierung. Bei der Aufnahme werden Soundeffekte und Mikrofonton im Video gespeichert. Außerhalb der Aufnahme wird kein Mikrofonton gespeichert. Aufnahmen nur auf Wunsch.",
        "A câmera mostra a magia e detecta a posição do rosto, e o microfone grava sons e vozes ao redor ao gravar um vídeo de magia. As posições dos rostos são processadas no aparelho, sem identificar pessoas. Durante a gravação, os efeitos sonoros e o áudio do microfone são salvos no vídeo. Fora da gravação, o áudio do microfone não é salvo. Capturas só são salvas quando solicitadas.",
        "La fotocamera mostra la magia e rileva la posizione del volto, e il microfono registra suoni e voci dell’ambiente mentre registri un video magico. Le posizioni dei volti sono elaborate sul dispositivo, senza identificare persone. Durante la registrazione, effetti sonori e audio del microfono vengono salvati nel video. Fuori dalla registrazione l’audio del microfono non viene salvato. Le riprese si salvano solo su richiesta.",
        "กล้องใช้แสดงเวทมนตร์และตรวจจับตำแหน่งใบหน้า และไมค์ใช้บันทึกเสียงรอบข้างและเสียงพูดขณะถ่ายวิดีโอเวทมนตร์ ตำแหน่งใบหน้าประมวลผลในเครื่อง ไม่ระบุตัวบุคคล ระหว่างอัดจะบันทึกเสียงเอฟเฟกต์และเสียงไมค์ลงในวิดีโอ นอกเหนือจากการอัดจะไม่บันทึกเสียงไมค์ บันทึกผลงานเมื่อสั่งเท่านั้น",
        "Camera dùng để hiển thị phép thuật và xác định vị trí khuôn mặt, mic dùng để ghi âm thanh xung quanh và giọng nói khi quay video phép thuật. Vị trí khuôn mặt xử lý trên thiết bị, không nhận dạng cá nhân. Khi quay, hiệu ứng âm thanh và tiếng mic được ghi vào video. Ngoài lúc quay, âm thanh mic không được lưu. Chỉ lưu ảnh/video khi được yêu cầu."],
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
