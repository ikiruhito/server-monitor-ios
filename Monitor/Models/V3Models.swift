import Foundation

struct V3Cockpit: Decodable {
    struct Health: Decodable {
        let state: String?
        let activeAlerts: Int?
        let unackedAlerts: Int?
        enum CodingKeys: String, CodingKey { case state; case activeAlerts = "active_alerts"; case unackedAlerts = "unacked_alerts" }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            state = c.flexOpt(String.self, forKey: .state)
            activeAlerts = c.flexOpt(Flex.self, forKey: .activeAlerts)?.int
            unackedAlerts = c.flexOpt(Flex.self, forKey: .unackedAlerts)?.int
        }
    }
    struct Pending: Decodable {
        let approvals: Int?; let failedTasks: Int?; let awaitingAcceptance: Int?; let unackedAlerts: Int?
        /// 状态真值口径：失败待处理 / 历史归档 / 历史原始失败总数 / 订单重试归档数。
        let failedArchived: Int?; let rawFailedTotal: Int?; let orderRetryArchived: Int?
        enum CodingKeys: String, CodingKey {
            case approvals; case failedTasks = "failed_tasks"; case awaitingAcceptance = "awaiting_acceptance"; case unackedAlerts = "unacked_alerts"
            case failedArchived = "failed_archived"; case rawFailedTotal = "raw_failed_total"; case orderRetryArchived = "order_retry_archived"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            approvals = c.flexOpt(Flex.self, forKey: .approvals)?.int
            failedTasks = c.flexOpt(Flex.self, forKey: .failedTasks)?.int
            awaitingAcceptance = c.flexOpt(Flex.self, forKey: .awaitingAcceptance)?.int
            unackedAlerts = c.flexOpt(Flex.self, forKey: .unackedAlerts)?.int
            failedArchived = c.flexOpt(Flex.self, forKey: .failedArchived)?.int
            rawFailedTotal = c.flexOpt(Flex.self, forKey: .rawFailedTotal)?.int
            orderRetryArchived = c.flexOpt(Flex.self, forKey: .orderRetryArchived)?.int
        }
    }
    struct Agents: Decodable {
        let online: Int?
        let running: Int?
        let total: Int?
        enum CodingKeys: String, CodingKey { case online, running, total }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            online = c.flexOpt(Flex.self, forKey: .online)?.int
            running = c.flexOpt(Flex.self, forKey: .running)?.int
            total = c.flexOpt(Flex.self, forKey: .total)?.int
        }
    }
    /// 3.0.7 后端若下发 needs_you 分道（等拍板/失败待处理），前端优先读它；
    /// 未下发时用 pending 计数 + 任务/审批列表在本地分道，不编造。
    struct NeedsYou: Decodable {
        struct Item: Decodable, Identifiable {
            let kind: String?; let title: String?; let detail: String?
            let taskId: String?; let approvalId: String?; let ts: Int64?
            var id: String { "\(kind ?? "")|\(taskId ?? "")|\(approvalId ?? "")|\(title ?? "")|\(detail ?? "")|\(ts.map(String.init) ?? "")" }
            enum CodingKeys: String, CodingKey {
                case kind, title, detail, ts
                case taskId = "task_id"; case approvalId = "approval_id"
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                kind = c.flexOpt(String.self, forKey: .kind)
                title = c.flexOpt(String.self, forKey: .title)
                detail = c.flexOpt(String.self, forKey: .detail)
                taskId = c.flexOpt(String.self, forKey: .taskId)
                approvalId = c.flexOpt(String.self, forKey: .approvalId)
                ts = c.flexOpt(Flex.self, forKey: .ts)?.int.map { Int64($0) }
            }
            init(kind: String? = nil, title: String? = nil, detail: String? = nil,
                 taskId: String? = nil, approvalId: String? = nil, ts: Int64? = nil) {
                self.kind = kind; self.title = title; self.detail = detail
                self.taskId = taskId; self.approvalId = approvalId; self.ts = ts
            }
        }
        let total: Int?; let approvals: Int?; let failedTasks: Int?
        let awaitingAcceptance: Int?; let unackedAlerts: Int?
        let items: [Item]?
        enum CodingKeys: String, CodingKey {
            case total, approvals, items
            case failedTasks = "failed_tasks"
            case awaitingAcceptance = "awaiting_acceptance"
            case unackedAlerts = "unacked_alerts"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            total = c.flexOpt(Flex.self, forKey: .total)?.int
            approvals = c.flexOpt(Flex.self, forKey: .approvals)?.int
            failedTasks = c.flexOpt(Flex.self, forKey: .failedTasks)?.int
            awaitingAcceptance = c.flexOpt(Flex.self, forKey: .awaitingAcceptance)?.int
            unackedAlerts = c.flexOpt(Flex.self, forKey: .unackedAlerts)?.int
            items = c.flexOpt([Item].self, forKey: .items)
        }
        init(total: Int? = nil, approvals: Int? = nil, failedTasks: Int? = nil,
             awaitingAcceptance: Int? = nil, unackedAlerts: Int? = nil, items: [Item]? = nil) {
            self.total = total; self.approvals = approvals; self.failedTasks = failedTasks
            self.awaitingAcceptance = awaitingAcceptance; self.unackedAlerts = unackedAlerts
            self.items = items
        }
    }
    let generatedTs: Int64?; let version: String?; let health: Health?; let pending: Pending?
    let agents: Agents?; let tasksByState: [String: Int]?; let emergencyStop: Bool?
    let needsYou: NeedsYou?
    enum CodingKeys: String, CodingKey { case generatedTs = "generated_ts"; case version, health, pending, agents
        case tasksByState = "tasks_by_state"; case emergencyStop = "emergency_stop"
        case needsYou = "needs_you" }
    /// needs_you 形状未知，解不出当未下发，不拖垮总览其余计数。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Flex.self, forKey: .generatedTs)?.int.map { Int64($0) }
        version = c.flexOpt(String.self, forKey: .version)
        health = c.flexOpt(Health.self, forKey: .health)
        pending = c.flexOpt(Pending.self, forKey: .pending)
        agents = c.flexOpt(Agents.self, forKey: .agents)
        let rawTasksByState = c.flexOpt([String: Flex].self, forKey: .tasksByState)
        tasksByState = rawTasksByState.flatMap { dict -> [String: Int]? in
            var out: [String: Int] = [:]
            for (key, value) in dict {
                guard let n = value.int else { return nil }
                out[key] = n
            }
            return out
        }
        emergencyStop = c.flexOpt(Flex.self, forKey: .emergencyStop)?.bool
        needsYou = (try? c.decodeIfPresent(NeedsYou.self, forKey: .needsYou)) ?? nil
    }
}

