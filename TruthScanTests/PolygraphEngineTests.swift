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
}
