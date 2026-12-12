import SwiftUI
import ARKit
import AVFoundation

@main struct BlowMagicApp: App {
    var body: some Scene { WindowGroup { MagicHome() } }
}

private enum HomeRoute:String,Identifiable { case live,ar; var id:String{rawValue} }
struct MagicHome:View {
    @AppStorage("magic.language") private var language="ja"
    @AppStorage("magic.previewPro") private var previewPro=true
    @State private var route:HomeRoute?
    @State private var settings=false
    var body:some View {
        #if DEBUG
        // No.022 render lab: only when the app was launched with -creatureLab.
        if CommandLine.arguments.contains("-customTextureLab") {
            CustomTextureLab()
        } else if let lab = CreatureLabScreen.launchConfiguration() {
            CreatureLabScreen(specKey: lab.specKey, fixedJaw: lab.jaw, cameraMode: lab.camera)
        } else if let stage = MagicScreen.launchConfiguration() {
            MagicScreen(initialCreature: stage.kind, forceCast: stage.cast)
        } else {
            homeContent
        }
        #else
        homeContent
        #endif
    }
    private var homeContent:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack {Spacer();Button{settings=true}label:{Label(tr("設定"),systemImage:"gearshape").padding(8)}.accessibilityLabel(tr("設定"))}
                VStack(alignment:.leading,spacing:8){
                    Text(tr("✦  息で、世界に魔法を。")).font(.subheadline.bold()).foregroundStyle(.mint)
                    Text("BLOW\nMAGIC!!").font(.system(size:52,weight:.black,design:.rounded)).minimumScaleFactor(0.6).accessibilityLabel("BLOW MAGIC")
                    Text(tr("いつもの景色が、魔法の世界に。")).font(.headline)
                    Text(MagicEditionAccess.debug && previewPro || MagicEditionAccess.internalBuild ? tr("開発用PROプレビュー"):tr("無料版")).font(.caption.bold()).foregroundStyle(.mint)
                }
                mode("LIVE MAGIC",detail:tr("通常カメラ • 自撮り・相手の顔・6種類の魔法"),icon:"camera.fill",color:.teal){route = .live}
                if ARWorldTrackingConfiguration.isSupported {
                    mode("AR MAGIC",detail:tr("床にドラゴンや恐竜を置いて魔法を放つ"),icon:"arkit",color:.indigo){route = .ar}
                } else {
                    Label(tr("この端末はAR非対応です。通常カメラで遊べます。"),systemImage:"info.circle").font(.subheadline)
                }
                HStack{Text("🌪️  🫧  🔥  🧊  💧  🌸").font(.title2);Spacer()}
                Text(tr("写真・動画を保存して楽しもう。")).font(.subheadline).foregroundStyle(.secondary)
                Text(tr("v0.5.0 • 開発版")).font(.caption).foregroundStyle(.secondary)
            }.padding(24).frame(maxWidth:560).frame(maxWidth:.infinity)
        }.id(language).background(LinearGradient(colors:[Color(red:0.06,green:0.12,blue:0.23),.black],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .fullScreenCover(item:$route){destination in
            switch destination {case .live:MagicScreen();case .ar:DirectARScreen()}
        }
        .sheet(isPresented:$settings){MagicSettings()}
    }
    private func mode(_ name:String,detail:String,icon:String,color:Color,action:@escaping ()->Void)->some View {
        Button(action:action){
            HStack(spacing:14){
                Image(systemName:icon).font(.system(size:30)).frame(width:54,height:54).background(.white.opacity(0.13),in:RoundedRectangle(cornerRadius:15))
                VStack(alignment:.leading,spacing:5){Text(name).font(.title2.bold());Text(detail).font(.subheadline).fixedSize(horizontal:false,vertical:true)}
                Spacer(minLength:4);Image(systemName:"chevron.right")
            }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(color.gradient,in:RoundedRectangle(cornerRadius:22))
        }.buttonStyle(.plain).foregroundStyle(.white)
    }
}
private struct DirectARScreen:View {
    @StateObject private var capture=Capture()
    @AppStorage("magic.mic") private var mic=true
    @AppStorage("magic.sensitivity") private var sensitivity=1.0
    var body:some View { ARPlacementScreen(capture:capture,mic:$mic,sensitivity:$sensitivity,backTitle:tr("〈 ホーム")) }
}
struct MagicSettings:View {
    @AppStorage("magic.language") private var language="ja"
    @AppStorage("magic.previewPro") private var previewPro=true
    @AppStorage("magic.sfx") private var sfx=true
    @AppStorage("magic.volume") private var volume=0.6
    @Environment(\.dismiss) private var dismiss
    @AppStorage("magic.mic") private var mic=true
    @AppStorage("magic.sensitivity") private var sensitivity=1.0
    var body:some View{
        NavigationStack {
            Form{
                Section(tr("言語")){
                    Picker(tr("言語"),selection:$language){ForEach(Array(MagicLanguage.codes.enumerated()),id:\.offset){item in Text(MagicLanguage.names[item.offset]).tag(item.element)}}
                    .pickerStyle(.navigationLink)
                }
                Section("FREE / PRO"){
                    Text(tr("無料版：6種類の魔法・通常カメラ・ドラゴンAR・写真保存"))
                    Text(tr("PRO：無料版の全機能＋恐竜・動画保存"))
                    if MagicEditionAccess.debug {
                        Toggle(tr("開発用PROプレビュー"),isOn:$previewPro)
                        Text(tr("開発用切替です。購入・請求は発生しません。")).font(.footnote)
                    }
                }
                Section(tr("操作")){
                    Toggle(tr("息検知"),isOn:$mic)
                    HStack{Text(tr("感度"));Slider(value:$sensitivity,in:0.5...2);Text(sensitivity.formatted(.number.precision(.fractionLength(2)))).monospacedDigit()}
                    Text(tr("マイクを使わない場合は長押しで魔法を放てます。")).font(.footnote)
                    Toggle(tr("効果音"),isOn:$sfx)
                    HStack{Text(tr("音量"));Slider(value:$volume,in:0...1).disabled(!sfx);Text("\(Int(volume*100))%").monospacedDigit()}
                    Text(tr("息操作では誤反応防止のため息を止めた後に短く鳴ります。長押しでは発射中に鳴ります。")).font(.footnote)
                    Button(tr("操作設定を初期値へ戻す")){mic=true;sensitivity=1;sfx=true;volume=0.6}
                }
                Section(tr("遊び方")){
                    Text(tr("通常カメラ：カメラを切り替え、魔法を選択。息を吹くか長押しで発射。"))
                    Text(tr("AR：床をタップして配置。人物を狙う場合は顔を選択。調整から大きさ・向きを変更。"))
                    Text(tr("撮影：写真または動画ボタン。動画は最大15秒・無音。"))
                }
                Section(tr("プライバシー・権限")){
                    Text(tr("カメラとマイクは魔法の表示・息検知に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。マイク音声は保存しません。撮影した作品は操作したときだけ保存します。"))
                    Button(tr("端末のアプリ設定を開く")){if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}}
                }
                Section(tr("アプリ情報")){Text(tr("BLOW MAGIC!! v0.5.0（開発版）"));Text(MagicLanguage.currentName)}
            }.id(language).navigationTitle(tr("設定")).toolbar{ToolbarItem(placement:.confirmationAction){Button(tr("閉じる")){dismiss()}}}
        }.preferredColorScheme(.dark)
    }
}

