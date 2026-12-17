import SwiftUI

/// The one purchase screen. The price shown is the App Store's own (`displayPrice`), so a price
/// change on App Store Connect reaches players without a new build; the ¥300 label is only the
/// fallback while the product loads or when the device is offline.
struct ProScreen: View {
    @ObservedObject private var store = ProStore.shared
    @AppStorage("magic.language") private var language = "ja"
    @Environment(\.dismiss) private var dismiss

    static let privacyURL = URL(string: "https://github.com/signlinkjp/blow-magic/blob/main/docs/privacy.md")!

    private var priceLine: String {
        if let price = store.displayPrice { return "\(price)・\(tr("買い切り"))" }
        return tr("¥300（税込・買い切り）")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if store.isPro { activeCard } else { benefitList }
                    freeNote
                    actionArea
                    smallPrint
                }
                .padding(22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(LinearGradient(colors: [Color(red: 0.06, green: 0.12, blue: 0.23), .black], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("閉じる")) { dismiss() }.accessibilityLabel(tr("閉じる"))
                }
            }
            .navigationTitle("PRO")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .id(language)
        .task {
            store.start()
            await store.loadProduct()
        }
        .onDisappear { store.clearMessage() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BLOW MAGIC!! PRO")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(priceLine)
                .font(.headline)
                .foregroundStyle(.mint)
        }
    }

    private var benefitList: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("PROで解放されるもの")).font(.subheadline.bold()).foregroundStyle(.secondary)
            benefit("🐉", tr("🐉 ドラゴン"), tr("ARでも通常カメラでも、火を吹くドラゴンを召喚できます。"))
            benefit("✨", tr("全6種類の魔法"), tr("泡・炎・花に加えて、風・氷・水が使えます。"))
            benefit("📦", tr("MY MAGIC CREATURE（持ち込み3D）"), tr("手持ちのGLBや画像を読み込み、口から魔法を放たせられます。"))
        }
    }

    private func benefit(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(icon).font(.system(size: 26)).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var freeNote: some View {
        Text(tr("無料版では、恐竜と3種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。"))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var actionArea: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.isPro {
                Text("✓ " + tr("PROは有効です"))
                    .font(.headline)
                    .foregroundStyle(.mint)
            } else {
                Button {
                    Task { await store.purchase() }
                } label: {
                    HStack {
                        Spacer()
                        if store.phase == .purchasing {
                            ProgressView().tint(.black)
                            Text(tr("購入を処理しています…")).font(.headline)
                        } else {
                            Text("\(tr("PROを購入")) — \(priceLine)").font(.headline)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 15)
                    .background(.mint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .disabled(store.phase == .purchasing || store.phase == .loading)
                .accessibilityLabel(tr("PROを購入"))
            }
            Button {
                Task { await store.restore() }
            } label: {
                HStack {
                    Spacer()
                    if store.phase == .loading {
                        ProgressView()
                        Text(tr("購入を確認しています…")).font(.subheadline)
                    } else {
                        Text(tr("購入を復元")).font(.subheadline)
                    }
                    Spacer()
                }
                .padding(.vertical, 12)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(store.phase == .loading || store.phase == .purchasing)
            .accessibilityLabel(tr("購入を復元"))

            statusLine
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch store.phase {
        case .purchased: message("✓ " + tr("購入が完了しました。PROが有効になりました。"), .mint)
        case .restored: message("✓ " + tr("購入を復元しました"), .mint)
        case .nothingToRestore: message(tr("購入が見つかりませんでした"), .orange)
        case .pending: message(tr("購入は承認待ちです。承認されるとPROが有効になります。"), .orange)
        case .failed(let reason): message(reason, .orange)
        default: EmptyView()
        }
    }

    private func message(_ text: String, _ color: Color) -> some View {
        Text(text).font(.footnote).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    private var smallPrint: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("買い切りです。サブスクリプションではありません。"))
            Text(tr("購入はこの端末のApple IDに紐づきます。機種変更のときは「購入を復元」を押してください。"))
            HStack(spacing: 14) {
                Link(tr("プライバシーポリシー"), destination: Self.privacyURL)
                Link(tr("問い合わせ先"), destination: URL(string: "mailto:t.maks.ts@gmail.com")!)
            }
            Text("t.maks.ts@gmail.com").foregroundStyle(.secondary)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
