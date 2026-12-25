import Foundation
import SwiftUI

// MARK: - 五模块首屏聚合（GET /api/v1/superapp/overview）
//
// 一次 /overview 填充五段：lifeos / team / learning / cloud / settings。
// 每段带 ok/error；子段失败只降级该段，不拖垮整屏。缺失字段保持 nil，不补 0。

struct SuperAppOverview: Decodable {
    let lifeos: SuperAppLifeOSSection?
    let team: SuperAppTeamSection?
    let learning: SuperAppLearningSection?
    let cloud: SuperAppCloudSection?
    let settings: SuperAppSettingsSection?
    var sectionLastSuccessAt: [String: Date] = [:]
    var staleSections: Set<String> = []
}

extension SuperAppOverview {
    private enum CodingKeys: String, CodingKey {
        case lifeos, team, learning, cloud, settings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func decode<T: Decodable>(_ type: T.Type, _ key: CodingKeys, _ fallback: T) -> T? {
            guard c.contains(key) else { return nil }
            do { return try c.decodeIfPresent(type, forKey: key) }
            catch { return fallback }
        }
        lifeos = decode(SuperAppLifeOSSection.self, .lifeos, SuperAppLifeOSSection(ok: false, error: nil, todayDate: nil, rings: nil, points: nil, news: nil, anki: nil, deeptutor: nil, health: nil))
        team = decode(SuperAppTeamSection.self, .team, SuperAppTeamSection(ok: false, error: nil, monitor: nil, company: nil, tasks: nil, resources: nil, events: nil, links: nil))
        learning = decode(SuperAppLearningSection.self, .learning, SuperAppLearningSection(ok: false, error: nil, anki: nil, deeptutor: nil, languageChannel: nil, links: nil))
        cloud = decode(SuperAppCloudSection.self, .cloud, SuperAppCloudSection(ok: false, error: nil, quota: nil, sources: nil, pcError: nil))
        settings = decode(SuperAppSettingsSection.self, .settings, SuperAppSettingsSection(ok: false, error: nil, version: nil, budget: nil, notifications: nil))
    }
}

// MARK: LifeOS 段

struct SuperAppLifeOSSection: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let todayDate: String?
    let rings: Rings?
    let points: SuperAppPoints?
    let news: SuperAppNews?
    let anki: SuperAppAnkiReview?
    let deeptutor: SuperAppDeepTutor?
    let health: HealthNote?

    enum CodingKeys: String, CodingKey {
        case ok, error, rings, points, news, anki, deeptutor, health
        case todayDate = "today_date"
    }

    struct Rings: Decodable {
        let studyMinutes: Double?
        let steps: Int?
        let activeKcal: Double?
        enum CodingKeys: String, CodingKey {
            case studyMinutes = "study_minutes"
            case steps
            case activeKcal = "active_kcal"
        }
    }

    struct HealthNote: Decodable {
        let source: String?
        let available: Bool?
        let note: String?
    }
}

struct SuperAppPoints: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let todayUsed: Double?
    let teamBudget: Int?
    let babyBudget: Int?
    let babyUsed: Double?
    let balance: Double?
    let balanceQuality: String?
    let updatedAt: String?
    let source: String?
    let note: String?

    enum CodingKeys: String, CodingKey {
        case ok, error, balance, source, note
        case todayUsed = "today_used"
        case teamBudget = "team_budget"
        case babyBudget = "baby_budget"
        case babyUsed = "baby_used"
        case balanceQuality = "balance_quality"
        case updatedAt = "updated_at"
    }
}

struct SuperAppNews: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let todayDate: String?
    let todayCount: Int?
    let items: [Item]?

    enum CodingKeys: String, CodingKey {
        case ok, error, items
        case todayDate = "today_date"
        case todayCount = "today_count"
    }

    struct Item: Decodable, Identifiable {
        let title: String?
        let score: Double?
        let at: String?
        let url: String?
        var id: String { (title ?? "") + (at ?? "") }
    }
}

struct SuperAppAnkiReview: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let source: String?
    let generatedAt: String?
    let stale: Bool?
    let ageSeconds: Int?
    let cardsTotal: Int?
    let dueReview: Int?
    let newCards: Int?
    let learning: Int?
    let todayReviews: Int?
    let todayMinutes: Double?
    let week: [WeekDay]?
    let totalHours: Double?
    let streakDays: Int?

    enum CodingKeys: String, CodingKey {
        case ok, error, source, stale, week, learning
        case generatedAt = "generated_at"
        case ageSeconds = "age_seconds"
        case cardsTotal = "cards_total"
        case dueReview = "due_review"
        case newCards = "new_cards"
        case todayReviews = "today_reviews"
        case todayMinutes = "today_minutes"
        case totalHours = "total_hours"
        case streakDays = "streak_days"
    }

    struct WeekDay: Decodable, Identifiable {
        let date: String?
        let reviews: Int?
        let minutes: Double?
        var id: String { date ?? "\(reviews ?? -1)-\(minutes ?? -1)" }
    }
}

struct SuperAppDeepTutor: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let status: String?
    let source: String?
}

// MARK: 团队段

struct SuperAppTeamSection: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let monitor: SuperAppMonitorSummary?
    let company: SuperAppCompanySummary?
    let tasks: SuperAppTasksSummary?
    let resources: SuperAppResourcesSummary?
    let events: SuperAppEventsSummary?
    let links: SuperAppLinks?
}

struct SuperAppMonitorSummary: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let status: String?
    let version: String?
    let coreOk: Int?
    let coreTotal: Int?
    let reasons: [String]?
    let stale: Bool?
    let sampleAgeSeconds: Int?
    let deeptutor: DeepTutor?
    let vitals: Vitals?
    let services: SuperAppServicesCounts?
    let alerts: Alerts?

    enum CodingKeys: String, CodingKey {
        case ok, error, status, version, reasons, stale, deeptutor, vitals, services, alerts
        case coreOk = "core_ok"
        case coreTotal = "core_total"
        case sampleAgeSeconds = "sample_age_seconds"
    }

    struct DeepTutor: Decodable {
        let ok: Bool?
        let overall: String?
        let error: SuperAppErrorPayload?
    }

    struct Alerts: Decodable {
        let ok: Bool?
        let active: Int?
        let unacked: Int?
    }
}

