import Foundation

// MARK: - 柔性数值
//
// 后端对「读不到的数据」会返回字符串 "unknown" 或 null，对正常数据返回数字。
// 所有数值字段统一用 Flex 解码，避免一种字段格式变化导致整个页面解不出来。

enum Flex: Decodable, Hashable {
    case number(Double)
    case text(String)
    case bool(Bool)
    case none

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .none
            return
        }
        if let d = try? c.decode(Double.self) {
            self = .number(d)
            return
        }
        if let b = try? c.decode(Bool.self) {
            self = .bool(b)
            return
        }
        if let s = try? c.decode(String.self) {
            self = .text(s)
            return
        }
        self = .none
    }

    static func decodeOrNone<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Flex {
        c.flexOpt(Flex.self, forKey: key) ?? Flex.none
    }

    var double: Double? {
        if case .number(let d) = self { return d }
        return nil
    }

    var int: Int? {
        guard let d = double, d.isFinite else { return nil }
        return Int(d)
    }

    var string: String? {
        if case .text(let s) = self { return s }
        return nil
    }

    /// 只在能确定时才返回 Bool。字符串 "unknown" 一律返回 nil，
    /// 避免 UI 把「不知道」当成 false。
    var bool: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let d): return d != 0
        case .text(let s):
            switch s.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        case .none: return nil
        }
    }

    /// 是否属于「后端明确说读不到」。
    var isUnknown: Bool {
        switch self {
        case .none: return true
        case .text(let s): return ["unknown", "null", ""].contains(s.lowercased())
        default: return false
        }
    }

    /// 给人看的文本。数字去掉多余小数，unknown 显示破折号。
    var display: String {
        switch self {
        case .number(let d):
            if d == d.rounded() && abs(d) < 1e15 { return String(Int(d)) }
            return String(format: "%.1f", d)
        case .text(let s):
            return ["unknown", "null", ""].contains(s.lowercased()) ? "—" : s
        case .bool(let b):
            return b ? "是" : "否"
        case .none:
            return "—"
        }
    }
}

extension KeyedDecodingContainer {
    /// 字段缺失或类型不符都返回 nil，绝不因为一个字段炸掉整页。
    func flexOpt<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

// MARK: - 总览

struct Summary: Decodable {
    var generatedTs: Int64?
    var status: String?
    var reasons: [String]
    var selfInfo: SelfInfo?
    var deeptutor: DeepTutorStatus?
    var vitals: Vitals?
    var services: [ServiceItem]
    var alerts: SummaryAlerts?
    var llm: SummaryLLM?
    var quietHours: QuietHours?

    enum CodingKeys: String, CodingKey {
        case generatedTs = "generated_ts"
        case status
        case reasons
        case selfInfo = "self"
        case deeptutor
        case vitals
        case services
        case alerts
        case llm
        case quietHours = "quiet_hours"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = try c.decodeIfPresent(Int64.self, forKey: .generatedTs)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        reasons = c.flexOpt([String].self, forKey: .reasons) ?? []
        selfInfo = try c.decodeIfPresent(SelfInfo.self, forKey: .selfInfo)
        deeptutor = try c.decodeIfPresent(DeepTutorStatus.self, forKey: .deeptutor)
        vitals = try c.decodeIfPresent(Vitals.self, forKey: .vitals)
        services = c.flexOpt([ServiceItem].self, forKey: .services) ?? []
        alerts = try c.decodeIfPresent(SummaryAlerts.self, forKey: .alerts)
        llm = try c.decodeIfPresent(SummaryLLM.self, forKey: .llm)
        quietHours = try c.decodeIfPresent(QuietHours.self, forKey: .quietHours)
    }
}

struct SelfInfo: Decodable {
    var lastSampleTs: Int64?
    var sampleAgeS: Int?
    var stale: Bool?
    var lastHealthTs: Int64?
    var startedTs: Int64?
    var version: String?

    enum CodingKeys: String, CodingKey {
        case lastSampleTs = "last_sample_ts"
        case sampleAgeS = "sample_age_s"
        case stale
        case lastHealthTs = "last_health_ts"
        case startedTs = "started_ts"
        case version
    }
}

struct DeepTutorStatus: Decodable {
    var overall: String?
    var frontend: ProbeHealth?
    var backend: ProbeHealth?

