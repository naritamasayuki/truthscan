import AVFoundation
import Combine
import CoreVideo
import Foundation
import os
import UIKit

/// PPG（光電容積脈波）の信号処理を行う純粋ロジッククラス
/// カメラフレームから得られた赤チャンネル平均値の時系列から、脈波・BPM・振幅を算出する
final class PPGSignalProcessor {
    private var rawRedBuffer: [Double] = []
    private var timestamps: [TimeInterval] = []
    private var filteredBuffer: [Double] = []

    /// 30fps想定のバッファ上限（約8秒分）
    private let maxSamples = 240
    /// DC成分除去用の移動平均ウィンドウサイズ（約0.6秒）
    private let dcWindowSize = 18
    /// 平滑化（ローパス）用の移動平均ウィンドウサイズ
    private let smoothWindowSize = 5

    /// 最新のサンプルを追加し、フィルタ済み脈波値と推定BPM・振幅を返す
    func appendSample(redAverage: Double, timestamp: TimeInterval) -> (filteredValue: Double, bpm: Double, amplitude: Double) {
        rawRedBuffer.append(redAverage)
        timestamps.append(timestamp)

        if rawRedBuffer.count > maxSamples {
            rawRedBuffer.removeFirst()
            timestamps.removeFirst()
        }

        // DC成分（ベースライン輝度）を移動平均で差し引く
        let dcSlice = rawRedBuffer.suffix(dcWindowSize)
        let dcMean = dcSlice.reduce(0, +) / Double(dcSlice.count)
        let acValue = redAverage - dcMean

        filteredBuffer.append(acValue)
        if filteredBuffer.count > maxSamples {
            filteredBuffer.removeFirst()
        }

        // 平滑化フィルタ
        let smoothSlice = filteredBuffer.suffix(smoothWindowSize)
        let smoothed = smoothSlice.reduce(0, +) / Double(smoothSlice.count)

        let bpm = estimateBPM()
        let amplitude = estimateAmplitude()
        return (smoothed, bpm, amplitude)
    }

    /// バッファをリセットする
    func reset() {
        rawRedBuffer.removeAll()
        timestamps.removeAll()
        filteredBuffer.removeAll()
    }

    /// ピーク間隔からBPMを推定する
    private func estimateBPM() -> Double {
        guard filteredBuffer.count >= 45, timestamps.count == filteredBuffer.count else {
            return 72.0
        }

        // 直近約4秒（120サンプル）を対象にピークを検出
        let count = min(120, filteredBuffer.count)
        let startIndex = filteredBuffer.count - count
        let slice = Array(filteredBuffer[startIndex...])
        let timeSlice = Array(timestamps[startIndex...])

        let mean = slice.reduce(0, +) / Double(slice.count)
        let variance = slice.reduce(0) { $0 + pow($1 - mean, 2) } / Double(slice.count)
        let stdDev = sqrt(variance)
        let threshold = max(0.05, stdDev * 0.35)

        var peakTimes: [TimeInterval] = []
        for i in 2..<(slice.count - 2) {
            let current = slice[i]
            if current > threshold,
               current > slice[i - 1], current >= slice[i - 2],
               current > slice[i + 1], current >= slice[i + 2] {
                if let lastPeak = peakTimes.last {
                    // 不応期 0.35秒未満の連続ピークは無視（最大約171BPM相当）
                    if timeSlice[i] - lastPeak >= 0.35 {
                        peakTimes.append(timeSlice[i])
                    }
                } else {
                    peakTimes.append(timeSlice[i])
                }
            }
        }

        guard peakTimes.count >= 2 else { return 72.0 }

        var intervals: [TimeInterval] = []
        for i in 1..<peakTimes.count {
            let dt = peakTimes[i] - peakTimes[i - 1]
            if dt >= 0.35 && dt <= 1.5 {
                intervals.append(dt)
            }
        }

        guard !intervals.isEmpty else { return 72.0 }
        let avgInterval = intervals.reduce(0, +) / Double(intervals.count)
        let rawBPM = 60.0 / avgInterval
        return min(max(rawBPM, 48.0), 165.0)
    }

