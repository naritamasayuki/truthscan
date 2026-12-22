import SwiftUI
import StoreKit

/// 判定結果画面（スタンプ演出・比較グラフ・画像シェア）
struct ResultView: View {
    let result: PolygraphResult
    var initialPlayerName: String? = nil
    var groupNextButtonTitle: String? = nil
    var onGroupNext: (() -> Void)? = nil
    let onRetry: () -> Void
    let onHome: () -> Void

    @Environment(\.requestReview) private var requestReview
    @AppStorage("truthscan_result_view_count") private var resultViewCount = 0
    @State private var hasRequestedReviewThisAppear = false
    @State private var stampScale: CGFloat = 2.4
    @State private var stampOpacity: Double = 0.0
    @State private var renderedShareImage: UIImage?
    @State private var savedRecordID: UUID?
    @State private var isShowingNameAlert = false
    @State private var playerNameDraft = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    // スタンプ演出カード
                    ResultShareCard(result: result)
                        .overlay(alignment: .topTrailing) {
                            Text(result.rank.stampTitle)
                                .font(.system(size: 28, weight: .black, design: .rounded))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(result.rank.color)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(result.rank.color, lineWidth: 4)
                                )
                                .rotationEffect(.degrees(-12))
                                .scaleEffect(stampScale)
                                .opacity(stampOpacity)
                                .padding(14)
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)

                    // 平常時 vs 回答時 比較グラフ
                    ComparisonWaveformChart(
                        baselinePoints: result.baselineWaveform,
                        interrogationPoints: result.interrogationWaveform,
                        verdictColor: result.rank.color
                    )
                    .padding(.horizontal)

                    // アクションボタン群
                    VStack(spacing: 12) {
                        if let groupNextButtonTitle, let onGroupNext {
                            Button {
                                onGroupNext()
                            } label: {
                                Label(groupNextButtonTitle, systemImage: "arrow.right.circle.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.purple)
                        }

                        Button {
                            isShowingNameAlert = true
                        } label: {
                            Label(String(localized: "result.save_player_name"), systemImage: "trophy.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)

                        if let renderedShareImage {
                            let sharePreview = SharePreview(
                                String(localized: "result.share.title"),
                                image: Image(uiImage: renderedShareImage)
                            )
                            ShareLink(
                                item: Image(uiImage: renderedShareImage),
                                preview: sharePreview
                            ) {
                                Label(String(localized: "result.share_button"), systemImage: "square.and.arrow.up")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)
                        }

                        Button {
                            onRetry()
                        } label: {
                            Label(String(localized: "result.retry_button"), systemImage: "arrow.clockwise")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)

                        Button {
                            onHome()
                        } label: {
                            Text(String(localized: "result.home_button"))
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)

                        // Amazon アソシエイトおすすめ導線（PR表記付き）
                        if let affiliateURL = AffiliateHelper.partyGoodsURL() {
                            Link(destination: affiliateURL) {
                                HStack(spacing: 10) {
                                    Text("PR")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.2))
                                        .foregroundStyle(.orange)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                    Text(String(localized: "affiliate.party_goods.title"))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 12)
                }
            }

            AdBannerView()
                .background(Color(.systemBackground))
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) {
                stampScale = 1.0
                stampOpacity = 1.0
            }
            if savedRecordID == nil {
                let record = if let initialPlayerName {
                    HistoryStore.shared.addResult(result, playerName: initialPlayerName)
                } else {
                    HistoryStore.shared.addResult(result)
                }
                savedRecordID = record.id
                playerNameDraft = record.playerName
            }
            renderShareCardImage()
            AdManager.shared.showInterstitialIfEligible()
            requestReviewIfAppropriate()
        }
        .alert(String(localized: "result.player_name.title"), isPresented: $isShowingNameAlert) {
            TextField(String(localized: "result.player_name.placeholder"), text: $playerNameDraft)
            Button(String(localized: "common.ok")) {
                if let savedRecordID {
                    HistoryStore.shared.updatePlayerName(id: savedRecordID, name: playerNameDraft)
                }
            }
            Button(String(localized: "common.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "result.player_name.message"))
        }
    }

    @MainActor
    private func renderShareCardImage() {
        let card = VStack(spacing: 12) {
            ResultShareCard(result: result)
                .overlay(alignment: .topTrailing) {
                    Text(result.rank.stampTitle)
                        .font(.system(size: 26, weight: .black, design: .rounded))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(result.rank.color)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(result.rank.color, lineWidth: 3.5)
                        )
                        .rotationEffect(.degrees(-12))
                        .padding(14)
                }
            SharePromoFooterView()
        }
        .frame(width: 360)
        .padding(12)
        .background(Color(.systemBackground))

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderedShareImage = renderer.uiImage
    }

    private func requestReviewIfAppropriate() {
        guard !hasRequestedReviewThisAppear else { return }
        hasRequestedReviewThisAppear = true
        resultViewCount += 1
        guard resultViewCount == 2 || resultViewCount == 6 else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.0))
            requestReview()
        }
    }
}

/// シェア画像生成および画面表示共通のサマリーカード
struct ResultShareCard: View {
    let result: PolygraphResult

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("TruthScan", systemImage: "waveform.path.ecg")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                if result.isSpicyMode {
                    Text(String(localized: "mode.spicy.badge"))
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red.opacity(0.15))
                        .foregroundStyle(.red)
                        .clipShape(Capsule())
                }
            }

            Text(result.questionText)
                .font(.headline)
                .padding(.trailing, 90)

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(String(localized: "result.agitation_label"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(result.agitationScore)%")
                    .font(.system(size: 46, weight: .black, design: .rounded))
                    .foregroundStyle(result.rank.color)
            }

            Text(result.rank.descriptionText)
                .font(.subheadline)
                .foregroundStyle(.primary)

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "result.baseline_bpm"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(Int(result.baselineBPM.rounded())) BPM")
                        .font(.subheadline.bold().monospacedDigit())
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "result.interrogation_bpm"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(Int(result.interrogationBPM.rounded())) BPM")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(result.rank.color)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "result.bpm_diff"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    let diff = result.bpmDifference
                    Text(diff >= 0 ? "+\(diff)" : "\(diff)")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(diff > 5 ? .red : .primary)
                }
            }
        }
        .padding(18)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
