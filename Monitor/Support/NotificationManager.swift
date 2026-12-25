import BackgroundTasks
import Combine
import Foundation
@preconcurrency import UserNotifications

/// 本地通知（I10）。
///
/// 只做两件事：
/// 1. 申请/汇报通知权限，被拒绝时给降级说明（不阻塞任何主流程）。
/// 2. 刷新时发现「新的 critical 告警」就投递一条本地通知。
///
/// 不做远程推送（后端用 Bark），也不申请 critical alert 特权。
@MainActor
final class NotificationManager: NSObject, ObservableObject {
    static let shared = NotificationManager()

    enum PermissionState: String, Equatable {
        case unknown
        case authorized
        case denied
        case provisional
        case notDetermined

        var label: String {
            switch self {
            case .authorized: return "已授权"
            case .denied: return "已拒绝"
            case .provisional: return "临时授权"
            case .notDetermined: return "未询问"
            case .unknown: return "未知"
            }
        }

        var isUsable: Bool { self == .authorized || self == .provisional }
    }

    @Published private(set) var permission: PermissionState = .unknown
    @Published private(set) var lastDeliveredTitle: String?

    private var seenAlertKeys: Set<String> = []
    private var primed = false

    func resetBaseline() {
        seenAlertKeys = []
        primed = false
    }

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        Task { [weak self] in await self?.refreshPermission() }
        NotificationCenter.default.addObserver(
            forName: Notification.Name("UIApplicationDidBecomeActiveNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refreshPermission() }
        }
    }

    func refreshPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        permission = Self.map(settings.authorizationStatus)
    }

    @discardableResult
    func requestAuthorization() async -> PermissionState {
        do {
            _ = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .timeSensitive])
        } catch {
            await refreshPermission()
            return permission
        }
        await refreshPermission()
        return permission
    }

    /// 首次刷新只记录基线，不补发历史告警；之后只对新增的 critical 告警发通知。
    func process(summary: Summary) {
        guard let active = summary.alerts?.active else { return }
        let wasPrimed = primed
        let previous = seenAlertKeys
        let critical = active.filter { ($0.severity ?? "") == "critical" }
        let unknownSeverityKeys = Set(active.filter { ($0.severity ?? "").isEmpty }.map { $0.alertKey ?? $0.id })
        let keys = Set(critical.map { $0.alertKey ?? $0.id }).union(previous.intersection(unknownSeverityKeys))
        seenAlertKeys = keys
        primed = true

        if !wasPrimed {
            let currentKeys = keys.union(unknownSeverityKeys)
            UNUserNotificationCenter.current().getDeliveredNotifications { notifications in
                let deliveredIDs = notifications.map { notification in notification.request.identifier }
                Task { @MainActor in
                    let stale = deliveredIDs.filter { id in !currentKeys.contains(id) }
                    if !stale.isEmpty {
                        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: stale)
                    }
                    let deliveredUnknown = Set(deliveredIDs).intersection(unknownSeverityKeys)
                    if !deliveredUnknown.isEmpty {
                        self.seenAlertKeys.formUnion(deliveredUnknown)
                    }
                }
            }
            return
        }

        let removed = previous.subtracting(keys)
        if !removed.isEmpty {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: Array(removed))
        }
        guard permission.isUsable else { return }

        let fresh = critical.filter { !previous.contains($0.alertKey ?? $0.id) }
        guard !fresh.isEmpty else { return }

        for alert in fresh {
            let title = alert.title ?? "监控告警"
            let body = alert.message ?? "检测到新的严重告警"
            deliver(identifier: alert.alertKey ?? alert.id, title: title, body: body)
        }
    }

    private func deliver(identifier: String, title: String, body: String) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.interruptionLevel = settings.timeSensitiveSetting == .enabled ? .timeSensitive : .active
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request) { [weak self] error in
                guard error == nil else { return }
                Task { @MainActor in
                    self?.lastDeliveredTitle = title
                }
            }
        }
    }

    private static func map(_ status: UNAuthorizationStatus) -> PermissionState {
        switch status {
        case .authorized: return .authorized
        case .denied: return .denied
        case .provisional: return .provisional
        case .notDetermined: return .notDetermined
        case .ephemeral: return .provisional
        @unknown default: return .unknown
        }
    }
}

extension NotificationManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}

/// 后台刷新：进入后台时排一次，回来再排下一次。
/// identifier 与 Info.plist 的 BGTaskSchedulerPermittedIdentifiers 保持一致。
enum BackgroundRefresh {
    static let taskIdentifier = "fun.purefeed.monitor.refresh"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // 模拟器 / 未登记 identifier 时会抛错，记录但不阻塞主流程。
            print("[BackgroundRefresh] submit failed: \(error)")
        }
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
    }
}