struct V3Task: Decodable, Identifiable {
    struct Run: Decodable, Identifiable { let runId: String; let state: String?; let startedTs: Int64?; let endedTs: Int64?; let summary: String?; let agentId: String?
        var id: String { runId.isEmpty ? "\(startedTs ?? 0)-\(agentId ?? "")" : runId }
        enum CodingKeys: String, CodingKey { case runId = "run_id"; case state; case startedTs = "started_ts"; case endedTs = "ended_ts"; case summary; case agentId = "agent_id" }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            runId = c.flexOpt(String.self, forKey: .runId) ?? ""
            state = c.flexOpt(String.self, forKey: .state)
            startedTs = c.flexOpt(Flex.self, forKey: .startedTs)?.int.map { Int64($0) }
            endedTs = c.flexOpt(Flex.self, forKey: .endedTs)?.int.map { Int64($0) }
            summary = c.flexOpt(String.self, forKey: .summary)
            agentId = c.flexOpt(String.self, forKey: .agentId)
        }
        var stateLabel: String {
            let key = (state ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return ["running":"执行中","completed":"已完成","failed":"失败","cancelled":"已取消",
                    "queued":"排队中","awaiting_acceptance":"待验收","unknown":"未知"][key] ?? (key.isEmpty ? "未知" : key)
        } }
    let taskId: String; let title: String; let goal: String?; let priority: String?; let state: String
    let assignee: String?; let dependsOn: [String]?; let createdTs: Int64?; let updatedTs: Int64?; let acceptance: String?; let stopCondition: String?
    let artifacts: [Artifact]?; let runs: [Run]?
    /// 失败归档（后端 failure_triage 扁平字段）：旧后端缺字段全部可选，缺字段不崩。
    let archived: Bool?
    let failureClassification: String?
    let archivedReason: String?
    let evidence: [String]?
    let supersededBy: String?
    /// 归档条目同时携带 category/reason，作为分类/依据的兼容回退。
    let category: String?
    let reason: String?
    struct Artifact: Decodable { let name: String?; let path: String?; let ts: Int64?
        enum CodingKeys: String, CodingKey { case name, path, ts }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.flexOpt(String.self, forKey: .name)
            path = c.flexOpt(String.self, forKey: .path)
            ts = c.flexOpt(Flex.self, forKey: .ts)?.int.map { Int64($0) }
        }
        var display: String { [name, path].compactMap { $0 }.first { !$0.isEmpty } ?? "产物" } }
    var id: String { taskId.isEmpty ? "\(title)-\(createdTs ?? 0)-\(goal ?? "")" : taskId }
    enum CodingKeys: String, CodingKey { case taskId = "task_id"; case title, goal, priority, state, assignee
        case dependsOn = "depends_on"; case createdTs = "created_ts"; case updatedTs = "updated_ts"
        case acceptance, artifacts, runs; case stopCondition = "stop_condition"
        case archived, evidence, category, reason
        case failureClassification = "failure_classification"
        case archivedReason = "archived_reason"
        case supersededBy = "superseded_by" }

    private static func ts(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int64? {
        guard let v = c.flexOpt(Flex.self, forKey: key), let n = v.int, n > 0 else { return nil }
        return Int64(n)
    }
    private static func decodeEvidence(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [String]? {
        if let arr = c.flexOpt([String].self, forKey: key) {
            return arr.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        // 旧 schema 的 evidence 是字符串：兼容包成单元素数组，不拖垮整页。
        if let s = c.flexOpt(String.self, forKey: key) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? [] : [s]
        }
        return nil
    }
    /// 逐字段容错：旧后端缺字段 / 类型漂移都不拖垮任务列表。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taskId = c.flexOpt(String.self, forKey: .taskId) ?? ""
        let rawTitle = c.flexOpt(String.self, forKey: .title) ?? ""
        title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名任务" : rawTitle
        goal = c.flexOpt(String.self, forKey: .goal)
        priority = c.flexOpt(String.self, forKey: .priority)
        state = c.flexOpt(String.self, forKey: .state) ?? "unknown"
        assignee = c.flexOpt(String.self, forKey: .assignee)
        dependsOn = c.flexOpt([String].self, forKey: .dependsOn)
        createdTs = Self.ts(c, .createdTs)
        updatedTs = Self.ts(c, .updatedTs)
        acceptance = c.flexOpt(String.self, forKey: .acceptance)
        stopCondition = c.flexOpt(String.self, forKey: .stopCondition)
        artifacts = c.flexOpt([Artifact].self, forKey: .artifacts)
        runs = c.flexOpt([Run].self, forKey: .runs)
        archived = c.flexOpt(Flex.self, forKey: .archived)?.bool
        failureClassification = c.flexOpt(String.self, forKey: .failureClassification)
        archivedReason = c.flexOpt(String.self, forKey: .archivedReason)
        evidence = Self.decodeEvidence(c, .evidence)
        supersededBy = c.flexOpt(String.self, forKey: .supersededBy)
        category = c.flexOpt(String.self, forKey: .category)
        reason = c.flexOpt(String.self, forKey: .reason)
    }

    /// 归档分类键：扁平 failure_classification 优先，回退 category。
    var classificationKey: String {
        let primary = (failureClassification ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !primary.isEmpty { return primary }
        return (category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var classificationLabel: String { V3Task.label(forClassification: classificationKey) }
    var archiveReasonText: String {
        let primary = (archivedReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !primary.isEmpty { return primary }
        return (reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var evidenceList: [String] { evidence ?? [] }
    static func label(forClassification key: String) -> String {
        switch key.lowercased() {
        case "retried_succeeded": return "重试成功"
        case "superseded_by_delivery": return "后续交付取代"
        case "false_positive": return "状态误报"
        case "early_attempt_superseded": return "早期尝试取代"
        case "needs_attention": return "需处理"
        case "": return "未分类"
        default: return key
        }
    }
    var priorityLabel: String {
        let key = (priority ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ["highest":"最高","high":"高","normal":"普通","low":"低"][key] ?? (key.isEmpty ? "—" : key)
    }
    var stateLabel: String {
        let key = state.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["pending":"待处理","queued":"排队中","assigned":"已分配","running":"执行中",
                "waiting_dependency":"等待依赖","awaiting_acceptance":"待验收","completed":"已完成",
                "failed":"失败","cancelled":"已取消","unknown":"未知"][key] ?? (key.isEmpty ? "未知" : key)
    }
}

/// 失败口径摘要（GET /api/v1/v3/tasks 的 failure_summary）：
/// 历史失败 42 = 归档 40 + 真需处理 2；归档不计入 needs_you。
struct V3FailureSummary: Decodable {
    let historicalRawFailedTotal: Int?
    let historicalArchivedCount: Int?
    let needsAttentionCount: Int?
    let archivedRetryAttemptsCount: Int?
    let categories: [String: Int]?
    let caliber: String?
    let needsAttention: [V3Task]?
    let defaultFailedCount: Int?
    let view: String?
    let triageAvailable: Bool?

    enum CodingKeys: String, CodingKey {
        case categories, caliber, view
        case historicalRawFailedTotal = "historical_raw_failed_total"
        case historicalArchivedCount = "historical_archived_count"
        case needsAttentionCount = "needs_attention_count"
        case archivedRetryAttemptsCount = "archived_retry_attempts_count"
        case needsAttention = "needs_attention"
        case defaultFailedCount = "default_failed_count"
        case triageAvailable = "triage_available"
    }

    /// 逐字段容错：摘要里任一子结构形状漂移都不拖垮任务页。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        historicalRawFailedTotal = c.flexOpt(Int.self, forKey: .historicalRawFailedTotal)
        historicalArchivedCount = c.flexOpt(Int.self, forKey: .historicalArchivedCount)
        needsAttentionCount = c.flexOpt(Int.self, forKey: .needsAttentionCount)
        archivedRetryAttemptsCount = c.flexOpt(Int.self, forKey: .archivedRetryAttemptsCount)
        categories = c.flexOpt([String: Flex].self, forKey: .categories).flatMap { dict -> [String: Int]? in
            var out: [String: Int] = [:]
            for (key, value) in dict {
                guard let n = value.int else { return nil }
                out[key] = n
            }
            return out
        }
        caliber = c.flexOpt(String.self, forKey: .caliber)
        needsAttention = c.flexOpt([V3Task].self, forKey: .needsAttention)
        defaultFailedCount = c.flexOpt(Int.self, forKey: .defaultFailedCount)
        view = c.flexOpt(String.self, forKey: .view)
        triageAvailable = c.flexOpt(Flex.self, forKey: .triageAvailable)?.bool
    }
}

private struct LossyDecodableElement<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
private func decodeLossyArray<T: Decodable, K: CodingKey>(
    _ type: T.Type, _ c: KeyedDecodingContainer<K>, _ key: K
) -> (values: [T], dropped: Int, partial: Bool) {
    guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return ([], 0, true) }
    guard let raw = try? c.decode([LossyDecodableElement<T>?].self, forKey: key) else { return ([], 0, true) }
    let values = raw.compactMap { $0?.value }
    let dropped = raw.count - values.count
    return (values, dropped, dropped > 0)
}

struct V3TasksResponse: Decodable {
    let generatedTs: Int64?; let count: Int?; let items: [V3Task]; let byState: [String: Int]?
    let itemsDropped: Int; let itemsPartial: Bool
    /// 失败归档口径：failure_summary / archived_failures(40) / archived_retry_attempts(2) / audit_view。
    let failureSummary: V3FailureSummary?
    let archivedFailures: [V3Task]?
    let archivedRetryAttempts: [V3Task]?
    let auditView: Bool?
    enum CodingKeys: String, CodingKey {
        case count, items
        case generatedTs = "generated_ts"
        case byState = "by_state"
        case failureSummary = "failure_summary"
        case archivedFailures = "archived_failures"
        case archivedRetryAttempts = "archived_retry_attempts"
        case auditView = "audit_view"
    }
    /// 单条坏数据不拖垮整个列表：逐条尝试解码，失败的条目跳过。
    private struct LossyTask: Decodable {
        let value: V3Task?
        init(from decoder: Decoder) throws { value = try? V3Task(from: decoder) }
    }
    private static func lossyTasks(_ c: KeyedDecodingContainer<CodingKeys>,
                                   _ key: CodingKeys) -> [V3Task]? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return nil }
        guard let raw = try? c.decode([LossyTask?].self, forKey: key) else { return nil }
        let values = raw.compactMap { $0?.value }
        return (values.isEmpty && !raw.isEmpty) ? nil : values
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Flex.self, forKey: .generatedTs)?.int.map { Int64($0) }
        let itemResult = decodeLossyArray(V3Task.self, c, .items)
        items = itemResult.values
        itemsDropped = itemResult.dropped
        itemsPartial = itemResult.partial
        count = itemResult.partial ? nil : c.flexOpt(Int.self, forKey: .count)
        byState = c.flexOpt([String: Flex].self, forKey: .byState).flatMap { dict -> [String: Int]? in
            var out: [String: Int] = [:]
            for (key, value) in dict {
                guard let n = value.int else { return nil }
                out[key] = n
            }
            return out
        }
        failureSummary = c.flexOpt(V3FailureSummary.self, forKey: .failureSummary)
        archivedFailures = Self.lossyTasks(c, .archivedFailures)
        archivedRetryAttempts = Self.lossyTasks(c, .archivedRetryAttempts)
        auditView = c.flexOpt(Flex.self, forKey: .auditView)?.bool
    }
}

struct V3Event: Decodable, Identifiable {
    let eventId: String; let eventType: String?; let severity: String?; let source: String?
    let ts: Int64?; let agentId: String?; let taskId: String?; let correlationId: String?; let message: String?
    let title: String?; let count: Int?; let sourceLabel: String?
    let serviceId: String?; let runId: String?; let firstTs: Int64?; let lastTs: Int64?
    var id: String { eventId.isEmpty ? "\(eventType ?? "")-\(ts ?? 0)-\(agentId ?? "")-\(taskId ?? "")-\(message ?? "")" : eventId }
    enum CodingKeys: String, CodingKey { case eventId = "event_id"; case eventType = "event_type"
        case severity, source, ts; case agentId = "agent_id"; case taskId = "task_id"
        case correlationId = "correlation_id"; case message, title, count
        case sourceLabel = "source_label"; case serviceId = "service_id"; case runId = "run_id"
        case firstTs = "first_ts"; case lastTs = "last_ts" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eventId = c.flexOpt(String.self, forKey: .eventId) ?? ""
        eventType = c.flexOpt(String.self, forKey: .eventType)
        severity = c.flexOpt(String.self, forKey: .severity)
        source = c.flexOpt(String.self, forKey: .source)
        ts = c.flexOpt(Flex.self, forKey: .ts)?.int.map { Int64($0) }
        agentId = c.flexOpt(String.self, forKey: .agentId)
        taskId = c.flexOpt(String.self, forKey: .taskId)
        correlationId = c.flexOpt(String.self, forKey: .correlationId)
        message = c.flexOpt(String.self, forKey: .message)
        title = c.flexOpt(String.self, forKey: .title)
        count = c.flexOpt(Flex.self, forKey: .count)?.int
        sourceLabel = c.flexOpt(String.self, forKey: .sourceLabel)
        serviceId = c.flexOpt(String.self, forKey: .serviceId)
        runId = c.flexOpt(String.self, forKey: .runId)
        firstTs = c.flexOpt(Flex.self, forKey: .firstTs)?.int.map { Int64($0) }
        lastTs = c.flexOpt(Flex.self, forKey: .lastTs)?.int.map { Int64($0) }
    }
}
struct V3EventsResponse: Decodable {
    let generatedTs: Int64?; let count: Int?; let items: [V3Event]
    let itemsDropped: Int; let itemsPartial: Bool
    enum CodingKeys: String, CodingKey { case count, items; case generatedTs = "generated_ts" }
    private struct LossyEvent: Decodable { let value: V3Event?; init(from decoder: Decoder) throws { value = try? V3Event(from: decoder) } }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Flex.self, forKey: .generatedTs)?.int.map { Int64($0) }
        let itemResult = decodeLossyArray(V3Event.self, c, .items)
        items = itemResult.values
        itemsDropped = itemResult.dropped
        itemsPartial = itemResult.partial
        count = itemResult.partial ? nil : ((try? c.decodeIfPresent(Int.self, forKey: .count)) ?? nil)
    }
}

