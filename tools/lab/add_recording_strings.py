#!/usr/bin/env python3
"""No.027: add the iOS recorded-audio strings to all three copies of the 12-language catalog.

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
    "カメラとマイクは魔法の表示・息検知に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。動画の録画中は効果音とマイクの音声を動画に収録します。録画していないときのマイク音声は保存しません。撮影した作品は操作したときだけ保存します。": [
        "カメラとマイクは魔法の表示・息検知に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。動画の録画中は効果音とマイクの音声を動画に収録します。録画していないときのマイク音声は保存しません。撮影した作品は操作したときだけ保存します。",
        "Camera and mic enable magic and breath detection. Face positions are processed on device, not used to identify people. While a video is recorded, the sound effects and microphone audio are stored in the video. Microphone audio is not saved at other times. Captures are saved only when requested.",
        "相机和麦克风用于魔法显示和呼吸检测。人脸位置在设备内处理，不用于身份识别。录像时会将音效和麦克风声音收录到视频中。非录像时不保存麦克风声音。仅按操作保存作品。",
        "相機和麥克風用於魔法顯示與呼吸偵測。人臉位置在裝置內處理，不用於身分識別。錄影時會將音效與麥克風聲音收錄到影片中。非錄影時不儲存麥克風聲音。僅依操作儲存作品。",
        "카메라와 마이크는 마법 표시와 숨결 감지에 사용됩니다. 얼굴 위치는 기기 안에서 처리하며 개인 식별에 사용하지 않습니다. 영상 녹화 중에는 효과음과 마이크 소리가 영상에 함께 저장됩니다. 녹화 중이 아닐 때는 마이크 음성을 저장하지 않습니다. 촬영물은 사용자가 요청할 때만 저장됩니다.",
        "Cámara y micrófono activan la magia y detectan el soplo. La posición del rostro se procesa en el dispositivo, sin identificar personas. Al grabar un vídeo se guardan en él los efectos de sonido y el audio del micrófono. Fuera de la grabación no se guarda el audio del micrófono. Las capturas solo se guardan cuando se solicitan.",
        "Caméra et micro servent à la magie et au souffle. Les positions des visages sont traitées sur l’appareil, sans identifier les personnes. Pendant l’enregistrement d’une vidéo, les effets sonores et le son du micro y sont enregistrés. Hors enregistrement, le son du micro n’est pas conservé. Les captures ne sont enregistrées que sur demande.",
        "Kamera und Mikrofon dienen Magie und Atemerkennung. Gesichtspositionen werden lokal verarbeitet, nicht zur Identifizierung. Bei einer Videoaufnahme werden Soundeffekte und Mikrofonton im Video gespeichert. Außerhalb der Aufnahme wird kein Mikrofonton gespeichert. Aufnahmen nur auf Wunsch.",
        "Câmera e microfone ativam a magia e detectam o sopro. As posições dos rostos são processadas no aparelho, sem identificar pessoas. Durante a gravação de um vídeo, os efeitos sonoros e o áudio do microfone são gravados no vídeo. Fora da gravação, o áudio do microfone não é salvo. Capturas só são salvas quando solicitadas.",
        "Fotocamera e microfono servono alla magia e al soffio. Le posizioni dei volti sono elaborate sul dispositivo, senza identificare persone. Durante la registrazione di un video, effetti sonori e audio del microfono vengono salvati nel video. Fuori dalla registrazione l’audio del microfono non viene salvato. Le riprese si salvano solo su richiesta.",
        "กล้องและไมค์ใช้แสดงเวทมนตร์และตรวจจับลม ตำแหน่งใบหน้าประมวลผลในเครื่อง ไม่ระบุตัวบุคคล ระหว่างอัดวิดีโอจะบันทึกเสียงเอฟเฟกต์และเสียงไมค์ลงในวิดีโอ นอกเหนือจากการอัดจะไม่บันทึกเสียงไมค์ บันทึกผลงานเมื่อสั่งเท่านั้น",
        "Camera và mic dùng cho phép thuật và phát hiện hơi thổi. Vị trí khuôn mặt xử lý trên thiết bị, không nhận dạng cá nhân. Khi quay video, hiệu ứng âm thanh và tiếng mic được ghi vào video. Ngoài lúc quay, âm thanh mic không được lưu. Chỉ lưu ảnh/video khi được yêu cầu."],
    "遊び方\\n通常カメラ：魔法を選び、息を吹くか長押しで発射。\\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\\n動画は最大15秒で、効果音とマイクの音声を収録します。": [
        "遊び方\\n通常カメラ：魔法を選び、息を吹くか長押しで発射。\\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\\n動画は最大15秒で、効果音とマイクの音声を収録します。",
        "How to play\\nLive: choose a spell, then blow or hold to cast.\\nAR: tap the floor to place a creature; tap a face to target it. Adjust size and direction.\\nVideos are up to 15 seconds and record the sound effects and microphone audio.",
        "玩法\\n普通相机：选择魔法，吹气或长按施法。\\nAR：点击地面放置角色，点击人脸选择目标，调整大小和方向。\\n视频最长15秒，并收录音效和麦克风声音。",
        "玩法\\n一般相機：選擇魔法，吹氣或長按施法。\\nAR：點擊地面放置角色，點擊人臉選擇目標，調整大小和方向。\\n影片最長15秒，並收錄音效與麥克風聲音。",
        "플레이 방법\\n일반: 마법을 선택한 뒤 불거나 길게 누르세요.\\nAR: 바닥을 탭해 배치하고 얼굴을 선택하세요. 크기와 방향을 조절할 수 있습니다.\\n영상은 최대 15초이며 효과음과 마이크 소리가 함께 녹음됩니다.",
        "Cómo jugar\\nCámara: elige un hechizo; sopla o mantén pulsado.\\nAR: toca el suelo, selecciona un rostro y ajusta tamaño y dirección.\\nLos vídeos duran hasta 15 s y graban los efectos de sonido y el audio del micrófono.",
        "Comment jouer\\nCaméra : choisissez un sort, soufflez ou maintenez.\\nRA : touchez le sol, sélectionnez un visage et réglez taille et direction.\\nLes vidéos durent jusqu’à 15 s et enregistrent les effets sonores et le son du micro.",
        "Spielanleitung\\nKamera: Zauber wählen, pusten oder halten.\\nAR: Boden antippen, Gesicht auswählen, Größe und Richtung anpassen.\\nVideos bis 15 s mit Soundeffekten und Mikrofonton.",
        "Como jogar\\nCâmera: escolha a magia; sopre ou segure.\\nAR: toque no chão, selecione um rosto e ajuste tamanho e direção.\\nOs vídeos têm até 15 s e gravam os efeitos sonoros e o áudio do microfone.",
        "Come giocare\\nFotocamera: scegli la magia; soffia o tieni premuto.\\nAR: tocca il pavimento, scegli un volto e regola dimensioni e direzione.\\nI video durano fino a 15 s e registrano gli effetti sonori e l’audio del microfono.",
        "วิธีเล่น\\nกล้องปกติ: เลือกเวทมนตร์ เป่าหรือกดค้าง\\nAR: แตะพื้นเพื่อวางตัวละคร เลือกใบหน้า ปรับขนาดและทิศทาง\\nวิดีโอสูงสุด 15 วินาที พร้อมเสียงเอฟเฟกต์และเสียงไมค์",
        "Cách chơi\\nCamera: chọn phép, thổi hoặc nhấn giữ.\\nAR: chạm sàn để đặt nhân vật, chọn khuôn mặt, chỉnh kích thước và hướng.\\nVideo tối đa 15 giây, ghi lại hiệu ứng âm thanh và tiếng mic."],
    "プライバシー・権限\\n顔の位置と息は端末内で処理します。顔による個人識別は行いません。録画中は効果音とマイク音声を動画に収録します。録画していないときの音声は保存しません。作品は撮影操作で保存します。": [
        "プライバシー・権限\\n顔の位置と息は端末内で処理します。顔による個人識別は行いません。録画中は効果音とマイク音声を動画に収録します。録画していないときの音声は保存しません。作品は撮影操作で保存します。",
        "Privacy & permissions\\nFace position and breath are processed on device. Face data is never used to identify anyone. While recording, sound effects and microphone audio are stored in the video. Audio is not saved when not recording. Captures are saved only when you tap save.",
        "隐私与权限\\n人脸位置与呼吸在设备内处理，不用于身份识别。录像时会将音效和麦克风声音收录到视频中。非录像时不保存声音。仅按拍摄操作保存作品。",
        "隱私與權限\\n人臉位置與呼吸在裝置內處理，不用於身分識別。錄影時會將音效與麥克風聲音收錄到影片中。非錄影時不儲存聲音。僅依拍攝操作儲存作品。",
        "개인정보 및 권한\\n얼굴 위치와 숨결은 기기 안에서 처리하며 개인 식별에 사용하지 않습니다. 녹화 중에는 효과음과 마이크 소리가 영상에 저장됩니다. 녹화 중이 아닐 때는 소리를 저장하지 않습니다. 촬영물은 촬영 조작 시에만 저장됩니다.",
        "Privacidad y permisos\\nLa posición del rostro y el soplo se procesan en el dispositivo, sin identificar personas. Al grabar se guardan en el vídeo los efectos de sonido y el audio del micrófono. Fuera de la grabación no se guarda audio. Las capturas solo se guardan al pulsar guardar.",
        "Confidentialité et autorisations\\nLes positions des visages et le souffle sont traités sur l’appareil, sans identifier les personnes. Pendant l’enregistrement, effets sonores et son du micro sont enregistrés dans la vidéo. Hors enregistrement, aucun son n’est conservé. Les captures ne sont enregistrées que sur demande.",
        "Datenschutz & Berechtigungen\\nGesichtsposition und Atem werden lokal verarbeitet, nie zur Identifizierung. Bei der Aufnahme werden Soundeffekte und Mikrofonton im Video gespeichert. Außerhalb der Aufnahme wird kein Ton gespeichert. Aufnahmen nur auf Wunsch.",
        "Privacidade e permissões\\nA posição do rosto e o sopro são processados no aparelho, sem identificar pessoas. Durante a gravação, efeitos sonoros e áudio do microfone são salvos no vídeo. Fora da gravação, nenhum áudio é salvo. Capturas só são salvas ao tocar em salvar.",
        "Privacy e permessi\\nPosizione del volto e soffio sono elaborati sul dispositivo, senza identificare persone. Durante la registrazione, effetti sonori e audio del microfono vengono salvati nel video. Fuori dalla registrazione nessun audio viene salvato. Le riprese si salvano solo su richiesta.",
        "ความเป็นส่วนตัวและสิทธิ์\\nตำแหน่งใบหน้าและลมหายใจประมวลผลในเครื่อง ไม่ระบุตัวบุคคล ระหว่างอัดจะบันทึกเสียงเอฟเฟกต์และเสียงไมค์ลงในวิดีโอ นอกเหนือจากการอัดจะไม่บันทึกเสียง บันทึกผลงานเมื่อสั่งเท่านั้น",
        "Quyền riêng tư và quyền truy cập\\nVị trí khuôn mặt và hơi thổi được xử lý trên thiết bị, không nhận dạng cá nhân. Khi quay, hiệu ứng âm thanh và tiếng mic được ghi vào video. Ngoài lúc quay, âm thanh không được lưu. Chỉ lưu ảnh/video khi bạn bấm lưu."],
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
