import SwiftUI

/// 尋問・リアルタイム波形計測画面
struct InterrogationView: View {
    @ObservedObject var engine: PolygraphEngine
    let questionText: String
    let isSpicyMode: Bool
    var playerBadge: String? = nil
    let onCancel: () -> Void

    private var scoreColor: Color {
        switch engine.currentAgitationScore {
        case 0..<35: return .green
        case 35..<70: return .orange
        default: return .red
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button(role: .cancel) {
                    engine.cancelAll()
                    onCancel()
                } label: {
                    Label(String(localized: "common.cancel"), systemImage: "xmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isSpicyMode {
                    Label(String(localized: "mode.spicy.badge"), systemImage: "flame.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.18))
                        .foregroundStyle(.red)
                        .clipShape(Capsule())
                }

                Label(
                    String(format: String(localized: "safety.torch.remaining"), engine.ppgManager.remainingTorchSeconds),
                    systemImage: "flashlight.on.fill"
                )
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.15))
                .foregroundStyle(.orange)
                .clipShape(Capsule())
            }
            .padding(.horizontal)

            if let playerBadge {
                Label(playerBadge, systemImage: "person.3.fill")
                    .font(.caption.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.purple.opacity(0.16))
                    .foregroundStyle(.purple)
                    .clipShape(Capsule())
            }

            // お題カード
            VStack(spacing: 8) {
                Text(String(localized: "interrogation.question_label"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(questionText)
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)

            // 動揺スコアメーター
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "interrogation.agitation_score"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(engine.currentAgitationScore)")
                            .font(.system(size: 44, weight: .black, design: .rounded))
                            .foregroundStyle(scoreColor)
                            .contentTransition(.numericText())
                        Text("%")
                            .font(.headline.bold())
                            .foregroundStyle(scoreColor)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    Label(
                        "BPM \(Int(engine.ppgManager.currentBPM.rounded()))",
                        systemImage: "heart.fill"
                    )
                    .font(.subheadline.monospacedDigit().bold())
                    .foregroundStyle(.pink)

                    HStack(spacing: 10) {
                        Label(
                            String(format: "%.2f", engine.motionVoice.currentMotionLevel),
                            systemImage: "iphone.radiowaves.left.and.right"
                        )
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                        if engine.motionVoice.isMicrophoneActive {
                            Label(
                                String(format: "%.2f", engine.motionVoice.currentVoiceLevel),
                                systemImage: "mic.fill"
                            )
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)

            // リアルタイムポリグラフ波形（緑→黄→赤）
            LivePolygraphChart(
                points: engine.liveWaveform,
                lineColor: scoreColor
            )
            .padding(.horizontal)

            // 残り自動判定時間プログレスバー
            VStack(spacing: 4) {
                ProgressView(
                    value: engine.interrogationElapsed,
                    total: PolygraphEngine.interrogationMaxDuration
                )
                .tint(scoreColor)
                Text(
                    String(
                        format: String(localized: "interrogation.auto_finish"),
                        max(0, Int(ceil(PolygraphEngine.interrogationMaxDuration - engine.interrogationElapsed)))
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            Spacer()

            Button {
                engine.finishInterrogation()
            } label: {
                Label(String(localized: "interrogation.judge_button"), systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(scoreColor)
            .padding(.horizontal)
            .padding(.bottom, 12)
        }
        .padding(.top, 12)
    }
}