struct V3Approval: Decodable, Identifiable {
    let approvalId: String; let kind: String?; let title: String?; let detail: String?
    let risk: String?; let state: String?; let result: String?; let rollback: String?
    var id: String { approvalId.isEmpty ? "\(kind ?? "")-\(title ?? "")-\(state ?? "")" : approvalId }
    enum CodingKeys: String, CodingKey { case approvalId = "approval_id"; case kind, title, detail, risk, state, result, rollback }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        approvalId = c.flexOpt(String.self, forKey: .approvalId) ?? ""
        kind = c.flexOpt(String.self, forKey: .kind)
        title = c.flexOpt(String.self, forKey: .title)
        detail = c.flexOpt(String.self, forKey: .detail)
        risk = c.flexOpt(String.self, forKey: .risk)
        state = c.flexOpt(String.self, forKey: .state)
        result = c.flexOpt(String.self, forKey: .result)
        rollback = c.flexOpt(String.self, forKey: .rollback)
    }
}
struct V3ApprovalsResponse: Decodable {
    let items: [V3Approval]; let emergencyStop: Bool?
    let itemsDropped: Int; let itemsPartial: Bool
    enum CodingKeys: String, CodingKey { case items; case emergencyStop = "emergency_stop" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let itemResult = decodeLossyArray(V3Approval.self, c, .items)
        items = itemResult.values
        itemsDropped = itemResult.dropped
        itemsPartial = itemResult.partial
        emergencyStop = c.flexOpt(Flex.self, forKey: .emergencyStop)?.bool
    }
}

struct V3SearchItem: Decodable, Identifiable { let kind: String; let rawId: String?; let title: String?; let subtitle: String?; let ts: Int64?
    var id: String { stableId }
    var stableId: String { kind + ([rawId, title].compactMap { $0 }.first { !$0.isEmpty } ?? "") }
    enum CodingKeys: String, CodingKey { case kind, title, subtitle, ts; case rawId = "id" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.flexOpt(String.self, forKey: .kind) ?? ""
        rawId = c.flexOpt(String.self, forKey: .rawId) ?? c.flexOpt(Flex.self, forKey: .rawId)?.int.map { String($0) }
        title = c.flexOpt(String.self, forKey: .title)
        subtitle = c.flexOpt(String.self, forKey: .subtitle)
        ts = c.flexOpt(Flex.self, forKey: .ts)?.int.map { Int64($0) }
    }
    var kindLabel: String {
        ["task":"任务","event":"事件","agent":"成员","service":"服务"][kind] ?? (kind.isEmpty ? "未知" : kind)
    } }
struct V3SearchResponse: Decodable {
    let count: Int?; let items: [V3SearchItem]
    let itemsDropped: Int; let itemsPartial: Bool
    enum CodingKeys: String, CodingKey { case count, items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let itemResult = decodeLossyArray(V3SearchItem.self, c, .items)
        items = itemResult.values
        itemsDropped = itemResult.dropped
        itemsPartial = itemResult.partial
        count = itemResult.partial ? nil : ((try? c.decodeIfPresent(Int.self, forKey: .count)) ?? nil)
    }
}

struct V3WriteResponse: Decodable { let ok: Bool?; let error: String?; let result: String?; let emergencyStop: Bool?
    enum CodingKeys: String, CodingKey { case ok, error, result; case emergencyStop = "emergency_stop" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.flexOpt(Flex.self, forKey: .ok)?.bool
        error = c.flexOpt(String.self, forKey: .error)
        result = c.flexOpt(String.self, forKey: .result)
        emergencyStop = c.flexOpt(Flex.self, forKey: .emergencyStop)?.bool
    } }

// MARK: 3.0.5 AI 只读问答（POST /api/v1/v3/analysis {q}）
// mode: read_only_model=模型回答 / read_only_evidence=证据汇总 /
// read_only_evidence_fallback=模型不可用已回退证据汇总。只读，绝不执行操作。
struct V3Evidence: Decodable, Identifiable {
    let ref: String?; let eventId: String?; let ts: Int64?; let type: String?
    let severity: String?; let source: String?; let title: String?; let count: Int?
    var id: String { [ref, eventId, title].compactMap { $0 }.first { !$0.isEmpty } ?? "\(ts ?? 0)-\(type ?? "")-\(source ?? "")-\(severity ?? "")-\(count ?? 0)" }
    enum CodingKeys: String, CodingKey {
        case ref, ts, type, severity, source, title, count
        case eventId = "event_id"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ref = c.flexOpt(String.self, forKey: .ref)
        eventId = c.flexOpt(String.self, forKey: .eventId)
        ts = c.flexOpt(Flex.self, forKey: .ts)?.int.map { Int64($0) }
        type = c.flexOpt(String.self, forKey: .type)
        severity = c.flexOpt(String.self, forKey: .severity)
        source = c.flexOpt(String.self, forKey: .source)
        title = c.flexOpt(String.self, forKey: .title)
        count = c.flexOpt(Flex.self, forKey: .count)?.int
    }
}
struct V3Analysis: Decodable {
    let answer: String?; let mode: String?; let question: String?
    let evidence: [V3Evidence]?; let citations: [String]?
    let fallbackReason: String?; let cached: Bool?; let readOnly: Bool?
    let generatedTs: Int64?; let note: String?
    enum CodingKeys: String, CodingKey {
        case answer, mode, question, evidence, citations, cached, note
        case fallbackReason = "fallback_reason"; case readOnly = "read_only"
        case generatedTs = "generated_ts"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        answer = c.flexOpt(String.self, forKey: .answer)
        mode = c.flexOpt(String.self, forKey: .mode)
        question = c.flexOpt(String.self, forKey: .question)
        evidence = c.flexOpt([V3Evidence].self, forKey: .evidence)
        citations = c.flexOpt([String].self, forKey: .citations)
        fallbackReason = c.flexOpt(String.self, forKey: .fallbackReason)
        cached = c.flexOpt(Flex.self, forKey: .cached)?.bool
        readOnly = c.flexOpt(Flex.self, forKey: .readOnly)?.bool
        generatedTs = c.flexOpt(Flex.self, forKey: .generatedTs)?.int.map { Int64($0) }
        note = c.flexOpt(String.self, forKey: .note)
    }
    var isFallback: Bool { mode == "read_only_evidence_fallback" }
    var modeLabel: String {
        switch mode {
        case "read_only_model": return cached == true ? "AI 回答（缓存）" : "AI 回答"
        case "read_only_evidence_fallback": return "AI 暂不可用 · 已回退证据汇总"
        case "read_only_evidence": return "证据汇总"
        default: return (mode ?? "").isEmpty ? "未知" : (mode ?? "未知")
        }
    }
    var fallbackLabel: String? {
        guard isFallback else { return nil }
        let r = (fallbackReason ?? "").lowercased()
        if r.contains("rate") { return "问得太频繁了，先给你证据汇总，稍后再问" }
        if r.contains("timeout") { return "AI 回答超时，先给你证据汇总" }
        return "AI 暂时没答上来，先给你证据汇总"
    }
    /// 被引用的证据优先；无引用时不硬凑。
    var citedEvidence: [V3Evidence] {
        let refs = Set(citations ?? [])
        return (evidence ?? []).filter { item in
            guard let ref = item.ref, !ref.isEmpty else { return false }
            return refs.contains(ref)
        }
    }
}