struct SuperAppServicesCounts: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let total: Int?
    let okCount: Int?
    let downCount: Int?
    let unknownCount: Int?
    let disabledCount: Int?
    let downLabels: [String]?

    enum CodingKeys: String, CodingKey {
        case ok, error, total
        case okCount = "ok_count"
        case downCount = "down_count"
        case unknownCount = "unknown_count"
        case disabledCount = "disabled_count"
        case downLabels = "down_labels"
    }
}

struct SuperAppCompanySummary: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let online: Int?
    let working: Int?
    let total: Int?
    let stale: Bool?
    let unknownCount: Int?
    let generatedAt: String?
    let members: [SuperAppMember]?

    enum CodingKeys: String, CodingKey {
        case ok, error, online, working, total, stale, members
        case unknownCount = "unknown_count"
        case generatedAt = "generated_at"
    }
}

struct SuperAppMember: Decodable, Identifiable {
    let memberId: String?
    let name: String?
    let role: String?
    let roleFull: String?
    let state: String?
    let stateLabel: String?
    let onlineStatus: String?
    let workingSeconds: Int?
    let lastActivityAt: String?
    let heartbeatAt: String?
    let heartbeatAgeSeconds: Int?
    let currentTask: String?
    let ideaText: String?
    let outputsTotal: Int?
    let outputs: [Output]?

    var id: String { memberId ?? name ?? "\(role ?? "")-\(lastActivityAt ?? "")" }

    enum CodingKeys: String, CodingKey {
        case name, role, state, outputs
        case memberId = "member_id"
        case roleFull = "role_full"
        case stateLabel = "state_label"
        case onlineStatus = "online_status"
        case workingSeconds = "working_seconds"
        case lastActivityAt = "last_activity_at"
        case heartbeatAt = "heartbeat_at"
        case heartbeatAgeSeconds = "heartbeat_age_seconds"
        case currentTask = "current_task"
        case ideaText = "idea_text"
        case outputsTotal = "outputs_total"
    }

    struct Output: Decodable, Identifiable {
        let name: String?
        let kind: String?
        let occurredAt: String?
        let summary: String?
        var id: String { (name ?? "") + (occurredAt ?? "") }
        enum CodingKeys: String, CodingKey {
            case name, kind, summary
            case occurredAt = "occurred_at"
        }
    }
}

struct SuperAppTasksSummary: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let count: Int?
    let byState: [String: Int]?
    let failureSummary: SuperAppFailureSummary?
    let archivedFailures: [SuperAppTask]?
    let archivedRetryAttempts: [SuperAppTask]?

    enum CodingKeys: String, CodingKey {
        case ok, error, count
        case byState = "by_state"
        case failureSummary = "failure_summary"
        case archivedFailures = "archived_failures"
        case archivedRetryAttempts = "archived_retry_attempts"
    }
}

struct SuperAppFailureSummary: Decodable {
    let historicalRawFailedTotal: Int?
    let historicalArchivedCount: Int?
    let needsAttentionCount: Int?
    let archivedRetryAttemptsCount: Int?
    let defaultFailedCount: Int?
    let triageAvailable: Bool?
    let categories: [String: Int]?
    let caliber: String?

    enum CodingKeys: String, CodingKey {
        case categories, caliber
        case historicalRawFailedTotal = "historical_raw_failed_total"
        case historicalArchivedCount = "historical_archived_count"
        case needsAttentionCount = "needs_attention_count"
        case archivedRetryAttemptsCount = "archived_retry_attempts_count"
        case defaultFailedCount = "default_failed_count"
        case triageAvailable = "triage_available"
    }
}

struct SuperAppTask: Decodable, Identifiable {
    let taskId: String
    let title: String?
    let state: String?
    let priority: String?
    let assignee: String?
    let createdAt: String?
    let updatedAt: String?
    let needsAttention: Bool?
    let archived: Bool?
    let failureClassification: String?
    let archivedReason: String?
    let evidence: [String]?

    var id: String { taskId }

    enum CodingKeys: String, CodingKey {
        case title, state, priority, assignee, archived, evidence
        case taskId = "task_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case needsAttention = "needs_attention"
        case failureClassification = "failure_classification"
        case archivedReason = "archived_reason"
    }

    private static let stateLabels: [String: String] = [
        "pending": "待处理", "queued": "排队中", "assigned": "已分配", "running": "执行中",
        "waiting_dependency": "等待依赖", "awaiting_acceptance": "待验收", "completed": "已完成",
        "failed": "失败", "cancelled": "已取消"
    ]

    var stateLabel: String {
        guard let state, !state.isEmpty else { return "未知" }
        return Self.stateLabels[state] ?? state
    }
}

struct SuperAppResourcesSummary: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let quotaGeneratedAt: String?
    let services: SuperAppServicesCounts?
    let providers: CountBlock?
    let newApiChannels: CountBlock?
    let wb2api: Wb2?

    enum CodingKeys: String, CodingKey {
        case ok, error, services, providers, wb2api
        case quotaGeneratedAt = "quota_generated_at"
        case newApiChannels = "new_api_channels"
    }

    struct CountBlock: Decodable {
        let ok: Bool?
        let total: Int?
        let unknownCount: Int?
        let enabledCount: Int?
        enum CodingKeys: String, CodingKey {
            case ok, total
            case unknownCount = "unknown_count"
            case enabledCount = "enabled_count"
        }
    }

    struct Wb2: Decodable {
        let ok: Bool?
        let balance: Double?
        let unit: String?
        let quality: String?
        let updatedAt: String?
        let source: String?
        let error: SuperAppErrorPayload?
        enum CodingKeys: String, CodingKey {
            case ok, balance, unit, quality, source, error
            case updatedAt = "updated_at"
        }
    }
}

