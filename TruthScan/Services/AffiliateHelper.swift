import Foundation

/// Amazon アソシエイト（物販アフィリエイト）用の安全なURL生成ヘルパー
enum AffiliateHelper {
    /// 日本向け共通 Amazon アソシエイト ID
    static let amazonJapanTag = "shirokumacamp-22"

    /// ロケールに応じたパーティーグッズ検索 URL を生成する
    static func partyGoodsURL(locale: Locale = .current) -> URL? {
        let isJapan = locale.region?.identifier.uppercased() == "JP"
            || locale.language.languageCode?.identifier == "ja"

        var components = URLComponents()
        components.scheme = "https"

        if isJapan {
            components.host = "www.amazon.co.jp"
            components.path = "/s"
            components.queryItems = [
                URLQueryItem(name: "k", value: "パーティーゲーム 罰ゲーム グッズ"),
                URLQueryItem(name: "tag", value: amazonJapanTag)
            ]
        } else {
            components.host = "www.amazon.com"
            components.path = "/s"
            components.queryItems = [
                URLQueryItem(name: "k", value: "party game board game truth or dare")
            ]
        }
        return components.url
    }
}