// MARK: 3.0.5 备份恢复
// GET /api/v1/v3/backups · POST /api/v1/v3/backup ·
// POST /api/v1/v3/backup/restore {filename, sha256, confirm:true}
// 恢复前后端自动备份当前状态，可再恢复回来；不含 token/密钥。
struct V3Backup: Decodable, Identifiable {
    let filename: String; let size: Int64?; let mtime: Int64?
    let sha256: String?; let restoreSupported: Bool?
    var id: String { filename.isEmpty ? "\(size ?? 0)-\(mtime ?? 0)-\(sha256 ?? "")" : filename }
    enum CodingKeys: String, CodingKey {
        case filename, size, mtime, sha256
        case restoreSupported = "restore_supported"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filename = try c.decode(String.self, forKey: .filename)
        size = c.flexOpt(Flex.self, forKey: .size)?.int.map { Int64($0) }
        mtime = c.flexOpt(Flex.self, forKey: .mtime)?.int.map { Int64($0) }
        sha256 = c.flexOpt(String.self, forKey: .sha256)
        restoreSupported = c.flexOpt(Flex.self, forKey: .restoreSupported)?.bool
    }
    var canRestore: Bool { restoreSupported == true }
}
struct V3BackupsResponse: Decodable {
    let generatedTs: Int64?; let count: Int?; let items: [V3Backup]
    let itemsDropped: Int; let itemsPartial: Bool
    enum CodingKeys: String, CodingKey {
        case count, items; case generatedTs = "generated_ts"
    }
    private struct LossyBackup: Decodable { let value: V3Backup?; init(from decoder: Decoder) throws { value = try? V3Backup(from: decoder) } }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Flex.self, forKey: .generatedTs)?.int.map { Int64($0) }
        let itemResult = decodeLossyArray(V3Backup.self, c, .items)
        items = itemResult.values
        itemsDropped = itemResult.dropped
        itemsPartial = itemResult.partial
        count = itemResult.partial ? nil : ((try? c.decodeIfPresent(Int.self, forKey: .count)) ?? nil)
    }
}
struct V3BackupResult: Decodable {
    struct PreBackup: Decodable { let filename: String? }
    let ok: Bool?; let error: String?; let code: String?; let filename: String?
    let restoredFiles: [String]?; let manifestVerified: Bool?
    let preRestoreBackup: PreBackup?; let note: String?; let size: Int64?
    enum CodingKeys: String, CodingKey {
        case ok, error, code, filename, note, size
        case restoredFiles = "restored_files"
        case manifestVerified = "manifest_verified"
        case preRestoreBackup = "pre_restore_backup"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.flexOpt(Flex.self, forKey: .ok)?.bool
        error = c.flexOpt(String.self, forKey: .error)
        code = c.flexOpt(String.self, forKey: .code)
        filename = c.flexOpt(String.self, forKey: .filename)
        restoredFiles = c.flexOpt([String].self, forKey: .restoredFiles)
        manifestVerified = c.flexOpt(Flex.self, forKey: .manifestVerified)?.bool
        preRestoreBackup = c.flexOpt(PreBackup.self, forKey: .preRestoreBackup)
        note = c.flexOpt(String.self, forKey: .note)
        size = c.flexOpt(Flex.self, forKey: .size)?.int.map { Int64($0) }
    }
}

