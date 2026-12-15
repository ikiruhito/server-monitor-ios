import Foundation

struct V3Cockpit: Decodable {
    struct Health: Decodable { let state: String?; let activeAlerts: Int?; let unackedAlerts: Int?
        enum CodingKeys: String, CodingKey { case state; case activeAlerts = "active_alerts"; case unackedAlerts = "unacked_alerts" } }
    struct Pending: Decodable { let approvals: Int?; let failedTasks: Int?; let awaitingAcceptance: Int?; let unackedAlerts: Int?
        enum CodingKeys: String, CodingKey { case approvals; case failedTasks = "failed_tasks"; case awaitingAcceptance = "awaiting_acceptance"; case unackedAlerts = "unacked_alerts" } }
    struct Agents: Decodable { let online: Int?; let running: Int?; let total: Int? }
    let generatedTs: Int64?; let version: String?; let health: Health?; let pending: Pending?
    let agents: Agents?; let tasksByState: [String: Int]?; let emergencyStop: Bool?
    enum CodingKeys: String, CodingKey { case generatedTs = "generated_ts"; case version, health, pending, agents
        case tasksByState = "tasks_by_state"; case emergencyStop = "emergency_stop" }
}

struct V3Task: Decodable, Identifiable {
    struct Run: Decodable, Identifiable { let runId: String; let state: String?; let startedTs: Int64?; let endedTs: Int64?; let summary: String?; let agentId: String?
        var id: String { runId }
        enum CodingKeys: String, CodingKey { case runId = "run_id"; case state; case startedTs = "started_ts"; case endedTs = "ended_ts"; case summary; case agentId = "agent_id" }
        var priorityLabel: String {
        ["highest":"最高","high":"高","normal":"普通","low":"低"][priority ?? ""] ?? (priority ?? "—")
    }
    var stateLabel: String {
            ["running":"执行中","completed":"已完成","failed":"失败","cancelled":"已取消",
             "queued":"排队中","awaiting_acceptance":"待验收"][state ?? ""] ?? (state ?? "未知")
        } }
    let taskId: String; let title: String; let goal: String?; let priority: String?; let state: String
    let assignee: String?; let dependsOn: [String]?; let createdTs: Int64?; let updatedTs: Int64?; let acceptance: String?; let stopCondition: String?
    let artifacts: [Artifact]?; let runs: [Run]?
    struct Artifact: Decodable { let name: String?; let path: String?; let ts: Int64?
        var display: String { name ?? path ?? "产物" } }
    var id: String { taskId }
    enum CodingKeys: String, CodingKey { case taskId = "task_id"; case title, goal, priority, state, assignee
        case dependsOn = "depends_on"; case createdTs = "created_ts"; case updatedTs = "updated_ts"
        case acceptance, artifacts, runs; case stopCondition = "stop_condition" }
    var stateLabel: String {
        ["pending":"待处理","queued":"排队中","assigned":"已分配","running":"执行中",
         "waiting_dependency":"等待依赖","awaiting_acceptance":"待验收","completed":"已完成",
         "failed":"失败","cancelled":"已取消"][state] ?? state
    }
}
struct V3TasksResponse: Decodable { let generatedTs: Int64?; let count: Int?; let items: [V3Task]; let byState: [String: Int]?
    enum CodingKeys: String, CodingKey { case count, items; case generatedTs = "generated_ts"; case byState = "by_state" } }

struct V3Event: Decodable, Identifiable {
    let eventId: String; let eventType: String?; let severity: String?; let source: String?
    let ts: Int64?; let agentId: String?; let taskId: String?; let correlationId: String?; let message: String?
    let title: String?; let count: Int?; let sourceLabel: String?
    let serviceId: String?; let runId: String?; let firstTs: Int64?; let lastTs: Int64?
    var id: String { eventId }
    enum CodingKeys: String, CodingKey { case eventId = "event_id"; case eventType = "event_type"
        case severity, source, ts; case agentId = "agent_id"; case taskId = "task_id"
        case correlationId = "correlation_id"; case message, title, count
        case sourceLabel = "source_label"; case serviceId = "service_id"; case runId = "run_id"
        case firstTs = "first_ts"; case lastTs = "last_ts" }
}
struct V3EventsResponse: Decodable { let generatedTs: Int64?; let count: Int?; let items: [V3Event]
    enum CodingKeys: String, CodingKey { case count, items; case generatedTs = "generated_ts" } }

