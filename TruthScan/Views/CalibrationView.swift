import AVFoundation
import SwiftUI
import UIKit

/// キャリブレーション（平常時ベースライン計測）画面
struct CalibrationView: View {
    @ObservedObject var engine: PolygraphEngine
    var playerBadge: String? = nil
    let onCancel: () -> Void

    @State private var pulseAnimation = false

    var body: some View {
        VStack(spacing: 20) {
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

            Spacer(minLength: 4)

            // 指先ガイド＋ライブカメラ確認窓＋カウントダウンリング
            ZStack {
                #if !targetEnvironment(simulator)
                CameraPreviewCircle(session: engine.ppgManager.captureSession)
                    .frame(width: 132, height: 132)
                    .clipShape(Circle())
                    .opacity(0.45)
                #endif

                Circle()
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 10)
                    .frame(width: 150, height: 150)

                Circle()
                    .trim(from: 0, to: engine.calibrationProgress)
                    .stroke(
                        engine.ppgManager.isFingerDetected ? Color.green : Color.orange,
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .frame(width: 150, height: 150)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: engine.calibrationProgress)

                VStack(spacing: 6) {
                    if engine.ppgManager.isFingerDetected {
                        Text("\(engine.calibrationRemainingSeconds)")
                            .font(.system(size: 46, weight: .black, design: .rounded))
                            .foregroundStyle(.green)
                            .contentTransition(.numericText())
                        Text("BPM: \(Int(engine.ppgManager.currentBPM.rounded()))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "hand.point.up.left.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(.orange)
                            .scaleEffect(pulseAnimation ? 1.12 : 0.95)
                            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulseAnimation)
                        Text(String(localized: "calibration.place_finger_short"))
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                    }
                }
            }

            VStack(spacing: 8) {
                Text(
                    engine.ppgManager.isFingerDetected
                        ? String(localized: "calibration.finger_detected")
                        : String(localized: "calibration.waiting_finger")
                )
                .font(.title3.bold())
                .multilineTextAlignment(.center)

                Text(String(localized: "calibration.instruction"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            if engine.ppgManager.permissionDenied {
                VStack(spacing: 10) {
                    Text(String(localized: "error.camera.denied"))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                    Button(String(localized: "common.open_settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
                .padding(.horizontal)
            }

            LivePolygraphChart(
                points: engine.liveWaveform,
                lineColor: .green
            )
            .padding(.horizontal)

            Spacer()
        }
        .padding(.top, 12)
        .onAppear {
            pulseAnimation = true
        }
    }
}

/// 指先位置合わせ用の小型カメラプレビュービュー
private struct CameraPreviewCircle: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
