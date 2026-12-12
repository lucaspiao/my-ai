import WidgetKit
import SwiftUI
import ActivityKit

struct LumenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LumenAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(LinearGradient(colors: [Color(red: 0.36, green: 0.42, blue: 1.0), Color(red: 0.22, green: 0.85, blue: 1.0)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.title).font(.system(size: 14, weight: .semibold))
                        Text(context.state.status).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(context.state.eta).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                ProgressView(value: max(0, min(context.state.progress, 1)))
                    .tint(Color(red: 0.22, green: 0.85, blue: 1.0))
                HStack {
                    Text(context.state.step).font(.system(size: 10)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(context.state.progress * 100))%").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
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
                    Text(context.state.eta)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 6) {
                        ProgressView(value: max(0, min(context.state.progress, 1)))
                            .tint(Color(red: 0.22, green: 0.85, blue: 1.0))
                        HStack {
                            Text(context.state.status)
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Text(context.state.step)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(context.state.progress * 100))%")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color(red: 0.22, green: 0.85, blue: 1.0))
            } compactTrailing: {
                Text("\(Int(context.state.progress * 100))%")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(red: 0.22, green: 0.85, blue: 1.0))
            } minimal: {
                ProgressView(value: max(0, min(context.state.progress, 1)))
                    .tint(Color(red: 0.22, green: 0.85, blue: 1.0))
                    .frame(width: 22)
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