struct V3Quality: Decodable {
    let value: Flex
    let quality: String?
    let source: String?
    let reason: String?
    let collectedTs: Int64?
    enum CodingKeys: String, CodingKey {
        case value, quality, source, reason
        case collectedTs = "collected_ts"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = Flex.decodeOrNone(c, .value)
        quality = c.flexOpt(String.self, forKey: .quality)
        source = c.flexOpt(String.self, forKey: .source)
        reason = c.flexOpt(String.self, forKey: .reason)
        collectedTs = c.flexOpt(Flex.self, forKey: .collectedTs)?.int.map { Int64($0) }
    }
    var label: String {
        let raw = (quality ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let key = raw.lowercased()
        return ["exact":"精确","local":"本地","estimate":"估算","estimated":"估算",
                "unknown":"未知","stale":"过期","expired":"过期"][key] ?? (raw.isEmpty ? "未知" : raw)
    }
    var isUnknownValue: Bool {
        if value.isUnknown { return true }
        let q = (quality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q.isEmpty || q == "unknown"
    }
    /// 口径严重度：未知 > 过期 > 估算 > 本地 > 精确，整卡取最差。
    var severity: Int {
        if isUnknownValue { return 4 }
        switch (quality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "unknown": return 4
        case "stale", "expired": return 3
        case "estimate", "estimated": return 2
        case "local": return 1
        case "exact": return 0
        default: return 4
        }
    }
}
struct V3RemainingDetail: Decodable {
    struct Account: Decodable {
        let account: String?; let tier: String?
        let remainCredits: Double?; let sizeCredits: Double?
        let remainPercent: String?; let updatedTs: Int64?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            account = c.flexOpt(String.self, forKey: .account)
            tier = c.flexOpt(String.self, forKey: .tier)
            remainCredits = c.flexOpt(Double.self, forKey: .remainCredits)
            sizeCredits = c.flexOpt(Double.self, forKey: .sizeCredits)
            remainPercent = c.flexOpt(String.self, forKey: .remainPercent)
            updatedTs = c.flexOpt(Flex.self, forKey: .updatedTs)?.int.map { Int64($0) }
        }
        enum CodingKeys: String, CodingKey {
            case account, tier
            case remainCredits = "remain_credits"; case sizeCredits = "size_credits"
            case remainPercent = "remain_percent"; case updatedTs = "updated_ts"
        }
    }
    let unit: String?; let note: String?
    let accounts: [Account]?; let accountsCount: Int?
    let usedCredits: Double?; let sizeCredits: Double?
    let creditUsedToday: Double?; let remainCreditsEstNow: Double?
    let creditUsedSinceSnapshot: Double?
    let snapshotUpdatedTs: Int64?; let snapshotOldestTs: Int64?
    let perModelRemainReq: [String: Double]?; let perModelLimit: Double?
    let remainIsUpperBound: Bool?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = c.flexOpt(String.self, forKey: .unit)
        note = c.flexOpt(String.self, forKey: .note)
        accounts = c.flexOpt([Account].self, forKey: .accounts)
        accountsCount = c.flexOpt(Flex.self, forKey: .accountsCount)?.int
        usedCredits = c.flexOpt(Double.self, forKey: .usedCredits)
        sizeCredits = c.flexOpt(Double.self, forKey: .sizeCredits)
        creditUsedToday = c.flexOpt(Double.self, forKey: .creditUsedToday)
        remainCreditsEstNow = c.flexOpt(Double.self, forKey: .remainCreditsEstNow)
        creditUsedSinceSnapshot = c.flexOpt(Double.self, forKey: .creditUsedSinceSnapshot)
        snapshotUpdatedTs = c.flexOpt(Flex.self, forKey: .snapshotUpdatedTs)?.int.map { Int64($0) }
        snapshotOldestTs = c.flexOpt(Flex.self, forKey: .snapshotOldestTs)?.int.map { Int64($0) }
        perModelRemainReq = c.flexOpt([String: Double].self, forKey: .perModelRemainReq)
        perModelLimit = c.flexOpt(Flex.self, forKey: .perModelLimit)?.double
        remainIsUpperBound = c.flexOpt(Flex.self, forKey: .remainIsUpperBound)?.bool
    }
    enum CodingKeys: String, CodingKey {
        case unit, note, accounts
        case accountsCount = "accounts_count"; case usedCredits = "used_credits"
        case sizeCredits = "size_credits"; case creditUsedToday = "credit_used_today"
        case remainCreditsEstNow = "remain_credits_est_now"
        case creditUsedSinceSnapshot = "credit_used_since_snapshot"
        case snapshotUpdatedTs = "snapshot_updated_ts"
        case snapshotOldestTs = "snapshot_oldest_ts"
        case perModelRemainReq = "per_model_remain_req"
        case perModelLimit = "per_model_limit"
        case remainIsUpperBound = "remain_is_upper_bound"
    }
}
struct V3Yesterday: Decodable {
    let date: String?; let calls: Double?; let tokens: Double?
    let cacheHitRate: Double?; let cacheReadTokens: Double?
    let cachePromptTokens: Double?; let creditUsed: Double?
    enum CodingKeys: String, CodingKey {
        case date, calls, tokens
        case cacheHitRate = "cache_hit_rate"
        case cacheReadTokens = "cache_read_tokens"
        case cachePromptTokens = "cache_prompt_tokens"
        case creditUsed = "credit_used"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = c.flexOpt(String.self, forKey: .date)
        calls = c.flexOpt(Flex.self, forKey: .calls)?.double
        tokens = c.flexOpt(Flex.self, forKey: .tokens)?.double
        cacheHitRate = c.flexOpt(Flex.self, forKey: .cacheHitRate)?.double
        cacheReadTokens = c.flexOpt(Flex.self, forKey: .cacheReadTokens)?.double
        cachePromptTokens = c.flexOpt(Flex.self, forKey: .cachePromptTokens)?.double
        creditUsed = c.flexOpt(Flex.self, forKey: .creditUsed)?.double
    }
}
struct V3LastActive: Decodable {
    let date: String?; let calls: Double?; let tokens: Double?
    enum CodingKeys: String, CodingKey { case date, calls, tokens }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = c.flexOpt(String.self, forKey: .date)
        calls = c.flexOpt(Flex.self, forKey: .calls)?.double
        tokens = c.flexOpt(Flex.self, forKey: .tokens)?.double
    }
}
struct V3ModelRow: Decodable, Identifiable {
    let model: String?; let calls: Double?; let failed: Double?
    let tokens: Double?; let limitReq: Double?; let remainReq: Double?
    let estimate: Bool?
    var id: String { ((model ?? "").isEmpty ? nil : model) ?? "\(calls.map { String($0) } ?? "nil")-\(failed.map { String($0) } ?? "nil")-\(tokens.map { String($0) } ?? "nil")-\(limitReq.map { String($0) } ?? "nil")-\(remainReq.map { String($0) } ?? "nil")" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = c.flexOpt(String.self, forKey: .model)
        calls = c.flexOpt(Flex.self, forKey: .calls)?.double
        failed = c.flexOpt(Flex.self, forKey: .failed)?.double
        tokens = c.flexOpt(Flex.self, forKey: .tokens)?.double
        limitReq = c.flexOpt(Flex.self, forKey: .limitReq)?.double
        remainReq = c.flexOpt(Flex.self, forKey: .remainReq)?.double
        estimate = c.flexOpt(Flex.self, forKey: .estimate)?.bool
    }
    enum CodingKeys: String, CodingKey {
        case model, calls, failed, tokens, estimate
        case limitReq = "limit_req"; case remainReq = "remain_req"
    }
}
struct FlexibleInt: Decodable {
    let value: Int?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if (try? c.decodeNil()) == true { value = nil; return }
        if let i = try? c.decode(Int.self) { value = i; return }
        if let d = try? c.decode(Double.self), d.isFinite, d == d.rounded(),
           d >= -9223372036854775808.0, d < 9223372036854775808.0 {
            value = Int(d); return
        }
        if let s = try? c.decode(String.self), let i = Int(s) { value = i; return }
        value = nil
    }
}
struct V3Provider: Decodable, Identifiable {
    let providerId: String?; let name: String?; let source: String?
    let collectedTs: Int64?; let updatedTs: Int64?
    let callsToday: V3Quality?; let tokensToday: V3Quality?
    let remaining: V3Quality?; let cacheHitRate: V3Quality?
    let callsSuccessToday: Double?; let failedToday: Double?
    let tokensInToday: FlexibleInt?; let tokensOutToday: FlexibleInt?
    let remainingUnit: String?; let remainingDetail: V3RemainingDetail?
    let remainNote: String?; let creditUsedToday: Double?
    let cacheHitPct: Double?; let cacheReadTokens: Double?
    let cachePromptTokens: Double?; let cacheCalls: Double?
    let cacheCaliber: String?; let cacheNote: String?
    let yesterday: V3Yesterday?; let lastActive: V3LastActive?
    let lastActivityTs: Int64?
    let lastLatencyMs: Double?; let lastLatencyTs: Int64?
    let lastLatencyModel: String?; let lastLatencySource: String?
    let modelRows: [V3ModelRow]?
    let perModel: Bool?; let perModelLimit: Double?
    let note: String?; let models: [String]?
    var id: String { [providerId, name].compactMap { (s: String?) -> String? in s }.first { !$0.isEmpty } ?? "\(source ?? "")-\(collectedTs.map { String($0) } ?? "nil")-\(updatedTs.map { String($0) } ?? "nil")" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        providerId = c.flexOpt(String.self, forKey: .providerId)
        name = c.flexOpt(String.self, forKey: .name)
        source = c.flexOpt(String.self, forKey: .source)
        collectedTs = c.flexOpt(Flex.self, forKey: .collectedTs)?.int.map { Int64($0) }
        updatedTs = c.flexOpt(Flex.self, forKey: .updatedTs)?.int.map { Int64($0) }
        callsToday = c.flexOpt(V3Quality.self, forKey: .callsToday)
        tokensToday = c.flexOpt(V3Quality.self, forKey: .tokensToday)
        remaining = c.flexOpt(V3Quality.self, forKey: .remaining)
        cacheHitRate = c.flexOpt(V3Quality.self, forKey: .cacheHitRate)
        callsSuccessToday = c.flexOpt(Flex.self, forKey: .callsSuccessToday)?.double
        failedToday = c.flexOpt(Flex.self, forKey: .failedToday)?.double
        tokensInToday = c.flexOpt(FlexibleInt.self, forKey: .tokensInToday)
        tokensOutToday = c.flexOpt(FlexibleInt.self, forKey: .tokensOutToday)
        remainingUnit = c.flexOpt(String.self, forKey: .remainingUnit)
        remainingDetail = c.flexOpt(V3RemainingDetail.self, forKey: .remainingDetail)
        remainNote = c.flexOpt(String.self, forKey: .remainNote)
        creditUsedToday = c.flexOpt(Flex.self, forKey: .creditUsedToday)?.double
        cacheHitPct = c.flexOpt(Flex.self, forKey: .cacheHitPct)?.double
        cacheReadTokens = c.flexOpt(Flex.self, forKey: .cacheReadTokens)?.double
        cachePromptTokens = c.flexOpt(Flex.self, forKey: .cachePromptTokens)?.double
        cacheCalls = c.flexOpt(Flex.self, forKey: .cacheCalls)?.double
        cacheCaliber = c.flexOpt(String.self, forKey: .cacheCaliber)
        cacheNote = c.flexOpt(String.self, forKey: .cacheNote)
        yesterday = c.flexOpt(V3Yesterday.self, forKey: .yesterday)
        lastActive = c.flexOpt(V3LastActive.self, forKey: .lastActive)
        lastActivityTs = c.flexOpt(Flex.self, forKey: .lastActivityTs)?.int.map { Int64($0) }
        lastLatencyMs = c.flexOpt(Double.self, forKey: .lastLatencyMs)
        lastLatencyTs = c.flexOpt(Flex.self, forKey: .lastLatencyTs)?.int.map { Int64($0) }
        lastLatencyModel = c.flexOpt(String.self, forKey: .lastLatencyModel)
        lastLatencySource = c.flexOpt(String.self, forKey: .lastLatencySource)
        modelRows = c.flexOpt([V3ModelRow].self, forKey: .modelRows)
        perModel = c.flexOpt(Flex.self, forKey: .perModel)?.bool
        perModelLimit = c.flexOpt(Flex.self, forKey: .perModelLimit)?.double
        note = c.flexOpt(String.self, forKey: .note)
        models = c.flexOpt([String].self, forKey: .models)
    }
    enum CodingKeys: String, CodingKey {
        case name, source, remaining, note, models, yesterday
        case providerId = "provider_id"
        case collectedTs = "collected_ts"; case updatedTs = "updated_ts"
        case callsToday = "calls_today"; case tokensToday = "tokens_today"
        case cacheHitRate = "cache_hit_rate"
        case callsSuccessToday = "calls_success_today"
        case failedToday = "failed_today"
        case tokensInToday = "tokens_in_today"
        case tokensOutToday = "tokens_out_today"
        case remainingUnit = "remaining_unit"
        case remainingDetail = "remaining_detail"
        case remainNote = "remain_note"
        case creditUsedToday = "credit_used_today"
        case cacheHitPct = "cache_hit_pct"
        case cacheReadTokens = "cache_read_tokens"
        case cachePromptTokens = "cache_prompt_tokens"
        case cacheCalls = "cache_calls"
        case cacheCaliber = "cache_caliber"; case cacheNote = "cache_note"
        case lastActive = "last_active"
        case lastActivityTs = "last_activity_ts"
        case lastLatencyMs = "last_latency_ms"; case lastLatencyTs = "last_latency_ts"
        case lastLatencyModel = "last_latency_model"; case lastLatencySource = "last_latency_source"
        case modelRows = "model_rows"
        case perModel = "per_model"; case perModelLimit = "per_model_limit"
    }
}
struct V3Channel: Decodable, Identifiable {
    struct ModelUsage: Decodable, Identifiable {
        let model: String?; let callsTotal: Double?; let tokensTotal: Double?
        var id: String { [model].compactMap { (s: String?) -> String? in s }.first { !$0.isEmpty } ?? "\(callsTotal.map { String($0) } ?? "nil")-\(tokensTotal.map { String($0) } ?? "nil")" }
        enum CodingKeys: String, CodingKey {
            case model; case callsTotal = "calls_total"; case tokensTotal = "tokens_total"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            model = c.flexOpt(String.self, forKey: .model)
            callsTotal = c.flexOpt(Flex.self, forKey: .callsTotal)?.double
            tokensTotal = c.flexOpt(Flex.self, forKey: .tokensTotal)?.double
        }
    }
    let channelId: Int?; let name: String?; let baseURL: String?
    let models: [String]?; let enabled: Bool?; let quality: String?
    let status: String?; let source: String?; let note: String?
    let callsToday: Double?; let tokensToday: Double?; let quotaUnitsToday: Double?
    let callsTotal: Double?; let tokensTotal: Double?; let quotaUnitsTotal: Double?
    let lastCallTs: Int64?; let modelUsage: [ModelUsage]?
    let usedQuota: Double?; let usedQuotaNote: String?
    let balance: Double?; let balanceQuality: String?
    let balanceUpdatedTs: Int64?; let balanceNote: String?
    let lastTestTs: Int64?; let verification: String?
    let lastLatencyMs: Double?; let lastLatencyTs: Int64?; let lastLatencyModel: String?; let lastLatencySource: String?
    let collectedTs: Int64?
    var id: String { "\(channelId.map { String($0) } ?? "nil")-\(name ?? "")" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        channelId = c.flexOpt(Flex.self, forKey: .channelId)?.int
        name = c.flexOpt(String.self, forKey: .name)
        baseURL = c.flexOpt(String.self, forKey: .baseURL)
        models = c.flexOpt([String].self, forKey: .models)
        enabled = c.flexOpt(Flex.self, forKey: .enabled)?.bool
        quality = c.flexOpt(String.self, forKey: .quality)
        status = c.flexOpt(String.self, forKey: .status)
        source = c.flexOpt(String.self, forKey: .source)
        note = c.flexOpt(String.self, forKey: .note)
        callsToday = c.flexOpt(Double.self, forKey: .callsToday)
        tokensToday = c.flexOpt(Double.self, forKey: .tokensToday)
        quotaUnitsToday = c.flexOpt(Double.self, forKey: .quotaUnitsToday)
        callsTotal = c.flexOpt(Double.self, forKey: .callsTotal)
        tokensTotal = c.flexOpt(Double.self, forKey: .tokensTotal)
        quotaUnitsTotal = c.flexOpt(Double.self, forKey: .quotaUnitsTotal)
        lastCallTs = c.flexOpt(Flex.self, forKey: .lastCallTs)?.int.map { Int64($0) }
        modelUsage = c.flexOpt([ModelUsage].self, forKey: .modelUsage)
        usedQuota = c.flexOpt(Flex.self, forKey: .usedQuota)?.double
        usedQuotaNote = c.flexOpt(String.self, forKey: .usedQuotaNote)
        balance = c.flexOpt(Flex.self, forKey: .balance)?.double
        balanceQuality = c.flexOpt(String.self, forKey: .balanceQuality)
        balanceUpdatedTs = c.flexOpt(Flex.self, forKey: .balanceUpdatedTs)?.int.map { Int64($0) }
        balanceNote = c.flexOpt(String.self, forKey: .balanceNote)
        lastTestTs = c.flexOpt(Flex.self, forKey: .lastTestTs)?.int.map { Int64($0) }
        verification = c.flexOpt(String.self, forKey: .verification)
        lastLatencyMs = c.flexOpt(Double.self, forKey: .lastLatencyMs)
        lastLatencyTs = c.flexOpt(Flex.self, forKey: .lastLatencyTs)?.int.map { Int64($0) }
        lastLatencyModel = c.flexOpt(String.self, forKey: .lastLatencyModel)
        lastLatencySource = c.flexOpt(String.self, forKey: .lastLatencySource)
        collectedTs = c.flexOpt(Flex.self, forKey: .collectedTs)?.int.map { Int64($0) }
    }
    enum CodingKeys: String, CodingKey {
        case name, models, enabled, quality, status, source, note, balance, verification
        case channelId = "channel_id"; case baseURL = "base_url"
        case callsToday = "calls_today"; case tokensToday = "tokens_today"
        case quotaUnitsToday = "quota_units_today"
        case callsTotal = "calls_total"; case tokensTotal = "tokens_total"
        case quotaUnitsTotal = "quota_units_total"
        case lastCallTs = "last_call_ts"; case modelUsage = "model_usage"
        case usedQuota = "used_quota"; case usedQuotaNote = "used_quota_note"
        case balanceQuality = "balance_quality"
        case balanceUpdatedTs = "balance_updated_ts"
        case balanceNote = "balance_note"
        case lastTestTs = "last_test_ts"; case collectedTs = "collected_ts"
        case lastLatencyMs = "last_latency_ms"; case lastLatencyTs = "last_latency_ts"
        case lastLatencyModel = "last_latency_model"
        case lastLatencySource = "last_latency_source"
    }
}
struct V3Resources: Decodable {
    struct DataQuality: Decodable {
        let unknownFields: Int?; let quotaGeneratedTs: Int64?
        let quotaDate: String?; let caliber: String?
        enum CodingKeys: String, CodingKey {
            case caliber; case unknownFields = "unknown_fields"
            case quotaGeneratedTs = "quota_generated_ts"; case quotaDate = "quota_date"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            unknownFields = c.flexOpt(Flex.self, forKey: .unknownFields)?.int
            quotaGeneratedTs = c.flexOpt(Flex.self, forKey: .quotaGeneratedTs)?.int.map { Int64($0) }
            quotaDate = c.flexOpt(String.self, forKey: .quotaDate)
            caliber = c.flexOpt(String.self, forKey: .caliber)
        }
    }
    let generatedTs: Int64?; let providers: [V3Provider]?; let channels: [V3Channel]?
    let dataQuality: DataQuality?; let quotaNote: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Flex.self, forKey: .generatedTs)?.int.map { Int64($0) }
        providers = c.flexOpt([V3Provider].self, forKey: .providers)
        channels = c.flexOpt([V3Channel].self, forKey: .channels)
        dataQuality = c.flexOpt(DataQuality.self, forKey: .dataQuality)
        quotaNote = c.flexOpt(String.self, forKey: .quotaNote)
    }
    enum CodingKeys: String, CodingKey {
        case providers; case generatedTs = "generated_ts"
        case channels = "new_api_channels"
        case dataQuality = "data_quality"; case quotaNote = "quota_note"
    }
}