// Generated from the common 12-language catalog. Keep simulation enum identifiers unchanged.
enum MagicLanguage {
    static let codes=["ja","en","zh-Hans","zh-Hant","ko","es","fr","de","pt","it","th","vi"]
    static let names=["日本語","English","简体中文","繁體中文","한국어","Español","Français","Deutsch","Português","Italiano","ไทย","Tiếng Việt"]
    static var index:Int { codes.firstIndex(of:UserDefaults.standard.string(forKey:"magic.language") ?? "ja") ?? 0 }
    static var currentName:String {names[index]}
    static let catalog:[String:[String]] = [
        "操作パネルを隠す": ["操作パネルを隠す","Hide controls","隐藏操作面板","隱藏操作面板","조작 패널 숨기기","Ocultar controles","Masquer les commandes","Bedienfeld ausblenden","Ocultar controles","Nascondi comandi","ซ่อนแผงควบคุม","Ẩn bảng điều khiển"],
        "操作パネルを表示": ["操作パネルを表示","Show controls","显示操作面板","顯示操作面板","조작 패널 표시","Mostrar controles","Afficher les commandes","Bedienfeld anzeigen","Mostrar controles","Mostra comandi","แสดงแผงควบคุม","Hiện bảng điều khiển"],
        "無料版": ["無料版","Free","免费版","免費版","무료 버전","Gratis","Gratuit","Kostenlos","Grátis","Gratis","ฟรี","Miễn phí"],
        "開発用PROプレビュー": ["開発用PROプレビュー","Developer PRO preview","开发用PRO预览","開發用PRO預覽","개발용 PRO 미리보기","Vista PRO de desarrollo","Aperçu PRO de développement","PRO-Entwicklungsvorschau","Prévia PRO de desenvolvimento","Anteprima PRO di sviluppo","ตัวอย่าง PRO สำหรับพัฒนา","Xem thử PRO cho phát triển"],
        "無料版：6種類の魔法・通常カメラ・ドラゴンAR・写真保存": ["無料版：6種類の魔法・通常カメラ・ドラゴンAR・写真保存","Free: six spells, live camera, dragon AR and photos","免费：六种魔法、普通相机、龙AR和照片保存","免費：六種魔法、一般相機、龍AR及照片儲存","무료: 마법 6종, 일반 카메라, 드래곤 AR, 사진 저장","Gratis: seis hechizos, cámara, dragón AR y fotos","Gratuit : six sorts, caméra, dragon RA et photos","Kostenlos: sechs Zauber, Kamera, Drachen-AR und Fotos","Grátis: seis magias, câmera, dragão AR e fotos","Gratis: sei magie, fotocamera, drago AR e foto","ฟรี: เวท 6 แบบ กล้องปกติ มังกร AR และภาพถ่าย","Miễn phí: 6 phép, camera, rồng AR và ảnh"],
        "PRO：無料版の全機能＋恐竜・動画保存": ["PRO：無料版の全機能＋恐竜・動画保存","PRO: all free features plus dinosaur and video saving","PRO：全部免费功能＋恐龙和视频保存","PRO：全部免費功能＋恐龍及影片儲存","PRO: 모든 무료 기능과 공룡, 영상 저장","PRO: todo lo gratis más dinosaurio y vídeos","PRO : toutes les fonctions gratuites, dinosaure et vidéos","PRO: alles Kostenlose plus Dino und Videos","PRO: tudo do grátis mais dinossauro e vídeos","PRO: tutte le funzioni gratuite più dinosauro e video","PRO: ทุกฟังก์ชันฟรี พร้อมไดโนเสาร์และบันทึกวิดีโอ","PRO: mọi tính năng miễn phí, thêm khủng long và lưu video"],
        "開発用切替です。購入・請求は発生しません。": ["開発用切替です。購入・請求は発生しません。","Development preview only. No purchase or charge.","仅供开发预览，不会购买或收费。","僅供開發預覽，不會購買或收費。","개발용 전환입니다. 구매나 결제가 발생하지 않습니다.","Solo para desarrollo. Sin compras ni cargos.","Aperçu de développement. Aucun achat ni débit.","Nur Entwicklungsvorschau. Kein Kauf und keine Kosten.","Apenas prévia de desenvolvimento. Sem compra ou cobrança.","Solo anteprima di sviluppo. Nessun acquisto o addebito.","ตัวอย่างสำหรับพัฒนาเท่านั้น ไม่มีการซื้อหรือเรียกเก็บเงิน","Chỉ dùng để thử nghiệm. Không mua hàng hay tính phí."],
        "効果音": ["効果音","Sound effects","音效","音效","효과음","Efectos de sonido","Effets sonores","Soundeffekte","Efeitos sonoros","Effetti sonori","เอฟเฟกต์เสียง","Hiệu ứng âm thanh"],
        "音量": ["音量","Volume","音量","音量","음량","Volumen","Volume","Lautstärke","Volume","Volume","ระดับเสียง","Âm lượng"],
        "息操作では誤反応防止のため息を止めた後に短く鳴ります。長押しでは発射中に鳴ります。": ["息操作では誤反応防止のため息を止めた後に短く鳴ります。長押しでは発射中に鳴ります。","With breath control, a short cue plays after you stop blowing to prevent feedback. Hold to hear sound during casting.","为防止误触发，吹气模式在停止吹气后短暂播放音效。长按时施法中播放。","為防止誤觸發，吹氣模式在停止吹氣後短暫播放音效。長按時施法中播放。","오작동 방지를 위해 숨결 조작은 불기를 멈춘 뒤 짧게 재생됩니다. 길게 누르면 발사 중 재생됩니다.","Con el soplo, un sonido breve suena al dejar de soplar para evitar realimentación. Mantén pulsado para oír el hechizo al lanzarlo.","Avec le souffle, un son bref joue à la fin pour éviter le retour audio. Maintenez le bouton pour entendre le sort en cours.","Bei Atemsteuerung ertönt nach dem Pusten ein kurzer Ton gegen Rückkopplung. Beim Halten ertönt der Zauber sofort.","Com o sopro, um som curto toca ao parar de soprar para evitar retorno. Ao segurar, o som toca durante a magia.","Con il soffio, un suono breve parte alla fine per evitare il ritorno audio. Tenendo premuto, il suono accompagna la magia.","โหมดเป่าจะเล่นเสียงสั้นเมื่อหยุดเป่าเพื่อป้องกันเสียงย้อนกลับ กดค้างเพื่อฟังเสียงขณะปล่อยเวท","Khi điều khiển bằng hơi thổi, âm thanh ngắn phát sau khi ngừng thổi để tránh phản hồi. Nhấn giữ để nghe âm khi tung phép."],
        "設定": ["設定","Settings","设置","設定","설정","Ajustes","Réglages","Einstellungen","Configurações","Impostazioni","การตั้งค่า","Cài đặt"],
        "言語": ["言語","Language","语言","語言","언어","Idioma","Langue","Sprache","Idioma","Lingua","ภาษา","Ngôn ngữ"],
        "操作": ["操作","Controls","操作","操作","조작","Controles","Commandes","Bedienung","Controles","Comandi","การควบคุม","Điều khiển"],
        "遊び方": ["遊び方","How to play","玩法","玩法","플레이 방법","Cómo jugar","Comment jouer","Spielanleitung","Como jogar","Come giocare","วิธีเล่น","Cách chơi"],
        "プライバシー・権限": ["プライバシー・権限","Privacy & permissions","隐私与权限","隱私與權限","개인정보 및 권한","Privacidad y permisos","Confidentialité et autorisations","Datenschutz & Berechtigungen","Privacidade e permissões","Privacy e permessi","ความเป็นส่วนตัวและสิทธิ์","Quyền riêng tư và quyền truy cập"],
        "アプリ情報": ["アプリ情報","About","关于应用","關於應用程式","앱 정보","Acerca de","À propos","Über die App","Sobre","Informazioni","เกี่ยวกับแอป","Giới thiệu"],
        "閉じる": ["閉じる","Close","关闭","關閉","닫기","Cerrar","Fermer","Schließen","Fechar","Chiudi","ปิด","Đóng"],
        "〈 ホーム": ["〈 ホーム","‹ Home","‹ 首页","‹ 首頁","‹ 홈","‹ Inicio","‹ Accueil","‹ Start","‹ Início","‹ Home","‹ หน้าหลัก","‹ Trang chủ"],
        "ホームへ戻る": ["ホームへ戻る","Back to home","返回首页","返回首頁","홈으로","Volver al inicio","Retour à l’accueil","Zur Startseite","Voltar ao início","Torna alla home","กลับหน้าหลัก","Về trang chủ"],
        "通常カメラ": ["通常カメラ","Live camera","普通相机","一般相機","일반 카메라","Cámara normal","Caméra classique","Normale Kamera","Câmera normal","Fotocamera normale","กล้องปกติ","Camera thường"],
        "〈 通常カメラ": ["〈 通常カメラ","‹ Live camera","‹ 普通相机","‹ 一般相機","‹ 일반 카메라","‹ Cámara","‹ Caméra","‹ Kamera","‹ Câmera","‹ Fotocamera","‹ กล้องปกติ","‹ Camera"],
        "息で、世界に魔法を。": ["息で、世界に魔法を。","Bring magic to life with your breath.","用呼吸让世界充满魔法。","用呼吸讓世界充滿魔法。","숨결로 세상에 마법을.","Da vida a la magia con tu aliento.","Donnez vie à la magie par votre souffle.","Erwecke Magie mit deinem Atem.","Dê vida à magia com seu sopro.","Dai vita alla magia con il tuo soffio.","เป่าให้โลกเต็มไปด้วยเวทมนตร์","Thổi hơi để mang phép màu vào cuộc sống."],
        "いつもの景色が、魔法の世界に。": ["いつもの景色が、魔法の世界に。","Turn everyday scenes into a magical world.","让日常景色变成魔法世界。","讓日常景色變成魔法世界。","일상의 풍경이 마법의 세계로.","Convierte tu entorno en un mundo mágico.","Transformez le quotidien en monde magique.","Verwandle deine Umgebung in eine magische Welt.","Transforme seu dia a dia em um mundo mágico.","Trasforma il quotidiano in un mondo magico.","เปลี่ยนภาพรอบตัวให้เป็นโลกเวทมนตร์","Biến cảnh vật thường ngày thành thế giới phép thuật."],
        "通常カメラ • 自撮り・相手の顔・6種類の魔法": ["通常カメラ • 自撮り・相手の顔・6種類の魔法","Live camera • selfies, faces and six spells","普通相机・自拍・人脸・六种魔法","一般相機・自拍・人臉・六種魔法","일반 카메라 · 셀카 · 얼굴 · 마법 6종","Cámara, selfis, rostros y seis hechizos","Caméra, selfies, visages et six sorts","Kamera, Selfies, Gesichter und sechs Zauber","Câmera, selfies, rostos e seis magias","Fotocamera, selfie, volti e sei magie","กล้อง เซลฟี ใบหน้า และเวทมนตร์ 6 แบบ","Camera, selfie, khuôn mặt và 6 phép thuật"],
        "床にドラゴンや恐竜を置いて魔法を放つ": ["床にドラゴンや恐竜を置いて魔法を放つ","Place a dragon or dinosaur on the floor and cast spells.","在地面放置龙或恐龙并施展魔法。","在地面放置龍或恐龍並施展魔法。","바닥에 용이나 공룡을 놓고 마법을 발사하세요.","Coloca un dragón o dinosaurio y lanza hechizos.","Placez un dragon ou un dinosaure et lancez des sorts.","Platziere einen Drachen oder Dino und zaubere.","Posicione um dragão ou dinossauro e lance magias.","Posiziona un drago o dinosauro e lancia magie.","วางมังกรหรือไดโนเสาร์บนพื้นแล้วปล่อยเวทมนตร์","Đặt rồng hoặc khủng long trên sàn và tung phép."],
        "この端末はAR非対応です。通常カメラで遊べます。": ["この端末はAR非対応です。通常カメラで遊べます。","AR is unavailable on this device. Use Live Magic.","此设备不支持AR，请使用普通相机。","此裝置不支援AR，請使用一般相機。","이 기기는 AR을 지원하지 않습니다. 일반 카메라를 이용하세요.","Este dispositivo no admite AR. Usa la cámara normal.","Cet appareil ne prend pas en charge la RA. Utilisez la caméra.","Dieses Gerät unterstützt kein AR. Nutze die Kamera.","Este dispositivo não suporta AR. Use a câmera normal.","Questo dispositivo non supporta AR. Usa la fotocamera.","อุปกรณ์นี้ไม่รองรับ AR ใช้กล้องปกติได้","Thiết bị không hỗ trợ AR. Hãy dùng camera thường."],
        "写真・動画を保存して楽しもう。": ["写真・動画を保存して楽しもう。","Save your magical photos and videos.","保存魔法照片和视频。","儲存魔法照片和影片。","마법 사진과 동영상을 저장하세요.","Guarda tus fotos y vídeos mágicos.","Enregistrez vos photos et vidéos magiques.","Speichere magische Fotos und Videos.","Salve suas fotos e vídeos mágicos.","Salva foto e video magici.","บันทึกภาพและวิดีโอเวทมนตร์","Lưu ảnh và video phép thuật."],
        "開発版": ["開発版","Development build","开发版","開發版","개발 버전","Versión de desarrollo","Version de développement","Entwicklerversion","Versão de desenvolvimento","Versione di sviluppo","รุ่นพัฒนา","Bản phát triển"],
        "息検知": ["息検知","Breath detection","呼吸检测","呼吸偵測","숨결 감지","Detección de soplo","Détection du souffle","Atemerkennung","Detecção de sopro","Rilevamento del soffio","ตรวจจับลมหายใจ","Phát hiện hơi thổi"],
        "感度": ["感度","Sensitivity","灵敏度","靈敏度","감도","Sensibilidad","Sensibilité","Empfindlichkeit","Sensibilidade","Sensibilità","ความไว","Độ nhạy"],
        "息の強さ": ["息の強さ","Breath strength","呼吸强度","呼吸強度","숨결 세기","Fuerza del soplo","Force du souffle","Atemstärke","Força do sopro","Intensità del soffio","ความแรงลม","Cường độ hơi thổi"],
        "マイクを使わない場合は長押しで魔法を放てます。": ["マイクを使わない場合は長押しで魔法を放てます。","Without the mic, hold the cast button to use magic.","不使用麦克风时，长按按钮施法。","不使用麥克風時，長按按鈕施法。","마이크 없이도 버튼을 길게 눌러 마법을 쓸 수 있습니다.","Sin micrófono, mantén pulsado el botón de magia.","Sans micro, maintenez le bouton de magie appuyé.","Ohne Mikrofon: Zaubertaste gedrückt halten.","Sem microfone, mantenha o botão de magia pressionado.","Senza microfono, tieni premuto il pulsante magia.","หากไม่ใช้ไมค์ ให้กดปุ่มเวทมนตร์ค้างไว้","Không dùng mic, hãy giữ nút phép thuật."],
        "操作設定を初期値へ戻す": ["操作設定を初期値へ戻す","Reset controls","重置操作设置","重設操作設定","조작 설정 초기화","Restablecer controles","Réinitialiser les commandes","Bedienung zurücksetzen","Redefinir controles","Ripristina comandi","รีเซ็ตการควบคุม","Đặt lại điều khiển"],
        "通常カメラ：カメラを切り替え、魔法を選択。息を吹くか長押しで発射。": ["通常カメラ：カメラを切り替え、魔法を選択。息を吹くか長押しで発射。","Live: switch cameras, choose a spell, then blow or hold to cast.","普通相机：切换相机，选择魔法，吹气或长按施法。","一般相機：切換相機，選擇魔法，吹氣或長按施法。","일반: 카메라를 바꾸고 마법을 선택한 뒤 불거나 길게 누르세요.","Cámara: elige cámara y hechizo; sopla o mantén pulsado.","Caméra : choisissez la caméra et le sort, soufflez ou maintenez.","Kamera: Kamera und Zauber wählen, pusten oder halten.","Câmera: escolha a câmera e a magia; sopre ou segure.","Fotocamera: scegli camera e magia, soffia o tieni premuto.","กล้องปกติ: สลับกล้อง เลือกเวทมนตร์ เป่าหรือกดค้าง","Camera: chọn camera và phép, thổi hoặc nhấn giữ."],
        "AR：床をタップして配置。人物を狙う場合は顔を選択。調整から大きさ・向きを変更。": ["AR：床をタップして配置。人物を狙う場合は顔を選択。調整から大きさ・向きを変更。","AR: tap the floor to place a creature; tap a face to target it. Adjust size and direction.","AR：点击地面放置角色，点击人脸选择目标，调整大小和方向。","AR：點擊地面放置角色，點擊人臉選擇目標，調整大小和方向。","AR: 바닥을 탭해 배치하고 얼굴을 선택하세요. 크기와 방향을 조절할 수 있습니다.","AR: toca el suelo, selecciona un rostro y ajusta tamaño y dirección.","RA : touchez le sol, sélectionnez un visage et réglez taille et direction.","AR: Boden antippen, Gesicht auswählen, Größe und Richtung anpassen.","AR: toque no chão, selecione um rosto e ajuste tamanho e direção.","AR: tocca il pavimento, scegli un volto e regola dimensioni e direzione.","AR: แตะพื้นเพื่อวางตัวละคร เลือกใบหน้า ปรับขนาดและทิศทาง","AR: chạm sàn để đặt nhân vật, chọn khuôn mặt, chỉnh kích thước và hướng."],
        "撮影：写真または動画ボタン。動画は最大15秒・無音。": ["撮影：写真または動画ボタン。動画は最大15秒・無音。","Capture: use the photo or video button. Videos are silent, up to 15 seconds.","拍摄：使用照片或视频按钮，视频最长15秒，无声。","拍攝：使用照片或影片按鈕，影片最長15秒，無聲。","촬영: 사진 또는 영상 버튼. 영상은 최대 15초, 무음입니다.","Captura: usa foto o vídeo. Vídeos sin audio de hasta 15 s.","Capture : bouton photo ou vidéo. Vidéos muettes de 15 s max.","Aufnahme: Foto- oder Videotaste. Videos bis 15 s ohne Ton.","Captura: use foto ou vídeo. Vídeos sem som de até 15 s.","Ripresa: pulsante foto o video. Video muti fino a 15 s.","ถ่ายภาพหรือวิดีโอด้วยปุ่ม วิดีโอไร้เสียงสูงสุด 15 วินาที","Chụp ảnh hoặc quay video bằng nút. Video tối đa 15 giây, không tiếng."],
        "カメラとマイクは魔法の表示・息検知に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。マイク音声は保存しません。撮影した作品は操作したときだけ保存します。": ["カメラとマイクは魔法の表示・息検知に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。マイク音声は保存しません。撮影した作品は操作したときだけ保存します。","Camera and mic enable magic and breath detection. Face positions are processed on device, not used to identify people. Mic audio is not saved. Captures are saved only when requested.","相机和麦克风用于魔法显示和呼吸检测。人脸位置在设备内处理，不用于身份识别。不保存麦克风声音，仅按操作保存作品。","相機和麥克風用於魔法顯示和呼吸偵測。人臉位置在裝置內處理，不用於身分識別。不儲存麥克風聲音，僅依操作儲存作品。","카메라와 마이크는 마법 및 숨결 감지에 사용됩니다. 얼굴 위치는 기기에서 처리하며 개인 식별에 쓰지 않습니다. 마이크 음성은 저장하지 않고 요청한 촬영물만 저장합니다.","Cámara y micrófono permiten la magia y detectar el soplo. La posición del rostro se procesa en el dispositivo, sin identificar personas. No se guarda audio. Solo se guardan capturas solicitadas.","Caméra et micro servent à la magie et au souffle. Les positions des visages sont traitées sur l’appareil, sans identifier les personnes. Le son du micro n’est pas conservé. Seules les captures demandées sont enregistrées.","Kamera und Mikrofon dienen Magie und Atemerkennung. Gesichtspositionen werden lokal verarbeitet, nicht zur Identifizierung. Mikrofonton wird nicht gespeichert. Aufnahmen nur auf Wunsch.","Câmera e microfone permitem magia e detecção de sopro. Posições dos rostos são processadas no aparelho, sem identificar pessoas. Áudio do microfone não é salvo. Capturas são salvas sob solicitação.","Fotocamera e microfono servono alla magia e al soffio. Le posizioni dei volti sono elaborate sul dispositivo, senza identificare persone. L’audio non viene salvato. Le riprese si salvano su richiesta.","กล้องและไมค์ใช้แสดงเวทมนตร์และตรวจจับลม ตำแหน่งใบหน้าประมวลผลในเครื่อง ไม่ระบุตัวบุคคล ไม่บันทึกเสียงไมค์ บันทึกผลงานเมื่อสั่งเท่านั้น","Camera và mic dùng cho phép thuật và phát hiện hơi thổi. Vị trí khuôn mặt xử lý trên thiết bị, không nhận dạng cá nhân. Không lưu âm mic. Chỉ lưu ảnh/video khi được yêu cầu."],
        "端末のアプリ設定を開く": ["端末のアプリ設定を開く","Open device app settings","打开设备应用设置","開啟裝置應用程式設定","기기 앱 설정 열기","Abrir ajustes de la app","Ouvrir les réglages système","App-Systemeinstellungen öffnen","Abrir ajustes do app","Apri impostazioni dell’app","เปิดการตั้งค่าแอปของเครื่อง","Mở cài đặt ứng dụng"],
        "カメラ切替": ["カメラ切替","Switch camera","切换相机","切換相機","카메라 전환","Cambiar cámara","Changer de caméra","Kamera wechseln","Trocar câmera","Cambia fotocamera","สลับกล้อง","Đổi camera"],
        "感度・追跡設定": ["感度・追跡設定","Sensitivity & tracking","灵敏度与追踪","靈敏度與追蹤","감도 및 추적","Sensibilidad y seguimiento","Sensibilité et suivi","Empfindlichkeit & Tracking","Sensibilidade e rastreamento","Sensibilità e tracciamento","ความไวและการติดตาม","Độ nhạy và theo dõi"],
        "口元自動追跡": ["口元自動追跡","Track mouth","自动追踪嘴部","自動追蹤嘴部","입 추적","Seguir boca","Suivre la bouche","Mund verfolgen","Rastrear boca","Segui bocca","ติดตามปาก","Theo dõi miệng"],
        "相手の顔を自動追跡": ["相手の顔を自動追跡","Track faces","自动追踪人脸","自動追蹤人臉","얼굴 추적","Seguir rostros","Suivre les visages","Gesichter verfolgen","Rastrear rostos","Segui volti","ติดตามใบหน้า","Theo dõi khuôn mặt"],
        "3D合成": ["3D合成","3D overlay","3D合成","3D合成","3D 합성","Capa 3D","Superposition 3D","3D-Einblendung","Sobreposição 3D","Sovrapposizione 3D","ซ้อนภาพ 3D","Ghép 3D"],
        "キャラクター": ["キャラクター","Character","角色","角色","캐릭터","Personaje","Personnage","Figur","Personagem","Personaggio","ตัวละคร","Nhân vật"],
        "🐉 ドラゴン": ["🐉 ドラゴン","🐉 Dragon","🐉 龙","🐉 龍","🐉 용","🐉 Dragón","🐉 Dragon","🐉 Drache","🐉 Dragão","🐉 Drago","🐉 มังกร","🐉 Rồng"],
        "🦖 恐竜": ["🦖 恐竜","🦖 Dinosaur","🦖 恐龙","🦖 恐龍","🦖 공룡","🦖 Dinosaurio","🦖 Dinosaure","🦖 Dino","🦖 Dinossauro","🦖 Dinosauro","🦖 ไดโนเสาร์","🦖 Khủng long"],
        "🌪️ 風": ["🌪️ 風","🌪️ Wind","🌪️ 风","🌪️ 風","🌪️ 바람","🌪️ Viento","🌪️ Vent","🌪️ Wind","🌪️ Vento","🌪️ Vento","🌪️ ลม","🌪️ Gió"],
        "🫧 泡": ["🫧 泡","🫧 Bubbles","🫧 泡泡","🫧 泡泡","🫧 거품","🫧 Burbujas","🫧 Bulles","🫧 Blasen","🫧 Bolhas","🫧 Bolle","🫧 ฟอง","🫧 Bong bóng"],
        "🔥 炎": ["🔥 炎","🔥 Fire","🔥 火焰","🔥 火焰","🔥 불","🔥 Fuego","🔥 Feu","🔥 Feuer","🔥 Fogo","🔥 Fuoco","🔥 ไฟ","🔥 Lửa"],
        "🧊 氷": ["🧊 氷","🧊 Ice","🧊 冰","🧊 冰","🧊 얼음","🧊 Hielo","🧊 Glace","🧊 Eis","🧊 Gelo","🧊 Ghiaccio","🧊 น้ำแข็ง","🧊 Băng"],
        "💧 水": ["💧 水","💧 Water","💧 水","💧 水","💧 물","💧 Agua","💧 Eau","💧 Wasser","💧 Água","💧 Acqua","💧 น้ำ","💧 Nước"],
        "🌸 花": ["🌸 花","🌸 Petals","🌸 花瓣","🌸 花瓣","🌸 꽃잎","🌸 Pétalos","🌸 Pétales","🌸 Blüten","🌸 Pétalas","🌸 Petali","🌸 กลีบดอก","🌸 Cánh hoa"],
        "魔法を放つ（長押し）": ["魔法を放つ（長押し）","Cast (hold)","施法（长按）","施法（長按）","마법 발사 (길게)","Lanzar (mantener)","Lancer (maintenir)","Zaubern (halten)","Lançar (segure)","Lancia (tieni premuto)","ปล่อยเวท (กดค้าง)","Tung phép (giữ)"],
        "画面タッチで手動指定・顔追跡は再ON可能": ["画面タッチで手動指定・顔追跡は再ON可能","Tap to aim manually; tracking can be re-enabled.","点击手动瞄准，可重新开启追踪。","點擊手動瞄準，可重新開啟追蹤。","탭하여 수동 조준, 추적은 다시 켤 수 있습니다.","Toca para apuntar; puedes reactivar el seguimiento.","Touchez pour viser ; le suivi peut être réactivé.","Tippen zum Zielen; Tracking erneut aktivierbar.","Toque para mirar; reative o rastreamento quando quiser.","Tocca per mirare; puoi riattivare il tracciamento.","แตะเพื่อเล็งเอง เปิดติดตามอีกครั้งได้","Chạm để ngắm thủ công; có thể bật lại theo dõi."],
        "写真": ["写真","Photo","照片","照片","사진","Foto","Photo","Foto","Foto","Foto","ภาพถ่าย","Ảnh"],
        "動画": ["動画","Video","视频","影片","영상","Vídeo","Vidéo","Video","Vídeo","Video","วิดีโอ","Video"],
        "録画停止": ["録画停止","Stop","停止录像","停止錄影","녹화 중지","Detener","Arrêter","Stopp","Parar","Stop","หยุดบันทึก","Dừng quay"],
        "調整": ["調整","Adjust","调整","調整","조절","Ajustar","Ajuster","Anpassen","Ajustar","Regola","ปรับ","Điều chỉnh"],
        "人物を狙う": ["人物を狙う","Target a face","瞄准人脸","瞄準人臉","얼굴 조준","Apuntar a rostro","Viser un visage","Gesicht anvisieren","Mirar rosto","Mira al volto","เล็งใบหน้า","Ngắm khuôn mặt"],
        "追跡中": ["追跡中","Tracking","追踪中","追蹤中","추적 중","Siguiendo","Suivi actif","Tracking aktiv","Rastreando","Tracciamento","กำลังติดตาม","Đang theo dõi"],
        "顔をタップして選択": ["顔をタップして選択","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"],
        "自由方向": ["自由方向","Free aim","自由瞄准","自由瞄準","자유 조준","Puntería libre","Visée libre","Freies Zielen","Mira livre","Mira libera","เล็งอิสระ","Ngắm tự do"],
        "サイズ": ["サイズ","Size","大小","大小","크기","Tamaño","Taille","Größe","Tamanho","Dimensioni","ขนาด","Kích thước"],
        "向き": ["向き","Direction","方向","方向","방향","Dirección","Direction","Richtung","Direção","Direzione","ทิศทาง","Hướng"],
        "床をタップして配置": ["床をタップして配置","Tap floor to place","点击地面放置","點擊地面放置","바닥을 탭해 배치","Toca el suelo","Touchez le sol","Boden antippen","Toque no chão","Tocca il pavimento","แตะพื้นเพื่อวาง","Chạm sàn để đặt"],
        "配置を解除": ["配置を解除","Remove creature","移除角色","移除角色","배치 해제","Quitar personaje","Retirer la créature","Figur entfernen","Remover criatura","Rimuovi creatura","นำตัวละครออก","Xóa nhân vật"],
        "最大15秒・無音": ["最大15秒・無音","Up to 15 s · silent","最长15秒・无声","最長15秒・無聲","최대 15초 · 무음","Hasta 15 s · sin audio","15 s max · muet","Max. 15 s · stumm","Até 15 s · sem som","Max 15 s · muto","สูงสุด 15 วิ · ไร้เสียง","Tối đa 15 giây · không tiếng"],
        "床にカメラを向け、ゆっくり動かしてタップ": ["床にカメラを向け、ゆっくり動かしてタップ","Point at the floor, move slowly, then tap.","相机对准地面，缓慢移动后点击。","相機對準地面，緩慢移動後點擊。","바닥을 향해 천천히 움직인 뒤 탭하세요.","Apunta al suelo, mueve despacio y toca.","Visez le sol, bougez lentement puis touchez.","Auf den Boden richten, langsam bewegen und tippen.","Aponte para o chão, mova devagar e toque.","Inquadra il pavimento, muovi lentamente e tocca.","เล็งกล้องที่พื้น เคลื่อนช้า ๆ แล้วแตะ","Hướng camera xuống sàn, di chuyển chậm rồi chạm."],
        "空間を認識中です": ["空間を認識中です","Scanning space…","正在识别空间…","正在辨識空間…","공간 인식 중…","Detectando espacio…","Analyse de l’espace…","Raum wird erfasst…","Detectando espaço…","Rilevamento spazio…","กำลังตรวจจับพื้นที่…","Đang nhận diện không gian…"],
        "顔を認識中です": ["顔を認識中です","Detecting faces…","正在检测人脸…","正在偵測人臉…","얼굴 감지 중…","Detectando rostros…","Détection des visages…","Gesichter werden erkannt…","Detectando rostos…","Rilevamento volti…","กำลังตรวจจับใบหน้า…","Đang phát hiện khuôn mặt…"],
        "人物を選択しました": ["人物を選択しました","Target selected","已选择目标","已選擇目標","대상 선택 완료","Objetivo seleccionado","Cible sélectionnée","Ziel ausgewählt","Alvo selecionado","Bersaglio selezionato","เลือกเป้าหมายแล้ว","Đã chọn mục tiêu"],
        "床を認識できません。ゆっくりカメラを動かしてください": ["床を認識できません。ゆっくりカメラを動かしてください","Floor not found. Move the camera slowly.","未识别地面，请缓慢移动相机。","未辨識地面，請緩慢移動相機。","바닥을 찾지 못했습니다. 카메라를 천천히 움직이세요.","No se detecta el suelo. Mueve la cámara despacio.","Sol non détecté. Déplacez lentement la caméra.","Boden nicht erkannt. Kamera langsam bewegen.","Chão não detectado. Mova a câmera devagar.","Pavimento non rilevato. Muovi lentamente la camera.","ไม่พบพื้น เคลื่อนกล้องช้า ๆ","Không thấy sàn. Di chuyển camera chậm."],
        "配置しました。息を吹くか長押しで魔法を放てます": ["配置しました。息を吹くか長押しで魔法を放てます","Placed! Blow or hold to cast.","放置成功！吹气或长按施法。","放置成功！吹氣或長按施法。","배치 완료! 불거나 길게 눌러 마법을 발사하세요.","¡Colocado! Sopla o mantén pulsado.","Placée ! Soufflez ou maintenez pour lancer.","Platziert! Pusten oder halten.","Posicionado! Sopre ou segure para lançar.","Posizionato! Soffia o tieni premuto.","วางแล้ว เป่าหรือกดค้างเพื่อปล่อยเวท","Đã đặt! Thổi hoặc giữ để tung phép."],
        "ARを開始できません。通常カメラに戻ってください": ["ARを開始できません。通常カメラに戻ってください","AR unavailable. Return and use Live Magic.","无法启动AR，请返回使用普通相机。","無法啟動AR，請返回使用一般相機。","AR을 시작할 수 없습니다. 돌아가서 일반 카메라를 이용하세요.","AR no disponible. Vuelve a la cámara normal.","RA indisponible. Revenez à la caméra.","AR nicht verfügbar. Zur Kamera zurückkehren.","AR indisponível. Volte à câmera normal.","AR non disponibile. Torna alla fotocamera.","เริ่ม AR ไม่ได้ กลับไปใช้กล้องปกติ","Không thể mở AR. Hãy quay lại camera thường."],
        "ARが中断されました": ["ARが中断されました","AR interrupted","AR已中断","AR已中斷","AR 중단됨","AR interrumpida","RA interrompue","AR unterbrochen","AR interrompida","AR interrotta","AR ถูกขัดจังหวะ","AR bị gián đoạn"],
        "床を再認識して配置してください": ["床を再認識して配置してください","Scan the floor and place again.","请重新识别地面并放置。","請重新辨識地面並放置。","바닥을 다시 인식해 배치하세요.","Detecta el suelo y coloca de nuevo.","Analysez le sol et replacez la créature.","Boden erneut erfassen und platzieren.","Detecte o chão e posicione novamente.","Rileva di nuovo il pavimento e posiziona.","สแกนพื้นแล้ววางใหม่","Quét lại sàn và đặt lại."],
        "カメラ準備中": ["カメラ準備中","Preparing camera…","正在准备相机…","正在準備相機…","카메라 준비 중…","Preparando cámara…","Préparation caméra…","Kamera wird vorbereitet…","Preparando câmera…","Preparazione fotocamera…","กำลังเตรียมกล้อง…","Đang chuẩn bị camera…"],
        "マイク準備中": ["マイク準備中","Preparing mic…","正在准备麦克风…","正在準備麥克風…","마이크 준비 중…","Preparando micrófono…","Préparation micro…","Mikrofon wird vorbereitet…","Preparando microfone…","Preparazione microfono…","กำลังเตรียมไมค์…","Đang chuẩn bị mic…"],
        "カメラ切替中": ["カメラ切替中","Switching camera…","正在切换相机…","正在切換相機…","카메라 전환 중…","Cambiando cámara…","Changement de caméra…","Kamerawechsel…","Trocando câmera…","Cambio fotocamera…","กำลังสลับกล้อง…","Đang đổi camera…"],
        "息検知 OFF": ["息検知 OFF","Breath OFF","呼吸检测关闭","呼吸偵測關閉","숨결 감지 꺼짐","Soplo OFF","Souffle OFF","Atem AUS","Sopro OFF","Soffio OFF","ตรวจจับลม ปิด","Hơi thổi TẮT"],
        "息検知 ON": ["息検知 ON","Breath ON","呼吸检测开启","呼吸偵測開啟","숨결 감지 켜짐","Soplo ON","Souffle ON","Atem AN","Sopro ON","Soffio ON","ตรวจจับลม เปิด","Hơi thổi BẬT"],
        "カメラ許可が必要（設定で変更）": ["カメラ許可が必要（設定で変更）","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."],
        "カメラ利用不可": ["カメラ利用不可","Camera unavailable","相机不可用","相機無法使用","카메라 사용 불가","Cámara no disponible","Caméra indisponible","Kamera nicht verfügbar","Câmera indisponível","Fotocamera non disponibile","ใช้กล้องไม่ได้","Camera không khả dụng"],
        "カメラ切替失敗": ["カメラ切替失敗","Camera switch failed","相机切换失败","相機切換失敗","카메라 전환 실패","Error al cambiar cámara","Échec du changement de caméra","Kamerawechsel fehlgeschlagen","Falha ao trocar câmera","Cambio fotocamera fallito","สลับกล้องไม่สำเร็จ","Không thể đổi camera"],
        "マイク許可なし・タッチ操作": ["マイク許可なし・タッチ操作","Mic permission denied · use touch","无麦克风权限・触控操作","無麥克風權限・觸控操作","마이크 권한 없음 · 터치 사용","Sin permiso de micrófono · usa el tacto","Micro non autorisé · utilisez le tactile","Kein Mikrofonzugriff · Touch nutzen","Sem permissão de microfone · use toque","Microfono non autorizzato · usa il tocco","ไม่มีสิทธิ์ไมค์ · ใช้การแตะ","Không có quyền mic · dùng chạm"],
        "マイク利用不可・タッチ操作": ["マイク利用不可・タッチ操作","Mic unavailable · use touch","麦克风不可用・触控操作","麥克風無法使用・觸控操作","마이크 사용 불가 · 터치 사용","Micrófono no disponible · usa el tacto","Micro indisponible · utilisez le tactile","Mikrofon nicht verfügbar · Touch nutzen","Microfone indisponível · use toque","Microfono non disponibile · usa il tocco","ใช้ไมค์ไม่ได้ · ใช้การแตะ","Mic không khả dụng · dùng chạm"],
        "写真を準備中": ["写真を準備中","Preparing photo…","正在准备照片…","正在準備照片…","사진 준비 중…","Preparando foto…","Préparation photo…","Foto wird vorbereitet…","Preparando foto…","Preparazione foto…","กำลังเตรียมภาพ…","Đang chuẩn bị ảnh…"],
        "カメラ映像を取得できません": ["カメラ映像を取得できません","No camera frame available","无法获取相机画面","無法取得相機畫面","카메라 영상 없음","No hay imagen de cámara","Image caméra indisponible","Kein Kamerabild verfügbar","Imagem da câmera indisponível","Immagine fotocamera non disponibile","ไม่พบภาพจากกล้อง","Không có hình ảnh camera"],
        "● 録画中（最大15秒・無音）": ["● 録画中（最大15秒・無音）","● Recording (15 s max, silent)","● 录像中（最长15秒，无声）","● 錄影中（最長15秒，無聲）","● 녹화 중 (최대 15초, 무음)","● Grabando (15 s máx., sin audio)","● Enregistrement (15 s max, muet)","● Aufnahme (max. 15 s, stumm)","● Gravando (15 s máx., sem som)","● Registrazione (max 15 s, muto)","● กำลังบันทึก (สูงสุด 15 วิ ไร้เสียง)","● Đang quay (tối đa 15 giây, không tiếng)"],
        "録画に失敗しました": ["録画に失敗しました","Recording failed","录像失败","錄影失敗","녹화 실패","Error de grabación","Échec de l’enregistrement","Aufnahme fehlgeschlagen","Falha na gravação","Registrazione fallita","บันทึกไม่สำเร็จ","Quay video thất bại"],
        "撮影を中止しました": ["撮影を中止しました","Capture canceled","已取消拍摄","已取消拍攝","촬영 취소됨","Captura cancelada","Capture annulée","Aufnahme abgebrochen","Captura cancelada","Ripresa annullata","ยกเลิกการถ่าย","Đã hủy chụp/quay"],
        "録画できる映像がありません": ["録画できる映像がありません","No video frames captured","没有可录像的画面","沒有可錄影的畫面","녹화된 프레임 없음","No hay fotogramas grabados","Aucune image enregistrée","Keine Videobilder aufgenommen","Nenhum quadro capturado","Nessun fotogramma acquisito","ไม่มีเฟรมวิดีโอ","Không có khung hình video"],
        "動画を保存中": ["動画を保存中","Saving video…","正在保存视频…","正在儲存影片…","영상 저장 중…","Guardando vídeo…","Enregistrement vidéo…","Video wird gespeichert…","Salvando vídeo…","Salvataggio video…","กำลังบันทึกวิดีโอ…","Đang lưu video…"],
        "動画生成に失敗しました": ["動画生成に失敗しました","Video creation failed","视频生成失败","影片產生失敗","영상 생성 실패","Error al crear vídeo","Échec de création vidéo","Videoerstellung fehlgeschlagen","Falha ao criar vídeo","Creazione video fallita","สร้างวิดีโอไม่สำเร็จ","Tạo video thất bại"],
        "写真ライブラリへの追加許可が必要です": ["写真ライブラリへの追加許可が必要です","Allow adding to Photos in settings.","需要允许添加到照片图库。","需要允許加入照片圖庫。","사진 보관함 추가 권한이 필요합니다.","Permite añadir a Fotos en ajustes.","Autorisez l’ajout à Photos.","Hinzufügen zu Fotos erlauben.","Permita adicionar às Fotos.","Consenti aggiunta a Foto.","อนุญาตให้เพิ่มลงในรูปภาพ","Cho phép thêm vào thư viện ảnh."],
        "写真アプリに保存しました": ["写真アプリに保存しました","Saved to Photos","已保存到照片","已儲存至照片","사진 앱에 저장됨","Guardado en Fotos","Enregistré dans Photos","In Fotos gespeichert","Salvo em Fotos","Salvato in Foto","บันทึกลงรูปภาพแล้ว","Đã lưu vào Ảnh"],
        "保存に失敗しました": ["保存に失敗しました","Save failed","保存失败","儲存失敗","저장 실패","Error al guardar","Échec de l’enregistrement","Speichern fehlgeschlagen","Falha ao salvar","Salvataggio fallito","บันทึกไม่สำเร็จ","Lưu thất bại"],
        "写真を保存中": ["写真を保存中","Saving photo…","正在保存照片…","正在儲存照片…","사진 저장 중…","Guardando foto…","Enregistrement photo…","Foto wird gespeichert…","Salvando foto…","Salvataggio foto…","กำลังบันทึกภาพ…","Đang lưu ảnh…"],
        "動画エンコーダー利用不可": ["動画エンコーダー利用不可","Video encoder unavailable","视频编码器不可用","影片編碼器無法使用","영상 인코더 사용 불가","Codificador no disponible","Encodeur vidéo indisponible","Videoencoder nicht verfügbar","Codificador indisponível","Encoder video non disponibile","ตัวเข้ารหัสวิดีโอใช้ไม่ได้","Bộ mã hóa video không khả dụng"],
        "端末に保存しました": ["端末に保存しました","Saved to device","已保存到设备","已儲存至裝置","기기에 저장됨","Guardado en el dispositivo","Enregistré sur l’appareil","Auf Gerät gespeichert","Salvo no dispositivo","Salvato sul dispositivo","บันทึกลงเครื่องแล้ว","Đã lưu vào thiết bị"],
        "保存先を開けません": ["保存先を開けません","Cannot open save location","无法打开保存位置","無法開啟儲存位置","저장 위치를 열 수 없음","No se puede abrir el destino","Destination inaccessible","Speicherort nicht verfügbar","Não foi possível abrir destino","Destinazione non accessibile","เปิดตำแหน่งบันทึกไม่ได้","Không mở được nơi lưu"],
        "保存をキャンセルしました": ["保存をキャンセルしました","Save canceled","已取消保存","已取消儲存","저장 취소됨","Guardado cancelado","Enregistrement annulé","Speichern abgebrochen","Salvamento cancelado","Salvataggio annullato","ยกเลิกการบันทึก","Đã hủy lưu"],
        "選択した場所に保存しました": ["選択した場所に保存しました","Saved to selected location","已保存到所选位置","已儲存至所選位置","선택한 위치에 저장됨","Guardado en el destino elegido","Enregistré à l’emplacement choisi","Am gewählten Ort gespeichert","Salvo no local escolhido","Salvato nella destinazione scelta","บันทึกในตำแหน่งที่เลือกแล้ว","Đã lưu vào vị trí đã chọn"],
        "キャラ": ["キャラ","Character","角色","角色","캐릭터","Personaje","Personnage","Figur","Personagem","Personaggio","ตัวละคร","Nhân vật"],
        "魔法を放つ": ["魔法を放つ","Cast (hold)","施法（长按）","施法（長按）","마법 발사 (길게)","Lanzar (mantener)","Lancer (maintenir)","Zaubern (halten)","Lançar (segure)","Lancia (tieni premuto)","ปล่อยเวท (กดค้าง)","Tung phép (giữ)"],
        "AR空間配置（試作）": ["AR空間配置（試作）","Tap floor to place","点击地面放置","點擊地面放置","바닥을 탭해 배치","Toca el suelo","Touchez le sol","Boden antippen","Toque no chão","Tocca il pavimento","แตะพื้นเพื่อวาง","Chạm sàn để đặt"],
        "顔をタップ": ["顔をタップ","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"],
        "顔の枠を1つタップしてください": ["顔の枠を1つタップしてください","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"],
        "顔の枠をタップして対象を選択": ["顔の枠をタップして対象を選択","Tap a face to select","点击人脸选择","點擊人臉選擇","얼굴을 탭해 선택","Toca un rostro","Touchez un visage","Gesicht antippen","Toque em um rosto","Tocca un volto","แตะใบหน้าเพื่อเลือก","Chạm khuôn mặt để chọn"],
        "人物を追跡中": ["人物を追跡中","Tracking","追踪中","追蹤中","추적 중","Siguiendo","Suivi actif","Tracking aktiv","Rastreando","Tracciamento","กำลังติดตาม","Đang theo dõi"],
        "人物を狙う（顔をタップ）": ["人物を狙う（顔をタップ）","Target a face","瞄准人脸","瞄準人臉","얼굴 조준","Apuntar a rostro","Viser un visage","Gesicht anvisieren","Mirar rosto","Mira al volto","เล็งใบหน้า","Ngắm khuôn mặt"],
        "カメラを準備中": ["カメラを準備中","Preparing camera…","正在准备相机…","正在準備相機…","카메라 준비 중…","Preparando cámara…","Préparation caméra…","Kamera wird vorbereitet…","Preparando câmera…","Preparazione fotocamera…","กำลังเตรียมกล้อง…","Đang chuẩn bị camera…"],
        "マイクを準備中": ["マイクを準備中","Preparing mic…","正在准备麦克风…","正在準備麥克風…","마이크 준비 중…","Preparando micrófono…","Préparation micro…","Mikrofon wird vorbereitet…","Preparando microfone…","Preparazione microfono…","กำลังเตรียมไมค์…","Đang chuẩn bị mic…"],
        "息検知 準備中": ["息検知 準備中","Preparing mic…","正在准备麦克风…","正在準備麥克風…","마이크 준비 중…","Preparando micrófono…","Préparation micro…","Mikrofon wird vorbereitet…","Preparando microfone…","Preparazione microfono…","กำลังเตรียมไมค์…","Đang chuẩn bị mic…"],
        "カメラ許可なし（設定で変更）": ["カメラ許可なし（設定で変更）","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."],
        "カメラ許可が必要です。設定から変更できます。": ["カメラ許可が必要です。設定から変更できます。","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."],
        "カメラ許可が必要です。通常カメラへ戻ってください": ["カメラ許可が必要です。通常カメラへ戻ってください","Camera permission required. Open settings.","需要相机权限，请打开设置。","需要相機權限，請開啟設定。","카메라 권한이 필요합니다. 설정을 여세요.","Permite la cámara en ajustes.","Autorisez la caméra dans les réglages.","Kamerazugriff in Einstellungen erlauben.","Permita a câmera nas configurações.","Consenti la fotocamera nelle impostazioni.","อนุญาตกล้องในการตั้งค่า","Cấp quyền camera trong cài đặt."],
        "マイク許可なし・タッチで操作": ["マイク許可なし・タッチで操作","Mic permission denied · use touch","无麦克风权限・触控操作","無麥克風權限・觸控操作","마이크 권한 없음 · 터치 사용","Sin permiso de micrófono · usa el tacto","Micro non autorisé · utilisez le tactile","Kein Mikrofonzugriff · Touch nutzen","Sem permissão de microfone · use toque","Microfono non autorizzato · usa il tocco","ไม่มีสิทธิ์ไมค์ · ใช้การแตะ","Không có quyền mic · dùng chạm"],
        "マイク利用不可・タッチで操作": ["マイク利用不可・タッチで操作","Mic unavailable · use touch","麦克风不可用・触控操作","麥克風無法使用・觸控操作","마이크 사용 불가 · 터치 사용","Micrófono no disponible · usa el tacto","Micro indisponible · utilisez le tactile","Mikrofon nicht verfügbar · Touch nutzen","Microfone indisponível · use toque","Microfono non disponibile · usa il tocco","ใช้ไมค์ไม่ได้ · ใช้การแตะ","Mic không khả dụng · dùng chạm"],
        "息検知停止・タッチ操作": ["息検知停止・タッチ操作","Mic unavailable · use touch","麦克风不可用・触控操作","麥克風無法使用・觸控操作","마이크 사용 불가 · 터치 사용","Micrófono no disponible · usa el tacto","Micro indisponible · utilisez le tactile","Mikrofon nicht verfügbar · Touch nutzen","Microfone indisponível · use toque","Microfono non disponibile · usa il tocco","ใช้ไมค์ไม่ได้ · ใช้การแตะ","Mic không khả dụng · dùng chạm"],
        "写真保存に失敗しました": ["写真保存に失敗しました","Save failed","保存失败","儲存失敗","저장 실패","Error al guardar","Échec de l’enregistrement","Speichern fehlgeschlagen","Falha ao salvar","Salvataggio fallito","บันทึกไม่สำเร็จ","Lưu thất bại"],
        "AR非対応端末です。通常カメラへ戻ってください": ["AR非対応端末です。通常カメラへ戻ってください","AR is unavailable on this device. Use Live Magic.","此设备不支持AR，请使用普通相机。","此裝置不支援AR，請使用一般相機。","이 기기는 AR을 지원하지 않습니다. 일반 카메라를 이용하세요.","Este dispositivo no admite AR. Usa la cámara normal.","Cet appareil ne prend pas en charge la RA. Utilisez la caméra.","Dieses Gerät unterstützt kein AR. Nutze die Kamera.","Este dispositivo não suporta AR. Use a câmera normal.","Questo dispositivo non supporta AR. Usa la fotocamera.","อุปกรณ์นี้ไม่รองรับ AR ใช้กล้องปกติได้","Thiết bị không hỗ trợ AR. Hãy dùng camera thường."],
        "AR非対応またはカメラ許可がありません。\n戻るボタンで前の画面へ戻ってください。": ["AR非対応またはカメラ許可がありません。\n戻るボタンで前の画面へ戻ってください。","AR unavailable. Return and use Live Magic.","无法启动AR，请返回使用普通相机。","無法啟動AR，請返回使用一般相機。","AR을 시작할 수 없습니다. 돌아가서 일반 카메라를 이용하세요.","AR no disponible. Vuelve a la cámara normal.","RA indisponible. Revenez à la caméra.","AR nicht verfügbar. Zur Kamera zurückkehren.","AR indisponível. Volte à câmera normal.","AR non disponibile. Torna alla fotocamera.","เริ่ม AR ไม่ได้ กลับไปใช้กล้องปกติ","Không thể mở AR. Hãy quay lại camera thường."],
        "AR描画を開始できません。通常カメラへ戻ってください": ["AR描画を開始できません。通常カメラへ戻ってください","AR unavailable. Return and use Live Magic.","无法启动AR，请返回使用普通相机。","無法啟動AR，請返回使用一般相機。","AR을 시작할 수 없습니다. 돌아가서 일반 카메라를 이용하세요.","AR no disponible. Vuelve a la cámara normal.","RA indisponible. Revenez à la caméra.","AR nicht verfügbar. Zur Kamera zurückkehren.","AR indisponível. Volte à câmera normal.","AR non disponibile. Torna alla fotocamera.","เริ่ม AR ไม่ได้ กลับไปใช้กล้องปกติ","Không thể mở AR. Hãy quay lại camera thường."],
        "ARトラッキングエラー。通常カメラに戻ってください": ["ARトラッキングエラー。通常カメラに戻ってください","AR interrupted","AR已中断","AR已中斷","AR 중단됨","AR interrumpida","RA interrompue","AR unterbrochen","AR interrompida","AR interrotta","AR ถูกขัดจังหวะ","AR bị gián đoạn"],
        "✦  息で、世界に魔法を。": ["✦  息で、世界に魔法を。","✦ Bring magic to life with your breath.","✦ 用呼吸让世界充满魔法。","✦ 用呼吸讓世界充滿魔法。","✦ 숨결로 세상에 마법을.","✦ Da vida a la magia con tu aliento.","✦ Donnez vie à la magie par votre souffle.","✦ Erwecke Magie mit deinem Atem.","✦ Dê vida à magia com seu sopro.","✦ Dai vita alla magia con il tuo soffio.","✦ เป่าให้โลกเต็มไปด้วยเวทมนตร์","✦ Thổi hơi để mang phép màu vào cuộc sống."],
        "✦ 息で、世界に魔法を。": ["✦ 息で、世界に魔法を。","✦ Bring magic to life with your breath.","✦ 用呼吸让世界充满魔法。","✦ 用呼吸讓世界充滿魔法。","✦ 숨결로 세상에 마법을.","✦ Da vida a la magia con tu aliento.","✦ Donnez vie à la magie par votre souffle.","✦ Erwecke Magie mit deinem Atem.","✦ Dê vida à magia com seu sopro.","✦ Dai vita alla magia con il tuo soffio.","✦ เป่าให้โลกเต็มไปด้วยเวทมนตร์","✦ Thổi hơi để mang phép màu vào cuộc sống."],
        "⚙ 設定": ["⚙ 設定","⚙ Settings","⚙ 设置","⚙ 設定","⚙ 설정","⚙ Ajustes","⚙ Réglages","⚙ Einstellungen","⚙ Configurações","⚙ Impostazioni","⚙ การตั้งค่า","⚙ Cài đặt"],
        "📷 写真": ["📷 写真","📷 Photo","📷 照片","📷 照片","📷 사진","📷 Foto","📷 Photo","📷 Foto","📷 Foto","📷 Foto","📷 ภาพถ่าย","📷 Ảnh"],
        "● 動画": ["● 動画","● Video","● 视频","● 影片","● 영상","● Vídeo","● Vidéo","● Video","● Vídeo","● Video","● วิดีโอ","● Video"],
        "■ 録画停止": ["■ 録画停止","■ Stop","■ 停止录像","■ 停止錄影","■ 녹화 중지","■ Detener","■ Arrêter","■ Stopp","■ Parar","■ Stop","■ หยุดบันทึก","■ Dừng quay"],
        "感度 ": ["感度 ","Sensitivity ","灵敏度 ","靈敏度 ","감도 ","Sensibilidad ","Sensibilité ","Empfindlichkeit ","Sensibilidade ","Sensibilità ","ความไว ","Độ nhạy "],
        "感度・追跡設定 ▾": ["感度・追跡設定 ▾","Sensitivity & tracking ▾","灵敏度与追踪 ▾","靈敏度與追蹤 ▾","감도 및 추적 ▾","Sensibilidad y seguimiento ▾","Sensibilité et suivi ▾","Empfindlichkeit & Tracking ▾","Sensibilidade e rastreamento ▾","Sensibilità e tracciamento ▾","ความไวและการติดตาม ▾","Độ nhạy và theo dõi ▾"],
        "感度・追跡設定 ▴": ["感度・追跡設定 ▴","Sensitivity & tracking ▴","灵敏度与追踪 ▴","靈敏度與追蹤 ▴","감도 및 추적 ▴","Sensibilidad y seguimiento ▴","Sensibilité et suivi ▴","Empfindlichkeit & Tracking ▴","Sensibilidade e rastreamento ▴","Sensibilità e tracciamento ▴","ความไวและการติดตาม ▴","Độ nhạy và theo dõi ▴"],
        "v0.5.0 • 開発版": ["v0.5.0 • 開発版","v0.5.0 • Development build","v0.5.0 • 开发版","v0.5.0 • 開發版","v0.5.0 • 개발 버전","v0.5.0 • Versión de desarrollo","v0.5.0 • Version de développement","v0.5.0 • Entwicklerversion","v0.5.0 • Versão de desenvolvimento","v0.5.0 • Versione di sviluppo","v0.5.0 • รุ่นพัฒนา","v0.5.0 • Bản phát triển"],
        "BLOW MAGIC!! v0.5.0（開発版）": ["BLOW MAGIC!! v0.5.0（開発版）","BLOW MAGIC!! v0.5.0 • Development build","BLOW MAGIC!! v0.5.0 • 开发版","BLOW MAGIC!! v0.5.0 • 開發版","BLOW MAGIC!! v0.5.0 • 개발 버전","BLOW MAGIC!! v0.5.0 • Versión de desarrollo","BLOW MAGIC!! v0.5.0 • Version de développement","BLOW MAGIC!! v0.5.0 • Entwicklerversion","BLOW MAGIC!! v0.5.0 • Versão de desenvolvimento","BLOW MAGIC!! v0.5.0 • Versione di sviluppo","BLOW MAGIC!! v0.5.0 • รุ่นพัฒนา","BLOW MAGIC!! v0.5.0 • Bản phát triển"],
        "📷 LIVE MAGIC\n通常カメラ・自撮り・魔法": ["📷 LIVE MAGIC\n通常カメラ・自撮り・魔法","📷 LIVE MAGIC\nLive camera • selfies, faces and six spells","📷 LIVE MAGIC\n普通相机・自拍・人脸・六种魔法","📷 LIVE MAGIC\n一般相機・自拍・人臉・六種魔法","📷 LIVE MAGIC\n일반 카메라 · 셀카 · 얼굴 · 마법 6종","📷 LIVE MAGIC\nCámara, selfis, rostros y seis hechizos","📷 LIVE MAGIC\nCaméra, selfies, visages et six sorts","📷 LIVE MAGIC\nKamera, Selfies, Gesichter und sechs Zauber","📷 LIVE MAGIC\nCâmera, selfies, rostos e seis magias","📷 LIVE MAGIC\nFotocamera, selfie, volti e sei magie","📷 LIVE MAGIC\nกล้อง เซลฟี ใบหน้า และเวทมนตร์ 6 แบบ","📷 LIVE MAGIC\nCamera, selfie, khuôn mặt và 6 phép thuật"],
        "🐉 AR MAGIC\n現実空間にドラゴン・恐竜を配置": ["🐉 AR MAGIC\n現実空間にドラゴン・恐竜を配置","🐉 AR MAGIC\nPlace a dragon or dinosaur on the floor and cast spells.","🐉 AR MAGIC\n在地面放置龙或恐龙并施展魔法。","🐉 AR MAGIC\n在地面放置龍或恐龍並施展魔法。","🐉 AR MAGIC\n바닥에 용이나 공룡을 놓고 마법을 발사하세요.","🐉 AR MAGIC\nColoca un dragón o dinosaurio y lanza hechizos.","🐉 AR MAGIC\nPlacez un dragon ou un dinosaure et lancez des sorts.","🐉 AR MAGIC\nPlatziere einen Drachen oder Dino und zaubere.","🐉 AR MAGIC\nPosicione um dragão ou dinossauro e lance magias.","🐉 AR MAGIC\nPosiziona un drago o dinosauro e lancia magie.","🐉 AR MAGIC\nวางมังกรหรือไดโนเสาร์บนพื้นแล้วปล่อยเวทมนตร์","🐉 AR MAGIC\nĐặt rồng hoặc khủng long trên sàn và tung phép."],
        "AR非対応端末は通常カメラで遊べます。\nv0.5.0 • 開発版": ["AR非対応端末は通常カメラで遊べます。\nv0.5.0 • 開発版","AR is unavailable on this device. Use Live Magic.\nv0.5.0 • Development build","此设备不支持AR，请使用普通相机。\nv0.5.0 • 开发版","此裝置不支援AR，請使用一般相機。\nv0.5.0 • 開發版","이 기기는 AR을 지원하지 않습니다. 일반 카메라를 이용하세요.\nv0.5.0 • 개발 버전","Este dispositivo no admite AR. Usa la cámara normal.\nv0.5.0 • Versión de desarrollo","Cet appareil ne prend pas en charge la RA. Utilisez la caméra.\nv0.5.0 • Version de développement","Dieses Gerät unterstützt kein AR. Nutze die Kamera.\nv0.5.0 • Entwicklerversion","Este dispositivo não suporta AR. Use a câmera normal.\nv0.5.0 • Versão de desenvolvimento","Questo dispositivo non supporta AR. Usa la fotocamera.\nv0.5.0 • Versione di sviluppo","อุปกรณ์นี้ไม่รองรับ AR ใช้กล้องปกติได้\nv0.5.0 • รุ่นพัฒนา","Thiết bị không hỗ trợ AR. Hãy dùng camera thường.\nv0.5.0 • Bản phát triển"],
        "遊び方\n通常カメラ：魔法を選び、息を吹くか長押しで発射。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。": ["遊び方\n通常カメラ：魔法を選び、息を吹くか長押しで発射。\nAR：床をタップして配置。人物を狙うときは顔を選択。調整からサイズ・向きを変更。\n動画は最大15秒・無音。","How to play\nLive: switch cameras, choose a spell, then blow or hold to cast.\nAR: tap the floor to place a creature; tap a face to target it. Adjust size and direction.\nCapture: use the photo or video button. Videos are silent, up to 15 seconds.","玩法\n普通相机：切换相机，选择魔法，吹气或长按施法。\nAR：点击地面放置角色，点击人脸选择目标，调整大小和方向。\n拍摄：使用照片或视频按钮，视频最长15秒，无声。","玩法\n一般相機：切換相機，選擇魔法，吹氣或長按施法。\nAR：點擊地面放置角色，點擊人臉選擇目標，調整大小和方向。\n拍攝：使用照片或影片按鈕，影片最長15秒，無聲。","플레이 방법\n일반: 카메라를 바꾸고 마법을 선택한 뒤 불거나 길게 누르세요.\nAR: 바닥을 탭해 배치하고 얼굴을 선택하세요. 크기와 방향을 조절할 수 있습니다.\n촬영: 사진 또는 영상 버튼. 영상은 최대 15초, 무음입니다.","Cómo jugar\nCámara: elige cámara y hechizo; sopla o mantén pulsado.\nAR: toca el suelo, selecciona un rostro y ajusta tamaño y dirección.\nCaptura: usa foto o vídeo. Vídeos sin audio de hasta 15 s.","Comment jouer\nCaméra : choisissez la caméra et le sort, soufflez ou maintenez.\nRA : touchez le sol, sélectionnez un visage et réglez taille et direction.\nCapture : bouton photo ou vidéo. Vidéos muettes de 15 s max.","Spielanleitung\nKamera: Kamera und Zauber wählen, pusten oder halten.\nAR: Boden antippen, Gesicht auswählen, Größe und Richtung anpassen.\nAufnahme: Foto- oder Videotaste. Videos bis 15 s ohne Ton.","Como jogar\nCâmera: escolha a câmera e a magia; sopre ou segure.\nAR: toque no chão, selecione um rosto e ajuste tamanho e direção.\nCaptura: use foto ou vídeo. Vídeos sem som de até 15 s.","Come giocare\nFotocamera: scegli camera e magia, soffia o tieni premuto.\nAR: tocca il pavimento, scegli un volto e regola dimensioni e direzione.\nRipresa: pulsante foto o video. Video muti fino a 15 s.","วิธีเล่น\nกล้องปกติ: สลับกล้อง เลือกเวทมนตร์ เป่าหรือกดค้าง\nAR: แตะพื้นเพื่อวางตัวละคร เลือกใบหน้า ปรับขนาดและทิศทาง\nถ่ายภาพหรือวิดีโอด้วยปุ่ม วิดีโอไร้เสียงสูงสุด 15 วินาที","Cách chơi\nCamera: chọn camera và phép, thổi hoặc nhấn giữ.\nAR: chạm sàn để đặt nhân vật, chọn khuôn mặt, chỉnh kích thước và hướng.\nChụp ảnh hoặc quay video bằng nút. Video tối đa 15 giây, không tiếng."],
        "プライバシー・権限\n顔の位置と息は端末内で処理します。顔による個人識別は行いません。音声は保存しません。作品は撮影操作で保存します。": ["プライバシー・権限\n顔の位置と息は端末内で処理します。顔による個人識別は行いません。音声は保存しません。作品は撮影操作で保存します。","Privacy & permissions\nCamera and mic enable magic and breath detection. Face positions are processed on device, not used to identify people. Mic audio is not saved. Captures are saved only when requested.","隐私与权限\n相机和麦克风用于魔法显示和呼吸检测。人脸位置在设备内处理，不用于身份识别。不保存麦克风声音，仅按操作保存作品。","隱私與權限\n相機和麥克風用於魔法顯示和呼吸偵測。人臉位置在裝置內處理，不用於身分識別。不儲存麥克風聲音，僅依操作儲存作品。","개인정보 및 권한\n카메라와 마이크는 마법 및 숨결 감지에 사용됩니다. 얼굴 위치는 기기에서 처리하며 개인 식별에 쓰지 않습니다. 마이크 음성은 저장하지 않고 요청한 촬영물만 저장합니다.","Privacidad y permisos\nCámara y micrófono permiten la magia y detectar el soplo. La posición del rostro se procesa en el dispositivo, sin identificar personas. No se guarda audio. Solo se guardan capturas solicitadas.","Confidentialité et autorisations\nCaméra et micro servent à la magie et au souffle. Les positions des visages sont traitées sur l’appareil, sans identifier les personnes. Le son du micro n’est pas conservé. Seules les captures demandées sont enregistrées.","Datenschutz & Berechtigungen\nKamera und Mikrofon dienen Magie und Atemerkennung. Gesichtspositionen werden lokal verarbeitet, nicht zur Identifizierung. Mikrofonton wird nicht gespeichert. Aufnahmen nur auf Wunsch.","Privacidade e permissões\nCâmera e microfone permitem magia e detecção de sopro. Posições dos rostos são processadas no aparelho, sem identificar pessoas. Áudio do microfone não é salvo. Capturas são salvas sob solicitação.","Privacy e permessi\nFotocamera e microfono servono alla magia e al soffio. Le posizioni dei volti sono elaborate sul dispositivo, senza identificare persone. L’audio non viene salvato. Le riprese si salvano su richiesta.","ความเป็นส่วนตัวและสิทธิ์\nกล้องและไมค์ใช้แสดงเวทมนตร์และตรวจจับลม ตำแหน่งใบหน้าประมวลผลในเครื่อง ไม่ระบุตัวบุคคล ไม่บันทึกเสียงไมค์ บันทึกผลงานเมื่อสั่งเท่านั้น","Quyền riêng tư và quyền truy cập\nCamera và mic dùng cho phép thuật và phát hiện hơi thổi. Vị trí khuôn mặt xử lý trên thiết bị, không nhận dạng cá nhân. Không lưu âm mic. Chỉ lưu ảnh/video khi được yêu cầu."],
        "炎の大きさ": ["炎の大きさ","Flame size","火焰大小","火焰大小","불꽃 크기","Tamaño de llama","Taille de la flamme","Flammengröße","Tamanho da chama","Dimensione fiamma","ขนาดเปลวไฟ","Cỡ lửa"],
        "小": ["小","Small","小","小","작게","Pequeña","Petite","Klein","Pequena","Piccola","เล็ก","Nhỏ"],
        "標準": ["標準","Standard","标准","標準","표준","Estándar","Standard","Standard","Padrão","Standard","มาตรฐาน","Tiêu chuẩn"],
        "大": ["大","Large","大","大","크게","Grande","Grande","Groß","Grande","Grande","ใหญ่","Lớn"],
    ]
}
func tr(_ source:String)->String {MagicLanguage.catalog[source]?[MagicLanguage.index] ?? source}
