import Charts
import SwiftUI

/// リアルタイムポリグラフ波形グラフ（Swift Charts）
struct LivePolygraphChart: View {
    let points: [WaveformPoint]
    let lineColor: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black.opacity(0.88))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(lineColor.opacity(0.5), lineWidth: 1.5)
                )

            if points.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.title2)
                        .foregroundStyle(lineColor.opacity(0.6))
                    Text(String(localized: "waveform.waiting"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Chart(points) { point in
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value("Amplitude", point.value)
                    )
                    .foregroundStyle(lineColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)

                    AreaMark(
                        x: .value("Time", point.time),
                        y: .value("Amplitude", point.value)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [lineColor.opacity(0.32), lineColor.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.14))
                    }
                }
                .chartYScale(domain: -3.5...3.5)
                .padding(12)
            }
        }
        .frame(height: 170)
    }
}

/// 結果画面用の「平常時 vs 回答時」波形比較グラフ
struct ComparisonWaveformChart: View {
    let baselinePoints: [WaveformPoint]
    let interrogationPoints: [WaveformPoint]
    let verdictColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Label(String(localized: "result.chart.baseline"), systemImage: "line.diagonal")
                    .font(.caption)
                    .foregroundStyle(.green)
                Label(String(localized: "result.chart.interrogation"), systemImage: "waveform.path.ecg")
                    .font(.caption)
                    .foregroundStyle(verdictColor)
            }

            Chart {
                ForEach(baselinePoints) { point in
                    LineMark(
                        x: .value("Index", point.time),
                        y: .value("Value", point.value),
                        series: .value("Series", "Baseline")
                    )
                    .foregroundStyle(.green.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [4, 3]))
                    .interpolationMethod(.catmullRom)
                }

                ForEach(interrogationPoints) { point in
                    LineMark(
                        x: .value("Index", point.time),
                        y: .value("Value", point.value),
                        series: .value("Series", "Interrogation")
                    )
                    .foregroundStyle(verdictColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.catmullRom)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: -3.5...3.5)
            .frame(height: 130)
            .padding(10)
            .background(Color.black.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}
