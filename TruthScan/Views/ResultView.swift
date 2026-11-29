import SwiftUI

/// 判定結果画面（スタンプ演出・比較グラフ・画像シェア）
struct ResultView: View {
    let result: PolygraphResult
    let onRetry: () -> Void
    let onHome: () -> Void

    @State private var stampScale: CGFloat = 2.4
    @State private var stampOpacity: Double = 0.0
    @State private var renderedShareImage: UIImage?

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
            renderShareCardImage()
            AdManager.shared.showInterstitialIfEligible()
        }
    }

    @MainActor
    private func renderShareCardImage() {
        let card = ResultShareCard(result: result)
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
            .frame(width: 360)
            .padding(12)
            .background(Color(.systemBackground))

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderedShareImage = renderer.uiImage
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
