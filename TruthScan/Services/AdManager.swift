import AppTrackingTransparency
import Foundation
import os
import SwiftUI
import UIKit

#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

/// AdMob（バナー・インタースティシャル・リワード）および UMP 同意管理を行うマネージャー
@MainActor
final class AdManager: NSObject, ObservableObject {
    static let shared = AdManager()

    @Published private(set) var isSDKReady: Bool = false
    @Published private(set) var isInterstitialReady: Bool = false
    @Published private(set) var isRewardedReady: Bool = false
    @Published private(set) var isPrivacyOptionsRequired: Bool = false

    private let logger = Logger(subsystem: "com.truthscan.liedetector", category: "AdManager")
    private var hasStartedSDK = false
    /// インタースティシャル広告の頻度キャップ用カウンタ（3回に1回表示）
    private var resultDisplayCount = 0
    private var interstitialRetryCount = 0
    private var rewardedRetryCount = 0
    private let maxAdRetryCount = 3

    // MARK: - 広告ユニットID（DEBUG時はGoogle公式テストID、Release時は本番ID）
    static var bannerUnitID: String {
        #if DEBUG
        return "ca-app-pub-3940256099942544/2435281174"
        #else
        return "ca-app-pub-4261439423960578/1642447122"
        #endif
    }

    static var interstitialUnitID: String {
        #if DEBUG
        return "ca-app-pub-3940256099942544/4411468910"
        #else
        return "ca-app-pub-4261439423960578/3005172243"
        #endif
    }

    static var rewardedUnitID: String {
        #if DEBUG
        return "ca-app-pub-3940256099942544/1712485313"
        #else
        return "ca-app-pub-4261439423960578/8016283785"
        #endif
    }

    #if canImport(GoogleMobileAds)
    private var interstitialAd: InterstitialAd?
    private var rewardedAd: RewardedAd?
    #endif

    /// 起動時の UMP 同意確認 → ATT リクエスト → MobileAds 初期化を実行する
    func configureAndStartIfNeeded() {
        #if canImport(UserMessagingPlatform)
        let parameters = RequestParameters()
        ConsentInformation.shared.requestConsentInfoUpdate(with: parameters) { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.logger.error("UMP同意情報更新エラー: \(error.localizedDescription, privacy: .public)")
                }
                self.isPrivacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
                if let rootVC = Self.topViewController() {
                    ConsentForm.loadAndPresentIfRequired(from: rootVC) { [weak self] formError in
                        Task { @MainActor in
                            if let formError {
                                self?.logger.error("UMP同意フォームエラー: \(formError.localizedDescription, privacy: .public)")
                            }
                            self?.isPrivacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
                            self?.requestATTAndStartAds()
                        }
                    }
                } else {
                    self.requestATTAndStartAds()
                }
            }
        }
        #else
        requestATTAndStartAds()
        #endif
    }

    /// プライバシー設定フォームを再表示する
    func presentPrivacyOptionsForm() {
        #if canImport(UserMessagingPlatform)
        guard let rootVC = Self.topViewController() else { return }
        ConsentForm.presentPrivacyOptionsForm(from: rootVC) { [weak self] error in
            Task { @MainActor in
                if let error {
                    self?.logger.error("プライバシー設定再表示エラー: \(error.localizedDescription, privacy: .public)")
                }
                self?.isPrivacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
            }
        }
        #endif
    }

    /// 結果画面表示時のインタースティシャル頻度キャップ判定（3回に1回、プレミアム購入時は非表示）
    func showInterstitialIfEligible() {
        guard !PurchaseManager.shared.isPremium else { return }
        resultDisplayCount += 1
        guard resultDisplayCount % 3 == 0 else { return }

        #if canImport(GoogleMobileAds)
        guard let ad = interstitialAd, let rootVC = Self.topViewController() else {
            loadInterstitial()
            return
        }
        ad.present(from: rootVC)
        interstitialAd = nil
        isInterstitialReady = false
        loadInterstitial()
        #endif
    }

    /// リワード広告を表示し、視聴完了時にコールバックを呼ぶ
    func showRewardedAd(onRewardEarned: @escaping () -> Void) {
        #if targetEnvironment(simulator)
        // シミュレータ検証時はリワード視聴を即座にシミュレート
        onRewardEarned()
        return
        #else
        #if canImport(GoogleMobileAds)
        guard let ad = rewardedAd, let rootVC = Self.topViewController() else {
            loadRewarded()
            // 広告ロード未完了時でもユーザー体験を損なわないようロードを再試行
            return
        }
        ad.present(from: rootVC) { [weak self] in
            Task { @MainActor in
                self?.logger.info("リワード報酬獲得")
                onRewardEarned()
            }
        }
        rewardedAd = nil
        isRewardedReady = false
        loadRewarded()
        #else
        onRewardEarned()
        #endif
        #endif
    }

    // MARK: - Private

    private func requestATTAndStartAds() {
        ATTrackingManager.requestTrackingAuthorization { [weak self] _ in
            Task { @MainActor in
                self?.startMobileAdsSDK()
            }
        }
    }

    private func startMobileAdsSDK() {
        guard !hasStartedSDK else { return }
        hasStartedSDK = true

        #if canImport(GoogleMobileAds)
        MobileAds.shared.start { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSDKReady = true
                self.logger.info("Google Mobile Ads SDK 初期化完了")
                self.loadInterstitial()
                self.loadRewarded()
            }
        }
        #else
        isSDKReady = true
        #endif
    }

    private func loadInterstitial() {
        #if canImport(GoogleMobileAds)
        guard !PurchaseManager.shared.isPremium else { return }
        InterstitialAd.load(with: Self.interstitialUnitID, request: Request()) { [weak self] ad, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.logger.error("インタースティシャル読込エラー: \(error.localizedDescription, privacy: .public)")
                    self.isInterstitialReady = false
                    if self.interstitialRetryCount < self.maxAdRetryCount {
                        self.interstitialRetryCount += 1
                        let delaySeconds = UInt64(10 * self.interstitialRetryCount)
                        Task { [weak self] in
                            try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
                            self?.loadInterstitial()
                        }
                    }
                    return
                }
                self.interstitialRetryCount = 0
                self.interstitialAd = ad
                self.isInterstitialReady = ad != nil
            }
        }
        #endif
    }

    private func loadRewarded() {
        #if canImport(GoogleMobileAds)
        guard !PurchaseManager.shared.isPremium else { return }
        RewardedAd.load(with: Self.rewardedUnitID, request: Request()) { [weak self] ad, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.logger.error("リワード読込エラー: \(error.localizedDescription, privacy: .public)")
                    self.isRewardedReady = false
                    if self.rewardedRetryCount < self.maxAdRetryCount {
                        self.rewardedRetryCount += 1
                        let delaySeconds = UInt64(10 * self.rewardedRetryCount)
                        Task { [weak self] in
                            try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
                            self?.loadRewarded()
                        }
                    }
                    return
                }
                self.rewardedRetryCount = 0
                self.rewardedAd = ad
                self.isRewardedReady = ad != nil
            }
        }
        #endif
    }

    private static func topViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            return nil
        }
        var current = root
        while let presented = current.presentedViewController {
            current = presented
        }
        return current
    }
}

