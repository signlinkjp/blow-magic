import Foundation
import StoreKit

/// StoreKit 2 purchase of the single non-consumable PRO product.
///
/// Only a transaction that StoreKit verified turns PRO on, and the answer is kept in
/// UserDefaults (`magic.proEntitlement`) so the rest of the app — and the pure `EditionPolicy`
/// — can ask without waiting for the network. Launching offline therefore keeps a purchase the
/// user already made; a revoked or refunded purchase clears it on the next refresh.
@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()
    static let productID = "jp.signlink.BlowMagic.pro"
    /// Mirrored in `MagicEditionAccess.verifiedPurchase`.
    static let entitlementKey = "magic.proEntitlement"

    enum Phase: Equatable {
        case idle
        case loading
        case purchasing
        case purchased
        case pending
        case restored
        case nothingToRestore
        case failed(String)
    }

    @Published private(set) var isPro: Bool
    /// The App Store's own price string ("¥300"), so a price change on App Store Connect reaches
    /// the screen without a new build. Falls back to the ¥300 label while it loads.
    @Published private(set) var displayPrice: String?
    @Published private(set) var phase: Phase = .idle

    private var updates: Task<Void, Never>?
    private var started = false

    private init() {
        isPro = UserDefaults.standard.bool(forKey: Self.entitlementKey)
    }

    /// Called from the home screen and again when the purchase screen opens. Idempotent.
    func start() {
        guard !started else { return }
        started = true
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result, transaction.productID == Self.productID {
                    await transaction.finish()
                }
                await self.refresh()
            }
        }
        Task { await refresh() }
    }

    func stop() {
        updates?.cancel()
        updates = nil
        started = false
    }

    /// Re-reads the entitlements this Apple ID actually owns.
    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.productID, transaction.revocationDate == nil { owned = true }
        }
        apply(owned)
        await loadProduct()
    }

    func loadProduct() async {
        do {
            if let product = try await Product.products(for: [Self.productID]).first {
                displayPrice = product.displayPrice
            }
        } catch {
            // The screen keeps the ¥300 fallback; nothing to report to the player yet.
        }
    }

    func purchase() async {
        guard phase != .purchasing else { return }
        phase = .purchasing
        do {
            guard let product = try await Product.products(for: [Self.productID]).first else {
                phase = .failed(tr("商品情報を取得できませんでした。通信環境を確認してください。"))
                return
            }
            displayPrice = product.displayPrice
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    phase = .failed(tr("購入を確認できませんでした。もう一度お試しください。"))
                    return
                }
                apply(true)
                await transaction.finish()
                phase = .purchased
            case .pending:
                phase = .pending
            case .userCancelled:
                phase = .idle
            @unknown default:
                phase = .idle
            }
        } catch {
            phase = .failed(tr("購入を完了できませんでした。通信環境を確認して、もう一度お試しください。"))
        }
    }

    func restore() async {
        guard phase != .loading else { return }
        phase = .loading
        do {
            try await AppStore.sync()
        } catch {
            phase = .failed(tr("購入を確認できませんでした。通信環境を確認して、もう一度お試しください。"))
            return
        }
        await refresh()
        phase = isPro ? .restored : .nothingToRestore
    }

    func clearMessage() { if phase != .purchasing && phase != .loading { phase = .idle } }

    private func apply(_ owned: Bool) {
        isPro = owned
        UserDefaults.standard.set(owned, forKey: Self.entitlementKey)
    }
}
