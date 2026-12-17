#!/usr/bin/env python3
"""No.030: add the PRO purchase strings to the 12-language catalog and rewrite both copies.

The catalog lives in localization/catalog.json and is duplicated verbatim in
ios/BlowMagic/BlowMagicApp.swift and android/.../MainActivity.kt; tests/localization_contract.py
checks that the three agree. This script adds the new keys, renames the version strings from
v0.5.0 to v1.0, and regenerates the Swift/Kotlin catalog blocks from the JSON so the three copies
cannot drift. Running it twice is a no-op for the values.
"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# ja, en, zh-Hans, zh-Hant, ko, es, fr, de, pt, it, th, vi
TABLE = {
    "PRO": ["PRO"] * 12,
    "PROで解放されるもの": [
        "PROで解放されるもの", "What PRO unlocks", "PRO 解锁的内容", "PRO 解鎖的內容",
        "PRO에서 열리는 것", "Lo que desbloquea PRO", "Ce que PRO débloque",
        "Das schaltet PRO frei", "O que o PRO libera", "Cosa sblocca PRO",
        "สิ่งที่ PRO ปลดล็อก", "Những gì PRO mở khóa"],
    "ARでも通常カメラでも、火を吹くドラゴンを召喚できます。": [
        "ARでも通常カメラでも、火を吹くドラゴンを召喚できます。",
        "Summon a fire-breathing dragon in AR or on the live camera.",
        "在AR或普通相机中召唤喷火的龙。",
        "在AR或一般相機中召喚噴火的龍。",
        "AR이나 일반 카메라에서 불을 뿜는 드래곤을 소환할 수 있습니다.",
        "Invoca un dragón que escupe fuego en RA o en la cámara normal.",
        "Invoquez un dragon qui crache du feu en RA ou avec la caméra.",
        "Beschwöre einen feuerspeienden Drachen in AR oder in der Kamera.",
        "Invoque um dragão que cospe fogo em AR ou na câmera normal.",
        "Evoca un drago che sputa fuoco in AR o con la fotocamera.",
        "เรียกมังกรพ่นไฟได้ทั้งใน AR และกล้องปกติ",
        "Triệu hồi rồng phun lửa trong AR hoặc camera thường."],
    "全6種類の魔法": [
        "全6種類の魔法", "All six spells", "全部6种魔法", "全部6種魔法", "마법 6종 전부",
        "Las seis magias", "Les six sorts", "Alle sechs Zauber", "As seis magias",
        "Tutte e sei le magie", "เวททั้ง 6 แบบ", "Cả 6 phép"],
    "泡・炎・花に加えて、風・氷・水が使えます。": [
        "泡・炎・花に加えて、風・氷・水が使えます。",
        "Wind, ice and water join bubble, flame and petals.",
        "除气泡、火焰、花瓣外，还可使用风、冰、水。",
        "除泡泡、火焰、花瓣外，還可使用風、冰、水。",
        "거품·불꽃·꽃잎에 더해 바람·얼음·물을 쓸 수 있습니다.",
        "Además de burbuja, llama y pétalos, usa viento, hielo y agua.",
        "En plus de bulle, flamme et pétales : vent, glace et eau.",
        "Zu Blase, Flamme und Blüten kommen Wind, Eis und Wasser.",
        "Além de bolha, chama e pétalas: vento, gelo e água.",
        "Oltre a bolla, fiamma e petali: vento, ghiaccio e acqua.",
        "นอกจากฟอง เปลวไฟ กลีบดอก ยังใช้ลม น้ำแข็ง และน้ำได้",
        "Ngoài bong bóng, lửa, cánh hoa, có thêm gió, băng và nước."],
    "手持ちのGLBや画像を読み込み、口から魔法を放たせられます。": [
        "手持ちのGLBや画像を読み込み、口から魔法を放たせられます。",
        "Load your own GLB or image and let it cast magic from its mouth.",
        "导入自己的GLB或图片，让它从嘴里放出魔法。",
        "匯入自己的GLB或圖片，讓它從嘴裡放出魔法。",
        "가지고 있는 GLB나 이미지를 불러와 입에서 마법을 쏘게 할 수 있습니다.",
        "Carga tu GLB o imagen y haz que lance magia por la boca.",
        "Chargez votre GLB ou image et faites-lui lancer un sort par la bouche.",
        "Lade dein GLB oder Bild und lass es Magie aus dem Mund schießen.",
        "Carregue seu GLB ou imagem e faça-a lançar magia pela boca.",
        "Carica il tuo GLB o immagine e fallo lanciare magie dalla bocca.",
        "โหลด GLB หรือภาพของคุณ แล้วให้มันพ่นเวทจากปาก",
        "Tải GLB hoặc ảnh của bạn và để nó phun phép từ miệng."],
    "無料版では、恐竜と3種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。": [
        "無料版では、恐竜と3種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。",
        "The free app includes the T-Rex, three spells, the live and AR cameras, and photo and video saving.",
        "免费版包含恐龙、3种魔法、普通/AR相机以及照片和视频保存。",
        "免費版包含恐龍、3種魔法、一般/AR相機以及照片和影片儲存。",
        "무료 버전에는 공룡과 마법 3종, 일반/AR 카메라, 사진·영상 저장이 포함됩니다.",
        "La versión gratis incluye el T-Rex, tres magias, cámara normal y RA, y guardar fotos y vídeos.",
        "La version gratuite comprend le T-Rex, trois sorts, la caméra et la RA, et l’enregistrement des photos et vidéos.",
        "Die kostenlose App enthält den T-Rex, drei Zauber, Kamera und AR sowie Speichern von Fotos und Videos.",
        "A versão grátis inclui o T-Rex, três magias, câmera normal e AR, e salvar fotos e vídeos.",
        "La versione gratuita include il T-Rex, tre magie, fotocamera e AR, e il salvataggio di foto e video.",
        "เวอร์ชันฟรีมีไดโนเสาร์ เวท 3 แบบ กล้องปกติ/AR และการบันทึกภาพและวิดีโอ",
        "Bản miễn phí có khủng long, 3 phép, camera thường/AR và lưu ảnh, video."],
    "PROを購入": [
        "PROを購入", "Buy PRO", "购买 PRO", "購買 PRO", "PRO 구매", "Comprar PRO",
        "Acheter PRO", "PRO kaufen", "Comprar PRO", "Acquista PRO", "ซื้อ PRO", "Mua PRO"],
    "購入を復元": [
        "購入を復元", "Restore purchase", "恢复购买", "恢復購買", "구매 복원",
        "Restaurar compra", "Restaurer l’achat", "Kauf wiederherstellen",
        "Restaurar compra", "Ripristina acquisto", "กู้คืนการซื้อ", "Khôi phục giao dịch"],
    "PROは有効です": [
        "PROは有効です", "PRO is active", "PRO 已启用", "PRO 已啟用",
        "PRO가 활성화되어 있습니다", "PRO está activo", "PRO est actif", "PRO ist aktiv",
        "PRO está ativo", "PRO è attivo", "PRO เปิดใช้งานแล้ว", "PRO đã kích hoạt"],
    "買い切りです。サブスクリプションではありません。": [
        "買い切りです。サブスクリプションではありません。",
        "One-time purchase. Not a subscription.",
        "一次买断，不是订阅。", "一次買斷，不是訂閱。",
        "한 번 구매하는 상품입니다. 구독이 아닙니다.",
        "Compra única. No es una suscripción.",
        "Achat unique. Ce n’est pas un abonnement.",
        "Einmaliger Kauf. Kein Abo.",
        "Compra única. Não é assinatura.",
        "Acquisto una tantum. Non è un abbonamento.",
        "ซื้อครั้งเดียว ไม่ใช่การสมัครสมาชิก",
        "Mua một lần. Không phải gói đăng ký."],
    "購入はこの端末のApple IDに紐づきます。機種変更のときは「購入を復元」を押してください。": [
        "購入はこの端末のApple IDに紐づきます。機種変更のときは「購入を復元」を押してください。",
        "The purchase is tied to the Apple ID on this device. On a new device, tap Restore purchase.",
        "购买与本机的 Apple ID 绑定。换机时请点「恢复购买」。",
        "購買與本機的 Apple ID 綁定。換機時請點「恢復購買」。",
        "구매는 이 기기의 Apple ID에 연결됩니다. 기기를 바꾸면 ‘구매 복원’을 눌러 주세요.",
        "La compra se vincula al Apple ID de este dispositivo. Al cambiar de equipo, pulsa «Restaurar compra».",
        "L’achat est lié à l’Apple ID de cet appareil. Sur un nouvel appareil, touchez « Restaurer l’achat ».",
        "Der Kauf hängt an der Apple ID dieses Geräts. Auf einem neuen Gerät „Kauf wiederherstellen“ tippen.",
        "A compra fica ligada ao Apple ID deste aparelho. Em outro aparelho, toque em «Restaurar compra».",
        "L’acquisto è legato all’Apple ID di questo dispositivo. Su un nuovo dispositivo tocca «Ripristina acquisto».",
        "การซื้อผูกกับ Apple ID ของเครื่องนี้ เมื่อเปลี่ยนเครื่องให้กด «กู้คืนการซื้อ»",
        "Giao dịch gắn với Apple ID của máy này. Khi đổi máy, hãy nhấn «Khôi phục giao dịch»."],
    "購入を復元しました": [
        "購入を復元しました", "Purchase restored", "已恢复购买", "已恢復購買",
        "구매를 복원했습니다", "Compra restaurada", "Achat restauré", "Kauf wiederhergestellt",
        "Compra restaurada", "Acquisto ripristinato", "กู้คืนการซื้อแล้ว", "Đã khôi phục giao dịch"],
    "購入が見つかりませんでした": [
        "購入が見つかりませんでした", "No purchase found", "未找到购买记录", "找不到購買紀錄",
        "구매 내역을 찾지 못했습니다", "No se encontró la compra", "Aucun achat trouvé",
        "Kein Kauf gefunden", "Nenhuma compra encontrada", "Nessun acquisto trovato",
        "ไม่พบการซื้อ", "Không tìm thấy giao dịch"],
    "購入は承認待ちです。承認されるとPROが有効になります。": [
        "購入は承認待ちです。承認されるとPROが有効になります。",
        "The purchase is awaiting approval. PRO turns on once it is approved.",
        "购买正在等待批准。批准后 PRO 生效。", "購買正在等待核准。核准後 PRO 生效。",
        "구매 승인을 기다리는 중입니다. 승인되면 PRO가 활성화됩니다.",
        "La compra espera aprobación. PRO se activará al aprobarse.",
        "L’achat attend une approbation. PRO s’activera dès qu’elle sera donnée.",
        "Der Kauf wartet auf Freigabe. Danach wird PRO aktiv.",
        "A compra aguarda aprovação. O PRO ativa quando for aprovada.",
        "L’acquisto attende approvazione. PRO si attiva dopo l’approvazione.",
        "การซื้อรอการอนุมัติ เมื่ออนุมัติแล้ว PRO จะเปิดใช้งาน",
        "Giao dịch đang chờ phê duyệt. PRO sẽ bật khi được duyệt."],
    "購入が完了しました。PROが有効になりました。": [
        "購入が完了しました。PROが有効になりました。",
        "Purchase complete. PRO is now active.",
        "购买完成，PRO 已生效。", "購買完成，PRO 已生效。",
        "구매가 완료되었습니다. PRO가 활성화되었습니다.",
        "Compra completada. PRO ya está activo.",
        "Achat terminé. PRO est actif.",
        "Kauf abgeschlossen. PRO ist aktiv.",
        "Compra concluída. O PRO está ativo.",
        "Acquisto completato. PRO è attivo.",
        "ซื้อสำเร็จ PRO เปิดใช้งานแล้ว",
        "Đã mua xong. PRO đã kích hoạt."],
    "購入を処理しています…": [
        "購入を処理しています…", "Processing purchase…", "正在处理购买…", "正在處理購買…",
        "구매를 처리하는 중…", "Procesando la compra…", "Traitement de l’achat…",
        "Kauf wird verarbeitet…", "Processando a compra…", "Elaborazione dell’acquisto…",
        "กำลังดำเนินการซื้อ…", "Đang xử lý giao dịch…"],
    "購入を確認しています…": [
        "購入を確認しています…", "Checking your purchases…", "正在确认购买记录…", "正在確認購買紀錄…",
        "구매 내역을 확인하는 중…", "Comprobando tus compras…", "Vérification de vos achats…",
        "Käufe werden geprüft…", "Verificando suas compras…", "Verifica degli acquisti…",
        "กำลังตรวจสอบการซื้อ…", "Đang kiểm tra giao dịch…"],
    "問い合わせ先": [
        "問い合わせ先", "Contact", "联系方式", "聯絡方式", "문의처", "Contacto", "Contact",
        "Kontakt", "Contato", "Contatti", "ติดต่อ", "Liên hệ"],
    "プライバシーポリシー": [
        "プライバシーポリシー", "Privacy policy", "隐私政策", "隱私權政策",
        "개인정보 처리방침", "Política de privacidad", "Politique de confidentialité",
        "Datenschutz", "Política de privacidade", "Informativa sulla privacy",
        "นโยบายความเป็นส่วนตัว", "Chính sách quyền riêng tư"],
    "¥300（税込・買い切り）": [
        "¥300（税込・買い切り）", "¥300 (tax included, one-time)", "¥300（含税・买断）",
        "¥300（含稅・買斷）", "¥300(세금 포함·1회 구매)", "¥300 (impuestos incluidos, pago único)",
        "¥300 (taxes incluses, achat unique)", "¥300 (inkl. Steuern, einmalig)",
        "¥300 (impostos incluídos, compra única)", "¥300 (tasse incluse, una tantum)",
        "¥300 (รวมภาษี ซื้อครั้งเดียว)", "¥300 (đã gồm thuế, mua một lần)"],
    "無料版：恐竜・魔法3種（泡・炎・花）・通常/ARカメラ・写真と動画": [
        "無料版：恐竜・魔法3種（泡・炎・花）・通常/ARカメラ・写真と動画",
        "Free: T-Rex, three spells (bubble, flame, petals), live & AR camera, photos and videos",
        "免费：恐龙、3种魔法（气泡·火焰·花瓣）、普通/AR相机、照片和视频",
        "免費：恐龍、3種魔法（泡泡·火焰·花瓣）、一般/AR相機、照片和影片",
        "무료: 공룡, 마법 3종(거품·불꽃·꽃잎), 일반/AR 카메라, 사진·영상",
        "Gratis: T-Rex, tres magias (burbuja, llama, pétalos), cámara y RA, fotos y vídeos",
        "Gratuit : T-Rex, trois sorts (bulle, flamme, pétales), caméra et RA, photos et vidéos",
        "Kostenlos: T-Rex, drei Zauber (Blase, Flamme, Blüten), Kamera und AR, Fotos und Videos",
        "Grátis: T-Rex, três magias (bolha, chama, pétalas), câmera e AR, fotos e vídeos",
        "Gratis: T-Rex, tre magie (bolla, fiamma, petali), fotocamera e AR, foto e video",
        "ฟรี: ไดโนเสาร์ เวท 3 แบบ (ฟอง เปลวไฟ กลีบดอก) กล้องปกติ/AR ภาพและวิดีโอ",
        "Miễn phí: khủng long, 3 phép (bong bóng, lửa, cánh hoa), camera thường/AR, ảnh và video"],
    "PRO：ドラゴン・全6魔法・MY MAGIC CREATURE": [
        "PRO：ドラゴン・全6魔法・MY MAGIC CREATURE",
        "PRO: dragon, all six spells, MY MAGIC CREATURE",
        "PRO：龙、全部6种魔法、MY MAGIC CREATURE",
        "PRO：龍、全部6種魔法、MY MAGIC CREATURE",
        "PRO: 드래곤, 마법 6종, MY MAGIC CREATURE",
        "PRO: dragón, las seis magias, MY MAGIC CREATURE",
        "PRO : dragon, six sorts, MY MAGIC CREATURE",
        "PRO: Drache, alle sechs Zauber, MY MAGIC CREATURE",
        "PRO: dragão, seis magias, MY MAGIC CREATURE",
        "PRO: drago, sei magie, MY MAGIC CREATURE",
        "PRO: มังกร เวททั้ง 6 และ MY MAGIC CREATURE",
        "PRO: rồng, 6 phép, MY MAGIC CREATURE"],
    "PROについて": [
        "PROについて", "About PRO", "关于 PRO", "關於 PRO", "PRO 안내", "Sobre PRO",
        "À propos de PRO", "Über PRO", "Sobre o PRO", "Informazioni su PRO",
        "เกี่ยวกับ PRO", "Về PRO"],
    "PROで解放する": [
        "PROで解放する", "Unlock with PRO", "用 PRO 解锁", "用 PRO 解鎖", "PRO로 열기",
        "Desbloquear con PRO", "Débloquer avec PRO", "Mit PRO freischalten",
        "Liberar com PRO", "Sblocca con PRO", "ปลดล็อกด้วย PRO", "Mở khóa với PRO"],
    "MY MAGIC CREATUREはPROで使えます。手持ちのGLBや画像を読み込み、口から魔法を放たせられます。": [
        "MY MAGIC CREATUREはPROで使えます。手持ちのGLBや画像を読み込み、口から魔法を放たせられます。",
        "MY MAGIC CREATURE is a PRO feature. Load your own GLB or image and let it cast magic from its mouth.",
        "MY MAGIC CREATURE 是 PRO 功能。可导入自己的GLB或图片，让它从嘴里放出魔法。",
        "MY MAGIC CREATURE 是 PRO 功能。可匯入自己的GLB或圖片，讓它從嘴裡放出魔法。",
        "MY MAGIC CREATURE는 PRO 기능입니다. 가지고 있는 GLB나 이미지를 불러와 입에서 마법을 쏘게 할 수 있습니다.",
        "MY MAGIC CREATURE es una función PRO. Carga tu GLB o imagen y haz que lance magia por la boca.",
        "MY MAGIC CREATURE est une fonction PRO. Chargez votre GLB ou image et faites-lui lancer un sort par la bouche.",
        "MY MAGIC CREATURE ist eine PRO-Funktion. Lade dein GLB oder Bild und lass es Magie aus dem Mund schießen.",
        "MY MAGIC CREATURE é um recurso PRO. Carregue seu GLB ou imagem e faça-a lançar magia pela boca.",
        "MY MAGIC CREATURE è una funzione PRO. Carica il tuo GLB o immagine e fallo lanciare magie dalla bocca.",
        "MY MAGIC CREATURE เป็นฟีเจอร์ PRO โหลด GLB หรือภาพของคุณ แล้วให้มันพ่นเวทจากปาก",
        "MY MAGIC CREATURE là tính năng PRO. Tải GLB hoặc ảnh của bạn và để nó phun phép từ miệng."],
    "商品情報を取得できませんでした。通信環境を確認してください。": [
        "商品情報を取得できませんでした。通信環境を確認してください。",
        "Could not load the product. Check your connection.",
        "无法获取商品信息。请检查网络连接。", "無法取得商品資訊。請檢查網路連線。",
        "상품 정보를 가져오지 못했습니다. 통신 환경을 확인하세요.",
        "No se pudo cargar el producto. Comprueba la conexión.",
        "Impossible de charger le produit. Vérifiez la connexion.",
        "Produkt konnte nicht geladen werden. Prüfe die Verbindung.",
        "Não foi possível carregar o produto. Verifique a conexão.",
        "Impossibile caricare il prodotto. Controlla la connessione.",
        "โหลดข้อมูลสินค้าไม่ได้ กรุณาตรวจสอบการเชื่อมต่อ",
        "Không tải được thông tin sản phẩm. Hãy kiểm tra kết nối."],
    "購入を確認できませんでした。もう一度お試しください。": [
        "購入を確認できませんでした。もう一度お試しください。",
        "The purchase could not be verified. Please try again.",
        "无法确认购买。请再试一次。", "無法確認購買。請再試一次。",
        "구매를 확인하지 못했습니다. 다시 시도해 주세요.",
        "No se pudo verificar la compra. Inténtalo de nuevo.",
        "L’achat n’a pas pu être vérifié. Réessayez.",
        "Der Kauf konnte nicht bestätigt werden. Bitte erneut versuchen.",
        "Não foi possível verificar a compra. Tente novamente.",
        "Impossibile verificare l’acquisto. Riprova.",
        "ตรวจสอบการซื้อไม่สำเร็จ กรุณาลองอีกครั้ง",
        "Không xác minh được giao dịch. Hãy thử lại."],
    "購入を完了できませんでした。通信環境を確認して、もう一度お試しください。": [
        "購入を完了できませんでした。通信環境を確認して、もう一度お試しください。",
        "The purchase did not complete. Check your connection and try again.",
        "购买未能完成。请检查网络后重试。", "購買未能完成。請檢查網路後重試。",
        "구매를 완료하지 못했습니다. 통신 환경을 확인하고 다시 시도해 주세요.",
        "La compra no se completó. Comprueba la conexión e inténtalo de nuevo.",
        "L’achat n’a pas abouti. Vérifiez la connexion et réessayez.",
        "Der Kauf wurde nicht abgeschlossen. Verbindung prüfen und erneut versuchen.",
        "A compra não foi concluída. Verifique a conexão e tente novamente.",
        "L’acquisto non è stato completato. Controlla la connessione e riprova.",
        "การซื้อไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง",
        "Giao dịch chưa hoàn tất. Kiểm tra kết nối và thử lại."],
    "購入を確認できませんでした。通信環境を確認して、もう一度お試しください。": [
        "購入を確認できませんでした。通信環境を確認して、もう一度お試しください。",
        "The purchase could not be checked. Check your connection and try again.",
        "无法确认购买。请检查网络后重试。", "無法確認購買。請檢查網路後重試。",
        "구매를 확인하지 못했습니다. 통신 환경을 확인하고 다시 시도해 주세요.",
        "No se pudo comprobar la compra. Comprueba la conexión e inténtalo de nuevo.",
        "L’achat n’a pas pu être vérifié. Vérifiez la connexion et réessayez.",
        "Der Kauf konnte nicht geprüft werden. Verbindung prüfen und erneut versuchen.",
        "Não foi possível verificar a compra. Verifique a conexão e tente novamente.",
        "Impossibile verificare l’acquisto. Controlla la connessione e riprova.",
        "ตรวจสอบการซื้อไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง",
        "Không kiểm tra được giao dịch. Kiểm tra kết nối và thử lại."],
    "買い切り": [
        "買い切り", "one-time", "买断", "買斷", "1회 구매", "pago único", "achat unique",
        "einmalig", "compra única", "una tantum", "ซื้อครั้งเดียว", "mua một lần"],
    "この機能はPROで解放されます": [
        "この機能はPROで解放されます", "This feature unlocks with PRO", "此功能用 PRO 解锁",
        "此功能用 PRO 解鎖", "이 기능은 PRO에서 열립니다", "Esta función se desbloquea con PRO",
        "Cette fonction se débloque avec PRO", "Diese Funktion schaltet PRO frei",
        "Este recurso é liberado com PRO", "Questa funzione si sblocca con PRO",
        "ฟีเจอร์นี้ปลดล็อกด้วย PRO", "Tính năng này mở khóa với PRO"],
    "Android版のアプリ内課金は準備中です。": [
        "Android版のアプリ内課金は準備中です。", "In-app purchase is not available in the Android build yet.",
        "Android 版的应用内购买正在准备中。", "Android 版的應用程式內購買正在準備中。",
        "Android 버전의 앱 내 구입은 준비 중입니다.", "La compra dentro de la app aún no está disponible en Android.",
        "L’achat intégré n’est pas encore disponible sur Android.",
        "In-App-Kauf ist in der Android-Version noch nicht verfügbar.",
        "A compra no app ainda não está disponível no Android.",
        "L’acquisto in-app non è ancora disponibile su Android.",
        "การซื้อในแอปยังไม่พร้อมใช้งานในเวอร์ชัน Android",
        "Tính năng mua trong ứng dụng chưa có trên bản Android."],
    "クレジット": [
        "クレジット", "Credits", "致谢", "致謝", "크레딧", "Créditos", "Crédits", "Danksagung",
        "Créditos", "Crediti", "เครดิต", "Ghi công"],
    "3DモデルはCC BY 4.0です。テクスチャは1024pxに縮小しています。": [
        "3DモデルはCC BY 4.0です。テクスチャは1024pxに縮小しています。",
        "The 3D models are CC BY 4.0. Textures are resized to 1024px.",
        "3D模型采用 CC BY 4.0 许可，贴图已缩小至1024px。",
        "3D模型採用 CC BY 4.0 授權，貼圖已縮小至1024px。",
        "3D 모델은 CC BY 4.0이며 텍스처는 1024px로 축소했습니다.",
        "Los modelos 3D son CC BY 4.0. Las texturas están reducidas a 1024px.",
        "Les modèles 3D sont sous CC BY 4.0. Les textures sont réduites à 1024 px.",
        "Die 3D-Modelle stehen unter CC BY 4.0. Texturen sind auf 1024 px verkleinert.",
        "Os modelos 3D são CC BY 4.0. As texturas foram reduzidas para 1024px.",
        "I modelli 3D sono CC BY 4.0. Le texture sono ridotte a 1024px.",
        "โมเดล 3D เป็นสัญญาอนุญาต CC BY 4.0 และย่อเท็กซ์เจอร์เหลือ 1024px",
        "Mô hình 3D theo giấy phép CC BY 4.0, họa tiết thu nhỏ còn 1024px."],
    "効果音は本アプリ用に生成したオリジナル音源です。": [
        "効果音は本アプリ用に生成したオリジナル音源です。",
        "The sound effects are original audio generated for this app.",
        "音效是为本应用生成的原创音源。", "音效是為本應用程式生成的原創音源。",
        "효과음은 이 앱을 위해 생성한 오리지널 음원입니다.",
        "Los efectos de sonido son audio original generado para esta app.",
        "Les effets sonores sont des sons originaux générés pour cette app.",
        "Die Soundeffekte sind eigens für diese App erzeugte Originaltöne.",
        "Os efeitos sonoros são áudio original gerado para este app.",
        "Gli effetti sonori sono audio originale generato per questa app.",
        "เอฟเฟกต์เสียงเป็นเสียงต้นฉบับที่สร้างขึ้นสำหรับแอปนี้",
        "Hiệu ứng âm thanh là âm thanh gốc được tạo cho ứng dụng này."],
    "v1.0": ["v1.0"] * 12,
    "BLOW MAGIC!! v1.0": [
        "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0",
        "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0",
        "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0", "BLOW MAGIC!! v1.0"],
    "AR非対応端末は通常カメラで遊べます。\nv1.0": [
        "AR非対応端末は通常カメラで遊べます。\nv1.0",
        "AR is unavailable on this device. Use Live Magic.\nv1.0",
        "此设备不支持AR，请使用普通相机。\nv1.0",
        "此裝置不支援AR，請使用一般相機。\nv1.0",
        "이 기기는 AR을 지원하지 않습니다. 일반 카메라를 이용하세요.\nv1.0",
        "Este dispositivo no admite AR. Usa la cámara normal.\nv1.0",
        "Cet appareil ne prend pas en charge la RA. Utilisez la caméra.\nv1.0",
        "Dieses Gerät unterstützt kein AR. Nutze die Kamera.\nv1.0",
        "Este dispositivo não suporta AR. Use a câmera normal.\nv1.0",
        "Questo dispositivo non supporta AR. Usa la fotocamera.\nv1.0",
        "อุปกรณ์นี้ไม่รองรับ AR ใช้กล้องปกติได้\nv1.0",
        "Thiết bị không hỗ trợ AR. Hãy dùng camera thường.\nv1.0"],
}

# The development-build version strings are replaced by the shipping 1.0 ones.
RENAME = {
    "BLOW MAGIC!! v1.0": "AR MAGIC!! v1.0",
    "v0.5.0 • 開発版": "v1.0",
    "BLOW MAGIC!! v0.5.0（開発版）": "BLOW MAGIC!! v1.0",
    "AR非対応端末は通常カメラで遊べます。\nv0.5.0 • 開発版": "AR非対応端末は通常カメラで遊べます。\nv1.0",
}


def q(text: str) -> str:
    return json.dumps(text, ensure_ascii=False)


def main() -> None:
    catalog_path = ROOT / "localization/catalog.json"
    catalog = json.loads(catalog_path.read_text())
    strings = catalog["strings"]

    for old, new in RENAME.items():
        if old in strings:
            values = strings.pop(old)
            values = [new if v == old else v for v in values]
        else:
            values = TABLE[new].copy()
        strings.setdefault(new, values)
    for key, values in TABLE.items():
        assert len(values) == 12, key
        assert values[0] == key, key
        strings[key] = values
    for key in REMOVE:
        strings.pop(key, None)
    catalog["strings"] = strings
    catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n")

    swift_path = ROOT / "ios/BlowMagic/BlowMagicApp.swift"
    swift = swift_path.read_text()
    marker = "    static let catalog:[String:[String]] = [\n"
    start = swift.index(marker) + len(marker)
    end = swift.index("\n    ]\n", start)
    body = "".join("        " + q(k) + ": [" + ",".join(q(v) for v in vals) + "],\n"
                   for k, vals in strings.items())
    swift = swift[:start] + body + swift[end + 1:]
    swift_path.write_text(swift)

    kotlin_path = ROOT / "android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt"
    kotlin = kotlin_path.read_text()
    kmarker = "    val catalog=mapOf(\n"
    kstart = kotlin.index(kmarker) + len(kmarker)
    kend = kotlin.index("\n    )\n", kstart)
    kbody = "".join("        " + q(k) + " to listOf(" + ",".join(q(v) for v in vals) + "),\n"
                    for k, vals in strings.items())
    kotlin = kotlin[:kstart] + kbody + kotlin[kend + 1:]
    kotlin_path.write_text(kotlin)

    print(f"catalog: {len(strings)} messages; swift and kotlin copies rewritten")



# ---------------------------------------------------------------------------------------------
# No.031: AR MAGIC!! — the rename and the microphone leaving.
#
# The app is no longer BLOW MAGIC!! and no longer listens to the microphone: the spell is cast
# with the on-screen button or, on the front camera, by opening the mouth. The strings that only
# existed to explain the breath are removed, and the ones that used to say 「息を吹く」 now say what
# the button does. This block runs after TABLE so a rerun of the script keeps the catalog honest.
# ---------------------------------------------------------------------------------------------

# Android's unshipped screen still shows the microphone rows, so the keys it reads stay in the
# catalog until the Android port follows this change (the iOS app no longer reads them).
REMOVE = set()
REMOVE.update({
    "息で、世界に魔法を。",
    "✦  息で、世界に魔法を。",
    "✦ 息で、世界に魔法を。",
    "息の強さ",
    "マイクを使わない場合は長押しで魔法を放てます。",
    "マイクを準備中",
    "マイク許可なし・タッチで操作",
    "マイク利用不可・タッチで操作",
    "通常カメラ：カメラを切り替え、魔法を選択。息を吹くか長押しで発射。",
    "カメラとマイクは魔法の表示・息検知に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。マイク音声は保存しません。撮影した作品は操作したときだけ保存します。",
    "息操作では誤反応防止のため息を止めた後に短く鳴ります。長押しでは発射中に鳴ります。",
    "遊び方\n通常カメラ：魔法を選び、息を吹くか長押しで発射。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。",
    "プライバシー・権限\n顔の位置と息は端末内で処理します。顔による個人識別は行いません。音声は保存しません。作品は撮影操作で保存します。",
    "感度 ",
    "感度・追跡設定",
    "感度・追跡設定 ▾",
    "感度・追跡設定 ▴",
})

TABLE.update({
    "✦  カメラに、魔法を。": [
        "✦  カメラに、魔法を。", "✦ Magic in your camera.", "✦ 用相机施展魔法。", "✦ 用相機施展魔法。",
        "✦ 카메라로 마법을.", "✦ Magia en tu cámara.", "✦ La magie dans votre caméra.",
        "✦ Magie in deiner Kamera.", "✦ Magia na sua câmera.", "✦ Magia nella tua fotocamera.",
        "✦ เวทมนตร์ในกล้องของคุณ", "✦ Phép màu trong camera của bạn."],
    "追跡設定": [
        "追跡設定", "Tracking", "追踪设置", "追蹤設定", "추적 설정", "Seguimiento", "Suivi",
        "Tracking", "Rastreamento", "Tracciamento", "การติดตาม", "Theo dõi"],
    "口を開けて発射（インカメラ）": [
        "口を開けて発射（インカメラ）", "Cast by opening your mouth (front camera)",
        "张嘴施法（前置相机）", "張嘴施法（前置相機）", "입을 벌려 발사 (전면 카메라)",
        "Lanzar abriendo la boca (cámara frontal)", "Lancer en ouvrant la bouche (caméra avant)",
        "Mit offenem Mund zaubern (Frontkamera)", "Lançar abrindo a boca (câmera frontal)",
        "Lancia aprendo la bocca (fotocamera frontale)", "ปล่อยเวทด้วยการอ้าปาก (กล้องหน้า)",
        "Tung phép bằng cách mở miệng (camera trước)"],
    "インカメラで口を大きく開けると魔法が発射されます。": [
        "インカメラで口を大きく開けると魔法が発射されます。",
        "On the front camera, open your mouth wide to cast.",
        "使用前置相机时，张大嘴巴即可施法。", "使用前置相機時，張大嘴巴即可施法。",
        "전면 카메라에서 입을 크게 벌리면 마법이 발사됩니다.",
        "En la cámara frontal, abre bien la boca para lanzar magia.",
        "Avec la caméra avant, ouvrez grand la bouche pour lancer un sort.",
        "Öffne vor der Frontkamera den Mund weit, um zu zaubern.",
        "Na câmera frontal, abra bem a boca para lançar magia.",
        "Con la fotocamera frontale, apri bene la bocca per lanciare la magia.",
        "เมื่อใช้กล้องหน้า อ้าปากกว้างเพื่อปล่อยเวทมนตร์",
        "Với camera trước, há miệng rộng để tung phép."],
    "通常カメラ：カメラを切り替え、魔法を選んで「魔法を放つ」を押すと発射。インカメラでは口を大きく開けても発射できます。": [
        "通常カメラ：カメラを切り替え、魔法を選んで「魔法を放つ」を押すと発射。インカメラでは口を大きく開けても発射できます。",
        "Live: switch cameras, pick a spell, then tap Cast. On the front camera you can also open your mouth wide to cast.",
        "普通相机：切换相机、选择魔法后点击「施法」即可发射。前置相机时张大嘴巴也能施法。",
        "一般相機：切換相機、選擇魔法後點擊「施法」即可發射。前置相機時張大嘴巴也能施法。",
        "일반 카메라: 카메라를 바꾸고 마법을 고른 뒤 「마법 발사」를 누르면 발사됩니다. 전면 카메라에서는 입을 크게 벌려도 발사할 수 있습니다.",
        "Cámara: cambia de cámara, elige un hechizo y pulsa «Lanzar». En la cámara frontal también puedes abrir la boca.",
        "Caméra : changez de caméra, choisissez un sort puis touchez « Lancer ». Avec la caméra avant, ouvrez aussi la bouche.",
        "Kamera: Kamera wechseln, Zauber wählen und „Zaubern“ tippen. Vor der Frontkamera kannst du auch den Mund öffnen.",
        "Câmera: troque de câmera, escolha a magia e toque em «Lançar». Na câmera frontal você também pode abrir a boca.",
        "Fotocamera: cambia camera, scegli la magia e tocca «Lancia». Con la fotocamera frontale puoi anche aprire la bocca.",
        "กล้องปกติ: สลับกล้อง เลือกเวทมนตร์ แล้วกด «ปล่อยเวท» กล้องหน้าอ้าปากกว้างก็ปล่อยเวทได้",
        "Camera: đổi camera, chọn phép rồi nhấn «Tung phép». Với camera trước, há miệng rộng cũng tung được phép."],
    "カメラは魔法の表示と顔の位置の検出に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。撮影した作品は操作したときだけ保存します。": [
        "カメラは魔法の表示と顔の位置の検出に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。撮影した作品は操作したときだけ保存します。",
        "The camera shows the magic and finds the face position. Face positions are processed on the device and never used to identify anyone. Captures are saved only when you ask.",
        "相机用于显示魔法和检测人脸位置。人脸位置在设备内处理，不用于身份识别。仅在操作时保存作品。",
        "相機用於顯示魔法和偵測人臉位置。人臉位置在裝置內處理，不用於身分識別。僅在操作時儲存作品。",
        "카메라는 마법 표시와 얼굴 위치 감지에 사용합니다. 얼굴 위치는 기기에서 처리하며 개인 식별에 쓰지 않습니다. 촬영물은 조작했을 때만 저장합니다.",
        "La cámara muestra la magia y detecta la posición del rostro. Se procesa en el dispositivo y nunca se usa para identificar a nadie. Solo se guardan capturas cuando lo pides.",
        "La caméra affiche la magie et détecte la position du visage. Elle est traitée sur l’appareil et ne sert jamais à identifier qui que ce soit. Les captures ne sont enregistrées que sur demande.",
        "Die Kamera zeigt die Magie und erkennt die Gesichtsposition. Sie wird lokal verarbeitet und nie zur Identifizierung genutzt. Aufnahmen werden nur auf Wunsch gespeichert.",
        "A câmera mostra a magia e detecta a posição do rosto. Ela é processada no aparelho e nunca usada para identificar pessoas. Capturas são salvas apenas quando você pede.",
        "La fotocamera mostra la magia e rileva la posizione del volto. Viene elaborata sul dispositivo e non serve mai a identificare qualcuno. Le riprese si salvano solo su richiesta.",
        "กล้องใช้แสดงเวทมนตร์และตรวจจับตำแหน่งใบหน้า ประมวลผลในเครื่อง ไม่ใช้ระบุตัวบุคคล บันทึกผลงานเมื่อสั่งเท่านั้น",
        "Camera hiển thị phép thuật và nhận vị trí khuôn mặt. Vị trí được xử lý trên thiết bị, không dùng để nhận dạng ai. Chỉ lưu ảnh/video khi bạn yêu cầu."],
    "遊び方\n通常カメラ：魔法を選び「魔法を放つ」で発射。インカメラでは口を大きく開けても発射できます。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。": [
        "遊び方\n通常カメラ：魔法を選び「魔法を放つ」で発射。インカメラでは口を大きく開けても発射できます。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。",
        "How to play\nLive: pick a spell and tap Cast. On the front camera you can also open your mouth wide to cast.\nAR: tap the floor to place a creature; tap a face to target it. Change size and direction in Adjust.\nCapture: photo or video, videos are silent, up to 15 seconds.",
        "玩法\n普通相机：选择魔法后点击「施法」发射。前置相机时张大嘴巴也能施法。\nAR：点击地面放置角色，点击人脸选择目标，在调整中修改大小和方向。\n拍摄：照片或视频，视频最长15秒、无声。",
        "玩法\n一般相機：選擇魔法後點擊「施法」發射。前置相機時張大嘴巴也能施法。\nAR：點擊地面放置角色，點擊人臉選擇目標，在調整中修改大小和方向。\n拍攝：照片或影片，影片最長15秒、無聲。",
        "플레이 방법\n일반 카메라: 마법을 고르고 「마법 발사」를 누르세요. 전면 카메라에서는 입을 크게 벌려도 발사됩니다.\nAR: 바닥을 탭해 배치하고 얼굴을 선택하세요. 조정에서 크기와 방향을 바꿀 수 있습니다.\n촬영: 사진 또는 영상. 영상은 최대 15초, 무음입니다.",
        "Cómo jugar\nCámara: elige un hechizo y pulsa «Lanzar». En la cámara frontal también puedes abrir la boca.\nAR: toca el suelo para colocarlo y un rostro para apuntar. Cambia tamaño y dirección en Ajustes.\nCaptura: foto o vídeo. Vídeos sin audio de hasta 15 s.",
        "Comment jouer\nCaméra : choisissez un sort et touchez « Lancer ». Avec la caméra avant, ouvrez aussi la bouche.\nRA : touchez le sol pour placer, un visage pour viser. Taille et direction dans Réglages.\nCapture : photo ou vidéo. Vidéos muettes de 15 s max.",
        "Spielanleitung\nKamera: Zauber wählen und „Zaubern“ tippen. Vor der Frontkamera kannst du auch den Mund öffnen.\nAR: Boden antippen zum Platzieren, Gesicht antippen zum Zielen. Größe und Richtung unter Einstellen.\nAufnahme: Foto oder Video. Videos bis 15 s ohne Ton.",
        "Como jogar\nCâmera: escolha a magia e toque em «Lançar». Na câmera frontal você também pode abrir a boca.\nAR: toque no chão para posicionar e num rosto para mirar. Tamanho e direção em Ajustar.\nCaptura: foto ou vídeo. Vídeos sem som de até 15 s.",
        "Come giocare\nFotocamera: scegli la magia e tocca «Lancia». Con la fotocamera frontale puoi anche aprire la bocca.\nAR: tocca il pavimento per posizionare, un volto per mirare. Dimensioni e direzione in Regola.\nRipresa: foto o video. Video muti fino a 15 s.",
        "วิธีเล่น\nกล้องปกติ: เลือกเวทมนตร์แล้วกด «ปล่อยเวท» กล้องหน้าอ้าปากกว้างก็ปล่อยเวทได้\nAR: แตะพื้นเพื่อวาง แตะใบหน้าเพื่อเล็ง ปรับขนาดและทิศทางได้ในปรับ\nถ่ายภาพหรือวิดีโอ วิดีโอไร้เสียงสูงสุด 15 วินาที",
        "Cách chơi\nCamera: chọn phép rồi nhấn «Tung phép». Với camera trước, há miệng rộng cũng tung được phép.\nAR: chạm sàn để đặt, chạm khuôn mặt để nhắm. Chỉnh kích thước và hướng trong Điều chỉnh.\nChụp: ảnh hoặc video. Video không tiếng, tối đa 15 giây."],
    "プライバシー・権限\n顔の位置は端末内で処理します。顔による個人識別は行いません。作品は撮影操作で保存します。": [
        "プライバシー・権限\n顔の位置は端末内で処理します。顔による個人識別は行いません。作品は撮影操作で保存します。",
        "Privacy & permissions\nFace positions are processed on the device and are never used to identify anyone. Captures are saved only when you ask.",
        "隐私与权限\n人脸位置在设备内处理，不用于身份识别。仅在操作时保存作品。",
        "隱私與權限\n人臉位置在裝置內處理，不用於身分識別。僅在操作時儲存作品。",
        "개인정보 및 권한\n얼굴 위치는 기기에서 처리하며 개인 식별에 쓰지 않습니다. 촬영물은 조작했을 때만 저장합니다.",
        "Privacidad y permisos\nLa posición del rostro se procesa en el dispositivo y nunca se usa para identificar a nadie. Solo se guardan capturas cuando lo pides.",
        "Confidentialité et autorisations\nLa position du visage est traitée sur l’appareil et ne sert jamais à identifier qui que ce soit. Les captures ne sont enregistrées que sur demande.",
        "Datenschutz & Berechtigungen\nDie Gesichtsposition wird lokal verarbeitet und nie zur Identifizierung genutzt. Aufnahmen werden nur auf Wunsch gespeichert.",
        "Privacidade e permissões\nA posição do rosto é processada no aparelho e nunca usada para identificar pessoas. Capturas são salvas apenas quando você pede.",
        "Privacy e permessi\nLa posizione del volto è elaborata sul dispositivo e non serve mai a identificare qualcuno. Le riprese si salvano solo su richiesta.",
        "ความเป็นส่วนตัวและสิทธิ์\nตำแหน่งใบหน้าประมวลผลในเครื่อง ไม่ระบุตัวบุคคล บันทึกผลงานเมื่อสั่งเท่านั้น",
        "Quyền riêng tư và quyền truy cập\nVị trí khuôn mặt được xử lý trên thiết bị, không dùng để nhận dạng ai. Chỉ lưu ảnh/video khi bạn yêu cầu."],
    "配置しました。魔法を放つボタンで発射できます": [
        "配置しました。魔法を放つボタンで発射できます",
        "Placed. Tap the cast button to fire.", "放置完成。点击「施法」即可发射。",
        "放置完成。點擊「施法」即可發射。", "배치 완료. 「마법 발사」 버튼으로 발사할 수 있습니다.",
        "Colocado. Pulsa el botón de lanzar.", "Placé. Touchez le bouton pour lancer.",
        "Platziert. Tippe zum Zaubern auf die Taste.", "Posicionado. Toque no botão para lançar.",
        "Posizionato. Tocca il pulsante per lanciare.", "วางแล้ว กดปุ่มเพื่อปล่อยเวท",
        "Đã đặt. Nhấn nút để tung phép."],
})


if __name__ == "__main__":
    main()