struct SuperAppEventsSummary: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let count: Int?
    let items: [SuperAppEvent]?
    let unackedAlerts: Int?

    enum CodingKeys: String, CodingKey {
        case ok, error, count, items
        case unackedAlerts = "unacked_alerts"
    }
}

struct SuperAppEvent: Decodable, Identifiable {
    let id: String
    let type: String?
    let severity: String?
    let source: String?
    let title: String?
    let occurredAt: String?
    let taskId: String?
    let repeatCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, type, severity, source, title
        case occurredAt = "occurred_at"
        case taskId = "task_id"
        case repeatCount = "repeat_count"
    }
}

struct SuperAppLinks: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let anki: String?
    let deeptutor: String?
    let languageChannel: String?
    let ankiStats: String?
    let ankiSync: String?
    let errors: [String: SuperAppFlexJSON]?

    enum CodingKeys: String, CodingKey {
        case ok, error, anki, deeptutor, errors
        case languageChannel = "language_channel"
        case ankiStats = "anki_stats"
        case ankiSync = "anki_sync"
    }
}

// MARK: 学习段

struct SuperAppLearningSection: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let anki: AnkiBlock?
    let deeptutor: SuperAppDeepTutor?
    let languageChannel: LanguageChannel?
    let links: SuperAppLinks?

    enum CodingKeys: String, CodingKey {
        case ok, error, anki, deeptutor, links
        case languageChannel = "language_channel"
    }

    struct AnkiBlock: Decodable {
        let review: SuperAppAnkiReview?
        let stats: AnkiStats?
        let sync: AnkiSync?
        let links: SuperAppLinks?
    }

    struct AnkiStats: Decodable {
        let ok: Bool?
        let error: SuperAppErrorPayload?
        let source: String?
        let reviewsToday: Int?
        let reviewsWeek: Int?
        let retentionPct: Double?
        let updatedAt: String?
        enum CodingKeys: String, CodingKey {
            case ok, error, source
            case reviewsToday = "reviews_today"
            case reviewsWeek = "reviews_week"
            case retentionPct = "retention_pct"
            case updatedAt = "updated_at"
        }
    }

    struct AnkiSync: Decodable {
        let ok: Bool?
        let error: SuperAppErrorPayload?
        let source: String?
        let status: String?
        let lastSyncAt: String?
        let queueDepth: Int?
        enum CodingKeys: String, CodingKey {
            case ok, error, source, status
            case lastSyncAt = "last_sync_at"
            case queueDepth = "queue_depth"
        }
    }

    struct LanguageChannel: Decodable {
        let available: Bool?
        let reason: String?
        let error: SuperAppErrorPayload?
    }
}

// MARK: 云盘段

struct SuperAppCloudSection: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let quota: SuperAppCloudQuota?
    let sources: [SuperAppCloudSource]?
    let pcError: SuperAppErrorPayload?

    enum CodingKeys: String, CodingKey {
        case ok, error, quota, sources
        case pcError = "pc_error"
    }
}

struct SuperAppCloudQuota: Decodable {
    let usedBytes: Int64?
    let quotaBytes: Int64?
    let fileCount: Int?
    let freeDiskBytes: Int64?
    let itemCount: Int?

    enum CodingKeys: String, CodingKey {
        case usedBytes = "used_bytes"
        case quotaBytes = "quota_bytes"
        case fileCount = "file_count"
        case freeDiskBytes = "free_disk_bytes"
        case itemCount = "item_count"
    }
}

struct SuperAppCloudSource: Decodable, Identifiable {
    let id: String
    let label: String?
    let reachable: Bool?
    let lastSeenAt: String?
    let capabilities: Capabilities?
    let quota: SuperAppCloudQuota?
    let error: SuperAppErrorPayload?

    enum CodingKeys: String, CodingKey {
        case id, label, reachable, capabilities, quota, error
        case lastSeenAt = "last_seen_at"
    }

    struct Capabilities: Decodable {
        let browse: Bool?
        let preview: Bool?
        let download: Bool?
        let upload: Bool?
        let delete: Bool?
        let share: Bool?
    }

    var isServer: Bool { id == "server" }
    /// 只有明确 reachable=true 才算在线；null/false 都是不可达。
    var isReachable: Bool { reachable == true }
}

// MARK: 设置段

struct SuperAppSettingsSection: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let version: SuperAppVersion?
    let budget: SuperAppPoints?
    let notifications: Notifications?

    struct Notifications: Decodable {
        let ok: Bool?
        let error: SuperAppErrorPayload?
        let quietHours: SuperAppFlexJSON?
        let nonCorePush: SuperAppFlexJSON?
        let localDeclaration: String?
        enum CodingKeys: String, CodingKey {
            case ok, error
            case quietHours = "quiet_hours"
            case nonCorePush = "non_core_push"
            case localDeclaration = "local_declaration"
        }
    }
}

struct SuperAppVersion: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let currentVersion: String?
    let latestVersion: String?
    let build: Int?
    let updateAvailable: Bool?
    let checkedAt: String?
    let ipa: SuperAppIPA?

    enum CodingKeys: String, CodingKey {
        case ok, error, build, ipa
        case currentVersion = "current_version"
        case latestVersion = "latest_version"
        case updateAvailable = "update_available"
        case checkedAt = "checked_at"
    }

    struct SuperAppIPA: Decodable {
        let ok: Bool?
        let available: Bool?
        let sizeBytes: Int64?
        let sha256: String?
        let downloadUrl: String?
        let expiresAt: String?
        enum CodingKeys: String, CodingKey {
            case ok, available, sha256
            case sizeBytes = "size_bytes"
            case downloadUrl = "download_url"
            case expiresAt = "expires_at"
        }
    }
}

// MARK: - 部分失败保留旧数据