struct V3WB2APIBalance: Decodable {
    let balance: Double?
    let unit: String?
    let realm: String?
    let accountsEnabled: Int?
    let accountsWithCreditData: Int?
    let updatedAt: Double?
    enum CodingKeys: String, CodingKey {
        case balance, unit, realm
        case accountsEnabled = "accounts_enabled"
        case accountsWithCreditData = "accounts_with_credit_data"
        case updatedAt = "updated_at"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        balance = c.flexOpt(Flex.self, forKey: .balance)?.double
        unit = c.flexOpt(String.self, forKey: .unit)
        realm = c.flexOpt(String.self, forKey: .realm)
        accountsEnabled = c.flexOpt(Flex.self, forKey: .accountsEnabled)?.int
        accountsWithCreditData = c.flexOpt(Flex.self, forKey: .accountsWithCreditData)?.int
        updatedAt = c.flexOpt(Flex.self, forKey: .updatedAt)?.double
    }
}

// MARK: 卡面剩余指示条口径（纯逻辑，便于自检；视图只负责画）
// 阈值：>=50% 绿（充足）、20–50% 黄（偏低）、<20% 红（危急）。
// 没有可核实总上限时 fraction=nil，视图画未知斜纹，不编造百分比；
// 剩余已知为 0（真实 0）与未知严格区分。

enum QuotaBarTier: String, Equatable {
    case sufficient, low, critical
    var label: String {
        switch self {
        case .sufficient: return "充足"
        case .low: return "偏低"
        case .critical: return "危急"
        }
    }
}

struct QuotaBarSpec: Equatable {
    /// 0...1；nil = 比例未知（无总上限或剩余未知），视图画斜纹。
    let fraction: Double?
    let percent: Int?
    let tier: QuotaBarTier?
    /// 比例未知时的短原因（含「无总上限」等，完整原因仍在详情）。
    let unknownReason: String?
    /// 剩余已知的数值（无总上限时卡面显示数值而不是「未知」）。
    let knownValue: Double?
    /// 剩余已知为 0（真实 0），不是未知。
    let isRealZero: Bool
    /// 百分比前缀：≤ 每模型上限 / ≈ 估算。
    let prefix: String

