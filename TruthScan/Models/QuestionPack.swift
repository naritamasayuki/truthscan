import Foundation

/// 質問パックの種別
enum QuestionPackType: String, CaseIterable, Identifiable, Codable {
    case basic     // 基本パック（無料20問）
    case couple    // カップル向け激辛パック（リワード解放15問）
    case party     // 飲み会向けパック（リワード解放15問）

    var id: String { rawValue }

    /// パック表示名
    var title: String {
        switch self {
        case .basic: return String(localized: "pack.basic.title")
        case .couple: return String(localized: "pack.couple.title")
        case .party: return String(localized: "pack.party.title")
        }
    }

    /// パック説明文
    var subtitle: String {
        switch self {
        case .basic: return String(localized: "pack.basic.subtitle")
        case .couple: return String(localized: "pack.couple.subtitle")
        case .party: return String(localized: "pack.party.subtitle")
        }
    }

    /// SF Symbol アイコン名
    var iconName: String {
        switch self {
        case .basic: return "sparkles"
        case .couple: return "heart.fill"
        case .party: return "wineglass.fill"
        }
    }

    /// 初期状態でロックされているか
    var requiresRewardUnlock: Bool {
        self != .basic
    }
}

/// 個別の質問項目
struct PolygraphQuestion: Identifiable, Equatable {
    let id: String
    let pack: QuestionPackType
    let localizedKey: String

    /// 現在の端末言語に応じた質問テキスト
    var text: String {
        String(localized: String.LocalizationValue(localizedKey))
    }
}

/// お題データおよびリワード解放状態の管理ストア
@MainActor
final class QuestionPackStore: ObservableObject {
    @Published private(set) var unlockedPacks: Set<QuestionPackType> = [.basic]
    @Published var isSpicyModeUnlocked: Bool = false
    @Published var isSpicyModeEnabled: Bool = false

    private let defaults = UserDefaults.standard
    private let unlockedPacksKey = "truthscan.unlockedPacks"
    private let spicyUnlockedKey = "truthscan.spicyModeUnlocked"

    init() {
        loadUnlockState()
    }

    /// 指定パックが利用可能か判定する（プレミアム購入時は全パック解放）
    func isUnlocked(_ pack: QuestionPackType, isPremium: Bool = false) -> Bool {
        isPremium || !pack.requiresRewardUnlock || unlockedPacks.contains(pack)
    }

    /// 辛口判定モードが利用可能か判定する（プレミアム購入時は自動解放）
    func isSpicyModeAvailable(isPremium: Bool = false) -> Bool {
        isPremium || isSpicyModeUnlocked
    }

    /// リワード視聴後にパックを解放する
    func unlockPack(_ pack: QuestionPackType) {
        unlockedPacks.insert(pack)
        let rawValues = unlockedPacks.map(\.rawValue)
        defaults.set(rawValues, forKey: unlockedPacksKey)
    }

    /// リワード視聴後に辛口判定モードを解放する
    func unlockSpicyMode() {
        isSpicyModeUnlocked = true
        isSpicyModeEnabled = true
        defaults.set(true, forKey: spicyUnlockedKey)
    }

    /// パック内の質問一覧を取得する
    func questions(for pack: QuestionPackType) -> [PolygraphQuestion] {
        switch pack {
        case .basic:
            return (1...20).map { index in
                PolygraphQuestion(
                    id: "basic_\(index)",
                    pack: .basic,
                    localizedKey: "question.basic.\(index)"
                )
            }
        case .couple:
            return (1...15).map { index in
                PolygraphQuestion(
                    id: "couple_\(index)",
                    pack: .couple,
                    localizedKey: "question.couple.\(index)"
                )
            }
        case .party:
            return (1...15).map { index in
                PolygraphQuestion(
                    id: "party_\(index)",
                    pack: .party,
                    localizedKey: "question.party.\(index)"
                )
            }
        }
    }

    /// ランダムに1問取得する
    func randomQuestion(from pack: QuestionPackType) -> PolygraphQuestion? {
        questions(for: pack).randomElement()
    }

    private func loadUnlockState() {
        if let saved = defaults.stringArray(forKey: unlockedPacksKey) {
            let restored = saved.compactMap(QuestionPackType.init(rawValue:))
            unlockedPacks = Set(restored).union([.basic])
        }
        isSpicyModeUnlocked = defaults.bool(forKey: spicyUnlockedKey)
    }
}
