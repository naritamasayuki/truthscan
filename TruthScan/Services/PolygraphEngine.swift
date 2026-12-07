import AudioToolbox
import Combine
import Foundation
import SwiftUI
import UIKit

/// ポリグラフ全体の状態管理・動揺度計算・フィードバック制御エンジン
@MainActor
final class PolygraphEngine: ObservableObject {
    @Published private(set) var phase: MeasurementPhase = .idle
    @Published private(set) var calibrationProgress: Double = 0.0
    @Published private(set) var calibrationRemainingSeconds: Int = 5
    @Published private(set) var interrogationElapsed: Double = 0.0
    @Published private(set) var liveWaveform: [WaveformPoint] = []
    @Published private(set) var currentAgitationScore: Int = 0
    @Published private(set) var baseline: BaselineMetrics = .empty
    @Published private(set) var lastResult: PolygraphResult?
    @Published var isSoundMuted: Bool = UserDefaults.standard.bool(forKey: "truthscan.isSoundMuted") {
        didSet {
            UserDefaults.standard.set(isSoundMuted, forKey: "truthscan.isSoundMuted")
        }
    }

    /// キャリブレーション秒数
    static let calibrationDuration: TimeInterval = 5.0
    /// 尋問の自動終了秒数
    static let interrogationMaxDuration: TimeInterval = 15.0

    let ppgManager = PPGHeartRateManager()
    let motionVoice = MotionVoiceAnalyzer()

    private var samplingTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var currentQuestionText: String = ""
    private var isSpicyMode: Bool = false

    // キャリブレーション用蓄積配列
    private var calBPMs: [Double] = []
    private var calAmplitudes: [Double] = []
    private var calMotions: [Double] = []
    private var calVoices: [Double] = []
    private var calWaveform: [WaveformPoint] = []
    private var calTime: Double = 0.0

    // 尋問用蓄積配列
    private var intBPMs: [Double] = []
    private var intAmplitudes: [Double] = []
    private var intMotions: [Double] = []
    private var intVoices: [Double] = []
    private var intWaveform: [WaveformPoint] = []
    private var intScores: [Int] = []
    private var intTime: Double = 0.0
    private var lastFeedbackTick: Int = -1

    init() {
        // 低温やけど防止の安全停止イベントを監視
        ppgManager.$didTriggerSafetyStop
            .receive(on: RunLoop.main)
            .sink { [weak self] stopped in
                guard let self, stopped else { return }
                self.handleSafetyStop()
            }
            .store(in: &cancellables)
    }