    enum CodingKeys: String, CodingKey { case overall, frontend, backend }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        overall = try c.decodeIfPresent(String.self, forKey: .overall)
        // 后端在「无探活数据」时返回 {"status": "unknown"}，不是完整 ProbeHealth。
        frontend = c.flexOpt(ProbeHealth.self, forKey: .frontend)
        backend = c.flexOpt(ProbeHealth.self, forKey: .backend)
    }
}

struct ProbeHealth: Decodable {
    var name: String?
    var label: String?
    var service: String?
    var ok: Bool?
    var statusCode: Flex
    var latencyMs: Flex
    var error: String?

    enum CodingKeys: String, CodingKey {
        case name, label, service, ok, error
        case statusCode = "status_code"
        case latencyMs = "latency_ms"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        service = try c.decodeIfPresent(String.self, forKey: .service)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        statusCode = Flex.decodeOrNone(c, .statusCode)
        latencyMs = Flex.decodeOrNone(c, .latencyMs)
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct Vitals: Decodable {
    var ts: Int64?
    var cpuPct: Flex
    var load1: Flex
    var load5: Flex
    var load15: Flex
    var memTotalMb: Flex
    var memUsedMb: Flex
    var memAvailableMb: Flex
    var memPct: Flex
    var memAvailablePct: Flex
    var swapTotalMb: Flex
    var swapUsedMb: Flex
    var swapPct: Flex
    var diskTotalGb: Flex
    var diskUsedGb: Flex
    var diskFreeGb: Flex
    var diskPct: Flex
    var netRxBps: Flex
    var netTxBps: Flex
    var netRxTotalMb: Flex
    var netTxTotalMb: Flex
    var uptimeS: Flex
    var procs: Flex

    enum CodingKeys: String, CodingKey {
        case ts, load1, load5, load15, procs
        case cpuPct = "cpu_pct"
        case memTotalMb = "mem_total_mb"
        case memUsedMb = "mem_used_mb"
        case memAvailableMb = "mem_available_mb"
        case memPct = "mem_pct"
        case memAvailablePct = "mem_available_pct"
        case swapTotalMb = "swap_total_mb"
        case swapUsedMb = "swap_used_mb"
        case swapPct = "swap_pct"
        case diskTotalGb = "disk_total_gb"
        case diskUsedGb = "disk_used_gb"
        case diskFreeGb = "disk_free_gb"
        case diskPct = "disk_pct"
        case netRxBps = "net_rx_bps"
        case netTxBps = "net_tx_bps"
        case netRxTotalMb = "net_rx_total_mb"
        case netTxTotalMb = "net_tx_total_mb"
        case uptimeS = "uptime_s"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = try c.decodeIfPresent(Int64.self, forKey: .ts)
        cpuPct = Flex.decodeOrNone(c, .cpuPct)
        load1 = Flex.decodeOrNone(c, .load1)
        load5 = Flex.decodeOrNone(c, .load5)
        load15 = Flex.decodeOrNone(c, .load15)
        memTotalMb = Flex.decodeOrNone(c, .memTotalMb)
        memUsedMb = Flex.decodeOrNone(c, .memUsedMb)
        memAvailableMb = Flex.decodeOrNone(c, .memAvailableMb)
        memPct = Flex.decodeOrNone(c, .memPct)
        memAvailablePct = Flex.decodeOrNone(c, .memAvailablePct)
        swapTotalMb = Flex.decodeOrNone(c, .swapTotalMb)
        swapUsedMb = Flex.decodeOrNone(c, .swapUsedMb)
        swapPct = Flex.decodeOrNone(c, .swapPct)
        diskTotalGb = Flex.decodeOrNone(c, .diskTotalGb)
        diskUsedGb = Flex.decodeOrNone(c, .diskUsedGb)
        diskFreeGb = Flex.decodeOrNone(c, .diskFreeGb)
        diskPct = Flex.decodeOrNone(c, .diskPct)
        netRxBps = Flex.decodeOrNone(c, .netRxBps)
        netTxBps = Flex.decodeOrNone(c, .netTxBps)
        netRxTotalMb = Flex.decodeOrNone(c, .netRxTotalMb)
        netTxTotalMb = Flex.decodeOrNone(c, .netTxTotalMb)
        uptimeS = Flex.decodeOrNone(c, .uptimeS)
        procs = Flex.decodeOrNone(c, .procs)
    }
}

struct ServiceItem: Decodable, Identifiable {
    var unit: String?
    var label: String?
    var core: Bool?
    var activeState: String?
    var subState: String?
    var memoryMb: Flex
    var restarts: Flex
    var uptimeS: Flex
    var ok: Bool?

