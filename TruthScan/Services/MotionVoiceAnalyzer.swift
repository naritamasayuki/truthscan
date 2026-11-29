import AVFoundation
import CoreMotion
import Foundation
import os

/// ジャイロ・加速度（指の震え）およびマイク（声の揺らぎ）を計測する補助センサーマネージャー
@MainActor
final class MotionVoiceAnalyzer: ObservableObject {
    @Published private(set) var currentMotionLevel: Double = 0.0
    @Published private(set) var currentVoiceLevel: Double = 0.0
    @Published private(set) var isMicrophoneActive: Bool = false

    private let logger = Logger(subsystem: "com.truthscan.liedetector", category: "MotionVoice")
    private let motionManager = CMMotionManager()
    private var audioEngine: AVAudioEngine?
    private var isRunning = false

    /// センサー計測を開始する（マイク未許可でもジャイロのみで安全に動作）
    func start() {
        guard !isRunning else { return }
        isRunning = true
        startMotionUpdates()
        requestAndStartAudioIfPossible()
    }

    /// センサー計測を停止する
    func stop() {
        isRunning = false
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        stopAudioEngine()
    }

    /// CoreMotion で端末の微細な揺れ（回転速度＋ユーザー加速度）を取得する
    private func startMotionUpdates() {
        #if targetEnvironment(simulator)
        currentMotionLevel = 0.02
        return
        #else
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
            guard let self else { return }
            if let error {
                self.logger.error("モーション取得エラー: \(error.localizedDescription, privacy: .public)")
                return
            }
            guard let data else { return }
            let rot = sqrt(
                pow(data.rotationRate.x, 2) +
                pow(data.rotationRate.y, 2) +
                pow(data.rotationRate.z, 2)
            )
            let acc = sqrt(
                pow(data.userAcceleration.x, 2) +
                pow(data.userAcceleration.y, 2) +
                pow(data.userAcceleration.z, 2)
            )
            self.currentMotionLevel = min(1.0, (rot * 0.4 + acc * 1.2))
        }
        #endif
    }

    /// マイク権限を確認し、許可されていれば音量レベルを取得する
    private func requestAndStartAudioIfPossible() {
        #if targetEnvironment(simulator)
        isMicrophoneActive = false
        currentVoiceLevel = 0.0
        return
        #else
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            startAudioEngine()
        case .undetermined:
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                Task { @MainActor in
                    guard let self, self.isRunning, granted else { return }
                    self.startAudioEngine()
                }
            }
        case .denied:
            isMicrophoneActive = false
        @unknown default:
            isMicrophoneActive = false
        }
        #endif
    }

    private func startAudioEngine() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
            try audioSession.setActive(true)

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            guard format.channelCount > 0 else { return }

            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let channelData = buffer.floatChannelData?[0] else { return }
                let frameLength = Int(buffer.frameLength)
                guard frameLength > 0 else { return }

                var sumSquares: Float = 0
                for i in 0..<frameLength {
                    let sample = channelData[i]
                    sumSquares += sample * sample
                }
                let rms = sqrt(sumSquares / Float(frameLength))
                let normalized = min(1.0, Double(rms) * 8.0)

                Task { @MainActor [weak self] in
                    self?.currentVoiceLevel = normalized
                }
            }

            try engine.start()
            self.audioEngine = engine
            self.isMicrophoneActive = true
        } catch {
            logger.error("マイク起動エラー: \(error.localizedDescription, privacy: .public)")
            isMicrophoneActive = false
        }
    }

    private func stopAudioEngine() {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
        isMicrophoneActive = false
    }
}
