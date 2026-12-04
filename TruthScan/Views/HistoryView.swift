import SwiftUI

/// 結果履歴および「今日のウソつきランキング」表示画面
struct HistoryView: View {
    @ObservedObject var historyStore: HistoryStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: DisplayMode = .ranking
    @State private var isShowingClearConfirm = false

    enum DisplayMode: String, CaseIterable, Identifiable {
        case ranking
        case recent

        var id: String { rawValue }
    }

    private var displayedRecords: [PolygraphHistoryRecord] {
        selectedTab == .ranking ? historyStore.rankedRecords : historyStore.records
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $selectedTab) {
                    Text(String(localized: "history.tab.ranking")).tag(DisplayMode.ranking)
                    Text(String(localized: "history.tab.recent")).tag(DisplayMode.recent)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if displayedRecords.isEmpty {
                    ContentUnavailableView(
                        String(localized: "history.empty.title"),
                        systemImage: "trophy",
                        description: Text(String(localized: "history.empty.subtitle"))
                    )
                } else {
                    List {
                        ForEach(Array(displayedRecords.enumerated()), id: \.element.id) { index, record in
                            HStack(spacing: 12) {
                                if selectedTab == .ranking {
                                    Text("#\(index + 1)")
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(index == 0 ? .red : (index == 1 ? .orange : .secondary))
                                        .frame(width: 34, alignment: .leading)
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(record.playerName)
                                            .font(.subheadline.bold())
                                        Text(record.rank.stampTitle)
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(record.rank.color.opacity(0.16))
                                            .foregroundStyle(record.rank.color)
                                            .clipShape(Capsule())
                                    }
                                    Text(record.questionText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                    Text(record.measuredAt, format: .dateTime.month().day().hour().minute())
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }

                                Spacer()

                                Text("\(record.agitationScore)%")
                                    .font(.title3.bold().monospacedDigit())
                                    .foregroundStyle(record.rank.color)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(String(localized: "history.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.close")) {
                        dismiss()
                    }
                }
                if !historyStore.records.isEmpty {
                    ToolbarItem(placement: .destructiveAction) {
                        Button(String(localized: "history.clear_button"), role: .destructive) {
                            isShowingClearConfirm = true
                        }
                    }
                }
            }
            .alert(String(localized: "history.clear_confirm.title"), isPresented: $isShowingClearConfirm) {
                Button(String(localized: "history.clear_button"), role: .destructive) {
                    historyStore.clearAll()
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "history.clear_confirm.message"))
            }
        }
    }
}
