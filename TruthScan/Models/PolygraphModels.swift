import Foundation
import SwiftUI

/// ポリグラフ計測のフェーズ
enum MeasurementPhase: Equatable {
    case idle
    case waitingForFinger
    case calibrating
    case interrogating
    case completed
    case safetyStopped
}

/// 判定結果のランク
enum VerdictRank: String, Codable, CaseIterable {
    case white // シロ（真実）
    case gray  // グレー（動揺あり）
    case black // クロ（ウソ濃厚！）

    /// ランクに応じたテーマカラー
    var color: Color {
        switch self {
        case .white: return .green
        case .gray: return .orange
        case .black: return .red
        }
    }

    /// 結果スタンプの表示タイトルキー
    var stampTitle: String {
        switch self {
        case .white: return String(localized: "verdict.white.stamp")
        case .gray: return String(localized: "verdict.gray.stamp")
        case .black: return String(localized: "verdict.black.stamp")
        }
    }

    /// 結果コメント
    var descriptionText: String {
        switch self {
        case .white: return String(localized: "verdict.white.desc")
        case .gray: return String(localized: "verdict.gray.desc")
        case .black: return String(localized: "verdict.black.desc")
        }
    }
}

/// 波形グラフ描画用のデータポイント
struct WaveformPoint: Identifiable, Equatable {
    let id = UUID()
    let time: Double
    let value: Double
}

/// 平常時（キャリブレーション）のベースラインデータ
struct BaselineMetrics: Equatable {
    let averageBPM: Double
    let averageAmplitude: Double
    let averageMotion: Double
    let averageVoiceLevel: Double
    let waveformSamples: [WaveformPoint]

    static let empty = BaselineMetrics(
        averageBPM: 72.0,
        averageAmplitude: 1.0,
        averageMotion: 0.02,
        averageVoiceLevel: 0.05,
        waveformSamples: []
    )
}

/// 判定結果データ一式
struct PolygraphResult: Identifiable, Equatable {
    let id = UUID()
    let questionText: String
    let agitationScore: Int // 0 〜 100
    let rank: VerdictRank
    let baselineBPM: Double
    let interrogationBPM: Double
    let motionDeltaScore: Double
    let voiceDeltaScore: Double
    let baselineWaveform: [WaveformPoint]
    let interrogationWaveform: [WaveformPoint]
    let isSpicyMode: Bool
    let measuredAt: Date

    /// 脈拍の変化量（BPM差分）
    var bpmDifference: Int {
        Int((interrogationBPM - baselineBPM).rounded())
    }
}
