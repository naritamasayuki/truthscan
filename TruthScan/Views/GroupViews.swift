import SwiftUI

/// 「みんなでモード」（2〜6人）開始前の設定シート
struct GroupSetupSheet: View {
    @ObservedObject var packStore: QuestionPackStore
    let isPremium: Bool
    let onStart: ([String], QuestionPackType) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var playerCount: Int = 3
    @State private var playerNames: [String] = (0..<6).map { GroupSessionStore.defaultPlayerName(index: $0) }
    @State private var selectedPack: QuestionPackType = .basic

    private var availablePacks: [QuestionPackType] {
        QuestionPackType.allCases.filter { packStore.isUnlocked($0, isPremium: isPremium) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text(String(localized: "group.setup.count_section"))) {
                    Stepper(value: $playerCount, in: 2...6) {
                        HStack {
                            Image(systemName: "person.3.fill")
                                .foregroundStyle(.purple)
                            Text(String(localized: "group.setup.player_count \(playerCount)"))
                                .font(.headline)
                        }
                    }
                }

                Section(header: Text(String(localized: "group.setup.names_section"))) {
                    ForEach(0..<playerCount, id: \.self) { index in
                        HStack {
                            Text("\(index + 1).")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 24, alignment: .leading)
                            TextField(
                                GroupSessionStore.defaultPlayerName(index: index),
                                text: $playerNames[index]
                            )
                        }
                    }
                }

                Section(header: Text(String(localized: "group.setup.pack_section"))) {
                    Picker(String(localized: "group.setup.pack_picker"), selection: $selectedPack) {
                        ForEach(availablePacks) { pack in
                            Text(pack.title).tag(pack)
                        }
                    }
                }

                Section {
                    Button {
                        let names = Array(playerNames.prefix(playerCount))
                        onStart(names, selectedPack)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Label(String(localized: "group.setup.start_button"), systemImage: "play.fill")
                                .font(.headline)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(Color.purple)
                    .foregroundStyle(.white)
                }
            }
            .navigationTitle(String(localized: "group.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.cancel")) {
                        dismiss()
                    }
                }
            }
        }
    }
}

/// 「みんなでモード」全員計測後のランキング結果・シェア画面
struct GroupSummaryView: View {
    @ObservedObject var groupStore: GroupSessionStore
    let onPlayAgain: () -> Void
    let onHome: () -> Void

    @State private var renderedShareImage: UIImage?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    GroupSummaryShareCard(rankedEntries: groupStore.rankedEntries)
                        .padding(.horizontal)
                        .padding(.top, 12)

                    VStack(spacing: 12) {
                        if let renderedShareImage {
                            let preview = SharePreview(
                                String(localized: "group.summary.share_title"),
                                image: Image(uiImage: renderedShareImage)
                            )
                            ShareLink(
                                item: Image(uiImage: renderedShareImage),
                                preview: preview
                            ) {
                                Label(String(localized: "group.summary.share_button"), systemImage: "square.and.arrow.up")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)
                        }

                        Button {
                            onPlayAgain()
                        } label: {
                            Label(String(localized: "group.summary.play_again"), systemImage: "arrow.clockwise")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.purple)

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
            renderShareImage()
            AdManager.shared.showInterstitialIfEligible()
        }
    }

    @MainActor
    private func renderShareImage() {
        let card = VStack(spacing: 12) {
            GroupSummaryShareCard(rankedEntries: groupStore.rankedEntries)
            SharePromoFooterView()
        }
        .frame(width: 360)
        .padding(12)
        .background(Color(.systemBackground))

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderedShareImage = renderer.uiImage
    }
}

/// グループランキング表示＋シェア画像生成共通カード
private struct GroupSummaryShareCard: View {
    let rankedEntries: [GroupMeasurementEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(String(localized: "group.title"), systemImage: "person.3.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.purple)
                Spacer()
                Text(String(localized: "app.name"))
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }

            if let top = rankedEntries.first {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "group.summary.top_liar_badge"))
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.15))
                        .foregroundStyle(.red)
                        .clipShape(Capsule())

                    HStack(alignment: .lastTextBaseline) {
                        Text("👑 \(top.playerName)")
                            .font(.title2.bold())
                            .lineLimit(1)
                        Spacer()
                        Text("\(top.result.agitationScore)%")
                            .font(.system(size: 36, weight: .black, design: .rounded))
                            .foregroundStyle(top.result.rank.color)
                    }
                }
                .padding()
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            VStack(spacing: 8) {
                ForEach(Array(rankedEntries.enumerated()), id: \.element.id) { index, entry in
                    HStack(spacing: 10) {
                        Text("#\(index + 1)")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(index == 0 ? .red : .secondary)
                            .frame(width: 28, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.playerName)
                                .font(.subheadline.bold())
                                .lineLimit(1)
                            Text(entry.result.questionText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Text(entry.result.rank.stampTitle)
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .foregroundStyle(entry.result.rank.color)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(entry.result.rank.color, lineWidth: 1.5)
                            )

                        Text("\(entry.result.agitationScore)%")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(entry.result.rank.color)
                            .frame(width: 44, alignment: .trailing)
                    }
                    .padding(.vertical, 4)
                    if index < rankedEntries.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(18)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

/// SNSシェア画像の下部に差し込む App Store 導線＋QRコードフッター
struct SharePromoFooterView: View {
    private let qrImage = ShareCardHelper.generateQRCode(size: 112)

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "app.name"))
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
                Text(String(localized: "share.footer.cta"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("App Store • TruthScan")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.green)
            }
            Spacer()
            if let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .padding(4)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
