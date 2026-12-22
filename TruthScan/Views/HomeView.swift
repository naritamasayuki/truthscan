import SwiftUI

/// ホーム・モード選択画面および計測フロー全体のルートコンテナ
struct HomeView: View {
    @StateObject private var engine = PolygraphEngine()
    @StateObject private var packStore = QuestionPackStore()
    @StateObject private var groupStore = GroupSessionStore()
    @ObservedObject private var historyStore = HistoryStore.shared
    @ObservedObject private var adManager = AdManager.shared
    @ObservedObject private var purchaseManager = PurchaseManager.shared

    @State private var selectedQuestionText: String = ""
    @State private var selectedPack: QuestionPackType = .basic
    @State private var isShowingQuestionPicker = false
    @State private var isShowingHistorySheet = false
    @State private var isShowingPremiumSheet = false
    @State private var isShowingGroupSetup = false
    @State private var isShowingFeedbackSheet = false
    @State private var isShowingCustomQuestionAlert = false
    @State private var customQuestionDraft = ""

    /// 公開プライバシーポリシーURL
    private static let privacyPolicyURL = URL(string: "https://naritamasayuki.github.io/truthscan/privacy-policy.html")!

    var body: some View {
        Group {
            if groupStore.isShowingSummary {
                GroupSummaryView(
                    groupStore: groupStore,
                    onPlayAgain: {
                        groupStore.restartSameMembers()
                        startGroupTurn()
                    },
                    onHome: {
                        groupStore.endSession()
                        engine.cancelAll()
                    }
                )
            } else {
                switch engine.phase {
                case .idle:
                    homeContent
                case .waitingForFinger, .calibrating:
                    CalibrationView(
                        engine: engine,
                        playerBadge: currentGroupBadge
                    ) {
                        groupStore.endSession()
                        engine.cancelAll()
                    }
                case .interrogating:
                    InterrogationView(
                        engine: engine,
                        questionText: selectedQuestionText,
                        isSpicyMode: packStore.isSpicyModeEnabled,
                        playerBadge: currentGroupBadge
                    ) {
                        groupStore.endSession()
                        engine.cancelAll()
                    }
                case .completed:
                    if let result = engine.lastResult {
                        ResultView(
                            result: result,
                            initialPlayerName: groupStore.isActive ? groupStore.currentPlayerName : nil,
                            groupNextButtonTitle: groupNextTitle,
                            onGroupNext: groupStore.isActive ? {
                                groupStore.recordResult(result)
                                if groupStore.advanceToNextPlayer() {
                                    startGroupTurn()
                                }
                            } : nil,
                            onRetry: {
                                startNextQuestion()
                            },
                            onHome: {
                                groupStore.endSession()
                                engine.cancelAll()
                            }
                        )
                    } else {
                        homeContent
                    }
                case .safetyStopped:
                    homeContent
                }
            }
        }
        .alert(String(localized: "safety.alert.title"), isPresented: safetyAlertBinding) {
            Button(String(localized: "common.ok")) {
                engine.cancelAll()
            }
        } message: {
            Text(String(localized: "safety.alert.message"))
        }
        .alert(String(localized: "home.custom_question.title"), isPresented: $isShowingCustomQuestionAlert) {
            TextField(String(localized: "home.custom_question.placeholder"), text: $customQuestionDraft)
            Button(String(localized: "common.start")) {
                let trimmed = customQuestionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                let question = trimmed.isEmpty ? String(localized: "home.freetalk.default_question") : trimmed
                startMeasurement(questionText: question, pack: .basic)
            }
            Button(String(localized: "common.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "home.custom_question.message"))
        }
        .sheet(isPresented: $isShowingQuestionPicker) {
            QuestionPickerSheet(
                pack: selectedPack,
                questions: packStore.questions(for: selectedPack)
            ) { chosen in
                isShowingQuestionPicker = false
                startMeasurement(questionText: chosen.text, pack: selectedPack)
            }
        }
        .sheet(isPresented: $isShowingHistorySheet) {
            HistoryView(historyStore: historyStore)
        }
        .sheet(isPresented: $isShowingPremiumSheet) {
            PremiumSheetView(purchaseManager: purchaseManager)
        }
        .sheet(isPresented: $isShowingGroupSetup) {
            GroupSetupSheet(
                packStore: packStore,
                isPremium: purchaseManager.isPremium
            ) { names, pack in
                groupStore.startSession(playerNames: names, pack: pack)
                startGroupTurn()
            }
        }
        .sheet(isPresented: $isShowingFeedbackSheet) {
            FeedbackSheetView()
        }
    }

    private var safetyAlertBinding: Binding<Bool> {
        Binding(
            get: { engine.phase == .safetyStopped },
            set: { newValue in
                if !newValue {
                    engine.cancelAll()
                }
            }
        )
    }

    private var homeContent: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 20) {
                        headerHero

                        // すぐ計測する（フリートーク）
                        VStack(spacing: 10) {
                            Button {
                                startMeasurement(
                                    questionText: String(localized: "home.freetalk.default_question"),
                                    pack: .basic
                                )
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "waveform.path.ecg")
                                        .font(.title2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(String(localized: "home.quick_start.title"))
                                            .font(.headline)
                                        Text(String(localized: "home.quick_start.subtitle"))
                                            .font(.caption)
                                            .opacity(0.9)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.subheadline.bold())
                                }
                                .padding()
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)

                            Button {
                                customQuestionDraft = ""
                                isShowingCustomQuestionAlert = true
                            } label: {
                                Label(String(localized: "home.custom_question.button"), systemImage: "square.and.pencil")
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)

                            // みんなでモード（2〜6人で順番に判定）
                            groupModeCard
                        }
                        .padding(.horizontal)