private extension SuperAppLifeOSSection {
    func preservingData(from old: SuperAppLifeOSSection?) -> SuperAppLifeOSSection {
        guard let old else { return self }
        if ok == false {
            return SuperAppLifeOSSection(ok: ok, error: error, todayDate: old.todayDate, rings: old.rings, points: old.points?.markingStale(), news: old.news?.markingStale(), anki: old.anki?.markingStale(), deeptutor: old.deeptutor?.markingStale(), health: old.health)
        }
        return SuperAppLifeOSSection(ok: ok, error: error, todayDate: todayDate, rings: rings, points: points.map { $0.preservingData(from: old.points) }, news: news.map { $0.preservingData(from: old.news) }, anki: anki.map { $0.preservingData(from: old.anki) }, deeptutor: deeptutor.map { $0.preservingData(from: old.deeptutor) }, health: health)
    }
}

private extension SuperAppTeamSection {
    func preservingData(from old: SuperAppTeamSection?) -> SuperAppTeamSection {
        guard let old else { return self }
        if ok == false {
            return SuperAppTeamSection(ok: ok, error: error, monitor: old.monitor?.markingStale(), company: old.company?.markingStale(), tasks: old.tasks?.markingStale(), resources: old.resources?.markingStale(), events: old.events?.markingStale(), links: old.links?.markingStale())
        }
        return SuperAppTeamSection(ok: ok, error: error, monitor: monitor.map { $0.preservingData(from: old.monitor) }, company: company.map { $0.preservingData(from: old.company) }, tasks: tasks.map { $0.preservingData(from: old.tasks) }, resources: resources.map { $0.preservingData(from: old.resources) }, events: events.map { $0.preservingData(from: old.events) }, links: links.map { $0.preservingData(from: old.links) })
    }
}

private extension SuperAppLearningSection {
    func preservingData(from old: SuperAppLearningSection?) -> SuperAppLearningSection {
        guard let old else { return self }
        if ok == false {
            return SuperAppLearningSection(ok: ok, error: error, anki: old.anki.map { (anki: SuperAppLearningSection.AnkiBlock) in SuperAppLearningSection.AnkiBlock(review: anki.review?.markingStale(), stats: anki.stats?.markingStale(), sync: anki.sync?.markingStale(), links: anki.links?.markingStale()) }, deeptutor: old.deeptutor?.markingStale(), languageChannel: old.languageChannel, links: old.links?.markingStale())
        }
        return SuperAppLearningSection(ok: ok, error: error, anki: anki.map { $0.preservingData(from: old.anki) }, deeptutor: deeptutor.map { $0.preservingData(from: old.deeptutor) }, languageChannel: languageChannel, links: links.map { $0.preservingData(from: old.links) })
    }
}

private extension SuperAppCloudSection {
    func preservingData(from old: SuperAppCloudSection?) -> SuperAppCloudSection {
        guard ok == false, let old else { return self }
        return SuperAppCloudSection(ok: ok, error: error, quota: old.quota, sources: old.sources, pcError: pcError)
    }
}

private extension SuperAppSettingsSection {
    func preservingData(from old: SuperAppSettingsSection?) -> SuperAppSettingsSection {
        guard let old else { return self }
        if ok == false {
            return SuperAppSettingsSection(ok: ok, error: error, version: old.version?.markingStale(), budget: old.budget?.markingStale(), notifications: old.notifications?.markingStale())
        }
        return SuperAppSettingsSection(ok: ok, error: error, version: version.map { $0.preservingData(from: old.version) }, budget: budget.map { $0.preservingData(from: old.budget) }, notifications: notifications.map { $0.preservingData(from: old.notifications) })
    }
}

// MARK: - 子段保留旧数据

private extension SuperAppPoints {
    func preservingData(from old: SuperAppPoints?) -> SuperAppPoints {
        guard ok != true, let old else { return self }
        return SuperAppPoints(ok: ok, error: error, todayUsed: old.todayUsed, teamBudget: old.teamBudget, babyBudget: old.babyBudget, babyUsed: old.babyUsed, balance: old.balance, balanceQuality: old.balanceQuality, updatedAt: old.updatedAt, source: old.source, note: old.note)
    }
}

private extension SuperAppNews {
    func preservingData(from old: SuperAppNews?) -> SuperAppNews {
        guard ok != true, let old else { return self }
        return SuperAppNews(ok: ok, error: error, todayDate: old.todayDate, todayCount: old.todayCount, items: old.items)
    }
}

private extension SuperAppAnkiReview {
    func preservingData(from old: SuperAppAnkiReview?) -> SuperAppAnkiReview {
        guard ok != true, let old else { return self }
        let age: Int?
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let generatedAt = old.generatedAt, let date = formatter.date(from: generatedAt) ?? ISO8601DateFormatter().date(from: generatedAt) {
            age = max(0, Int(Date().timeIntervalSince(date)))
        } else {
            age = nil
        }
        return SuperAppAnkiReview(ok: ok, error: error, source: old.source, generatedAt: old.generatedAt, stale: true, ageSeconds: age, cardsTotal: old.cardsTotal, dueReview: old.dueReview, newCards: old.newCards, learning: old.learning, todayReviews: old.todayReviews, todayMinutes: old.todayMinutes, week: old.week, totalHours: old.totalHours, streakDays: old.streakDays)
    }

    func markingStale() -> SuperAppAnkiReview {
        let age: Int?
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let generatedAt, let date = formatter.date(from: generatedAt) ?? ISO8601DateFormatter().date(from: generatedAt) {
            age = max(0, Int(Date().timeIntervalSince(date)))
        } else {
            age = nil
        }
        return SuperAppAnkiReview(ok: false, error: nil, source: source, generatedAt: generatedAt, stale: true, ageSeconds: age, cardsTotal: cardsTotal, dueReview: dueReview, newCards: newCards, learning: learning, todayReviews: todayReviews, todayMinutes: todayMinutes, week: week, totalHours: totalHours, streakDays: streakDays)
    }
}