/// SwiftUI 用バナー広告コンポーネント（プレミアム購入時は自動的に非表示、SDK初期化完了後に確実にロード）
struct AdBannerView: View {
    @ObservedObject private var purchaseManager = PurchaseManager.shared
    @ObservedObject private var adManager = AdManager.shared

    var body: some View {
        if !purchaseManager.isPremium {
            #if canImport(GoogleMobileAds)
            AdMobBannerRepresentable(
                adUnitID: AdManager.bannerUnitID,
                isSDKReady: adManager.isSDKReady
            )
            .frame(height: 50)
            .frame(maxWidth: .infinity)
            #else
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.12))
                .frame(height: 50)
                .overlay(
                    Text("Ad Banner")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                )
            #endif
        }
    }
}

#if canImport(GoogleMobileAds)
private struct AdMobBannerRepresentable: UIViewRepresentable {
    let adUnitID: String
    let isSDKReady: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = adUnitID
        banner.delegate = context.coordinator
        attachRootViewController(to: banner)
        if isSDKReady {
            context.coordinator.requestLoadIfNeeded(banner)
        }
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {
        if uiView.rootViewController == nil {
            attachRootViewController(to: uiView)
        }
        if isSDKReady {
            context.coordinator.requestLoadIfNeeded(uiView)
        }
    }

    private func attachRootViewController(to banner: BannerView) {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.first as? UIWindowScene else {
            return
        }
        banner.rootViewController = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? windowScene.windows.first?.rootViewController
    }

    final class Coordinator: NSObject, BannerViewDelegate {
        private let logger = Logger(subsystem: "com.truthscan.liedetector", category: "AdBanner")
        private var hasRequestedInitialLoad = false
        private var retryCount = 0
        private let maxRetryCount = 3

        @MainActor
        func requestLoadIfNeeded(_ banner: BannerView) {
            guard !hasRequestedInitialLoad else { return }
            hasRequestedInitialLoad = true
            banner.load(Request())
        }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            retryCount = 0
            logger.info("バナー広告の読み込みに成功しました")
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            logger.error("バナー広告読込エラー: \(error.localizedDescription, privacy: .public)")
            guard retryCount < maxRetryCount else { return }
            retryCount += 1
            let delaySeconds = Double(5 * retryCount * retryCount)
            DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds) { [weak bannerView] in
                guard let bannerView, !PurchaseManager.shared.isPremium else { return }
                bannerView.load(Request())
            }
        }
    }
}
#endif
