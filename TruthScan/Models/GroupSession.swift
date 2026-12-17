import Foundation

/// 「みんなでモード」1人分の判定結果エントリ
struct GroupMeasurementEntry: Identifiable, Equatable {
    let id: UUID
    let playerName: String
    let result: PolygraphResult

    init(id: UUID = UUID(), playerName: String, result: PolygraphResult) {
        self.id = id
        self.playerName = playerName
        self.result = result
    }
}

/// 飲み会・パーティー向け「みんなでモード」（順番に回して全員を判定）状態管理
@MainActor
final class GroupSessionStore: ObservableObject {
    @Published private(set) var isActive: Bool = false
    @Published private(set) var playerNames: [String] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var selectedPack: QuestionPackType = .basic
    @Published private(set) var entries: [GroupMeasurementEntry] = []
    @Published var isShowingSummary: Bool = false

    /// 現在のプレイヤー名
    var currentPlayerName: String {
        guard playerNames.indices.contains(currentIndex) else {
            return Self.defaultPlayerName(index: currentIndex)
        }
        return playerNames[currentIndex]
    }

    /// 進捗バッジ文字列（例: "1 / 4"）
    var progressText: String {
        "\(min(currentIndex + 1, max(1, playerNames.count))) / \(max(1, playerNames.count))"
    }

    /// 次のプレイヤーが存在するか
    var hasNextPlayer: Bool {
        currentIndex + 1 < playerNames.count
    }

    /// 次のプレイヤー名（存在しない場合は nil）
    var nextPlayerName: String? {
        guard hasNextPlayer else { return nil }
        return playerNames[currentIndex + 1]
    }

    /// 動揺スコア降順のランキング
    var rankedEntries: [GroupMeasurementEntry] {
        entries.sorted { $0.result.agitationScore > $1.result.agitationScore }
    }

    /// 最高動揺スコア（ウソつき王）
    var topLiarEntry: GroupMeasurementEntry? {
        rankedEntries.first
    }

    /// グループセッションを開始する
    func startSession(playerNames: [String], pack: QuestionPackType) {
        let sanitized = playerNames.enumerated().map { idx, name in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? Self.defaultPlayerName(index: idx) : trimmed
        }
        self.playerNames = sanitized.isEmpty ? [Self.defaultPlayerName(index: 0), Self.defaultPlayerName(index: 1)] : sanitized
        self.selectedPack = pack
        self.currentIndex = 0
        self.entries = []
        self.isShowingSummary = false
        self.isActive = true
    }

    /// 現在のプレイヤーの結果を記録する（重複記録を防止）
    func recordResult(_ result: PolygraphResult) {
        guard isActive else { return }
        if entries.count > currentIndex {
            entries[currentIndex] = GroupMeasurementEntry(playerName: currentPlayerName, result: result)
        } else {
            entries.append(GroupMeasurementEntry(playerName: currentPlayerName, result: result))
        }
    }

    /// 次のプレイヤーへ進める（全員完了時は false を返す）
    @discardableResult
    func advanceToNextPlayer() -> Bool {
        guard hasNextPlayer else {
            isShowingSummary = true
            return false
        }
        currentIndex += 1
        return true
    }

    /// 同じメンバー・同じパックで最初からやり直す
    func restartSameMembers() {
        currentIndex = 0
        entries = []
        isShowingSummary = false
        isActive = true
    }

    /// グループセッションを終了してホームへ戻る
    func endSession() {
        isActive = false
        isShowingSummary = false
        entries = []
        currentIndex = 0
    }

    static func defaultPlayerName(index: Int) -> String {
        String(localized: "group.player_default \(index + 1)")
    }
}
