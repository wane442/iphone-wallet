import ActivityKit
import Foundation

struct SpendAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let amount: Int
        let total: Int
        let budget: Int
        let merchant: String
        let card: String
        let isRefund: Bool
        let expiresAt: Date
    }
    var title: String
}
func won(_ n: Int) -> String {
    n.formatted(.number.locale(Locale(identifier: "ko_KR"))) + "원"
}