    /// 直近2秒の波形振幅（標準偏差）を算出する
    private func estimateAmplitude() -> Double {
        let slice = filteredBuffer.suffix(60)
        guard slice.count >= 10 else { return 0.5 }
        let mean = slice.reduce(0, +) / Double(slice.count)
        let variance = slice.reduce(0) { $0 + pow($1 - mean, 2) } / Double(slice.count)
        return sqrt(variance)
    }
}

/// カメラ＋トーチを用いたリアルタイム指先PPG計測マネージャー
@MainActor
final class PPGHeartRateManager: NSObject, ObservableObject {
    @Published private(set) var isFingerDetected: Bool = false
    @Published private(set) var currentBPM: Double = 72.0
    @Published private(set) var currentAmplitude: Double = 0.5
    @Published private(set) var latestFilteredWave: Double = 0.0
    @Published private(set) var permissionDenied: Bool = false
    @Published private(set) var didTriggerSafetyStop: Bool = false
    @Published private(set) var remainingTorchSeconds: Int = 45
    @Published private(set) var errorMessage: String?

    /// 低温やけど防止のための最大連続トーチ点灯時間（秒）
    static let maxTorchDurationSeconds: TimeInterval = 45.0

    private let logger = Logger(subsystem: "com.truthscan.liedetector", category: "PPGHeartRate")
    private let session = AVCaptureSession()
    private let videoQueue = DispatchQueue(label: "com.truthscan.ppg.videoQueue", qos: .userInteractive)
    private let processor = PPGSignalProcessor()

