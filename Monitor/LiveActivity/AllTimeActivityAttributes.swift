import ActivityKit
import Foundation

/// 灵动岛 / 实时活动共享类型：同时编入 app target 与 AllTimeWidgets 扩展 target。
struct AllTimeActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String        // 如「韩语学习」「服务器状态」
        var subtitle: String     // 如「专注 25 分钟」「集群待命」
        var kind: String         // "study" | "plan" | "server"
        var startDate: Date
        var endDate: Date?       // 倒计时结束；nil 表示正计时/状态展示
        var statusText: String   // 状态文案，可空串

        public init(title: String,
                    subtitle: String,
                    kind: String,
                    startDate: Date,
                    endDate: Date?,
                    statusText: String) {
            self.title = title
            self.subtitle = subtitle
            self.kind = kind
            self.startDate = startDate
            self.endDate = endDate
            self.statusText = statusText
        }
    }

    var sessionID: String

    public init(sessionID: String) {
        self.sessionID = sessionID
    }
}
