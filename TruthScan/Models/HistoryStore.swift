import Foundation

/// 計測結果の履歴レコード（ランキング・振り返り用）
struct PolygraphHistoryRecord: Identifiable, Codable, Equatable {
    let id: UUID
    var playerName: String
    let questionText: String
    let agitationScore: Int
    let rank: VerdictRank
    let bpmDifference: Int
    let isSpicyMode: Bool
    let measuredAt: Date

    init(
        id: UUID = UUID(),
        playerName: String,
        questionText: String,
        agitationScore: Int,
        rank: VerdictRank,
        bpmDifference: Int,
        isSpicyMode: Bool,
        measuredAt: Date = Date()
    ) {
        self.id = id
        self.playerName = playerName
        self.questionText = questionText
        self.agitationScore = agitationScore
        self.rank = rank
        self.bpmDifference = bpmDifference
        self.isSpicyMode = isSpicyMode
        self.measuredAt = measuredAt
    }
}

/// 計測履歴およびランキングデータの永続化ストア
@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var records: [PolygraphHistoryRecord] = []

    private let defaults: UserDefaults
    private let storageKey = "truthscan.historyRecords"
    private let maxRecords = 50

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    /// 計測結果を履歴の先頭に追加して保存する
    @discardableResult
    func addResult(_ result: PolygraphResult, playerName: String = "") -> PolygraphHistoryRecord {
        let trimmed = playerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty
            ? String(format: String(localized: "history.default_player"), records.count + 1)
            : trimmed

        let record = PolygraphHistoryRecord(
            playerName: resolvedName,
            questionText: result.questionText,
            agitationScore: result.agitationScore,
            rank: result.rank,
            bpmDifference: result.bpmDifference,
            isSpicyMode: result.isSpicyMode,
            measuredAt: result.measuredAt
        )
        records.insert(record, at: 0)
        if records.count > maxRecords {
            records = Array(records.prefix(maxRecords))
        }
        save()
        return record
    }

    /// 既存レコードのプレイヤー名を更新する
    func updatePlayerName(id: UUID, name: String) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        records[index].playerName = trimmed
        save()
    }

    /// 動揺スコアの高い順（ウソつきランキング順）に並べた一覧を返す
    var rankedRecords: [PolygraphHistoryRecord] {
        records.sorted { lhs, rhs in
            if lhs.agitationScore != rhs.agitationScore {
                return lhs.agitationScore > rhs.agitationScore
            }
            return lhs.measuredAt > rhs.measuredAt
        }
    }

    /// 履歴をすべて削除する
    func clearAll() {
        records.removeAll()
        defaults.removeObject(forKey: storageKey)
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey) else { return }
        if let decoded = try? JSONDecoder().decode([PolygraphHistoryRecord].self, from: data) {
            records = decoded
        }
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(records) {
            defaults.set(encoded, forKey: storageKey)
        }
    }
}