private extension SuperAppDeepTutor {
    func preservingData(from old: SuperAppDeepTutor?) -> SuperAppDeepTutor {
        guard ok != true, let old else { return self }
        return SuperAppDeepTutor(ok: ok, error: error, status: old.status, source: old.source)
    }

    func markingStale() -> SuperAppDeepTutor {
        SuperAppDeepTutor(ok: false, error: nil, status: status, source: source)
    }
}

private extension SuperAppPoints {
    func markingStale() -> SuperAppPoints {
        SuperAppPoints(ok: false, error: nil, todayUsed: todayUsed, teamBudget: teamBudget, babyBudget: babyBudget, babyUsed: babyUsed, balance: balance, balanceQuality: balanceQuality, updatedAt: updatedAt, source: source, note: note)
    }
}

private extension SuperAppNews {
    func markingStale() -> SuperAppNews {
        SuperAppNews(ok: false, error: nil, todayDate: todayDate, todayCount: todayCount, items: items)
    }
}

private extension SuperAppTasksSummary {
    func markingStale() -> SuperAppTasksSummary {
        SuperAppTasksSummary(ok: false, error: nil, count: count, byState: byState, failureSummary: failureSummary, archivedFailures: archivedFailures, archivedRetryAttempts: archivedRetryAttempts)
    }
}

private extension SuperAppResourcesSummary {
    func markingStale() -> SuperAppResourcesSummary {
        SuperAppResourcesSummary(ok: false, error: nil, quotaGeneratedAt: quotaGeneratedAt, services: services, providers: providers, newApiChannels: newApiChannels, wb2api: wb2api)
    }
}

private extension SuperAppEventsSummary {
    func markingStale() -> SuperAppEventsSummary {
        SuperAppEventsSummary(ok: false, error: nil, count: count, items: items, unackedAlerts: unackedAlerts)
    }
}

private extension SuperAppLinks {
    func markingStale() -> SuperAppLinks {
        SuperAppLinks(ok: false, error: nil, anki: anki, deeptutor: deeptutor, languageChannel: languageChannel, ankiStats: ankiStats, ankiSync: ankiSync, errors: errors)
    }
}

private extension SuperAppLearningSection.AnkiStats {
    func markingStale() -> SuperAppLearningSection.AnkiStats {
        SuperAppLearningSection.AnkiStats(ok: false, error: nil, source: source, reviewsToday: reviewsToday, reviewsWeek: reviewsWeek, retentionPct: retentionPct, updatedAt: updatedAt)
    }
}

private extension SuperAppLearningSection.AnkiSync {
    func markingStale() -> SuperAppLearningSection.AnkiSync {
        SuperAppLearningSection.AnkiSync(ok: false, error: nil, source: source, status: status, lastSyncAt: lastSyncAt, queueDepth: queueDepth)
    }
}

private extension SuperAppSettingsSection.Notifications {
    func markingStale() -> SuperAppSettingsSection.Notifications {
        SuperAppSettingsSection.Notifications(ok: false, error: nil, quietHours: quietHours, nonCorePush: nonCorePush, localDeclaration: localDeclaration)
    }
}

private extension SuperAppVersion {
    func markingStale() -> SuperAppVersion {
        SuperAppVersion(ok: false, error: nil, currentVersion: currentVersion, latestVersion: latestVersion, build: build, updateAvailable: updateAvailable, checkedAt: checkedAt, ipa: ipa?.markingStale())
    }
}

private extension SuperAppVersion.SuperAppIPA {
    func markingStale() -> SuperAppVersion.SuperAppIPA {
        SuperAppVersion.SuperAppIPA(ok: false, available: available, sizeBytes: sizeBytes, sha256: sha256, downloadUrl: downloadUrl, expiresAt: expiresAt)
    }
}

private extension SuperAppMonitorSummary {
    func preservingData(from old: SuperAppMonitorSummary?) -> SuperAppMonitorSummary {
        guard let old else { return self }
        if ok != true {
            return SuperAppMonitorSummary(ok: ok, error: error, status: old.status, version: old.version, coreOk: old.coreOk, coreTotal: old.coreTotal, reasons: old.reasons, stale: true, sampleAgeSeconds: nil, deeptutor: old.deeptutor, vitals: old.vitals, services: old.services, alerts: old.alerts)
        }
        return SuperAppMonitorSummary(ok: ok, error: error, status: status, version: version, coreOk: coreOk, coreTotal: coreTotal, reasons: reasons, stale: stale, sampleAgeSeconds: sampleAgeSeconds, deeptutor: deeptutor.map { $0.preservingData(from: old.deeptutor) }, vitals: vitals, services: services.map { $0.preservingData(from: old.services) }, alerts: alerts.map { $0.preservingData(from: old.alerts) })
    }

    func markingStale() -> SuperAppMonitorSummary {
        SuperAppMonitorSummary(ok: false, error: nil, status: status, version: version, coreOk: coreOk, coreTotal: coreTotal, reasons: reasons, stale: true, sampleAgeSeconds: nil, deeptutor: deeptutor, vitals: vitals, services: services, alerts: alerts)
    }
}

private extension SuperAppMonitorSummary.DeepTutor {
    func preservingData(from old: SuperAppMonitorSummary.DeepTutor?) -> SuperAppMonitorSummary.DeepTutor {
        guard ok != true, let old else { return self }
        return SuperAppMonitorSummary.DeepTutor(ok: ok, overall: old.overall, error: error)
    }
}

private extension SuperAppMonitorSummary.Alerts {
    func preservingData(from old: SuperAppMonitorSummary.Alerts?) -> SuperAppMonitorSummary.Alerts {
        guard ok != true, let old else { return self }
        return SuperAppMonitorSummary.Alerts(ok: ok, active: old.active, unacked: old.unacked)
    }
}

