import SwiftUI
import ARKit
import AVFoundation

@main struct BlowMagicApp: App {
    var body: some Scene { WindowGroup { MagicHome() } }
}

private enum HomeRoute:String,Identifiable { case live,ar; var id:String{rawValue} }
struct MagicHome:View {
    @State private var route:HomeRoute?
    @State private var settings=false
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack {Spacer();Button{settings=true}label:{Label("設定",systemImage:"gearshape").padding(8)}.accessibilityLabel("設定")}
                VStack(alignment:.leading,spacing:8){
                    Text("✦  息で、世界に魔法を。").font(.subheadline.bold()).foregroundStyle(.mint)
                    Text("BLOW\nMAGIC!!").font(.system(size:52,weight:.black,design:.rounded)).minimumScaleFactor(0.6).accessibilityLabel("BLOW MAGIC")
                    Text("いつもの景色が、魔法の世界に。").font(.headline)
                }
                mode("LIVE MAGIC",detail:"通常カメラ • 自撮り・相手の顔・6種類の魔法",icon:"camera.fill",color:.teal){route = .live}
                if ARWorldTrackingConfiguration.isSupported {
                    mode("AR MAGIC",detail:"床にドラゴンや恐竜を置いて魔法を放つ",icon:"arkit",color:.indigo){route = .ar}
                } else {
                    Label("この端末はAR非対応です。通常カメラで遊べます。",systemImage:"info.circle").font(.subheadline)
                }
                HStack{Text("🌪️  🫧  🔥  🧊  💧  🌸").font(.title2);Spacer()}
                Text("写真・動画を保存して楽しもう。").font(.subheadline).foregroundStyle(.secondary)
                Text("v0.5.0 • 開発版").font(.caption).foregroundStyle(.secondary)
            }.padding(24).frame(maxWidth:560).frame(maxWidth:.infinity)
        }.background(LinearGradient(colors:[Color(red:0.06,green:0.12,blue:0.23),.black],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea())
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
    var body:some View { ARPlacementScreen(capture:capture,mic:$mic,sensitivity:$sensitivity,backTitle:"〈 ホーム") }
}
struct MagicSettings:View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("magic.mic") private var mic=true
    @AppStorage("magic.sensitivity") private var sensitivity=1.0
    var body:some View{
        NavigationStack {
            Form{
                Section("操作"){
                    Toggle("息検知",isOn:$mic)
                    HStack{Text("感度");Slider(value:$sensitivity,in:0.5...2);Text(sensitivity.formatted(.number.precision(.fractionLength(2)))).monospacedDigit()}
                    Text("マイクを使わない場合は長押しで魔法を放てます。").font(.footnote)
                    Button("操作設定を初期値へ戻す"){mic=true;sensitivity=1}
                }
                Section("遊び方"){
                    Text("通常カメラ：カメラを切り替え、魔法を選択。息を吹くか長押しで発射。")
                    Text("AR：床をタップして配置。人物を狙う場合は顔を選択。調整から大きさ・向きを変更。")
                    Text("撮影：写真または動画ボタン。動画は最大15秒・無音。")
                }
                Section("プライバシー・権限"){
                    Text("カメラとマイクは魔法の表示・息検知に使用します。顔の位置は端末内で処理し、個人を識別するためには使用しません。マイク音声は保存しません。撮影した作品は操作したときだけ保存します。")
                    Button("端末のアプリ設定を開く"){if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}}
                }
                Section("アプリ情報"){Text("BLOW MAGIC!! v0.5.0（開発版）");Text("現在は日本語UIです。")}
            }.navigationTitle("設定").toolbar{ToolbarItem(placement:.confirmationAction){Button("閉じる"){dismiss()}}}
        }.preferredColorScheme(.dark)
    }
}