    var id: String { unit ?? label ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case unit, label, core, ok
        case activeState = "active_state"
        case subState = "sub_state"
        case memoryMb = "memory_mb"
        case restarts
        case uptimeS = "uptime_s"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        core = try c.decodeIfPresent(Bool.self, forKey: .core)
        activeState = try c.decodeIfPresent(String.self, forKey: .activeState)
        subState = try c.decodeIfPresent(String.self, forKey: .subState)
        memoryMb = Flex.decodeOrNone(c, .memoryMb)
        restarts = Flex.decodeOrNone(c, .restarts)
        uptimeS = Flex.decodeOrNone(c, .uptimeS)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
    }

    var isOK: Bool { ok ?? (activeState == "active") }
}

struct SummaryAlerts: Decodable {
    var active: [AlertStateRow]
    var recent: [AlertRecordRow]
    var pushed24h: Flex
    var silenced24h: Flex
    var maintenance24h: Flex

    enum CodingKeys: String, CodingKey {
        case active, recent
        case pushed24h = "pushed_24h"
        case silenced24h = "silenced_24h"
        case maintenance24h = "maintenance_24h"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        active = c.flexOpt([AlertStateRow].self, forKey: .active) ?? []
        recent = c.flexOpt([AlertRecordRow].self, forKey: .recent) ?? []
        pushed24h = Flex.decodeOrNone(c, .pushed24h)
        silenced24h = Flex.decodeOrNone(c, .silenced24h)
        maintenance24h = Flex.decodeOrNone(c, .maintenance24h)
    }
}

struct AlertStateRow: Decodable, Identifiable {
    var alertKey: String?
    var state: String?
    var severity: String?
    var kind: String?
    var firstTs: Int64?
    var lastChangeTs: Int64?
    var message: String?
    var title: String?

    var id: String { alertKey ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case state, severity, kind, message, title
        case alertKey = "alert_key"
        case firstTs = "first_ts"
        case lastChangeTs = "last_change_ts"
    }
}

struct AlertRecordRow: Decodable, Identifiable {
    var ts: Int64?
    var alertKey: String?
    var kind: String?
    var severity: String?
    var event: String?
    var message: String?
    var pushed: Flex
    var silenced: Flex
    var maintenance: Flex

    var id: String { "\(ts ?? 0)-\(alertKey ?? "")-\(event ?? "")" }

    enum CodingKeys: String, CodingKey {
        case ts, kind, severity, event, message, pushed, silenced, maintenance
        case alertKey = "alert_key"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = try c.decodeIfPresent(Int64.self, forKey: .ts)
        alertKey = try c.decodeIfPresent(String.self, forKey: .alertKey)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        severity = try c.decodeIfPresent(String.self, forKey: .severity)
        event = try c.decodeIfPresent(String.self, forKey: .event)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        pushed = Flex.decodeOrNone(c, .pushed)
        silenced = Flex.decodeOrNone(c, .silenced)
        maintenance = Flex.decodeOrNone(c, .maintenance)
    }
}

struct SummaryLLM: Decodable {
    var summary: String?
    var statsDate: String?
    var stale: Flex
    var providers: [LLMProvider]

    enum CodingKeys: String, CodingKey {
        case summary, providers, stale
        case statsDate = "stats_date"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        statsDate = try c.decodeIfPresent(String.self, forKey: .statsDate)
        stale = Flex.decodeOrNone(c, .stale)
        providers = c.flexOpt([LLMProvider].self, forKey: .providers) ?? []
    }
}

struct QuietHours: Decodable {
    var inQuiet: Bool?
    var inMaintenance: Bool?
    var start: Int?
    var end: Int?

    enum CodingKeys: String, CodingKey {
        case start, end
        case inQuiet = "in_quiet"
        case inMaintenance = "in_maintenance"
    }
}

// MARK: - 历史曲线

struct HistorySeries: Decodable {
    var metric: String?
    var range: String?
    var bucketSeconds: Int?
    var count: Int?
    var points: [HistoryPoint]