                        // お題パックから選ぶ
                        VStack(alignment: .leading, spacing: 12) {
                            Text(String(localized: "home.packs.section_title"))
                                .font(.headline)
                                .padding(.horizontal)

                            ForEach(QuestionPackType.allCases) { pack in
                                packCard(for: pack)
                            }
                        }

                        // 辛口判定モード（リワードまたはプレミアム解放）
                        spicyModeCard
                            .padding(.horizontal)

                        // 買い切りプレミアムプラン案内カード（未購入時のみ表示）
                        if !purchaseManager.isPremium {
                            premiumPromoCard
                                .padding(.horizontal)
                        }

                        // 免責事項 & プライバシー設定フッター
                        footerSection
                            .padding(.horizontal)
                            .padding(.bottom, 12)
                    }
                    .padding(.top, 12)
                }

                AdBannerView()
                    .background(Color(.systemBackground))
            }
            .navigationTitle(String(localized: "app.name"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isShowingHistorySheet = true
                    } label: {
                        Image(systemName: "trophy.fill")
                            .foregroundStyle(.orange)
                    }
                    .accessibilityLabel(String(localized: "history.title"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            isShowingPremiumSheet = true
                        } label: {
                            Image(systemName: "crown.fill")
                                .foregroundStyle(purchaseManager.isPremium ? Color.yellow : Color.orange)
                        }
                        .accessibilityLabel(String(localized: "premium.nav_title"))

                        Button {
                            engine.isSoundMuted.toggle()
                        } label: {
                            Image(systemName: engine.isSoundMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .foregroundStyle(engine.isSoundMuted ? Color.secondary : Color.green)
                        }
                        .accessibilityLabel(String(localized: "home.sound_toggle"))
                    }
                }
            }
        }
    }

    private var headerHero: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.18))
                    .frame(width: 56, height: 56)
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.title)
                    .foregroundStyle(.green)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "home.hero.title"))
                    .font(.headline)
                Text(String(localized: "home.hero.subtitle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private func packCard(for pack: QuestionPackType) -> some View {
        let isUnlocked = packStore.isUnlocked(pack, isPremium: purchaseManager.isPremium)
        return HStack(spacing: 14) {
            Image(systemName: pack.iconName)
                .font(.title2)
                .foregroundStyle(isUnlocked ? .green : .orange)
                .frame(width: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(pack.title)
                    .font(.subheadline.bold())
                Text(pack.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isUnlocked {
                HStack(spacing: 8) {
                    Button(String(localized: "home.pack.list_button")) {
                        selectedPack = pack
                        isShowingQuestionPicker = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(String(localized: "home.pack.random_button")) {
                        let q = packStore.randomQuestion(from: pack)?.text
                            ?? String(localized: "home.freetalk.default_question")
                        startMeasurement(questionText: q, pack: pack)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.small)
                }
            } else {
                Button {
                    adManager.showRewardedAd {
                        packStore.unlockPack(pack)
                    }
                } label: {
                    Label(String(localized: "home.reward.unlock_button"), systemImage: "play.rectangle.fill")
                        .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal)
    }

    private var spicyModeCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "flame.fill")
                .font(.title2)
                .foregroundStyle(.red)
                .frame(width: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "mode.spicy.title"))
                    .font(.subheadline.bold())
                Text(String(localized: "mode.spicy.subtitle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if packStore.isSpicyModeAvailable(isPremium: purchaseManager.isPremium) {
                Toggle("", isOn: $packStore.isSpicyModeEnabled)
                    .labelsHidden()
                    .tint(.red)
            } else {
                Button {
                    adManager.showRewardedAd {
                        packStore.unlockSpicyMode()
                    }
                } label: {
                    Label(String(localized: "home.reward.unlock_button"), systemImage: "play.rectangle.fill")
                        .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.small)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var premiumPromoCard: some View {
        Button {
            isShowingPremiumSheet = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "crown.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                    .frame(width: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "home.premium.card_title"))
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Text(String(localized: "home.premium.card_subtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
            }
            .padding()
            .background(
                LinearGradient(
                    colors: [Color.orange.opacity(0.14), Color.yellow.opacity(0.08)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.orange.opacity(0.35), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var footerSection: some View {
        VStack(spacing: 8) {
            Text(String(localized: "home.disclaimer.footer"))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 16) {
                Link(String(localized: "home.privacy_policy"), destination: Self.privacyPolicyURL)
                    .font(.caption2)

                Button(String(localized: "feedback.title")) {
                    isShowingFeedbackSheet = true
                }
                .font(.caption2)

                if adManager.isPrivacyOptionsRequired {
                    Button(String(localized: "home.privacy_settings")) {
                        adManager.presentPrivacyOptionsForm()
                    }
                    .font(.caption2)
                }
            }
        }
        .padding(.top, 4)
    }

    private var groupModeCard: some View {
        Button {
            isShowingGroupSetup = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.3.fill")
                    .font(.title3)
                    .foregroundStyle(.purple)
                    .frame(width: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "group.home.card_title"))
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Text(String(localized: "group.home.card_subtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.purple)
            }
            .padding()
            .background(
                LinearGradient(
                    colors: [Color.purple.opacity(0.14), Color.pink.opacity(0.08)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.purple.opacity(0.35), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var currentGroupBadge: String? {
        guard groupStore.isActive else { return nil }
        return "\(groupStore.currentPlayerName) (\(groupStore.progressText))"
    }

    private var groupNextTitle: String? {
        guard groupStore.isActive else { return nil }
        if let nextName = groupStore.nextPlayerName {
            return String(localized: "group.result.next_player \(nextName)")
        }
        return String(localized: "group.result.show_summary")
    }

    private func startGroupTurn() {
        let q = packStore.randomQuestion(from: groupStore.selectedPack)?.text
            ?? String(localized: "home.freetalk.default_question")
        startMeasurement(questionText: q, pack: groupStore.selectedPack)
    }

    private func startMeasurement(questionText: String, pack: QuestionPackType) {
        selectedPack = pack
        selectedQuestionText = questionText
        engine.startCalibration(
            questionText: questionText,
            isSpicyMode: packStore.isSpicyModeEnabled
        )
    }

    private func startNextQuestion() {
        let nextQ = packStore.randomQuestion(from: selectedPack)?.text
            ?? selectedQuestionText
        startMeasurement(questionText: nextQ, pack: selectedPack)
    }
}

/// お題リスト選択シート
private struct QuestionPickerSheet: View {
    let pack: QuestionPackType
    let questions: [PolygraphQuestion]
    let onSelect: (PolygraphQuestion) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(questions) { question in
                Button {
                    onSelect(question)
                } label: {
                    HStack {
                        Text(question.text)
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "play.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle(pack.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.close")) {
                        dismiss()
                    }
                }
            }
        }
    }
}
