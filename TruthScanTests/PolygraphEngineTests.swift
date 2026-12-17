import XCTest
@testable import TruthScan

final class PolygraphEngineTests: XCTestCase {
    @MainActor
    func testAgitationScoreCalmVsAgitated() {
        let calmScore = PolygraphEngine.calculateAgitationScore(
            baselineBPM: 70,
            currentBPM: 71,
            baselineAmplitude: 1.0,
            currentAmplitude: 1.05,
            baselineMotion: 0.02,
            currentMotion: 0.02,
            baselineVoice: 0.1,
            currentVoice: 0.1,
            isSpicyMode: false
        )
        XCTAssertLessThan(calmScore, 35)
        XCTAssertEqual(PolygraphEngine.verdictRank(for: calmScore), .white)

        let agitatedScore = PolygraphEngine.calculateAgitationScore(
            baselineBPM: 70,
            currentBPM: 96,
            baselineAmplitude: 1.0,
            currentAmplitude: 1.8,
            baselineMotion: 0.02,
            currentMotion: 0.25,
            baselineVoice: 0.1,
            currentVoice: 0.45,
            isSpicyMode: false
        )
        XCTAssertGreaterThanOrEqual(agitatedScore, 70)
        XCTAssertEqual(PolygraphEngine.verdictRank(for: agitatedScore), .black)
    }

    @MainActor
    func testSpicyModeIncreasesSensitivity() {
        let normal = PolygraphEngine.calculateAgitationScore(
            baselineBPM: 72,
            currentBPM: 82,
            baselineAmplitude: 1.0,
            currentAmplitude: 1.3,
            baselineMotion: 0.02,
            currentMotion: 0.08,
            baselineVoice: 0.1,
            currentVoice: 0.2,
            isSpicyMode: false
        )
        let spicy = PolygraphEngine.calculateAgitationScore(
            baselineBPM: 72,
            currentBPM: 82,
            baselineAmplitude: 1.0,
            currentAmplitude: 1.3,
            baselineMotion: 0.02,
            currentMotion: 0.08,
            baselineVoice: 0.1,
            currentVoice: 0.2,
            isSpicyMode: true
        )
        XCTAssertGreaterThan(spicy, normal)
    }

    func testPPGSignalProcessorDetectsSimulatedPulse() {
        let processor = PPGSignalProcessor()
        var lastBPM = 72.0
        // 75 BPM = 1.25 Hz の擬似PPG信号を5秒分（30fps = 150サンプル）入力
        for i in 0..<150 {
            let t = Double(i) / 30.0
            let red = 200.0 + 3.0 * sin(2.0 * .pi * 1.25 * t)
            let output = processor.appendSample(redAverage: red, timestamp: t)
            lastBPM = output.bpm
        }
        XCTAssertTrue((60.0...90.0).contains(lastBPM), "Expected BPM near 75, got \(lastBPM)")
    }

    @MainActor
    func testQuestionPackCountsAndSafetyLimit() {
        let store = QuestionPackStore()
        XCTAssertTrue(store.isUnlocked(.basic))
        XCTAssertEqual(store.questions(for: .basic).count, 20)
        XCTAssertEqual(store.questions(for: .couple).count, 15)
        XCTAssertEqual(store.questions(for: .party).count, 15)
        XCTAssertLessThanOrEqual(PPGHeartRateManager.maxTorchDurationSeconds, 60.0)
    }

    func testFingerDetectionThresholds() {
        // 標準的な赤透過光
        XCTAssertTrue(PPGHeartRateManager.detectFinger(meanRed: 150, meanGreen: 60, meanBlue: 50))
        // 指が密着してやや暗めの赤
        XCTAssertTrue(PPGHeartRateManager.detectFinger(meanRed: 55, meanGreen: 20, meanBlue: 18))
        // トーチ反射で明るめの赤〜ピンク
        XCTAssertTrue(PPGHeartRateManager.detectFinger(meanRed: 220, meanGreen: 175, meanBlue: 170))
        // 通常の室内映像（グレー・白系）は未検知
        XCTAssertFalse(PPGHeartRateManager.detectFinger(meanRed: 120, meanGreen: 118, meanBlue: 115))
        // 真っ暗（指なし・レンズ蓋など）は未検知
        XCTAssertFalse(PPGHeartRateManager.detectFinger(meanRed: 10, meanGreen: 10, meanBlue: 10))
    }

