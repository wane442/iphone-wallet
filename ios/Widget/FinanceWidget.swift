import ActivityKit
import WidgetKit
import SwiftUI

@main
struct FinanceWidgetBundle: WidgetBundle {
    var body: some Widget { FinanceActivityWidget() }
}

struct FinanceActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SpendAttributes.self) { context in
            if context.isStale {
                HStack {
                    Image(systemName: "wallet.bifold")
                    Text("결제 알림 종료")
                    Spacer()
                    Text("앱에서 지출 확인").font(.caption)
                }.padding().activityBackgroundTint(Color.black.opacity(0.95)).activitySystemActionForegroundColor(.white)
            } else {
                ActivityDetail(state: context.state)
                    .padding(16)
                    .activityBackgroundTint(Color(red: 0.07, green: 0.12, blue: 0.11))
                    .activitySystemActionForegroundColor(.white)
            }
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.isStale ? "종료" : "최근 결제", systemImage: "wallet.bifold")
                        .font(.caption).foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.isStale { Countdown(end: context.state.expiresAt) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        Text("결제 알림 종료 · 앱에서 확인").font(.caption)
                    } else {
                        ActivityDetail(state: context.state).padding(.bottom, 5)
                    }
                }
            } compactLeading: {
                Image(systemName: context.isStale ? "checkmark" : "wallet.bifold").foregroundStyle(.mint)
            } compactTrailing: {
                if context.isStale {
                    Text("종료").font(.caption)
                } else {
                    Text(won(context.state.total)).font(.caption2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                }
            } minimal: {
                Image(systemName: context.isStale ? "checkmark" : "wallet.bifold").foregroundStyle(.mint)
            }.keylineTint(.mint)
        }
    }
}
struct Countdown: View {
    let end: Date
    var body: some View {
        if end > Date() {
            Text(timerInterval: Date()...end, countsDown: true).monospacedDigit().font(.caption).foregroundStyle(.secondary)
        } else { Text("00:00").font(.caption) }
    }
}
struct ActivityDetail: View {
    let state: SpendAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("이번 달 누적 지출").font(.caption).foregroundStyle(.secondary)
                    Text(won(state.total)).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(state.isRefund ? "취소·환불" : "최근 결제").font(.caption).foregroundStyle(.secondary)
                    Text((state.isRefund ? "+" : "−") + won(state.amount)).font(.subheadline.weight(.semibold)).foregroundStyle(.mint).monospacedDigit()
                }
            }
            Text("\(state.card) · \(state.merchant)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if state.budget > 0 {
                ProgressView(value: min(1,max(0,Double(state.total)/Double(state.budget)))).tint(.mint)
                HStack {
                    Text("남은 예산").foregroundStyle(.secondary)
                    Spacer()
                    Text(won(state.budget - state.total)).fontWeight(.semibold)
                }.font(.caption2)
            }
        }.foregroundStyle(.white)
    }
}