    private var activeDevice: AVCaptureDevice?
    private var safetyTimer: Timer?
    private var torchStartTime: Date?
    private var simulatorTimer: Timer?
    private var simulatorElapsed: Double = 0.0
    private var isRunning = false
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        setupLifecycleObservers()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// カメラ権限を確認して計測セッションを開始する
    func startMonitoring() {
        guard !isRunning else { return }
        didTriggerSafetyStop = false
        errorMessage = nil
        processor.reset()

        #if targetEnvironment(simulator)
        startSimulatorDemoMode()
        return
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStartCapture()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted {
                        self.configureAndStartCapture()
                    } else {
                        self.permissionDenied = true
                        self.errorMessage = String(localized: "error.camera.denied")
                    }
                }
            }
        case .denied, .restricted:
            permissionDenied = true
            errorMessage = String(localized: "error.camera.denied")
        @unknown default:
            permissionDenied = true
            errorMessage = String(localized: "error.camera.unavailable")
        }
        #endif
    }

    /// 計測セッションとトーチを安全に停止する
    func stopMonitoring() {
        isRunning = false
        safetyTimer?.invalidate()
        safetyTimer = nil
        simulatorTimer?.invalidate()
        simulatorTimer = nil
        torchStartTime = nil
        remainingTorchSeconds = Int(Self.maxTorchDurationSeconds)

        #if !targetEnvironment(simulator)
        let deviceToTurnOff = activeDevice
        videoQueue.async { [weak self] in
            if let device = deviceToTurnOff, device.hasTorch {
                do {
                    try device.lockForConfiguration()
                    if device.torchMode != .off {
                        device.torchMode = .off
                    }
                    device.unlockForConfiguration()
                } catch {
                    self?.logger.error("トーチ消灯エラー: \(error.localizedDescription, privacy: .public)")
                }
            }
            if self?.session.isRunning == true {
                self?.session.stopRunning()
            }
        }
        #endif
    }

    /// 背面広角カメラとトーチのセットアップを行う
    private func configureAndStartCapture() {
        isRunning = true
        torchStartTime = Date()
        remainingTorchSeconds = Int(Self.maxTorchDurationSeconds)
        startSafetyTimer()

        videoQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .low

            // 既存の入出力をクリア
            for input in self.session.inputs {
                self.session.removeInput(input)
            }
            for output in self.session.outputs {
                self.session.removeOutput(output)
            }

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
                Task { @MainActor in
                    self.errorMessage = String(localized: "error.camera.unavailable")
                    self.stopMonitoring()
                }
                self.session.commitConfiguration()
                return
            }

            self.activeDevice = device

            do {
                let input = try AVCaptureDeviceInput(device: device)
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }

                let output = AVCaptureVideoDataOutput()
                output.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: NSNumber(value: kCVPixelFormatType_32BGRA)
                ]
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: self.videoQueue)

                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                }

                self.session.commitConfiguration()
                self.session.startRunning()

                // 30fps固定・低〜中出力トーチ点灯（低温やけど対策）
                try device.lockForConfiguration()
                device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
                device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
                if device.hasTorch && device.isTorchModeSupported(.on) {
                    try device.setTorchModeOn(level: 0.35)
                }
                device.unlockForConfiguration()
            } catch {
                self.logger.error("カメラ起動エラー: \(error.localizedDescription, privacy: .public)")
                self.session.commitConfiguration()
                Task { @MainActor in
                    self.errorMessage = String(localized: "error.camera.unavailable")
                    self.stopMonitoring()
                }
            }
        }
    }

    /// 低温やけど防止用タイマー（45秒経過で強制消灯）
    private func startSafetyTimer() {
        safetyTimer?.invalidate()
        safetyTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning, let start = self.torchStartTime else { return }
                let elapsed = Date().timeIntervalSince(start)
                let remaining = max(0, Int(ceil(Self.maxTorchDurationSeconds - elapsed)))
                self.remainingTorchSeconds = remaining

                if elapsed >= Self.maxTorchDurationSeconds {
                    self.logger.warning("安全装置作動: トーチ点灯上限(\(Self.maxTorchDurationSeconds)秒)に達したため自動停止します")
                    self.didTriggerSafetyStop = true
                    self.stopMonitoring()
                }
            }
        }
    }

    /// シミュレータ環境用のデモ波形生成（UI検証・スクリーンショット用）
    private func startSimulatorDemoMode() {
        isRunning = true
        isFingerDetected = true
        torchStartTime = Date()
        simulatorElapsed = 0.0
        startSafetyTimer()

        simulatorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.simulatorElapsed += 1.0 / 30.0
                let t = self.simulatorElapsed
                // 心拍風の2峰性合成波（PPGらしい波形）
                let simulatedBPM = 74.0 + sin(t * 0.4) * 6.0
                let freq = simulatedBPM / 60.0
                let primary = sin(2.0 * .pi * freq * t)
                let dicrotic = 0.35 * sin(4.0 * .pi * freq * t - 0.8)
                let noise = Double.random(in: -0.08...0.08)
                self.latestFilteredWave = (primary + dicrotic + noise) * 1.4
                self.currentBPM = simulatedBPM
                self.currentAmplitude = 1.2 + abs(sin(t * 0.3)) * 0.4
            }
        }
    }

    /// アプリがバックグラウンドへ移行する際は即座にトーチを消灯する
    private func setupLifecycleObservers() {
        let resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stopMonitoring()
            }
        }
        observers.append(resignObserver)
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
extension PPGHeartRateManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let buffer = baseAddress.assumingMemoryBound(to: UInt8.self)

        // 高速化のため4ピクセルおきにサンプリングしてRGB平均を算出
        var redSum: Double = 0
        var greenSum: Double = 0
        var blueSum: Double = 0
        var sampleCount: Double = 0

        let step = 4
        for y in stride(from: 0, to: height, by: step) {
            let rowOffset = y * bytesPerRow
            for x in stride(from: 0, to: width, by: step) {
                let pixelOffset = rowOffset + x * 4
                let b = Double(buffer[pixelOffset])
                let g = Double(buffer[pixelOffset + 1])
                let r = Double(buffer[pixelOffset + 2])
                blueSum += b
                greenSum += g
                redSum += r
                sampleCount += 1
            }
        }

        guard sampleCount > 0 else { return }
        let meanRed = redSum / sampleCount
        let meanGreen = greenSum / sampleCount
        let meanBlue = blueSum / sampleCount

        // 指先検知判定（赤が支配的で十分な輝度がある状態）
        let fingerPresent = meanRed > 140.0 && meanRed > meanGreen * 1.55 && meanRed > meanBlue * 1.55
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds

        Task { @MainActor [weak self] in
            guard let self, self.isRunning else { return }
            self.isFingerDetected = fingerPresent
            if fingerPresent {
                let result = self.processor.appendSample(redAverage: meanRed, timestamp: timestamp)
                self.latestFilteredWave = result.filteredValue
                self.currentBPM = result.bpm
                self.currentAmplitude = result.amplitude
            } else {
                self.latestFilteredWave = 0.0
            }
        }
    }
}
