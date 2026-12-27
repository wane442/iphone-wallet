import ActivityKit
import AppIntents
import Foundation

@MainActor
enum SpendActivity {
    static func show(amount: Int, total: Int, budget: Int, merchant: String, card: String, refund: Bool, seconds: Int = 300) async throws {
        let expires = Date().addingTimeInterval(TimeInterval(max(30, min(seconds, 900))))
        let state = SpendAttributes.ContentState(amount: max(0, amount), total: total, budget: max(0, budget), merchant: String(merchant.prefix(70)), card: String(card.prefix(35)), isRefund: refund, expiresAt: expires)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw ActivityError.disabled }
        await endExpired()
        if let existing = Activity<SpendAttributes>.activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
            await existing.update(ActivityContent(state: state, staleDate: expires))
        } else {
            _ = try Activity<SpendAttributes>.request(attributes: SpendAttributes(title: "Wane Finance"), content: ActivityContent(state: state, staleDate: expires), pushType: nil)
        }
        // Best effort only, works while the process is scheduled; iOS may suspend it.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(30, min(seconds, 900))))
            await endExpired()
        }
    }
    static func endExpired() async {
        for activity in Activity<SpendAttributes>.activities where activity.content.state.expiresAt <= Date() {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
    static func stop() async {
        for activity in Activity<SpendAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
    enum ActivityError: LocalizedError {
        case disabled
        var errorDescription: String? { "설정에서 실시간 현황을 허용해 주세요." }
    }
}

struct ShowSpendIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "결제 실시간 현황 표시"
    static var description = IntentDescription("최근 결제와 월간 사용 금액을 다이내믹 아일랜드에 표시합니다.")
    static var openAppWhenRun: Bool = false
    @Parameter(title: "결제 금액") var amount: Int
    @Parameter(title: "이번 달 누적 지출") var total: Int
    @Parameter(title: "월간 예산") var budget: Int
    @Parameter(title: "가맹점") var merchant: String
    @Parameter(title: "카드사") var card: String
    @Parameter(title: "취소·환불 여부", default: false) var refund: Bool
    @Parameter(title: "표시 시간(초)", default: 300) var seconds: Int

    @MainActor func perform() async throws -> some IntentResult {
        try await SpendActivity.show(amount: amount, total: total, budget: budget, merchant: merchant, card: card, refund: refund, seconds: seconds)
        return .result()
    }
}

struct StopSpendIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "결제 실시간 현황 종료"
    static var openAppWhenRun: Bool = false
    @MainActor func perform() async throws -> some IntentResult {
        await SpendActivity.stop()
        return .result()
    }
}


// Register discoverable app shortcuts in addition to the configurable actions.
struct FinanceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowSpendIntent(),
            phrases: ["Show spending in \(.applicationName)", "\(.applicationName) 결제 현황 표시"],
            shortTitle: "결제 현황 표시",
            systemImageName: "wallet.bifold"
        )
        AppShortcut(
            intent: StopSpendIntent(),
            phrases: ["Stop spending activity in \(.applicationName)", "\(.applicationName) 결제 현황 종료"],
            shortTitle: "결제 현황 종료",
            systemImageName: "stop.circle"
        )
    }
}