private extension SuperAppServicesCounts {
    func preservingData(from old: SuperAppServicesCounts?) -> SuperAppServicesCounts {
        guard ok != true, let old else { return self }
        return SuperAppServicesCounts(ok: ok, error: error, total: old.total, okCount: old.okCount, downCount: old.downCount, unknownCount: old.unknownCount, disabledCount: old.disabledCount, downLabels: old.downLabels)
    }
}

private extension SuperAppCompanySummary {
    func preservingData(from old: SuperAppCompanySummary?) -> SuperAppCompanySummary {
        guard ok != true, let old else { return self }
        return SuperAppCompanySummary(ok: ok, error: error, online: old.online, working: old.working, total: old.total, stale: true, unknownCount: old.unknownCount, generatedAt: old.generatedAt, members: old.members)
    }

    func markingStale() -> SuperAppCompanySummary {
        SuperAppCompanySummary(ok: false, error: nil, online: online, working: working, total: total, stale: true, unknownCount: unknownCount, generatedAt: generatedAt, members: members)
    }
}

private extension SuperAppTasksSummary {
    func preservingData(from old: SuperAppTasksSummary?) -> SuperAppTasksSummary {
        guard ok != true, let old else { return self }
        return SuperAppTasksSummary(ok: ok, error: error, count: old.count, byState: old.byState, failureSummary: old.failureSummary, archivedFailures: old.archivedFailures, archivedRetryAttempts: old.archivedRetryAttempts)
    }
}

private extension SuperAppResourcesSummary {
    func preservingData(from old: SuperAppResourcesSummary?) -> SuperAppResourcesSummary {
        guard let old else { return self }
        if ok != true {
            return SuperAppResourcesSummary(ok: ok, error: error, quotaGeneratedAt: old.quotaGeneratedAt, services: old.services, providers: old.providers, newApiChannels: old.newApiChannels, wb2api: old.wb2api)
        }
        return SuperAppResourcesSummary(ok: ok, error: error, quotaGeneratedAt: quotaGeneratedAt, services: services.map { $0.preservingData(from: old.services) }, providers: providers.map { $0.preservingData(from: old.providers) }, newApiChannels: newApiChannels.map { $0.preservingData(from: old.newApiChannels) }, wb2api: wb2api.map { $0.preservingData(from: old.wb2api) })
    }
}

private extension SuperAppResourcesSummary.CountBlock {
    func preservingData(from old: SuperAppResourcesSummary.CountBlock?) -> SuperAppResourcesSummary.CountBlock {
        guard ok != true, let old else { return self }
        return SuperAppResourcesSummary.CountBlock(ok: ok, total: old.total, unknownCount: old.unknownCount, enabledCount: old.enabledCount)
    }
}

private extension SuperAppResourcesSummary.Wb2 {
    func preservingData(from old: SuperAppResourcesSummary.Wb2?) -> SuperAppResourcesSummary.Wb2 {
        guard ok != true, let old else { return self }
        return SuperAppResourcesSummary.Wb2(ok: ok, balance: old.balance, unit: old.unit, quality: old.quality, updatedAt: old.updatedAt, source: old.source, error: error)
    }
}

private extension SuperAppEventsSummary {
    func preservingData(from old: SuperAppEventsSummary?) -> SuperAppEventsSummary {
        guard ok != true, let old else { return self }
        return SuperAppEventsSummary(ok: ok, error: error, count: old.count, items: old.items, unackedAlerts: old.unackedAlerts)
    }
}

private extension SuperAppLinks {
    func preservingData(from old: SuperAppLinks?) -> SuperAppLinks {
        guard ok != true, let old else { return self }
        return SuperAppLinks(ok: ok, error: error, anki: old.anki, deeptutor: old.deeptutor, languageChannel: old.languageChannel, ankiStats: old.ankiStats, ankiSync: old.ankiSync, errors: old.errors)
    }
}

private extension SuperAppLearningSection.AnkiBlock {
    func preservingData(from old: SuperAppLearningSection.AnkiBlock?) -> SuperAppLearningSection.AnkiBlock {
        guard let old else { return self }
        return SuperAppLearningSection.AnkiBlock(review: review.map { $0.preservingData(from: old.review) } ?? old.review?.markingStale(), stats: stats.map { $0.preservingData(from: old.stats) } ?? old.stats?.markingStale(), sync: sync.map { $0.preservingData(from: old.sync) } ?? old.sync?.markingStale(), links: links.map { $0.preservingData(from: old.links) } ?? old.links?.markingStale())
    }
}

private extension SuperAppLearningSection.AnkiStats {
    func preservingData(from old: SuperAppLearningSection.AnkiStats?) -> SuperAppLearningSection.AnkiStats {
        guard ok != true, let old else { return self }
        return SuperAppLearningSection.AnkiStats(ok: ok, error: error, source: old.source, reviewsToday: old.reviewsToday, reviewsWeek: old.reviewsWeek, retentionPct: old.retentionPct, updatedAt: old.updatedAt)
    }
}

private extension SuperAppLearningSection.AnkiSync {
    func preservingData(from old: SuperAppLearningSection.AnkiSync?) -> SuperAppLearningSection.AnkiSync {
        guard ok != true, let old else { return self }
        return SuperAppLearningSection.AnkiSync(ok: ok, error: error, source: old.source, status: old.status, lastSyncAt: old.lastSyncAt, queueDepth: old.queueDepth)
    }
}

private extension SuperAppSettingsSection.Notifications {
    func preservingData(from old: SuperAppSettingsSection.Notifications?) -> SuperAppSettingsSection.Notifications {
        guard ok != true, let old else { return self }
        return SuperAppSettingsSection.Notifications(ok: ok, error: error, quietHours: old.quietHours, nonCorePush: old.nonCorePush, localDeclaration: old.localDeclaration)
    }
}

