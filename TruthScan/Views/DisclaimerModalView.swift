import SwiftUI

/// 初回起動時に表示する免責事項同意モーダル
struct DisclaimerModalView: View {
    let onAccept: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform.path.ecg.rectangle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.green)
                        Text(String(localized: "disclaimer.title"))
                            .font(.title2.bold())
                    }
                    .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 12) {
                        Label(String(localized: "disclaimer.point1.title"), systemImage: "party.popper.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Text(String(localized: "disclaimer.point1.body"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 12) {
                        Label(String(localized: "disclaimer.point2.title"), systemImage: "flashlight.on.fill")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        Text(String(localized: "disclaimer.point2.body"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 12) {
                        Label(String(localized: "disclaimer.point3.title"), systemImage: "lock.shield.fill")
                            .font(.headline)
                            .foregroundStyle(.blue)
                        Text(String(localized: "disclaimer.point3.body"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    onAccept()
                } label: {
                    Text(String(localized: "disclaimer.accept"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .padding()
                .background(.ultraThinMaterial)
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }
}
