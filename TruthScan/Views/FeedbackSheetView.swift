import os
import SwiftUI

/// 完全匿名フィードバック送信シート（FormSubmit 利用）
struct FeedbackSheetView: View {
    enum Category: String, CaseIterable, Identifiable {
        case feature
        case bug
        case other

        var id: String { rawValue }

        var title: String {
            switch self {
            case .feature: return String(localized: "feedback.category.feature")
            case .bug: return String(localized: "feedback.category.bug")
            case .other: return String(localized: "feedback.category.other")
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var category: Category = .feature
    @State private var messageText: String = ""
    @State private var isSending: Bool = false
    @State private var didSend: Bool = false
    @State private var errorMessage: String?

    private let logger = Logger(subsystem: "com.truthscan.liedetector", category: "Feedback")
    private static let endpointURL = URL(string: "https://formsubmit.co/ajax/doronko.narunaru@gmail.com")!

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text(String(localized: "feedback.section.category"))) {
                    Picker(String(localized: "feedback.section.category"), selection: $category) {
                        ForEach(Category.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(
                    header: Text(String(localized: "feedback.section.message")),
                    footer: Text(String(localized: "feedback.anonymous_note"))
                ) {
                    TextEditor(text: $messageText)
                        .frame(minHeight: 120)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if didSend {
                    Section {
                        Label(String(localized: "feedback.sent_success"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                Section {
                    Button {
                        Task {
                            await sendFeedback()
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if isSending {
                                ProgressView()
                            } else {
                                Text(String(localized: "feedback.send_button"))
                                    .font(.headline)
                            }
                            Spacer()
                        }
                    }
                    .disabled(
                        isSending ||
                        didSend ||
                        messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
            .navigationTitle(String(localized: "feedback.title"))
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

    private func sendFeedback() async {
        let trimmed = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSending = true
        errorMessage = nil
        defer { isSending = false }

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "8"
        let payload: [String: String] = [
            "_subject": "【嘘発見器 TruthScan】匿名フィードバック（\(category.rawValue)）",
            "category": category.rawValue,
            "message": trimmed,
            "appVersion": "\(version) (\(build))",
            "locale": Locale.current.identifier
        ]

        var request = URLRequest(url: Self.endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                logger.error("フィードバック送信HTTPエラー")
                errorMessage = String(localized: "feedback.error.send_failed")
                return
            }
            didSend = true
            messageText = ""
        } catch {
            logger.error("フィードバック送信エラー: \(error.localizedDescription, privacy: .public)")
            errorMessage = String(localized: "feedback.error.send_failed")
        }
    }
}