private extension SuperAppVersion {
    func preservingData(from old: SuperAppVersion?) -> SuperAppVersion {
        guard let old else { return self }
        if ok != true {
            return SuperAppVersion(ok: ok, error: error, currentVersion: old.currentVersion, latestVersion: old.latestVersion, build: old.build, updateAvailable: old.updateAvailable, checkedAt: old.checkedAt, ipa: old.ipa?.markingStale())
        }
        return SuperAppVersion(ok: ok, error: error, currentVersion: currentVersion, latestVersion: latestVersion, build: build, updateAvailable: updateAvailable, checkedAt: checkedAt, ipa: ipa.map { $0.preservingData(from: old.ipa) })
    }
}

private extension SuperAppVersion.SuperAppIPA {
    func preservingData(from old: SuperAppVersion.SuperAppIPA?) -> SuperAppVersion.SuperAppIPA {
        guard ok != true, let old else { return self }
        return SuperAppVersion.SuperAppIPA(ok: ok, available: old.available, sizeBytes: old.sizeBytes, sha256: old.sha256, downloadUrl: old.downloadUrl, expiresAt: old.expiresAt)
    }
}

// MARK: - 首屏 Store

@MainActor
final class SuperAppStore: ObservableObject {
    static let shared = SuperAppStore()

    @Published private(set) var overview: SuperAppOverview?
    @Published private(set) var meta: SuperAppMeta?
    @Published private(set) var loading = false
    @Published private(set) var error: SuperAppAPIError?
    @Published private(set) var lastLoadedAt: Date?

    private var generation: Int = 0
    private var refreshTask: Task<Void, Never>?

    init() {
        loadCachedOverview()
    }

