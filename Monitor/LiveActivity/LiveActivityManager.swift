import ActivityKit
import Combine
import Foundation

@MainActor
final class LiveActivityManager: ObservableObject {
    static let shared = LiveActivityManager()

    @Published private(set) var isActive: Bool = false
    @Published private(set) var lastError: String?

    /// 当前活动的状态快照：update 时保留 title/kind/startDate/endDate，只改 statusText 与可选 subtitle。
    private var currentState: AllTimeActivityAttributes.ContentState?
    private var currentActivityID: String?
    private var requestGeneration = 0
    private var activityStateObservationTask: Task<Void, Never>? = nil

    private init() {
        // 冷启动时与系统里仍然存在的活动对齐，避免界面状态失真。
        isActive = !Activity<AllTimeActivityAttributes>.activities.isEmpty
        if let existing = Activity<AllTimeActivityAttributes>.activities.first {
            currentActivityID = existing.id
            currentState = existing.content.state
            observeActivity(existing)
        }
    }

    // MARK: - 启动入口

    func startStudy(minutes: Int, title: String = "学习计时") async {
        let safeMinutes = max(1, minutes)
        let start = Date()
        let end = start.addingTimeInterval(TimeInterval(safeMinutes * 60))
        let state = AllTimeActivityAttributes.ContentState(
            title: title,
            subtitle: "专注 \(safeMinutes) 分钟",
            kind: "study",
            startDate: start,
            endDate: end,
            statusText: ""
        )
        await request(state: state)
    }

    func startPlan(title: String, subtitle: String) async {
        let start = Date()
        let state = AllTimeActivityAttributes.ContentState(
            title: title,
            subtitle: subtitle,
            kind: "plan",
            startDate: start,
            endDate: nil,
            statusText: "进行中"
        )
        await request(state: state)
    }

    func startServerStatus(statusText: String) async {
        let start = Date()
        let state = AllTimeActivityAttributes.ContentState(
            title: "服务器状态",
            subtitle: "集群待命",
            kind: "server",
            startDate: start,
            endDate: nil,
            statusText: statusText
        )
        await request(state: state)
    }

    // MARK: - 更新

    func update(statusText: String, subtitle: String? = nil) async {
        guard var newState = currentState else {
            lastError = "灵动岛现在没有在运行，没法更新。"
            isActive = false
            return
        }

        newState.statusText = statusText
        if let newSubtitle = subtitle {
            newState.subtitle = newSubtitle
        }
        requestGeneration += 1
        let generation = requestGeneration

        guard let activity = currentActivity() else {
            currentState = nil
            currentActivityID = nil
            isActive = false
            lastError = "灵动岛活动被系统结束了，请重新上岛。"
            return
        }

        let staleDate = newState.endDate ?? newState.startDate.addingTimeInterval(8 * 3600)
        let content = ActivityContent(state: newState, staleDate: staleDate)

        let activityID = activity.id
        do {
            await activity.update(content)
            guard generation == requestGeneration, currentActivityID == activityID else { return }
            currentState = newState
            isActive = true
            lastError = nil
        } catch {
            guard generation == requestGeneration, currentActivityID == activityID else { return }
            lastError = "更新灵动岛失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 结束

    func endAll() async {
        requestGeneration += 1
        let generation = requestGeneration
        activityStateObservationTask?.cancel()
        activityStateObservationTask = nil
        await endAllActivities()
        guard generation == requestGeneration else { return }
        currentState = nil
        currentActivityID = nil
        isActive = false
        lastError = nil
    }

    private func endAllActivities() async {
        let activities = Activity<AllTimeActivityAttributes>.activities
        for activity in activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // MARK: - 内部实现

    /// 同时只保留一个活动：先清掉旧的，再请求新的。
    private func request(state: AllTimeActivityAttributes.ContentState) async {
        lastError = nil
        requestGeneration += 1
        let generation = requestGeneration
        activityStateObservationTask?.cancel()
        activityStateObservationTask = nil

        await endAllActivities()
        guard generation == requestGeneration else { return }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            currentState = nil
            currentActivityID = nil
            isActive = false
            lastError = "系统已关闭实时活动，请在「设置 > AllTime > 实时活动」中开启后再试。"
            return
        }

        let attributes = AllTimeActivityAttributes(sessionID: UUID().uuidString)
        let staleDate = state.endDate ?? state.startDate.addingTimeInterval(8 * 3600)
        let content = ActivityContent(state: state, staleDate: staleDate)

        do {
            // 自签环境无推送，pushType 传 nil。
            let activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            currentState = state
            currentActivityID = activity.id
            isActive = true
            lastError = nil
            observeActivity(activity)
        } catch {
            currentState = nil
            currentActivityID = nil
            isActive = false
            lastError = "启动灵动岛失败：\(error.localizedDescription)"
        }
    }

    private func observeActivity(_ activity: Activity<AllTimeActivityAttributes>) {
        activityStateObservationTask?.cancel()
        let activityID = activity.id
        activityStateObservationTask = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                if Task.isCancelled {
                    return
                }
                guard let self = self else { return }
                guard self.currentActivityID == activityID else { continue }
                switch state {
                case .ended, .dismissed:
                    self.requestGeneration += 1
                    self.currentState = nil
                    self.currentActivityID = nil
                    self.isActive = false
                    return
                default:
                    continue
                }
            }
        }
    }

    private func currentActivity() -> Activity<AllTimeActivityAttributes>? {
        let activities = Activity<AllTimeActivityAttributes>.activities
        if let id = currentActivityID {
            return activities.first(where: { $0.id == id })
        }
        return activities.first
    }
}