    enum CodingKeys: String, CodingKey {
        case metric, range, count, points
        case bucketSeconds = "bucket_seconds"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        metric = try c.decodeIfPresent(String.self, forKey: .metric)
        range = try c.decodeIfPresent(String.self, forKey: .range)
        bucketSeconds = try c.decodeIfPresent(Int.self, forKey: .bucketSeconds)
        count = try c.decodeIfPresent(Int.self, forKey: .count)
        points = c.flexOpt([HistoryPoint].self, forKey: .points) ?? []
    }
}

struct HistoryPoint: Decodable, Identifiable {
    var ts: Int64
    var value: Double?
    var rx: Double?
    var tx: Double?

    var id: Int64 { ts }

    enum CodingKeys: String, CodingKey { case ts, value, rx, tx }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = (try? c.decode(Int64.self, forKey: .ts)) ?? 0
        value = c.flexOpt(Double.self, forKey: .value)
        rx = c.flexOpt(Double.self, forKey: .rx)
        tx = c.flexOpt(Double.self, forKey: .tx)
    }

    var date: Date { Date(timeIntervalSince1970: TimeInterval(ts)) }
}

// MARK: - 服务 + 探活

struct ServicesResponse: Decodable {
    var generatedTs: Int64?
    var collectedTs: Int64?
    var items: [ServiceItem]
    var health: [String: ProbeHealth]

    enum CodingKeys: String, CodingKey {
        case items, health
        case generatedTs = "generated_ts"
        case collectedTs = "collected_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = try c.decodeIfPresent(Int64.self, forKey: .generatedTs)
        collectedTs = try c.decodeIfPresent(Int64.self, forKey: .collectedTs)
        items = c.flexOpt([ServiceItem].self, forKey: .items) ?? []
        health = c.flexOpt([String: ProbeHealth].self, forKey: .health) ?? [:]
    }
}

// MARK: - 日志

struct LogsResponse: Decodable {
    var generatedTs: Int64?
    var count: Int?
    var items: [LogItem]

    enum CodingKeys: String, CodingKey {
        case count, items
        case generatedTs = "generated_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = try c.decodeIfPresent(Int64.self, forKey: .generatedTs)
        count = try c.decodeIfPresent(Int.self, forKey: .count)
        items = c.flexOpt([LogItem].self, forKey: .items) ?? []
    }
}

struct LogItem: Decodable, Identifiable {
    var ts: Int64?
    var type: String?
    var kind: String?
    var severity: String?
    var action: String?
    var message: String?
    var pushed: Flex
    var silenced: Flex
    var maintenance: Flex

    var id: String { "\(ts ?? 0)-\(type ?? "")-\(kind ?? "")-\(action ?? "")-\(message ?? "")" }

    enum CodingKeys: String, CodingKey {
        case ts, type, kind, severity, action, message, pushed, silenced, maintenance
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = try c.decodeIfPresent(Int64.self, forKey: .ts)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        severity = try c.decodeIfPresent(String.self, forKey: .severity)
        action = try c.decodeIfPresent(String.self, forKey: .action)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        pushed = Flex.decodeOrNone(c, .pushed)
        silenced = Flex.decodeOrNone(c, .silenced)
        maintenance = Flex.decodeOrNone(c, .maintenance)
    }

    var date: Date { Date(timeIntervalSince1970: TimeInterval(ts ?? 0)) }

    var isAlert: Bool { type == "alert" }
    var isRecovered: Bool { action == "recovered" }
    var isTriggered: Bool { action == "triggered" || action == "renotify" || action == "escalated" }

