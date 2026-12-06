import StoreKit
import SwiftUI

/// 買い切りプレミアムプラン（広告非表示＋全パック解放）の購入・復元シート
struct PremiumSheetView: View {
    @ObservedObject var purchaseManager: PurchaseManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    // ヘッダーアイコン＆タイトル
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.orange.opacity(0.25), Color.yellow.opacity(0.15)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 80, height: 80)

                            Image(systemName: "crown.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(.orange)
                        }

                        Text(String(localized: "premium.title"))
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)

                        Text(String(localized: "premium.subtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    // 特典リスト
                    VStack(spacing: 12) {
                        benefitRow(
                            icon: "nosign",
                            color: .green,
                            title: String(localized: "premium.benefit.no_ads.title"),
                            subtitle: String(localized: "premium.benefit.no_ads.subtitle")
                        )
                        benefitRow(
                            icon: "lock.open.fill",
                            color: .orange,
                            title: String(localized: "premium.benefit.all_packs.title"),
                            subtitle: String(localized: "premium.benefit.all_packs.subtitle")
                        )
                        benefitRow(
                            icon: "flame.fill",
                            color: .red,
                            title: String(localized: "premium.benefit.spicy_mode.title"),
                            subtitle: String(localized: "premium.benefit.spicy_mode.subtitle")
                        )
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // ステータス・エラーメッセージ
                    if let statusMessage = purchaseManager.statusMessage {
                        Text(statusMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.green)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    if let errorMessage = purchaseManager.errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    // 購入／購入済みアクション
                    if purchaseManager.isPremium {
                        Label(String(localized: "premium.purchased.badge"), systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(Color.green.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        VStack(spacing: 12) {
                            Button {
                                Task {
                                    await purchaseManager.purchasePremium()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if purchaseManager.isLoading {
                                        ProgressView()
                                            .tint(.white)
                                    } else {
                                        Image(systemName: "crown.fill")
                                        Text(purchaseButtonTitle)
                                            .font(.headline)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .disabled(purchaseManager.isLoading)

                            Text(String(localized: "premium.one_time_note"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // 購入の復元ボタン（Apple審査必須）
                    Button {
                        Task {
                            await purchaseManager.restorePurchases()
                        }
                    } label: {
                        Text(String(localized: "premium.restore_button"))
                            .font(.subheadline)
                    }
                    .disabled(purchaseManager.isLoading)
                    .padding(.top, 4)
                }
                .padding()
            }
            .navigationTitle(String(localized: "premium.nav_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.close")) {
                        dismiss()
                    }
                }
            }
            .task {
                if purchaseManager.premiumProduct == nil {
                    await purchaseManager.loadProducts()
                }
            }
        }
    }

    private var purchaseButtonTitle: String {
        if let price = purchaseManager.premiumProduct?.displayPrice {
            return String(localized: "premium.buy_button_with_price \(price)")
        }
        return String(localized: "premium.buy_button")
    }

    private func benefitRow(icon: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.bold())
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}
