#!/usr/bin/env python3
"""Add the No.025-B importer strings to all three copies of the 12-language catalog.

The catalog lives in localization/catalog.json and is duplicated verbatim in
ios/BlowMagic/BlowMagicApp.swift and android/.../MainActivity.kt; tests/localization_contract.py
checks that the three agree. Running this twice is a no-op.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
TABLE = {
    "MY MAGIC CREATURE（持ち込み3D）": [
        "MY MAGIC CREATURE（持ち込み3D）", "MY MAGIC CREATURE (import 3D)", "MY MAGIC CREATURE（导入3D）",
        "MY MAGIC CREATURE（匯入3D）", "MY MAGIC CREATURE (3D 가져오기)", "MY MAGIC CREATURE (importar 3D)",
        "MY MAGIC CREATURE (importer 3D)", "MY MAGIC CREATURE (3D importieren)",
        "MY MAGIC CREATURE (importar 3D)", "MY MAGIC CREATURE (importa 3D)",
        "MY MAGIC CREATURE (นำเข้า 3D)", "MY MAGIC CREATURE (nhập 3D)"],
    "端末内のGLB・PNG・JPEGを読み込みます。外部に送信しません。": [
        "端末内のGLB・PNG・JPEGを読み込みます。外部に送信しません。",
        "Load a GLB, PNG or JPEG from this device. Nothing is sent anywhere.",
        "从本机读取GLB、PNG或JPEG，不会发送到外部。", "從本機讀取GLB、PNG或JPEG，不會傳送到外部。",
        "기기 안의 GLB·PNG·JPEG를 불러옵니다. 외부로 전송하지 않습니다.",
        "Carga un GLB, PNG o JPEG del dispositivo. No se envía nada.",
        "Chargez un GLB, PNG ou JPEG de l’appareil. Rien n’est envoyé.",
        "Lade GLB, PNG oder JPEG vom Gerät. Nichts wird gesendet.",
        "Carregue um GLB, PNG ou JPEG do aparelho. Nada é enviado.",
        "Carica un GLB, PNG o JPEG dal dispositivo. Niente viene inviato.",
        "โหลด GLB, PNG หรือ JPEG จากเครื่อง ไม่มีการส่งออกภายนอก",
        "Tải GLB, PNG hoặc JPEG từ máy. Không gửi đi đâu cả."],
    "対応：GLB（30MBまで）。静的・骨格付き・アニメーション付き・複数パーツに対応。アニメーションは先頭フレームのポーズで表示します。テクスチャは埋め込みPNG（各2048pxまで）。": [
        "対応：GLB（30MBまで）。静的・骨格付き・アニメーション付き・複数パーツに対応。アニメーションは先頭フレームのポーズで表示します。テクスチャは埋め込みPNG（各2048pxまで）。",
        "Supported: GLB up to 30 MB — static, rigged, animated and multi-part models. Animations are shown at their first frame. Textures must be embedded PNGs up to 2048 px each.",
        "支持：GLB（最大30MB）。支持静态、骨骼、动画及多部件模型。动画以第一帧姿势显示。贴图须为内嵌PNG（每张最大2048px）。",
        "支援：GLB（最大30MB）。支援靜態、骨骼、動畫及多部件模型。動畫以第一幀姿勢顯示。貼圖須為內嵌PNG（每張最大2048px）。",
        "지원: GLB(최대 30MB). 정적·리그·애니메이션·다중 파트 모델을 지원합니다. 애니메이션은 첫 프레임 포즈로 표시합니다. 텍스처는 내장 PNG(각 2048px까지)만 가능합니다.",
        "Compatible: GLB de hasta 30 MB (estático, con esqueleto, animado y de varias piezas). Las animaciones se muestran en su primer fotograma. Texturas PNG incrustadas de hasta 2048 px.",
        "Pris en charge : GLB jusqu'à 30 Mo (statique, avec squelette, animé et multi-parties). Les animations s'affichent sur leur première image. Textures PNG intégrées jusqu'à 2048 px.",
        "Unterstützt: GLB bis 30 MB (statisch, mit Skelett, animiert und mehrteilig). Animationen werden im ersten Frame gezeigt. Eingebettete PNG-Texturen bis 2048 px.",
        "Compatível: GLB até 30 MB (estático, com esqueleto, animado e com várias partes). Animações aparecem no primeiro quadro. Texturas PNG embutidas de até 2048 px.",
        "Supporta: GLB fino a 30 MB (statico, con scheletro, animato e multi-parte). Le animazioni sono mostrate al primo fotogramma. Texture PNG incorporate fino a 2048 px.",
        "รองรับ: GLB ไม่เกิน 30MB (คงที่ มีโครงกระดูก มีแอนิเมชัน และหลายชิ้นส่วน) แอนิเมชันแสดงที่เฟรมแรก เท็กซ์เจอร์เป็น PNG ฝังในไฟล์ ขนาดไม่เกิน 2048px ต่อรูป",
        "Hỗ trợ: GLB tối đa 30MB (tĩnh, có xương, có hoạt ảnh và nhiều phần). Hoạt ảnh hiển thị ở khung hình đầu. Họa tiết là PNG nhúng, tối đa 2048px mỗi ảnh."],
    "ファイルを選ぶ（GLB / PNG / JPEG）": [
        "ファイルを選ぶ（GLB / PNG / JPEG）", "Choose a file (GLB / PNG / JPEG)", "选择文件（GLB / PNG / JPEG）",
        "選擇檔案（GLB / PNG / JPEG）", "파일 선택 (GLB / PNG / JPEG)", "Elegir archivo (GLB / PNG / JPEG)",
        "Choisir un fichier (GLB / PNG / JPEG)", "Datei wählen (GLB / PNG / JPEG)",
        "Escolher arquivo (GLB / PNG / JPEG)", "Scegli un file (GLB / PNG / JPEG)",
        "เลือกไฟล์ (GLB / PNG / JPEG)", "Chọn tệp (GLB / PNG / JPEG)"],
    "画像の口の位置をタップしてください": [
        "画像の口の位置をタップしてください", "Tap the mouth on your image.", "请点击图片中嘴巴的位置。",
        "請點擊圖片中嘴巴的位置。", "이미지에서 입 위치를 탭하세요.", "Toca la boca en tu imagen.",
        "Touchez la bouche sur votre image.", "Tippe den Mund auf deinem Bild an.",
        "Toque na boca da sua imagem.", "Tocca la bocca nella tua immagine.",
        "แตะตำแหน่งปากบนภาพ", "Chạm vào miệng trên ảnh của bạn."],
    "大きさ": ["大きさ", "Size", "大小", "大小", "크기", "Tamaño", "Taille", "Größe",
            "Tamanho", "Dimensioni", "ขนาด", "Kích thước"],
    "このキャラクターを取り除く": [
        "このキャラクターを取り除く", "Remove this character", "移除这个角色", "移除這個角色",
        "이 캐릭터 제거", "Quitar este personaje", "Retirer ce personnage", "Diese Figur entfernen",
        "Remover este personagem", "Rimuovi questo personaggio", "นำตัวละครนี้ออก", "Xóa nhân vật này"],
    "表面をタップするか X / Y / Z で口の位置を調整": [
        "表面をタップするか X / Y / Z で口の位置を調整",
        "Tap the surface, or adjust X / Y / Z, to set the mouth.",
        "点击模型表面，或用X / Y / Z调整嘴巴位置。", "點擊模型表面，或用X / Y / Z調整嘴巴位置。",
        "표면을 탭하거나 X / Y / Z로 입 위치를 조정하세요.",
        "Toca la superficie o ajusta X / Y / Z para fijar la boca.",
        "Touchez la surface ou réglez X / Y / Z pour placer la bouche.",
        "Oberfläche antippen oder X / Y / Z für den Mund einstellen.",
        "Toque na superfície ou ajuste X / Y / Z para a boca.",
        "Tocca la superficie o regola X / Y / Z per la bocca.",
        "แตะพื้นผิว หรือปรับ X / Y / Z เพื่อกำหนดตำแหน่งปาก",
        "Chạm bề mặt hoặc chỉnh X / Y / Z để đặt miệng."],
    "端末に保存": ["端末に保存", "Save on device", "保存到本机", "儲存到本機", "기기에 저장",
             "Guardar en el dispositivo", "Enregistrer sur l’appareil", "Auf Gerät speichern",
             "Salvar no aparelho", "Salva sul dispositivo", "บันทึกในเครื่อง", "Lưu vào máy"],
    "呼び出す": ["呼び出す", "Load saved", "调用已保存", "載入已儲存", "불러오기", "Cargar",
             "Charger", "Laden", "Carregar", "Carica", "เรียกใช้", "Tải lại"],
    "保存を削除": ["保存を削除", "Delete saved", "删除保存", "刪除儲存", "저장 삭제", "Borrar guardado",
              "Supprimer la sauvegarde", "Gespeichertes löschen", "Apagar salvo", "Elimina salvato",
              "ลบที่บันทึก", "Xóa bản lưu"],
    "3Dを読み込みました。口の位置を表面タップで指定できます": [
        "3Dを読み込みました。口の位置を表面タップで指定できます",
        "3D loaded. Tap its surface to place the mouth.",
        "已载入3D。点击表面即可指定嘴巴位置。", "已載入3D。點擊表面即可指定嘴巴位置。",
        "3D를 불러왔습니다. 표면을 탭해 입 위치를 지정하세요.",
        "3D cargado. Toca la superficie para colocar la boca.",
        "3D chargé. Touchez sa surface pour placer la bouche.",
        "3D geladen. Oberfläche antippen, um den Mund zu setzen.",
        "3D carregado. Toque na superfície para definir a boca.",
        "3D caricato. Tocca la superficie per la bocca.",
        "โหลด 3D แล้ว แตะพื้นผิวเพื่อกำหนดตำแหน่งปาก",
        "Đã tải 3D. Chạm bề mặt để đặt miệng."],
    "画像を読み込みました。口の位置をタップしてください": [
        "画像を読み込みました。口の位置をタップしてください", "Image loaded. Tap the mouth.",
        "已载入图片。请点击嘴巴位置。", "已載入圖片。請點擊嘴巴位置。",
        "이미지를 불러왔습니다. 입 위치를 탭하세요.", "Imagen cargada. Toca la boca.",
        "Image chargée. Touchez la bouche.", "Bild geladen. Mund antippen.",
        "Imagem carregada. Toque na boca.", "Immagine caricata. Tocca la bocca.",
        "โหลดภาพแล้ว แตะตำแหน่งปาก", "Đã tải ảnh. Chạm vào miệng."],
    "取り除きました": ["取り除きました", "Removed", "已移除", "已移除", "제거했습니다", "Eliminado",
               "Retiré", "Entfernt", "Removido", "Rimosso", "นำออกแล้ว", "Đã xóa"],
    "保存しました": ["保存しました", "Saved", "已保存", "已儲存", "저장했습니다", "Guardado",
               "Enregistré", "Gespeichert", "Salvo", "Salvato", "บันทึกแล้ว", "Đã lưu"],
    "保存されたキャラクターはありません": [
        "保存されたキャラクターはありません", "No saved character", "没有已保存的角色", "沒有已儲存的角色",
        "저장된 캐릭터가 없습니다", "No hay personaje guardado", "Aucun personnage enregistré",
        "Keine gespeicherte Figur", "Nenhum personagem salvo", "Nessun personaggio salvato",
        "ไม่มีตัวละครที่บันทึกไว้", "Không có nhân vật đã lưu"],
    "削除に失敗しました": ["削除に失敗しました", "Delete failed", "删除失败", "刪除失敗", "삭제 실패",
                 "Error al borrar", "Échec de la suppression", "Löschen fehlgeschlagen",
                 "Falha ao apagar", "Eliminazione fallita", "ลบไม่สำเร็จ", "Xóa thất bại"],
    "3Dを表示できませんでした": ["3Dを表示できませんでした", "Could not show the 3D model",
                       "无法显示3D模型", "無法顯示3D模型", "3D를 표시할 수 없습니다",
                       "No se pudo mostrar el 3D", "Impossible d’afficher la 3D",
                       "3D konnte nicht angezeigt werden", "Não foi possível mostrar o 3D",
                       "Impossibile mostrare il 3D", "แสดง 3D ไม่ได้", "Không hiển thị được 3D"],
    "保存を削除しました": ["保存を削除しました", "Saved character deleted", "已删除保存", "已刪除儲存",
                 "저장을 삭제했습니다", "Guardado borrado", "Sauvegarde supprimée",
                 "Gespeichertes gelöscht", "Salvo apagado", "Salvato eliminato",
                 "ลบที่บันทึกแล้ว", "Đã xóa bản lưu"],
    "読み込み中…": ["読み込み中…", "Loading…", "正在读取…", "正在讀取…", "불러오는 중…", "Cargando…",
               "Chargement…", "Wird geladen…", "Carregando…", "Caricamento…", "กำลังโหลด…", "Đang tải…"],

    # -- the reason table (CustomCreatureIssue.message)
    "ファイルが空です": ["ファイルが空です", "The file is empty.", "文件是空的。", "檔案是空的。",
                "파일이 비어 있습니다.", "El archivo está vacío.", "Le fichier est vide.",
                "Die Datei ist leer.", "O arquivo está vazio.", "Il file è vuoto.",
                "ไฟล์ว่างเปล่า", "Tệp trống."],
    "30MBを超えています。30MB以下のGLBを選んでください": [
        "30MBを超えています。30MB以下のGLBを選んでください", "Over 30 MB. Choose a GLB of 30 MB or less.",
        "超过30MB。请选择30MB以下的GLB。", "超過30MB。請選擇30MB以下的GLB。",
        "30MB를 넘었습니다. 30MB 이하의 GLB를 선택하세요.", "Supera 30 MB. Elige un GLB de 30 MB o menos.",
        "Plus de 30 Mo. Choisissez un GLB de 30 Mo maximum.", "Über 30 MB. Wähle ein GLB bis 30 MB.",
        "Acima de 30 MB. Escolha um GLB de até 30 MB.", "Oltre 30 MB. Scegli un GLB fino a 30 MB.",
        "เกิน 30MB เลือก GLB ที่ไม่เกิน 30MB", "Quá 30MB. Chọn GLB từ 30MB trở xuống."],
    "GLBファイルではありません。拡張子.glbのファイルを選んでください": [
        "GLBファイルではありません。拡張子.glbのファイルを選んでください",
        "Not a GLB file. Choose a file ending in .glb.",
        "不是GLB文件。请选择扩展名为.glb的文件。", "不是GLB檔案。請選擇副檔名為.glb的檔案。",
        "GLB 파일이 아닙니다. 확장자가 .glb인 파일을 선택하세요.",
        "No es un archivo GLB. Elige un archivo con extensión .glb.",
        "Ce n’est pas un fichier GLB. Choisissez un fichier .glb.",
        "Keine GLB-Datei. Wähle eine Datei mit der Endung .glb.",
        "Não é um arquivo GLB. Escolha um arquivo com extensão .glb.",
        "Non è un file GLB. Scegli un file con estensione .glb.",
        "ไม่ใช่ไฟล์ GLB เลือกไฟล์นามสกุล .glb", "Không phải tệp GLB. Chọn tệp có đuôi .glb."],
    "ファイルが壊れています。書き出し直してください": [
        "ファイルが壊れています。書き出し直してください", "The file is damaged. Please export it again.",
        "文件已损坏。请重新导出。", "檔案已損壞。請重新匯出。",
        "파일이 손상되었습니다. 다시 내보내세요.", "El archivo está dañado. Vuelve a exportarlo.",
        "Le fichier est endommagé. Exportez-le à nouveau.", "Die Datei ist beschädigt. Bitte neu exportieren.",
        "O arquivo está danificado. Exporte novamente.", "Il file è danneggiato. Esportalo di nuovo.",
        "ไฟล์เสียหาย กรุณาส่งออกใหม่", "Tệp bị hỏng. Hãy xuất lại."],
    "GLBの中身を読み取れません。壊れているか、別の形式です": [
        "GLBの中身を読み取れません。壊れているか、別の形式です",
        "The GLB content cannot be read. It is damaged or another format.",
        "无法读取GLB内容。文件已损坏或格式不同。", "無法讀取GLB內容。檔案已損壞或格式不同。",
        "GLB 내용을 읽을 수 없습니다. 손상되었거나 다른 형식입니다.",
        "No se puede leer el contenido del GLB. Está dañado o es otro formato.",
        "Le contenu du GLB est illisible. Fichier endommagé ou autre format.",
        "Der GLB-Inhalt ist nicht lesbar. Beschädigt oder ein anderes Format.",
        "Não é possível ler o conteúdo do GLB. Está danificado ou é outro formato.",
        "Il contenuto del GLB non è leggibile. Danneggiato o di altro formato.",
        "อ่านเนื้อหา GLB ไม่ได้ ไฟล์เสียหายหรือเป็นรูปแบบอื่น", "Không đọc được nội dung GLB. Tệp hỏng hoặc khác định dạng."],
    "glTF 2.0のGLBだけに対応しています": [
        "glTF 2.0のGLBだけに対応しています", "Only glTF 2.0 GLB files are supported.",
        "仅支持glTF 2.0的GLB。", "僅支援glTF 2.0的GLB。", "glTF 2.0 GLB만 지원합니다.",
        "Solo se admiten GLB de glTF 2.0.", "Seuls les GLB glTF 2.0 sont pris en charge.",
        "Nur GLB nach glTF 2.0 werden unterstützt.", "Só GLB de glTF 2.0 é suportado.",
        "Sono supportati solo GLB glTF 2.0.", "รองรับเฉพาะ GLB ของ glTF 2.0", "Chỉ hỗ trợ GLB glTF 2.0."],
    "3Dデータの構成が対応していません。静的メッシュ1つで書き出してください": [
        "3Dデータの構成が対応していません。静的メッシュ1つで書き出してください",
        "This 3D layout is not supported. Export one static mesh.",
        "不支持该3D结构。请导出一个静态网格。", "不支援此3D結構。請匯出一個靜態網格。",
        "이 3D 구성은 지원하지 않습니다. 정적 메시 하나로 내보내세요.",
        "Esta estructura 3D no es compatible. Exporta una sola malla estática.",
        "Cette structure 3D n’est pas prise en charge. Exportez un maillage statique unique.",
        "Diese 3D-Struktur wird nicht unterstützt. Exportiere ein statisches Mesh.",
        "Esta estrutura 3D não é compatível. Exporte uma única malha estática.",
        "Questa struttura 3D non è supportata. Esporta una sola mesh statica.",
        "ไม่รองรับโครงสร้าง 3D นี้ ส่งออกเป็นเมชคงที่หนึ่งชิ้น",
        "Cấu trúc 3D này không được hỗ trợ. Xuất một lưới tĩnh duy nhất."],
    "リグ（骨格）付きモデルは未対応です。リグを外して書き出してください": [
        "リグ（骨格）付きモデルは未対応です。リグを外して書き出してください",
        "Rigged models are not supported. Remove the rig and export again.",
        "不支持带骨骼的模型。请移除骨骼后导出。", "不支援帶骨骼的模型。請移除骨骼後匯出。",
        "리그(골격) 모델은 지원하지 않습니다. 리그를 제거하고 내보내세요.",
        "No se admiten modelos con esqueleto. Quita el rig y vuelve a exportar.",
        "Les modèles avec squelette ne sont pas pris en charge. Retirez le rig et exportez.",
        "Modelle mit Skelett werden nicht unterstützt. Rig entfernen und neu exportieren.",
        "Modelos com esqueleto não são suportados. Remova o rig e exporte novamente.",
        "I modelli con scheletro non sono supportati. Rimuovi il rig ed esporta.",
        "ไม่รองรับโมเดลที่มีโครงกระดูก นำโครงกระดูกออกแล้วส่งออกใหม่",
        "Không hỗ trợ mô hình có xương. Hãy bỏ rig rồi xuất lại."],
    "アニメーション付きモデルは未対応です。アニメーションを外して書き出してください": [
        "アニメーション付きモデルは未対応です。アニメーションを外して書き出してください",
        "Animated models are not supported. Remove animations and export again.",
        "不支持带动画的模型。请移除动画后导出。", "不支援帶動畫的模型。請移除動畫後匯出。",
        "애니메이션 모델은 지원하지 않습니다. 애니메이션을 제거하고 내보내세요.",
        "No se admiten modelos animados. Quita las animaciones y vuelve a exportar.",
        "Les modèles animés ne sont pas pris en charge. Retirez les animations et exportez.",
        "Animierte Modelle werden nicht unterstützt. Animationen entfernen und neu exportieren.",
        "Modelos animados não são suportados. Remova as animações e exporte novamente.",
        "I modelli animati non sono supportati. Rimuovi le animazioni ed esporta.",
        "ไม่รองรับโมเดลที่มีแอนิเมชัน นำแอนิเมชันออกแล้วส่งออกใหม่",
        "Không hỗ trợ mô hình có hoạt ảnh. Hãy bỏ hoạt ảnh rồi xuất lại."],
    "圧縮（Dracoなど）されたGLBは未対応です。非圧縮で書き出してください": [
        "圧縮（Dracoなど）されたGLBは未対応です。非圧縮で書き出してください",
        "Compressed GLB (Draco etc.) is not supported. Export uncompressed.",
        "不支持压缩的GLB（如Draco）。请以非压缩格式导出。", "不支援壓縮的GLB（如Draco）。請以非壓縮格式匯出。",
        "압축(Draco 등)된 GLB는 지원하지 않습니다. 비압축으로 내보내세요.",
        "No se admite GLB comprimido (Draco, etc.). Exporta sin compresión.",
        "Les GLB compressés (Draco, etc.) ne sont pas pris en charge. Exportez sans compression.",
        "Komprimiertes GLB (Draco usw.) wird nicht unterstützt. Unkomprimiert exportieren.",
        "GLB comprimido (Draco etc.) não é suportado. Exporte sem compressão.",
        "I GLB compressi (Draco ecc.) non sono supportati. Esporta senza compressione.",
        "ไม่รองรับ GLB ที่บีบอัด (Draco ฯลฯ) ส่งออกแบบไม่บีบอัด",
        "Không hỗ trợ GLB nén (Draco…). Hãy xuất không nén."],
    "外部ファイルを参照するGLBは未対応です。テクスチャを埋め込んで書き出してください": [
        "外部ファイルを参照するGLBは未対応です。テクスチャを埋め込んで書き出してください",
        "GLB that references external files is not supported. Embed the texture.",
        "不支持引用外部文件的GLB。请将贴图嵌入后导出。", "不支援引用外部檔案的GLB。請將貼圖嵌入後匯出。",
        "외부 파일을 참조하는 GLB는 지원하지 않습니다. 텍스처를 포함해 내보내세요.",
        "No se admite GLB que referencia archivos externos. Incorpora la textura.",
        "Les GLB référençant des fichiers externes ne sont pas pris en charge. Intégrez la texture.",
        "GLB mit externen Dateien wird nicht unterstützt. Textur einbetten.",
        "GLB que referencia arquivos externos não é suportado. Incorpore a textura.",
        "I GLB che referenziano file esterni non sono supportati. Incorpora la texture.",
        "ไม่รองรับ GLB ที่อ้างอิงไฟล์ภายนอก ฝังเท็กซ์เจอร์แล้วส่งออก",
        "Không hỗ trợ GLB tham chiếu tệp ngoài. Hãy nhúng ảnh vào tệp."],
    "パーツが複数あるモデルは未対応です。1つに結合して書き出してください": [
        "パーツが複数あるモデルは未対応です。1つに結合して書き出してください",
        "Models with several parts are not supported. Join them into one.",
        "不支持多个部件的模型。请合并为一个后导出。", "不支援多個部件的模型。請合併為一個後匯出。",
        "부품이 여러 개인 모델은 지원하지 않습니다. 하나로 합쳐 내보내세요.",
        "No se admiten modelos con varias piezas. Únelas en una.",
        "Les modèles en plusieurs parties ne sont pas pris en charge. Fusionnez-les.",
        "Modelle aus mehreren Teilen werden nicht unterstützt. Zu einem zusammenführen.",
        "Modelos com várias partes não são suportados. Una-as em uma.",
        "I modelli con più parti non sono supportati. Uniscile in una.",
        "ไม่รองรับโมเดลที่มีหลายชิ้นส่วน รวมเป็นชิ้นเดียวแล้วส่งออก",
        "Không hỗ trợ mô hình nhiều phần. Hãy gộp thành một."],
    "メッシュが複数あるモデルは未対応です。1つに結合して書き出してください": [
        "メッシュが複数あるモデルは未対応です。1つに結合して書き出してください",
        "Models with several meshes are not supported. Join them into one.",
        "不支持多个网格的模型。请合并为一个后导出。", "不支援多個網格的模型。請合併為一個後匯出。",
        "메시가 여러 개인 모델은 지원하지 않습니다. 하나로 합쳐 내보내세요.",
        "No se admiten modelos con varias mallas. Únelas en una.",
        "Les modèles à plusieurs maillages ne sont pas pris en charge. Fusionnez-les.",
        "Modelle mit mehreren Meshes werden nicht unterstützt. Zu einem zusammenführen.",
        "Modelos com várias malhas não são suportados. Una-as em uma.",
        "I modelli con più mesh non sono supportati. Uniscile in una.",
        "ไม่รองรับโมเดลที่มีหลายเมช รวมเป็นชิ้นเดียวแล้วส่งออก",
        "Không hỗ trợ mô hình nhiều lưới. Hãy gộp thành một."],
    "マテリアルが複数あるモデルは未対応です。マテリアルを1つにまとめてください": [
        "マテリアルが複数あるモデルは未対応です。マテリアルを1つにまとめてください",
        "Models with several materials are not supported. Merge them into one.",
        "不支持多个材质的模型。请合并为一个材质。", "不支援多個材質的模型。請合併為一個材質。",
        "머티리얼이 여러 개인 모델은 지원하지 않습니다. 하나로 합치세요.",
        "No se admiten modelos con varios materiales. Únelos en uno.",
        "Les modèles à plusieurs matériaux ne sont pas pris en charge. Fusionnez-les.",
        "Modelle mit mehreren Materialien werden nicht unterstützt. Zu einem zusammenführen.",
        "Modelos com vários materiais não são suportados. Una-os em um.",
        "I modelli con più materiali non sono supportati. Uniscili in uno.",
        "ไม่รองรับโมเดลที่มีหลายวัสดุ รวมเป็นหนึ่งเดียว",
        "Không hỗ trợ mô hình nhiều vật liệu. Hãy gộp thành một."],
    "テクスチャが大きすぎます。2048px以下のPNGにしてください": [
        "テクスチャが大きすぎます。2048px以下のPNGにしてください",
        "The texture is too large. Use a PNG of 2048 px or less.",
        "贴图过大。请使用2048px以下的PNG。", "貼圖過大。請使用2048px以下的PNG。",
        "텍스처가 너무 큽니다. 2048px 이하의 PNG로 하세요.",
        "La textura es demasiado grande. Usa un PNG de 2048 px o menos.",
        "La texture est trop grande. Utilisez un PNG de 2048 px maximum.",
        "Die Textur ist zu groß. PNG mit höchstens 2048 px verwenden.",
        "A textura é grande demais. Use um PNG de até 2048 px.",
        "La texture è troppo grande. Usa un PNG fino a 2048 px.",
        "เท็กซ์เจอร์ใหญ่เกินไป ใช้ PNG ไม่เกิน 2048px",
        "Ảnh quá lớn. Dùng PNG từ 2048px trở xuống."],
    "テクスチャはPNG1枚だけに対応しています。JPEGなどはPNGに変換してください": [
        "テクスチャはPNG1枚だけに対応しています。JPEGなどはPNGに変換してください",
        "Only one PNG texture is supported. Convert JPEG etc. to PNG.",
        "仅支持1张PNG贴图。请将JPEG等转换为PNG。", "僅支援1張PNG貼圖。請將JPEG等轉換為PNG。",
        "PNG 텍스처 1장만 지원합니다. JPEG 등은 PNG로 변환하세요.",
        "Solo se admite una textura PNG. Convierte JPEG etc. a PNG.",
        "Une seule texture PNG est prise en charge. Convertissez les JPEG en PNG.",
        "Nur eine PNG-Textur wird unterstützt. JPEG usw. in PNG umwandeln.",
        "Só uma textura PNG é suportada. Converta JPEG etc. em PNG.",
        "È supportata una sola texture PNG. Converti i JPEG in PNG.",
        "รองรับเท็กซ์เจอร์ PNG 1 รูป แปลง JPEG เป็น PNG",
        "Chỉ hỗ trợ một ảnh PNG. Hãy chuyển JPEG sang PNG."],
    "画像を読み込めません。PNGかJPEGを選んでください": [
        "画像を読み込めません。PNGかJPEGを選んでください", "The image cannot be read. Choose a PNG or JPEG.",
        "无法读取图片。请选择PNG或JPEG。", "無法讀取圖片。請選擇PNG或JPEG。",
        "이미지를 읽을 수 없습니다. PNG나 JPEG를 선택하세요.",
        "No se puede leer la imagen. Elige PNG o JPEG.",
        "L’image est illisible. Choisissez un PNG ou JPEG.",
        "Das Bild ist nicht lesbar. PNG oder JPEG wählen.",
        "Não é possível ler a imagem. Escolha PNG ou JPEG.",
        "Impossibile leggere l’immagine. Scegli PNG o JPEG.",
        "อ่านภาพไม่ได้ เลือก PNG หรือ JPEG", "Không đọc được ảnh. Chọn PNG hoặc JPEG."],
    "ポリゴン数が多すぎます。頂点20万・三角形40万以下にしてください": [
        "ポリゴン数が多すぎます。頂点20万・三角形40万以下にしてください",
        "Too many polygons. Keep it under 200,000 vertices and 400,000 triangles.",
        "多边形过多。请控制在20万顶点、40万三角形以内。", "多邊形過多。請控制在20萬頂點、40萬三角形以內。",
        "폴리곤이 너무 많습니다. 정점 20만·삼각형 40만 이하로 하세요.",
        "Demasiados polígonos. Mantén 200.000 vértices y 400.000 triángulos como máximo.",
        "Trop de polygones. Restez sous 200 000 sommets et 400 000 triangles.",
        "Zu viele Polygone. Höchstens 200.000 Vertices und 400.000 Dreiecke.",
        "Polígonos demais. Mantenha até 200.000 vértices e 400.000 triângulos.",
        "Troppi poligoni. Resta sotto 200.000 vertici e 400.000 triangoli.",
        "โพลีกอนมากเกินไป ใช้ไม่เกิน 200,000 จุดยอด และ 400,000 สามเหลี่ยม",
        "Quá nhiều đa giác. Giữ dưới 200.000 đỉnh và 400.000 tam giác."],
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