    @MainActor
    func testHistoryStoreRankingAndClear() {
        let suiteName = "truthscan.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = HistoryStore(defaults: defaults)
        let lowResult = PolygraphResult(
            questionText: "Q1",
            agitationScore: 22,
            rank: .white,
            baselineBPM: 70,
            interrogationBPM: 72,
            motionDeltaScore: 0.01,
            voiceDeltaScore: 0.01,
            baselineWaveform: [],
            interrogationWaveform: [],
            isSpicyMode: false,
            measuredAt: Date()
        )
        let highResult = PolygraphResult(
            questionText: "Q2",
            agitationScore: 88,
            rank: .black,
            baselineBPM: 70,
            interrogationBPM: 98,
            motionDeltaScore: 0.2,
            voiceDeltaScore: 0.3,
            baselineWaveform: [],
            interrogationWaveform: [],
            isSpicyMode: true,
            measuredAt: Date()
        )

        let rec1 = store.addResult(lowResult, playerName: "Alice")
        _ = store.addResult(highResult, playerName: "Bob")

        XCTAssertEqual(store.records.count, 2)
        XCTAssertEqual(store.rankedRecords.first?.playerName, "Bob")
        XCTAssertEqual(store.rankedRecords.last?.playerName, "Alice")

        store.updatePlayerName(id: rec1.id, name: "AliceUpdated")
        XCTAssertEqual(store.rankedRecords.last?.playerName, "AliceUpdated")

        store.clearAll()
        XCTAssertTrue(store.records.isEmpty)
    }

    func testAffiliateURLGenerationByLocale() {
        let jpURL = AffiliateHelper.partyGoodsURL(locale: Locale(identifier: "ja_JP"))
        XCTAssertNotNil(jpURL)
        XCTAssertEqual(jpURL?.host, "www.amazon.co.jp")
        XCTAssertTrue(jpURL?.absoluteString.contains("tag=shirokumacamp-22") == true)

        let usURL = AffiliateHelper.partyGoodsURL(locale: Locale(identifier: "en_US"))
        XCTAssertNotNil(usURL)
        XCTAssertEqual(usURL?.host, "www.amazon.com")
        XCTAssertFalse(usURL?.absoluteString.contains("shirokumacamp-22") == true)
    }

    @MainActor
    func testPremiumUnlocksAllPacksAndPersistsState() {
        let suiteName = "truthscan.purchase.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = PurchaseManager(defaults: defaults)
        XCTAssertFalse(manager.isPremium)

        let packStore = QuestionPackStore()
        XCTAssertTrue(packStore.isUnlocked(.couple, isPremium: true))
        XCTAssertTrue(packStore.isUnlocked(.party, isPremium: true))
        XCTAssertTrue(packStore.isSpicyModeAvailable(isPremium: true))

        manager.setPremium(true)
        XCTAssertTrue(manager.isPremium)

        // 別インスタンスで再起動時のキャッシュ復元を検証
        let reloaded = PurchaseManager(defaults: defaults)
        XCTAssertTrue(reloaded.isPremium)
    }

    @MainActor
    func testPPGResignActiveKeepsMonitoringAndBackgroundStops() async {
        let manager = PPGHeartRateManager()
        manager.startMonitoring()
        XCTAssertTrue(manager.isMonitoringActive)

        // 権限ダイアログ等の willResignActive では計測状態が維持されること
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(manager.isMonitoringActive)

        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(manager.isMonitoringActive)

        // バックグラウンド移行では低温やけど防止のため必ず停止すること
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(manager.isMonitoringActive)
    }

    func testShareQRCodeGeneration() {
        let qr = ShareCardHelper.generateQRCode(from: ShareCardHelper.appStoreURLString, size: 120)
        XCTAssertNotNil(qr)
        XCTAssertGreaterThan(qr?.size.width ?? 0, 50)
        XCTAssertGreaterThan(qr?.size.height ?? 0, 50)
    }

    @MainActor
    func testGroupSessionFlowAndRanking() {
        let store = GroupSessionStore()
        store.startSession(playerNames: ["Taro", "Hanako", ""], pack: .basic)
        XCTAssertTrue(store.isActive)
        XCTAssertEqual(store.currentPlayerName, "Taro")
        XCTAssertEqual(store.progressText, "1 / 3")

        let makeResult: (Int) -> PolygraphResult = { score in
            PolygraphResult(
                questionText: "Q",
                agitationScore: score,
                rank: PolygraphEngine.verdictRank(for: score),
                baselineBPM: 70,
                interrogationBPM: 85,
                motionDeltaScore: 0.05,
                voiceDeltaScore: 0.1,
                baselineWaveform: [],
                interrogationWaveform: [],
                isSpicyMode: false,
                measuredAt: Date()
            )
        }

        store.recordResult(makeResult(25))
        XCTAssertTrue(store.advanceToNextPlayer())
        XCTAssertEqual(store.currentPlayerName, "Hanako")

        store.recordResult(makeResult(91))
        XCTAssertTrue(store.advanceToNextPlayer())

        store.recordResult(makeResult(55))
        XCTAssertFalse(store.advanceToNextPlayer())
        XCTAssertTrue(store.isShowingSummary)

        XCTAssertEqual(store.topLiarEntry?.playerName, "Hanako")
        XCTAssertEqual(store.rankedEntries.map(\.result.agitationScore), [91, 55, 25])

        store.endSession()
        XCTAssertFalse(store.isActive)
        XCTAssertTrue(store.entries.isEmpty)
    }
}
