import Foundation
import ActivityKit

@MainActor
final class Island {
    static let shared = Island()
    private var activity: Activity<LumenAttributes>?

    func start(status: String, detail: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if activity != nil {
            update(status: status, detail: detail)
            return
        }
        let attributes = LumenAttributes(title: "Lumen")
        let content = ActivityContent(
            state: LumenAttributes.ContentState(status: status, detail: detail),
            staleDate: nil
        )
        activity = try? Activity.request(attributes: attributes, content: content, pushType: nil)
    }

    func update(status: String, detail: String) {
        guard let activity else { return }
        let content = ActivityContent(
            state: LumenAttributes.ContentState(status: status, detail: detail),
            staleDate: nil
        )
        Task { await activity.update(content) }
    }

    func end() {
        guard let activity else { return }
        let content = ActivityContent(state: activity.contentState, staleDate: nil)
        Task { await activity.end(content, dismissalPolicy: .immediate) }
        self.activity = nil
    }
}