    var isKnownRatio: Bool { fraction != nil }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    static func provider(_ p: V3Provider) -> QuotaBarSpec {
        let quality = (p.remaining?.quality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let knownQuality = ["exact", "local", "estimate", "estimated"].contains(quality)
        let stale = ["stale", "expired"].contains(quality)
        let valueUnknown = p.remaining?.isUnknownValue ?? true
        let hasValue = !valueUnknown
        let value = (hasValue && knownQuality && !stale) ? p.remaining?.value.double : nil
        let total: Double?
        if p.perModel == true {
            total = p.perModelLimit ?? p.remainingDetail?.perModelLimit
        } else {
            total = p.remainingDetail?.sizeCredits
        }
        let baseReason = nonEmpty(p.remaining?.reason) ?? nonEmpty(p.remainNote) ?? nonEmpty(p.remainingDetail?.note)
        let reason: String?
        if stale {
            reason = "数据已过期"
        } else if p.remaining != nil && !knownQuality {
            reason = "质量未知"
        } else {
            reason = baseReason
        }
        let estimate = ["estimate", "estimated"].contains(quality)
        let upper = p.perModel == true || p.remainingDetail?.remainIsUpperBound == true
        // 积分总量（size_credits）是 wb2api 账号快照的官方额度总量，非实时；
        // 标「快照」前缀，避免被误读成实时硬上限。
        let snapshot = !(p.perModel == true) && (p.remainingDetail?.snapshotUpdatedTs ?? 0) > 0
        return make(remaining: value, unknownReason: reason, total: total,
                    upperBound: upper, estimate: estimate, snapshot: snapshot)
    }

    static func channel(_ c: V3Channel) -> QuotaBarSpec {
        let quality = (c.balanceQuality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let knownQuality = ["exact", "local", "estimate", "estimated"].contains(quality)
        let stale = ["stale", "expired"].contains(quality)
        let baseReason = nonEmpty(c.balanceNote) ?? nonEmpty(c.note)
        let hasValue = c.balance != nil
        let reason: String?
        if stale {
            reason = "数据已过期"
        } else if hasValue && !knownQuality {
            reason = "质量未知"
        } else {
            reason = baseReason ?? ((c.balanceUpdatedTs ?? 0) > 0 ? "后端未提供" : "未刷新")
        }
        let remaining = (hasValue && knownQuality && !stale) ? c.balance : nil
        return make(remaining: remaining, unknownReason: reason, total: nil)
    }

    static func make(remaining: Double?, unknownReason: String?,
                     total: Double?, upperBound: Bool = false,
                     estimate: Bool = false, snapshot: Bool = false) -> QuotaBarSpec {
        let short = shortReason(unknownReason)
        guard let remaining else {
            // 剩余未知：绝不编百分比；无总上限时明确写出原因。
            let hasTotal = (total ?? 0) > 0
            let reason = hasTotal || short == "无总上限" ? short : "无总上限 · \(short)"
            return QuotaBarSpec(fraction: nil, percent: nil, tier: nil,
                                unknownReason: reason, knownValue: nil,
                                isRealZero: false, prefix: "")
        }
        let realZero = remaining == 0
        guard remaining.isFinite, remaining >= 0 else {
            return QuotaBarSpec(fraction: nil, percent: nil, tier: nil,
                                unknownReason: "数值异常", knownValue: nil,
                                isRealZero: false, prefix: "")
        }
        guard let total, total > 0, total.isFinite else {
            // 剩余已知但无总上限：不编分母，斜纹 + 无总上限；数值与真实 0 照常显示。
            return QuotaBarSpec(fraction: nil, percent: nil, tier: nil,
                                unknownReason: "无总上限", knownValue: remaining,
                                isRealZero: realZero, prefix: "")
        }
        let f = min(max(remaining / total, 0), 1)
        // 向下取整显示，阈值按显示值判定，避免 19.6% 显示 20% 却是红档。
        let pct = Int((f * 100 + 1e-9).rounded(.down))
        let tier: QuotaBarTier = pct >= 50 ? .sufficient : (pct >= 20 ? .low : .critical)
        let prefix = realZero ? ""
            : (estimate ? "≈" : (upperBound ? "≤" : (snapshot ? "快照" : "")))
        return QuotaBarSpec(fraction: f, percent: pct, tier: tier,
                            unknownReason: nil, knownValue: remaining,
                            isRealZero: realZero, prefix: prefix)
    }

    /// 卡面只放短因，避免长文；完整后端原因保留在详情里。
    static func shortReason(_ raw: String?) -> String {
        let t = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "后端未提供" }
        if t.contains("免费池") { return "免费池无查询接口" }
        if t.contains("无官方额度接口") { return "无官方额度接口" }
        if t.contains("从未刷新") { return "未刷新" }
        if t.contains("不可读") { return "数据源不可读" }
        if t.contains("wb2api") && t.contains("无快照") { return "wb2api 无快照" }
        let first = t.split(whereSeparator: { ",，;；。".contains($0) })
            .first.map(String.init) ?? t
        return first.count > 14 ? String(first.prefix(14)) + "…" : first
    }
}

// MARK: 3.0.4 合作图真实边（GET /api/v1/v3/cooperation）
// 后端给 from/to/weight/kind（collaborates/reviews/depends_on/assigns，
// 任务依赖 + 事件关联 + 账本审查的真实计数）。无边 = 暂无协作记录，
// 前端不补假边、不回退旧账本边。
//
// 3.0.7 Watch 触发边：谁的产出触发谁开工（如 Seraphine Veyr 验收标准 → Isolde Thorne 实现
// → Nyx Valerius 审查 → Seraphine Veyr 验收）。优先读后端下发的 watch_edges / trigger_edges
// 数组，或 edges 里 kind=watch/trigger 的边；后端未下发时用下方与后端一致
// 的静态 Watch 定义兜底，UI 明确标注「静态定义」，不冒充真实记录。
struct V3CooperationEdge: Decodable, Identifiable {
    let from: String?; let to: String?; let weight: Int?
    let kind: String?; let task: String?; let ts: Int64?
    let label: String?; let count: Int?; let lastTs: Int64?; let active: Bool?
    /// 后端 Watch 边字段：on=触发事件（如 task.awaiting_acceptance），action=触发动作。
    let on: String?; let action: String?
    var displayLabel: String? {
        let trimmedLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedLabel, !trimmedLabel.isEmpty { return trimmedLabel }
        let rawOn = (on ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch rawOn.lowercased() {
        case "task.awaiting_acceptance": return "待验收"
        case "task.failed": return "失败"
        case "task.submitted": return "新任务"
        case "task.completed": return "已完成"
        default: return rawOn.isEmpty ? nil : rawOn
        }
    }
    var id: String { "\(fromName)->\(toName):\(kind ?? ""):\(task ?? ""):\(on ?? ""):\(action ?? ""):\(label ?? "")" }
    var fromName: String {
        let raw = (from ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        return TeamAgentCards.card(for: raw)?.displayName ?? raw.capitalized
    }
    var toName: String {
        let raw = (to ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        return TeamAgentCards.card(for: raw)?.displayName ?? raw.capitalized
    }
    var isValid: Bool {
        !fromName.isEmpty && !toName.isEmpty && fromName != toName
    }
    var isWatch: Bool {
        let key = (kind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["watch", "trigger", "triggers", "watch_trigger"].contains(key)
    }
    var displayWeight: Int { max(1, weight ?? count ?? 1) }
    var kindLabel: String {
        let raw = (kind ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch raw.lowercased() {
        case "reviews": return "审查"
        case "assigns": return "分配"
        case "depends_on": return "依赖"
        case "watch", "trigger", "triggers", "watch_trigger": return "触发"
        case "collaborates": return "协作"
        case "": return "未知"
        default: return raw
        }
    }
    enum CodingKeys: String, CodingKey {
        case from, to, weight, kind, task, ts, label, count, active, on, action
        case lastTs = "last_ts"
    }
    /// 逐字段容错：后端字段类型漂移（如 weight 给字符串）不拖垮整图。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        from = (try? c.decodeIfPresent(String.self, forKey: .from)) ?? nil
        to = (try? c.decodeIfPresent(String.self, forKey: .to)) ?? nil
        weight = (try? c.decodeIfPresent(Int.self, forKey: .weight)) ?? (try? c.decodeIfPresent(String.self, forKey: .weight)).flatMap { Int($0) }
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil
        task = (try? c.decodeIfPresent(String.self, forKey: .task)) ?? nil
        ts = c.flexOpt(Flex.self, forKey: .ts)?.int.map { Int64($0) }
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? nil
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? (try? c.decodeIfPresent(String.self, forKey: .count)).flatMap { Int($0) }
        lastTs = c.flexOpt(Flex.self, forKey: .lastTs)?.int.map { Int64($0) }
        active = (try? c.decodeIfPresent(Bool.self, forKey: .active)) ?? nil
        on = (try? c.decodeIfPresent(String.self, forKey: .on)) ?? nil
        action = (try? c.decodeIfPresent(String.self, forKey: .action)) ?? nil
    }
    init(from: String, to: String, kind: String, label: String?) {
        self.from = from; self.to = to; self.kind = kind; self.label = label
        weight = nil; task = nil; ts = nil; count = nil; lastTs = nil; active = nil
        on = nil; action = nil
    }
}
struct V3CooperationResponse: Decodable {
    let generatedTs: Int64?; let source: String?; let edges: [V3CooperationEdge]?
    let watchEdges: [V3CooperationEdge]?
    let triggerEdges: [V3CooperationEdge]?
    let agentCards: [V3AgentCard]?
    enum CodingKeys: String, CodingKey {
        case source, edges; case generatedTs = "generated_ts"
        case watchEdges = "watch_edges"; case triggerEdges = "trigger_edges"
        case agentCards = "agent_cards"
    }
    /// 新字段（watch_edges/agent_cards）形状未知，解不出就当未下发，
    /// 不让真实合作边跟着一起失败。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Flex.self, forKey: .generatedTs)?.int.map { Int64($0) }
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? nil
        let edgeResult = decodeLossyArray(V3CooperationEdge.self, c, .edges)
        if c.contains(.edges) {
            let valid = edgeResult.values.filter(\.isValid)
            edges = (valid.isEmpty && (edgeResult.partial || !edgeResult.values.isEmpty)) ? nil : valid
        } else {
            edges = nil
        }
        let watchResult = decodeLossyArray(V3CooperationEdge.self, c, .watchEdges)
        if c.contains(.watchEdges) {
            let valid = watchResult.values.filter(\.isValid)
            watchEdges = (valid.isEmpty && (watchResult.partial || !watchResult.values.isEmpty)) ? nil : valid
        } else {
            watchEdges = nil
        }
        let triggerResult = decodeLossyArray(V3CooperationEdge.self, c, .triggerEdges)
        if c.contains(.triggerEdges) {
            let valid = triggerResult.values.filter(\.isValid)
            triggerEdges = (valid.isEmpty && (triggerResult.partial || !triggerResult.values.isEmpty)) ? nil : valid
        } else {
            triggerEdges = nil
        }
        let cardResult = decodeLossyArray(V3AgentCard.self, c, .agentCards)
        let validCards = cardResult.values.filter(\.isValid)
        let hadCards = !cardResult.values.isEmpty
        if c.contains(.agentCards) {
            agentCards = (validCards.isEmpty && (cardResult.partial || hadCards)) ? nil : validCards
        } else {
            agentCards = nil
        }
    }
    var validEdges: [V3CooperationEdge] { (edges ?? []).filter(\.isValid) }
    /// 真实合作边（不含 Watch 触发边）。
    var realEdges: [V3CooperationEdge] { validEdges.filter { !$0.isWatch } }
    /// 后端下发的 Watch 触发边（独立数组或 kind=watch 的边）；nil = 未下发。
    var backendWatchEdges: [V3CooperationEdge]? {
        let separate = ((watchEdges ?? []) + (triggerEdges ?? [])).filter(\.isValid)
        if !separate.isEmpty { return separate }
        let inline = validEdges.filter(\.isWatch)
        if !inline.isEmpty { return inline }
        return (watchEdges != nil || triggerEdges != nil) ? [] : nil
    }
}

// MARK: 3.0.7 Agent Card（A2A 名片：技能 / Constraints / Watch）
// 优先读后端（合作接口 agent_cards 或 GET /api/v1/v3/agents/cards），
// 未下发时用下方静态定义兜底并在 UI 标注来源。字段容错：
// skills/constraints 可为字符串数组、单字符串或 [{name}] 对象数组。
struct V3AgentCard: Decodable, Identifiable {
    let name: String?
    let role: String?
    let summary: String?
    let skills: [String]
    let constraints: [String]
    /// 本人监听谁的产出（Watch）：对方产出触发本人开工。
    let watches: [String]
    var id: String { displayName }
    var displayName: String { name ?? "" }
    var isValid: Bool { !displayName.isEmpty }
    var skillsLine: String { skills.joined(separator: " · ") }
    var constraintsLine: String { constraints.joined(separator: "；") }

    enum CodingKeys: String, CodingKey {
        case name, role, summary, skills, constraints, watches, watch
        case agentId = "agent_id"; case id; case description
        case skill; case constraint
    }
    private struct Named: Decodable { let name: String?; let title: String? }
    private static func stringList(_ c: KeyedDecodingContainer<CodingKeys>,
                                   _ keys: [CodingKeys]) -> [String] {
        for key in keys {
            if let arr = try? c.decodeIfPresent([String].self, forKey: key) {
                let values = arr.filter { !$0.isEmpty }
                if !values.isEmpty { return values }
            }
            if let named = try? c.decodeIfPresent([Named].self, forKey: key) {
                let values = named.compactMap { (n: Named) -> String? in
                    [n.name, n.title].compactMap { (s: String?) -> String? in s }.first { !$0.isEmpty }
                }
                if !values.isEmpty { return values }
            }
            if let one = try? c.decodeIfPresent(String.self, forKey: key), !one.isEmpty {
                return [one]
            }
        }
        return []
    }
    private static func optString(_ c: KeyedDecodingContainer<CodingKeys>,
                                  _ keys: [CodingKeys]) -> String? {
        for key in keys {
            if let v = try? c.decodeIfPresent(String.self, forKey: key) {
                let text = v.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        }
        return nil
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = Self.optString(c, [.name, .agentId, .id])
        role = Self.optString(c, [.role])
        summary = Self.optString(c, [.summary, .description])
        skills = Self.stringList(c, [.skills, .skill])
        constraints = Self.stringList(c, [.constraints, .constraint])
        watches = Self.stringList(c, [.watches, .watch])
    }
    init(name: String, role: String, skills: [String],
         constraints: [String], watches: [String]) {
        self.name = name; self.role = role; summary = nil
        self.skills = skills; self.constraints = constraints; self.watches = watches
    }
}

/// GET /api/v1/v3/agents/cards 容错响应：{items|cards|agent_cards:[...]} 或裸数组。
struct V3AgentCardsResponse: Decodable {
    let cards: [V3AgentCard]
    let watchEdges: [V3CooperationEdge]
    enum CodingKeys: String, CodingKey {
        case items, cards; case agentCards = "agent_cards"
        case watchEdges = "watch_edges"
    }
    init(from decoder: Decoder) throws {
        if let arr = try? [V3AgentCard](from: decoder) {
            cards = arr.filter(\.isValid); watchEdges = []; return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var raw: [V3AgentCard] = []
        for key in [CodingKeys.items, .cards, .agentCards] {
            if let v = try? c.decodeIfPresent([V3AgentCard].self, forKey: key),
               v.contains(where: { $0.isValid }) { raw = v; break }
        }
        cards = raw.filter(\.isValid)
        watchEdges = ((try? c.decodeIfPresent([V3CooperationEdge].self,
                                              forKey: .watchEdges)) ?? nil)?
            .filter(\.isValid) ?? []
    }
}

// MARK: 静态 Agent Card / Watch 定义（后端未下发时兜底，UI 标注「静态定义」）
// 与团队分工一致：Seraphine Veyr 分配验收 → Rhea/Atlas 实现、Nova 维修、Lyra 调研
// → Nyx Valerius 审查 → Seraphine Veyr 验收；Lyra 调研结论触发 Seraphine Veyr 决策分配。
enum TeamAgentCards {
    private static let legacyNameMap: [String: String] = [
        "selene": "Seraphine Veyr", "rhea": "Isolde Thorne", "vega": "Nyx Valerius",
        "atlas": "Aurelia Noctis", "nova": "Vesper Kade", "lyra": "Odette Lumière",
    ]
    static let all: [V3AgentCard] = [
        V3AgentCard(name: "Seraphine Veyr", role: "计划者 Chief Strategist",
                    skills: ["拆活分配", "验收把关"],
                    constraints: ["先读额度再分配", "不亲自下场实现"],
                    watches: ["Nyx Valerius", "Odette Lumière", "Vesper Kade"]),
        V3AgentCard(name: "Isolde Thorne", role: "主力工程师（兼 iOS）",
                    skills: ["后端/iOS 实现", "联调交付"],
                    constraints: ["改完自测验证才交付", "不动底层模型/网关"],
                    watches: ["Seraphine Veyr"]),
        V3AgentCard(name: "Nyx Valerius", role: "代码审查（兼测试）",
                    skills: ["代码审查", "回归测试"],
                    constraints: ["只审查不改代码", "结论给证据"],
                    watches: ["Isolde Thorne", "Aurelia Noctis"]),
        V3AgentCard(name: "Aurelia Noctis", role: "架构师（兼无障碍、合规）",
                    skills: ["插件开发", "架构落地"],
                    constraints: ["插件隔离", "不拖垮主服务"],
                    watches: ["Seraphine Veyr"]),
        V3AgentCard(name: "Vesper Kade", role: "维修管家（兼 DevOps、安全巡检）",
                    skills: ["运维维修", "服务巡检"],
                    constraints: ["先备份可回滚才动手"],
                    watches: ["Seraphine Veyr"]),
        V3AgentCard(name: "Odette Lumière", role: "研究员（兼设计评审、反方）",
                    skills: ["调研", "设计评审", "反方"],
                    constraints: ["结论带出处", "分事实与推测"],
                    watches: ["Seraphine Veyr"]),
    ]
    static func card(for name: String?) -> V3AgentCard? {
        guard let name else { return nil }
        let normalized = legacyNameMap[name.lowercased()] ?? name
        return all.first { $0.displayName.lowercased() == normalized.lowercased() }
    }
    /// 静态 Watch 触发边：from 产出 → 触发 to 开工，label 说明产出物。
    static let watchEdges: [V3CooperationEdge] = [
        V3CooperationEdge(from: "Seraphine Veyr", to: "Isolde Thorne", kind: "watch", label: "分配+验收标准"),
        V3CooperationEdge(from: "Seraphine Veyr", to: "Aurelia Noctis", kind: "watch", label: "分配"),
        V3CooperationEdge(from: "Seraphine Veyr", to: "Vesper Kade", kind: "watch", label: "分配"),
        V3CooperationEdge(from: "Seraphine Veyr", to: "Odette Lumière", kind: "watch", label: "调研题"),
        V3CooperationEdge(from: "Isolde Thorne", to: "Nyx Valerius", kind: "watch", label: "交付"),
        V3CooperationEdge(from: "Aurelia Noctis", to: "Nyx Valerius", kind: "watch", label: "交付"),
        V3CooperationEdge(from: "Nyx Valerius", to: "Seraphine Veyr", kind: "watch", label: "审查结论"),
        V3CooperationEdge(from: "Odette Lumière", to: "Seraphine Veyr", kind: "watch", label: "调研结论"),
        V3CooperationEdge(from: "Vesper Kade", to: "Seraphine Veyr", kind: "watch", label: "巡检异常"),
    ]
    /// 由 Agent Card 的 watches 反推触发边（后端只下发 Card、没下发边时用）。
    static func watchEdges(fromCards cards: [V3AgentCard]) -> [V3CooperationEdge] {
        cards.flatMap { card in
            card.watches.map {
                V3CooperationEdge(from: $0, to: card.displayName,
                                  kind: "watch", label: "产出")
            }
        }.filter(\.isValid)
    }
}
