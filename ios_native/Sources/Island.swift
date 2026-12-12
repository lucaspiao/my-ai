import Foundation
import ActivityKit

@MainActor
final class Island {
    static let shared = Island()
    private var activity: Activity<LumenAttributes>?

    func start(status: String, detail: String, progress: Double, step: String, eta: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if activity != nil {
            update(status: status, detail: detail, progress: progress, step: step, eta: eta)
            return
        }
        let attributes = LumenAttributes(title: "Lumen")
        let content = ActivityContent(
            state: LumenAttributes.ContentState(status: status, detail: detail, progress: progress, step: step, eta: eta),
            staleDate: nil
        )
        activity = try? Activity.request(attributes: attributes, content: content, pushType: nil)
    }

    func update(status: String, detail: String, progress: Double, step: String, eta: String) {
        guard let activity else { return }
        let content = ActivityContent(
            state: LumenAttributes.ContentState(status: status, detail: detail, progress: progress, step: step, eta: eta),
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
