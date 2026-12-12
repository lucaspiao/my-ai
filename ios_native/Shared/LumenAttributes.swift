import Foundation
import ActivityKit

/// 灵动岛 / 实时活动 的数据结构（App 与 Widget 共用）
struct LumenAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var status: String
        var detail: String
        var progress: Double   // 0...1
        var step: String       // 当前步骤
        var eta: String        // 预计完成
    }
    var title: String
}
