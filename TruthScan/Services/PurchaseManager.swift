import Foundation
import os
import StoreKit

/// StoreKit 2 を用いた買い切りプレミアムプラン（広告非表示＋全パック解放）管理マネージャー
@MainActor
final class PurchaseManager: ObservableObject {
    static let shared = PurchaseManager()

    /// App Store Connect に登録する非消耗型アプリ内課金の商品ID
    static let premiumProductID = "com.truthscan.liedetector.premium"

    @Published private(set) var isPremium: Bool = false
    @Published private(set) var premiumProduct: Product?
    @Published private(set) var isLoading: Bool = false
    @Published var statusMessage: String?
    @Published var errorMessage: String?

    private let logger = Logger(subsystem: "com.truthscan.liedetector", category: "PurchaseManager")
    private let defaults: UserDefaults
    private let cachedPremiumKey = "truthscan.isPremiumPurchased"
    private var updatesTask: Task<Void, Never>?
    private var hasStarted = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isPremium = defaults.bool(forKey: cachedPremiumKey)
    }

    deinit {
        updatesTask?.cancel()
    }

    /// 起動時の初期化（トランザクション監視開始・権利再確認・商品情報取得）
    func start() async {
        guard !hasStarted else { return }
        hasStarted = true

        listenForTransactions()
        await refreshEntitlements()
        await loadProducts()
    }

    /// App Store から商品情報を読み込む
    func loadProducts() async {
        do {
            let products = try await Product.products(for: [Self.premiumProductID])
            premiumProduct = products.first
            if premiumProduct == nil {
                logger.warning("プレミアム商品が StoreKit から取得できませんでした: \(Self.premiumProductID, privacy: .public)")
            }
        } catch {
            logger.error("StoreKit 商品取得エラー: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// プレミアムプランを購入する
    func purchasePremium() async {
        errorMessage = nil
        statusMessage = nil

        if premiumProduct == nil {
            await loadProducts()
        }

        guard let product = premiumProduct else {
            errorMessage = String(localized: "premium.error.product_unavailable")
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try verifyTransaction(verification)
                await transaction.finish()
                setPremium(true)
                statusMessage = String(localized: "premium.status.purchased")
                logger.info("プレミアム購入完了: \(transaction.productID, privacy: .public)")

            case .userCancelled:
                logger.info("ユーザーが購入をキャンセルしました")

            case .pending:
                statusMessage = String(localized: "premium.status.pending")
                logger.info("プレミアム購入が承認待ち（Ask to Buy等）になりました")

            @unknown default:
                logger.warning("未知の購入結果が返されました")
            }
        } catch {
            logger.error("プレミアム購入エラー: \(error.localizedDescription, privacy: .public)")
            errorMessage = String(localized: "premium.error.purchase_failed")
        }
    }

    /// 過去の購入を復元する（App Review 必須要件）
    func restorePurchases() async {
        errorMessage = nil
        statusMessage = nil
        isLoading = true
        defer { isLoading = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if isPremium {
                statusMessage = String(localized: "premium.status.restored")
            } else {
                statusMessage = String(localized: "premium.status.nothing_to_restore")
            }
        } catch {
            logger.error("購入復元エラー: \(error.localizedDescription, privacy: .public)")
            errorMessage = String(localized: "premium.error.restore_failed")
        }
    }

    /// 現在の StoreKit 権利状態を再確認する
    func refreshEntitlements() async {
        var entitled = false
        for await result in Transaction.currentEntitlements {
            do {
                let transaction = try verifyTransaction(result)
                if transaction.productID == Self.premiumProductID && transaction.revocationDate == nil {
                    entitled = true
                }
            } catch {
                logger.error("権利検証エラー: \(error.localizedDescription, privacy: .public)")
            }
        }
        setPremium(entitled)
    }

    /// ユニットテストおよび内部状態更新用ヘルパー
    func setPremium(_ purchased: Bool) {
        isPremium = purchased
        defaults.set(purchased, forKey: cachedPremiumKey)
    }

    // MARK: - Private

    private func listenForTransactions() {
        updatesTask?.cancel()
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                do {
                    let transaction = try self.verifyTransaction(result)
                    if transaction.productID == Self.premiumProductID {
                        self.setPremium(transaction.revocationDate == nil)
                    }
                    await transaction.finish()
                } catch {
                    self.logger.error("トランザクション更新検証エラー: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    private func verifyTransaction<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified(_, let error):
            throw error
        case .verified(let safe):
            return safe
        }
    }
}