    var symbol: String {
        if isAlert {
            if isRecovered { return "arrow.uturn.backward.circle.fill" }
            if isTriggered { return "exclamationmark.triangle.fill" }
            return "bell.fill"
        }
        switch (kind ?? "") {
        case "audit": return "checkmark.seal.fill"
        case "service": return "gearshape.2.fill"
        case "alert": return "bell.badge.fill"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}

// MARK: - LLM

struct LLMProvider: Decodable, Identifiable {
    var provider: String?
    var label: String?
    var status: String?
    var callsToday: Flex
    var tokensToday: Flex
    var callsInFile: Flex
    var tokensInFile: Flex
    var statsDate: String?
    var limitReq: Flex
    var remainReq: Flex
    var limitTok: Flex
    var errorRate: Flex
    var models: [String]
    var note: String?

    var id: String { provider ?? label ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case provider, label, status, models, note
        case callsToday = "calls_today"
        case tokensToday = "tokens_today"
        case callsInFile = "calls_in_file"
        case tokensInFile = "tokens_in_file"
        case statsDate = "stats_date"
        case limitReq = "limit_req"
        case remainReq = "remain_req"
        case limitTok = "limit_tok"
        case errorRate = "error_rate"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(String.self, forKey: .provider)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        callsToday = Flex.decodeOrNone(c, .callsToday)
        tokensToday = Flex.decodeOrNone(c, .tokensToday)
        callsInFile = Flex.decodeOrNone(c, .callsInFile)
        tokensInFile = Flex.decodeOrNone(c, .tokensInFile)
        statsDate = try c.decodeIfPresent(String.self, forKey: .statsDate)
        limitReq = Flex.decodeOrNone(c, .limitReq)
        remainReq = Flex.decodeOrNone(c, .remainReq)
        limitTok = Flex.decodeOrNone(c, .limitTok)
        errorRate = Flex.decodeOrNone(c, .errorRate)
        models = c.flexOpt([String].self, forKey: .models) ?? []
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct LLMResponse: Decodable {
    var generatedTs: Int64?
    var readable: Bool?
    var statsDate: String?
    var stale: Flex
    var quotaSource: String?
    var providers: [LLMProvider]
    var notes: [String]

    enum CodingKeys: String, CodingKey {
        case readable, providers, notes, stale
        case generatedTs = "generated_ts"
        case statsDate = "stats_date"
        case quotaSource = "quota_source"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = try c.decodeIfPresent(Int64.self, forKey: .generatedTs)
        readable = try c.decodeIfPresent(Bool.self, forKey: .readable)
        statsDate = try c.decodeIfPresent(String.self, forKey: .statsDate)
        stale = Flex.decodeOrNone(c, .stale)
        quotaSource = try c.decodeIfPresent(String.self, forKey: .quotaSource)
        providers = c.flexOpt([LLMProvider].self, forKey: .providers) ?? []
        notes = c.flexOpt([String].self, forKey: .notes) ?? []
    }
}

// MARK: - API 平台 / 渠道

struct ApiProvider: Decodable, Identifiable {
    var idKey: String?
    var label: String?
    var kind: String?
    var status: String?
    var callsToday: Flex
    var tokensToday: Flex
    var limitReq: Flex
    var remainReq: Flex
    var limitTok: Flex
    var usedQuota: Flex
    var balance: Flex
    var lastTestTs: Flex
    var baseURL: String?
    var errorRate: Flex
    var note: String?

    var id: String { idKey ?? label ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case label, kind, status, balance, note
        case idKey = "id"
        case callsToday = "calls_today"
        case tokensToday = "tokens_today"
        case limitReq = "limit_req"
        case remainReq = "remain_req"
        case limitTok = "limit_tok"
        case usedQuota = "used_quota"
        case lastTestTs = "last_test_ts"
        case baseURL = "base_url"
        case errorRate = "error_rate"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        idKey = try c.decodeIfPresent(String.self, forKey: .idKey)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        callsToday = Flex.decodeOrNone(c, .callsToday)
        tokensToday = Flex.decodeOrNone(c, .tokensToday)
        limitReq = Flex.decodeOrNone(c, .limitReq)
        remainReq = Flex.decodeOrNone(c, .remainReq)
        limitTok = Flex.decodeOrNone(c, .limitTok)
        usedQuota = Flex.decodeOrNone(c, .usedQuota)
        balance = Flex.decodeOrNone(c, .balance)
        lastTestTs = Flex.decodeOrNone(c, .lastTestTs)
        baseURL = c.flexOpt(String.self, forKey: .baseURL)
        errorRate = Flex.decodeOrNone(c, .errorRate)
        note = c.flexOpt(String.self, forKey: .note)
    }

    var isChannel: Bool { kind == "newapi_channel" }

    /// 额度使用比例，仅在有 limit/remain 时给出。
    var quotaFraction: Double? {
        guard let limit = limitReq.double, limit > 0 else { return nil }
        let remain = remainReq.double ?? limit
        return min(max((limit - remain) / limit, 0), 1)
    }
}

struct ProvidersResponse: Decodable {
    var generatedTs: Int64?
    var providers: [ApiProvider]
    var notes: [String]
    var newAPIReadable: Bool?
    var llmStatsDate: String?
    var llmStatsReadable: Bool?
    var llmStatsStale: Flex

    enum CodingKeys: String, CodingKey {
        case providers, notes, sources
        case generatedTs = "generated_ts"
    }

    private struct Sources: Decodable {
        var llmStats: LLMStats?
        var newapiDb: NewAPI?

        enum CodingKeys: String, CodingKey {
            case llmStats = "llm_stats"
            case newapiDb = "newapi_db"
        }

        struct LLMStats: Decodable {
            var readable: Bool?
            var statsDate: String?
            var stale: Flex

            enum CodingKeys: String, CodingKey {
                case readable, stale
                case statsDate = "stats_date"
            }
        }

        struct NewAPI: Decodable {
            var readable: Bool?
            var note: String?
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = try c.decodeIfPresent(Int64.self, forKey: .generatedTs)
        providers = c.flexOpt([ApiProvider].self, forKey: .providers) ?? []
        notes = c.flexOpt([String].self, forKey: .notes) ?? []
        let s = c.flexOpt(Sources.self, forKey: .sources)
        newAPIReadable = s?.newapiDb?.readable
        llmStatsDate = s?.llmStats?.statsDate
        llmStatsReadable = s?.llmStats?.readable
        llmStatsStale = s?.llmStats?.stale ?? Flex.none
    }
}

// MARK: - 公司

struct CompanyResponse: Decodable {
    var generatedTs: Int64?
    var available: Bool?
    var source: String?
    var employees: [Employee]
    var unknown: [String]
    var summary: CompanySummary?

    enum CodingKeys: String, CodingKey {
        case available, source, employees, unknown, summary
        case generatedTs = "generated_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = try c.decodeIfPresent(Int64.self, forKey: .generatedTs)
        available = try c.decodeIfPresent(Bool.self, forKey: .available)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        employees = c.flexOpt([Employee].self, forKey: .employees) ?? []
        unknown = c.flexOpt([String].self, forKey: .unknown) ?? []
        summary = c.flexOpt(CompanySummary.self, forKey: .summary)
    }
}

struct Employee: Decodable, Identifiable {
    var name: String?
    var role: String?
    var status: String?
    var activeSessions: Flex
    var sessionsSeen: Flex
    var lastActivityTs: Flex
    var task: String?
    var outputs: [EmployeeOutput]

    var id: String { name ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case name, role, status, task, outputs
        case activeSessions = "active_sessions"
        case sessionsSeen = "sessions_seen"
        case lastActivityTs = "last_activity_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        role = try c.decodeIfPresent(String.self, forKey: .role)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        activeSessions = Flex.decodeOrNone(c, .activeSessions)
        sessionsSeen = Flex.decodeOrNone(c, .sessionsSeen)
        lastActivityTs = Flex.decodeOrNone(c, .lastActivityTs)
        task = c.flexOpt(String.self, forKey: .task)
        outputs = c.flexOpt([EmployeeOutput].self, forKey: .outputs) ?? []
    }
}

struct EmployeeOutput: Decodable, Identifiable {
    var name: String?
    var mtimeTs: Int64?
    var sizeBytes: Int64?

    var id: String { name ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case name
        case mtimeTs = "mtime_ts"
        case sizeBytes = "size_bytes"
    }
}

struct CompanySummary: Decodable {
    var totalSessions: Flex
    var activeSessions: Flex
    var eventsToday: Flex
    var agentsByStatus: [String: Flex]

    enum CodingKeys: String, CodingKey {
        case totalSessions = "total_sessions"
        case activeSessions = "active_sessions"
        case eventsToday = "events_today"
        case agentsByStatus = "agents_by_status"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalSessions = Flex.decodeOrNone(c, .totalSessions)
        activeSessions = Flex.decodeOrNone(c, .activeSessions)
        eventsToday = Flex.decodeOrNone(c, .eventsToday)
        agentsByStatus = c.flexOpt([String: Flex].self, forKey: .agentsByStatus) ?? [:]
    }
}

// MARK: - 健康探针

struct HealthResponse: Decodable {
    var ok: Bool?
    var service: String?
    var version: String?
    var ts: Int64?
}