    /// キャリブレーションを開始する
    func startCalibration(questionText: String, isSpicyMode: Bool) {
        self.currentQuestionText = questionText
        self.isSpicyMode = isSpicyMode
        resetBuffers()

        phase = .waitingForFinger
        // カメラ権限とマイク権限の初回ダイアログ競合を防ぐため、カメラ開始後にマイク・モーションを開始
        ppgManager.startMonitoring { [weak self] in
            guard let self, self.phase == .waitingForFinger || self.phase == .calibrating else { return }
            self.motionVoice.start()
        }

        samplingTimer?.invalidate()
        samplingTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickCalibration()
            }
        }
    }

    /// 尋問フェーズへ移行する
    func startInterrogation() {
        intBPMs.removeAll()
        intAmplitudes.removeAll()
        intMotions.removeAll()
        intVoices.removeAll()
        intWaveform.removeAll()
        intScores.removeAll()
        intTime = 0.0
        interrogationElapsed = 0.0
        currentAgitationScore = 0
        lastFeedbackTick = -1
        liveWaveform.removeAll()

        phase = .interrogating
        samplingTimer?.invalidate()
        samplingTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickInterrogation()
            }
        }
    }

    /// 尋問を終了して判定結果を確定する
    func finishInterrogation() {
        guard phase == .interrogating else { return }
        samplingTimer?.invalidate()
        samplingTimer = nil
        ppgManager.stopMonitoring()
        motionVoice.stop()

        let avgIntBPM = intBPMs.isEmpty ? baseline.averageBPM : (intBPMs.reduce(0, +) / Double(intBPMs.count))
        let maxScore = intScores.max() ?? currentAgitationScore
        let avgScore = intScores.isEmpty ? currentAgitationScore : (intScores.reduce(0, +) / intScores.count)
        // ピーク動揺度と平均動揺度をブレンドして納得感のあるスコアを算出
        let finalScore = min(100, max(0, Int((Double(maxScore) * 0.55 + Double(avgScore) * 0.45).rounded())))
        let rank = Self.verdictRank(for: finalScore)

        let avgIntMotion = intMotions.isEmpty ? 0 : (intMotions.reduce(0, +) / Double(intMotions.count))
        let avgIntVoice = intVoices.isEmpty ? 0 : (intVoices.reduce(0, +) / Double(intVoices.count))

        let result = PolygraphResult(
            questionText: currentQuestionText,
            agitationScore: finalScore,
            rank: rank,
            baselineBPM: baseline.averageBPM,
            interrogationBPM: avgIntBPM,
            motionDeltaScore: max(0, avgIntMotion - baseline.averageMotion),
            voiceDeltaScore: max(0, avgIntVoice - baseline.averageVoiceLevel),
            baselineWaveform: downsampleWaveform(baseline.waveformSamples, targetCount: 45),
            interrogationWaveform: downsampleWaveform(intWaveform, targetCount: 45),
            isSpicyMode: isSpicyMode,
            measuredAt: Date()
        )
        lastResult = result
        phase = .completed

        triggerResultFeedback(rank: rank)
    }

    /// すべての計測をキャンセルして初期状態に戻す
    func cancelAll() {
        samplingTimer?.invalidate()
        samplingTimer = nil
        ppgManager.stopMonitoring()
        motionVoice.stop()
        resetBuffers()
        phase = .idle
    }

    // MARK: - 純粋計算ロジック（テスト対象）

    /// ベースラインと現在値から動揺スコア（0〜100）を算出する
    static func calculateAgitationScore(
        baselineBPM: Double,
        currentBPM: Double,
        baselineAmplitude: Double,
        currentAmplitude: Double,
        baselineMotion: Double,
        currentMotion: Double,
        baselineVoice: Double,
        currentVoice: Double,
        isSpicyMode: Bool
    ) -> Int {
        let safeBaseBPM = max(45.0, baselineBPM)
        let bpmIncreaseRatio = max(0.0, (currentBPM - safeBaseBPM) / safeBaseBPM)
        // 脈拍上昇（+20%で最大50点）
        let bpmComponent = min(50.0, bpmIncreaseRatio * 250.0)

        let safeBaseAmp = max(0.1, baselineAmplitude)
        let ampChaos = abs(currentAmplitude - safeBaseAmp) / safeBaseAmp
        // 振幅の乱れ（最大25点）
        let ampComponent = min(25.0, ampChaos * 30.0)

        let motionDelta = max(0.0, currentMotion - baselineMotion)
        // 指の震え（最大15点）
        let motionComponent = min(15.0, motionDelta * 60.0)

        let voiceDelta = abs(currentVoice - baselineVoice)
        // 声の揺らぎ（最大10点）
        let voiceComponent = min(10.0, voiceDelta * 30.0)

        let rawScore = bpmComponent + ampComponent + motionComponent + voiceComponent
        let multiplier = isSpicyMode ? 1.25 : 1.0
        return min(100, max(0, Int((rawScore * multiplier).rounded())))
    }

    /// 動揺スコアから判定ランクを決定する
    static func verdictRank(for score: Int) -> VerdictRank {
        switch score {
        case 0..<35: return .white
        case 35..<70: return .gray
        default: return .black
        }
    }

    // MARK: - Private

    private func tickCalibration() {
        guard ppgManager.isFingerDetected else {
            // 指が外れたら待機状態に戻す
            if phase == .calibrating {
                phase = .waitingForFinger
                calTime = 0.0
                calibrationProgress = 0.0
                calibrationRemainingSeconds = Int(Self.calibrationDuration)
                calBPMs.removeAll()
                calAmplitudes.removeAll()
                calMotions.removeAll()
                calVoices.removeAll()
                calWaveform.removeAll()
                liveWaveform.removeAll()
            }
            return
        }

        if phase == .waitingForFinger {
            phase = .calibrating
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
        }

        let dt = 1.0 / 15.0
        calTime += dt
        calibrationProgress = min(1.0, calTime / Self.calibrationDuration)
        calibrationRemainingSeconds = max(0, Int(ceil(Self.calibrationDuration - calTime)))

        let point = WaveformPoint(time: calTime, value: ppgManager.latestFilteredWave)
        calWaveform.append(point)
        appendLivePoint(point)

        calBPMs.append(ppgManager.currentBPM)
        calAmplitudes.append(ppgManager.currentAmplitude)
        calMotions.append(motionVoice.currentMotionLevel)
        calVoices.append(motionVoice.currentVoiceLevel)

        if calTime >= Self.calibrationDuration {
            baseline = BaselineMetrics(
                averageBPM: calBPMs.isEmpty ? 72.0 : (calBPMs.reduce(0, +) / Double(calBPMs.count)),
                averageAmplitude: calAmplitudes.isEmpty ? 1.0 : (calAmplitudes.reduce(0, +) / Double(calAmplitudes.count)),
                averageMotion: calMotions.isEmpty ? 0.02 : (calMotions.reduce(0, +) / Double(calMotions.count)),
                averageVoiceLevel: calVoices.isEmpty ? 0.0 : (calVoices.reduce(0, +) / Double(calVoices.count)),
                waveformSamples: calWaveform
            )
            startInterrogation()
        }
    }

    private func tickInterrogation() {
        let dt = 1.0 / 15.0
        intTime += dt
        interrogationElapsed = intTime

        // シミュレータや瞬間的なブレを考慮した波形ポイント記録
        let waveVal = ppgManager.isFingerDetected ? ppgManager.latestFilteredWave : 0.0
        let point = WaveformPoint(time: intTime, value: waveVal)
        intWaveform.append(point)
        appendLivePoint(point)

        #if targetEnvironment(simulator)
        // シミュレータ検証時はリアルな動揺推移を再現
        let simulatedBPM = baseline.averageBPM + (sin(intTime * 0.9) + 0.8) * 9.0
        let simulatedMotion = baseline.averageMotion + abs(sin(intTime * 2.1)) * 0.12
        let simulatedVoice = baseline.averageVoiceLevel + abs(cos(intTime * 1.6)) * 0.15
        intBPMs.append(simulatedBPM)
        intAmplitudes.append(ppgManager.currentAmplitude)
        intMotions.append(simulatedMotion)
        intVoices.append(simulatedVoice)
        let score = Self.calculateAgitationScore(
            baselineBPM: baseline.averageBPM,
            currentBPM: simulatedBPM,
            baselineAmplitude: baseline.averageAmplitude,
            currentAmplitude: ppgManager.currentAmplitude,
            baselineMotion: baseline.averageMotion,
            currentMotion: simulatedMotion,
            baselineVoice: baseline.averageVoiceLevel,
            currentVoice: simulatedVoice,
            isSpicyMode: isSpicyMode
        )
        #else
        intBPMs.append(ppgManager.currentBPM)
        intAmplitudes.append(ppgManager.currentAmplitude)
        intMotions.append(motionVoice.currentMotionLevel)
        intVoices.append(motionVoice.currentVoiceLevel)
        let score = Self.calculateAgitationScore(
            baselineBPM: baseline.averageBPM,
            currentBPM: ppgManager.currentBPM,
            baselineAmplitude: baseline.averageAmplitude,
            currentAmplitude: ppgManager.currentAmplitude,
            baselineMotion: baseline.averageMotion,
            currentMotion: motionVoice.currentMotionLevel,
            baselineVoice: baseline.averageVoiceLevel,
            currentVoice: motionVoice.currentVoiceLevel,
            isSpicyMode: isSpicyMode
        )
        #endif

        currentAgitationScore = score
        intScores.append(score)

        // 1秒ごとの鼓動チック音・触覚フィードバック
        let secTick = Int(intTime)
        if secTick > lastFeedbackTick {
            lastFeedbackTick = secTick
            let style: UIImpactFeedbackGenerator.FeedbackStyle = score >= 70 ? .heavy : (score >= 35 ? .medium : .light)
            UIImpactFeedbackGenerator(style: style).impactOccurred()
            if !isSoundMuted {
                AudioServicesPlaySystemSound(1104)
            }
        }

        if intTime >= Self.interrogationMaxDuration {
            finishInterrogation()
        }
    }

    private func handleSafetyStop() {
        samplingTimer?.invalidate()
        samplingTimer = nil
        motionVoice.stop()
        phase = .safetyStopped
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func appendLivePoint(_ point: WaveformPoint) {
        liveWaveform.append(point)
        if liveWaveform.count > 75 {
            liveWaveform.removeFirst()
        }
    }

    private func downsampleWaveform(_ points: [WaveformPoint], targetCount: Int) -> [WaveformPoint] {
        guard points.count > targetCount, targetCount > 0 else { return points }
        let strideStep = Double(points.count) / Double(targetCount)
        var sampled: [WaveformPoint] = []
        for i in 0..<targetCount {
            let idx = min(points.count - 1, Int(Double(i) * strideStep))
            sampled.append(WaveformPoint(time: Double(i), value: points[idx].value))
        }
        return sampled
    }

    private func resetBuffers() {
        calBPMs.removeAll()
        calAmplitudes.removeAll()
        calMotions.removeAll()
        calVoices.removeAll()
        calWaveform.removeAll()
        intBPMs.removeAll()
        intAmplitudes.removeAll()
        intMotions.removeAll()
        intVoices.removeAll()
        intWaveform.removeAll()
        intScores.removeAll()
        liveWaveform.removeAll()
        calTime = 0.0
        intTime = 0.0
        calibrationProgress = 0.0
        calibrationRemainingSeconds = Int(Self.calibrationDuration)
        interrogationElapsed = 0.0
        currentAgitationScore = 0
    }

    private func triggerResultFeedback(rank: VerdictRank) {
        let generator = UINotificationFeedbackGenerator()
        switch rank {
        case .white:
            generator.notificationOccurred(.success)
            if !isSoundMuted { AudioServicesPlaySystemSound(1025) }
        case .gray:
            generator.notificationOccurred(.warning)
            if !isSoundMuted { AudioServicesPlaySystemSound(1005) }
        case .black:
            generator.notificationOccurred(.error)
            if !isSoundMuted { AudioServicesPlaySystemSound(1006) }
        }
    }
}
