import WidgetKit
import SwiftUI
import ActivityKit

struct LumenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LumenAttributes.self) { context in
            // 锁屏 / 通知中心
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(LinearGradient(colors: [Color(red: 0.36, green: 0.42, blue: 1.0), Color(red: 0.22, green: 0.85, blue: 1.0)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(.system(size: 14, weight: .semibold))
                    Text(context.state.status)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(context.state.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(14)
            .activityBackgroundTint(Color.black.opacity(0.25))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        Text(context.attributes.title)
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.status)
                        .font(.system(size: 13, weight: .medium))
                }
            } compactLeading: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color(red: 0.22, green: 0.85, blue: 1.0))
            } compactTrailing: {
                Text(context.state.status)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            } minimal: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color(red: 0.22, green: 0.85, blue: 1.0))
            }
        }
    }
}

@main
struct LumenWidgetBundle: WidgetBundle {
    var body: some Widget {
        LumenLiveActivity()
    }
}