    private var cacheFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("AllTime", isDirectory: true)
            .appendingPathComponent("superapp_overview_cache.json", isDirectory: false)
    }

    private func loadCachedOverview() {
        guard let url = cacheFileURL else { return }
        let expectedGeneration = generation
        Self.cacheQueue.async {
            let cached = Self.readCachedOverview(url)
            Task { @MainActor [weak self] in
                guard let self, self.generation == expectedGeneration, self.overview == nil, let cached else { return }
                var loaded = cached.data
                var allOK = true
                if let lifeos = loaded.lifeos {
                    if lifeos.ok == false {
                        loaded.staleSections.insert("lifeos")
                        allOK = false
                    } else if lifeos.ok == true {
                        loaded.sectionLastSuccessAt["lifeos"] = cached.modified
                        loaded.staleSections.remove("lifeos")
                    } else {
                        loaded.staleSections.insert("lifeos")
                        allOK = false
                    }
                }
                if let team = loaded.team {
                    if team.ok == false {
                        loaded.staleSections.insert("team")
                        allOK = false
                    } else if team.ok == true {
                        loaded.sectionLastSuccessAt["team"] = cached.modified
                        loaded.staleSections.remove("team")
                    } else {
                        loaded.staleSections.insert("team")
                        allOK = false
                    }
                }
                if let learning = loaded.learning {
                    if learning.ok == false {
                        loaded.staleSections.insert("learning")
                        allOK = false
                    } else if learning.ok == true {
                        loaded.sectionLastSuccessAt["learning"] = cached.modified
                        loaded.staleSections.remove("learning")
                    } else {
                        loaded.staleSections.insert("learning")
                        allOK = false
                    }
                }
                if let cloud = loaded.cloud {
                    if cloud.ok == false {
                        loaded.staleSections.insert("cloud")
                        allOK = false
                    } else if cloud.ok == true {
                        loaded.sectionLastSuccessAt["cloud"] = cached.modified
                        loaded.staleSections.remove("cloud")
                    } else {
                        loaded.staleSections.insert("cloud")
                        allOK = false
                    }
                }
                if let settings = loaded.settings {
                    if settings.ok == false {
                        loaded.staleSections.insert("settings")
                        allOK = false
                    } else if settings.ok == true {
                        loaded.sectionLastSuccessAt["settings"] = cached.modified
                        loaded.staleSections.remove("settings")
                    } else {
                        loaded.staleSections.insert("settings")
                        allOK = false
                    }
                }
                self.overview = loaded
                self.meta = cached.meta
                let allSectionsPresent = loaded.lifeos != nil && loaded.team != nil && loaded.learning != nil && loaded.cloud != nil && loaded.settings != nil
                self.lastLoadedAt = allOK && allSectionsPresent ? cached.modified : nil
            }
        }
    }

    nonisolated private static func readCachedOverview(_ url: URL) -> (data: SuperAppOverview, meta: SuperAppMeta?, modified: Date)? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attrs[.modificationDate] as? Date,
              let raw = try? Data(contentsOf: url) else { return nil }
        do {
            let env = try JSONDecoder().decode(SuperAppEnvelope<SuperAppOverview>.self, from: raw)
            guard env.ok == true, let data = env.data else {
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            return (data, env.meta, modified)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    private static let cacheQueue = DispatchQueue(label: "AllTime.superapp.overview.cache")

    private func saveCachedOverview(_ raw: Data) {
        guard let url = cacheFileURL else { return }
        Self.cacheQueue.async {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try raw.write(to: url, options: .atomic)
            } catch {
            }
        }
    }

    private func deleteCachedOverview() {
        guard let url = cacheFileURL else { return }
        Self.cacheQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 含失败子段的响应可能携带本地保留的旧数据，不覆盖完整缓存，避免冷启动回退丢失。
    nonisolated private static func containsFailedSection(_ raw: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: raw) else { return true }
        func containsFailure(_ value: Any) -> Bool {
            if let object = value as? [String: Any] {
                if let rawOK = object["ok"] {
                    if let ok = rawOK as? Bool {
                        if !ok { return true }
                    } else {
                        return true
                    }
                }
                return object.values.contains(where: containsFailure)
            }
            if let array = value as? [Any] {
                return array.contains(where: containsFailure)
            }
            return false
        }
        return containsFailure(root)
    }

    var hasLoadedOnce: Bool { overview != nil || error != nil }

    private func mergeSection<T>(_ incoming: T?, old: T?, ok: Bool?, preserve: (T, T?) -> T) -> T? {
        guard let incoming else { return old }
        if ok == true {
            return old.map { oldValue in preserve(incoming, oldValue) } ?? incoming
        }
        if ok == false { return old.map { oldValue in preserve(incoming, oldValue) } ?? incoming }
        return old ?? incoming
    }

    private func mergeOverview(_ incoming: SuperAppOverview, old: SuperAppOverview?, now: Date) -> SuperAppOverview {
        var merged = SuperAppOverview(
            lifeos: mergeSection(incoming.lifeos, old: old?.lifeos, ok: incoming.lifeos?.ok) { $0.preservingData(from: $1) },
            team: mergeSection(incoming.team, old: old?.team, ok: incoming.team?.ok) { $0.preservingData(from: $1) },
            learning: mergeSection(incoming.learning, old: old?.learning, ok: incoming.learning?.ok) { $0.preservingData(from: $1) },
            cloud: mergeSection(incoming.cloud, old: old?.cloud, ok: incoming.cloud?.ok) { $0.preservingData(from: $1) },
            settings: mergeSection(incoming.settings, old: old?.settings, ok: incoming.settings?.ok) { $0.preservingData(from: $1) }
        )
        var last = old?.sectionLastSuccessAt ?? [:]
        var stale = old?.staleSections ?? []
        func apply(_ key: String, _ ok: Bool?, _ hasIncoming: Bool, _ hasOld: Bool) {
            if ok == true, hasIncoming {
                last[key] = now
                stale.remove(key)
            } else if hasOld {
                stale.insert(key)
            } else {
                stale.remove(key)
            }
        }
        apply("lifeos", incoming.lifeos?.ok, incoming.lifeos != nil, old?.lifeos != nil)
        apply("team", incoming.team?.ok, incoming.team != nil, old?.team != nil)
        apply("learning", incoming.learning?.ok, incoming.learning != nil, old?.learning != nil)
        apply("cloud", incoming.cloud?.ok, incoming.cloud != nil, old?.cloud != nil)
        apply("settings", incoming.settings?.ok, incoming.settings != nil, old?.settings != nil)
        merged.sectionLastSuccessAt = last
        merged.staleSections = stale
        return merged
    }

    func refresh(force: Bool = false) async {
        if let task = refreshTask, !force {
            await task.value
            return
        }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            generation += 1
            refreshTask?.cancel()
            refreshTask = nil
            loading = false
            overview = nil
            meta = nil
            lastLoadedAt = nil
            deleteCachedOverview()
            error = .notConfigured
            return
        }
        if !force, error == nil, let last = lastLoadedAt, Date().timeIntervalSince(last) < 60, overview != nil { return }
        generation += 1
        let gen = generation
        refreshTask?.cancel()
        loading = true
        let task = Task { @MainActor in
            defer { if gen == generation { loading = false; refreshTask = nil } }
            do {
                let r: (data: SuperAppOverview, meta: SuperAppMeta?, raw: Data) = try await api.getWithRaw(SuperAppEndpoint.overview)
                guard gen == generation else { return }
                let raw = r.raw
                let rawHasFailure = Self.containsFailedSection(raw)
                guard gen == generation else { return }
                let hasUnknownSection =
                    (r.data.lifeos != nil && r.data.lifeos?.ok == nil) ||
                    (r.data.team != nil && r.data.team?.ok == nil) ||
                    (r.data.learning != nil && r.data.learning?.ok == nil) ||
                    (r.data.cloud != nil && r.data.cloud?.ok == nil) ||
                    (r.data.settings != nil && r.data.settings?.ok == nil)
                let partialFailure = rawHasFailure ||
                    hasUnknownSection ||
                    r.data.lifeos?.ok == false ||
                    r.data.team?.ok == false ||
                    r.data.learning?.ok == false ||
                    r.data.cloud?.ok == false ||
                    r.data.settings?.ok == false ||
                    r.data.lifeos == nil ||
                    r.data.team == nil ||
                    r.data.learning == nil ||
                    r.data.cloud == nil ||
                    r.data.settings == nil
                let now = Date()
                if partialFailure {
                    if let old = overview {
                        overview = mergeOverview(r.data, old: old, now: now)
                    } else {
                        overview = mergeOverview(r.data, old: nil, now: now)
                        lastLoadedAt = nil
                    }
                    meta = r.meta
                    if error != nil { error = nil }
                    return
                }
                if !rawHasFailure {
                    saveCachedOverview(r.raw)
                }
                overview = mergeOverview(r.data, old: overview, now: now)
                meta = r.meta
                if error != nil { error = nil }
                lastLoadedAt = now
            } catch let e as SuperAppAPIError {
                guard gen == generation else { return }
                if case .cancelled = e { return }
                error = e
                if var current = overview {
                    if current.lifeos != nil { current.staleSections.insert("lifeos") }
                    if current.team != nil { current.staleSections.insert("team") }
                    if current.learning != nil { current.staleSections.insert("learning") }
                    if current.cloud != nil { current.staleSections.insert("cloud") }
                    if current.settings != nil { current.staleSections.insert("settings") }
                    overview = current
                }
            } catch {
                guard gen == generation else { return }
                self.error = .transport((error as NSError).localizedDescription)
                if var current = overview {
                    if current.lifeos != nil { current.staleSections.insert("lifeos") }
                    if current.team != nil { current.staleSections.insert("team") }
                    if current.learning != nil { current.staleSections.insert("learning") }
                    if current.cloud != nil { current.staleSections.insert("cloud") }
                    if current.settings != nil { current.staleSections.insert("settings") }
                    overview = current
                }
            }
        }
        refreshTask = task
        await task.value
        if gen == generation { refreshTask = nil }
    }

    func clear() {
        generation += 1
        refreshTask?.cancel()
        refreshTask = nil
        loading = false
        overview = nil
        meta = nil
        error = nil
        lastLoadedAt = nil
        deleteCachedOverview()
    }
}
