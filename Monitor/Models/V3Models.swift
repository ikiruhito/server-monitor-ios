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
    struct Run: Decodable, Identifiable { let runId: String; let state: String?; let startedTs: Int64?; let endedTs: Int64?; let summary: String?
        var id: String { runId }
        enum CodingKeys: String, CodingKey { case runId = "run_id"; case state; case startedTs = "started_ts"; case endedTs = "ended_ts"; case summary } }
    let taskId: String; let title: String; let goal: String?; let priority: String?; let state: String
    let assignee: String?; let dependsOn: [String]?; let createdTs: Int64?; let acceptance: String?
    let artifacts: [Artifact]?; let runs: [Run]?
    struct Artifact: Decodable { let name: String?; let ts: Int64? }
    var id: String { taskId }
    enum CodingKeys: String, CodingKey { case taskId = "task_id"; case title, goal, priority, state, assignee
        case dependsOn = "depends_on"; case createdTs = "created_ts"; case acceptance, artifacts, runs }
    var stateLabel: String {
        ["pending":"待处理","queued":"排队中","assigned":"已分配","running":"执行中",
         "waiting_dependency":"等待依赖","awaiting_acceptance":"待验收","completed":"已完成",
         "failed":"失败","cancelled":"已取消"][state] ?? state
    }
}
struct V3TasksResponse: Decodable { let count: Int?; let items: [V3Task]; let byState: [String: Int]?
    enum CodingKeys: String, CodingKey { case count, items; case byState = "by_state" } }

struct V3Event: Decodable, Identifiable {
    let eventId: String; let eventType: String?; let severity: String?; let source: String?
    let ts: Int64?; let agentId: String?; let taskId: String?; let correlationId: String?; let message: String?
    var id: String { eventId }
    enum CodingKeys: String, CodingKey { case eventId = "event_id"; case eventType = "event_type"
        case severity, source, ts; case agentId = "agent_id"; case taskId = "task_id"
        case correlationId = "correlation_id"; case message }
}
struct V3EventsResponse: Decodable { let count: Int?; let items: [V3Event] }

struct V3Approval: Decodable, Identifiable {
    let approvalId: String; let kind: String?; let title: String?; let detail: String?
    let risk: String?; let state: String?; let result: String?; let rollback: String?
    var id: String { approvalId }
    enum CodingKeys: String, CodingKey { case approvalId = "approval_id"; case kind, title, detail, risk, state, result, rollback }
}
struct V3ApprovalsResponse: Decodable { let items: [V3Approval]; let emergencyStop: Bool?
    enum CodingKeys: String, CodingKey { case items; case emergencyStop = "emergency_stop" } }

struct V3SearchItem: Decodable, Identifiable { let kind: String; let id: String?; let title: String?; let subtitle: String?; let ts: Int64?
    var stableId: String { kind + (id ?? title ?? "") } }
struct V3SearchResponse: Decodable { let count: Int?; let items: [V3SearchItem] }

struct V3WriteResponse: Decodable { let ok: Bool?; let error: String?; let result: String?; let emergencyStop: Bool?
    enum CodingKeys: String, CodingKey { case ok, error, result; case emergencyStop = "emergency_stop" } }

struct V3Analysis: Decodable { let answer: String?; let mode: String? }