struct V3Approval: Decodable, Identifiable {
    let approvalId: String; let kind: String?; let title: String?; let detail: String?
    let risk: String?; let state: String?; let result: String?; let rollback: String?
    var id: String { approvalId }
    enum CodingKeys: String, CodingKey { case approvalId = "approval_id"; case kind, title, detail, risk, state, result, rollback }
}
struct V3ApprovalsResponse: Decodable { let items: [V3Approval]; let emergencyStop: Bool?
    enum CodingKeys: String, CodingKey { case items; case emergencyStop = "emergency_stop" } }

struct V3SearchItem: Decodable, Identifiable { let kind: String; let id: String?; let title: String?; let subtitle: String?; let ts: Int64?
    var stableId: String { kind + (id ?? title ?? "") }
    var kindLabel: String {
        ["task":"任务","event":"事件","agent":"成员","service":"服务"][kind] ?? kind
    } }
struct V3SearchResponse: Decodable { let count: Int?; let items: [V3SearchItem] }

struct V3WriteResponse: Decodable { let ok: Bool?; let error: String?; let result: String?; let emergencyStop: Bool?
    enum CodingKeys: String, CodingKey { case ok, error, result; case emergencyStop = "emergency_stop" } }

struct V3Analysis: Decodable { let answer: String?; let mode: String? }

struct V3Quality: Decodable {
    let value: Flex
    let quality: String?
    let source: String?
    enum CodingKeys: String, CodingKey { case value, quality, source }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = Flex.decodeOrNone(c, .value)
        quality = try c.decodeIfPresent(String.self, forKey: .quality)
        source = try c.decodeIfPresent(String.self, forKey: .source)
    }
    var label: String {
        ["exact":"精确","local":"本地","estimate":"估算","estimated":"估算","unknown":"未知","stale":"过期"][quality ?? ""] ?? (quality ?? "未知")
    }
}
struct V3Provider: Decodable, Identifiable {
    let providerId: String?; let name: String?
    let callsToday: V3Quality?; let tokensToday: V3Quality?
    let remaining: V3Quality?; let cacheHitRate: V3Quality?
    let models: [String]?
    var id: String { providerId ?? name ?? UUID().uuidString }
    enum CodingKeys: String, CodingKey {
        case name, models
        case providerId = "provider_id"; case callsToday = "calls_today"
        case tokensToday = "tokens_today"; case remaining; case cacheHitRate = "cache_hit_rate"
    }
}
struct V3Channel: Decodable, Identifiable {
    let channelId: Int?; let name: String?; let baseURL: String?
    let models: [String]?; let enabled: Bool?; let quality: String?
    var id: String { "\(channelId ?? 0)-\(name ?? "")" }
    enum CodingKeys: String, CodingKey {
        case name, models, enabled, quality
        case channelId = "channel_id"; case baseURL = "base_url"
    }
}
struct V3Resources: Decodable {
    let generatedTs: Int64?; let providers: [V3Provider]?; let channels: [V3Channel]?
    enum CodingKeys: String, CodingKey {
        case providers; case generatedTs = "generated_ts"; case channels = "new_api_channels"
    }
}

// MARK: 3.0.4 合作图真实边（GET /api/v1/v3/cooperation）
// 后端只给 from/to/weight（任务依赖 + 事件关联计数），kind/task/ts 为可选扩展。
// 无边 = 暂无协作记录，前端不补假边、不回退旧账本边。
struct V3CooperationEdge: Decodable, Identifiable {
    let from: String?; let to: String?; let weight: Int?
    let kind: String?; let task: String?; let ts: Int64?
    var id: String { "\(fromName)->\(toName)" }
    var fromName: String { (from ?? "").capitalized }
    var toName: String { (to ?? "").capitalized }
    var isValid: Bool {
        !fromName.isEmpty && !toName.isEmpty && fromName != toName
    }
}
struct V3CooperationResponse: Decodable {
    let generatedTs: Int64?; let source: String?; let edges: [V3CooperationEdge]?
    enum CodingKeys: String, CodingKey {
        case source, edges; case generatedTs = "generated_ts"
    }
    var validEdges: [V3CooperationEdge] { (edges ?? []).filter(\.isValid) }
}
