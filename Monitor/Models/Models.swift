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
        switch self {
        case .number(let d):
            return d
        case .text(let s):
            guard let d = Double(s), d.isFinite else { return nil }
            return d
        default:
            return nil
        }
    }

    var int: Int? {
        guard let d = double, d.isFinite else { return nil }
        return Int(exactly: d.rounded(.towardZero))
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

    private static let unknownTexts: Set<String> = ["unknown", "null", ""]

    /// 是否属于「后端明确说读不到」。
    var isUnknown: Bool {
        switch self {
        case .none: return true
        case .text(let s): return Self.unknownTexts.contains(s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        default: return false
        }
    }

    /// 给人看的文本。数字去掉多余小数，unknown 显示破折号。
    var display: String {
        switch self {
        case .number(let d):
            guard d.isFinite else { return "—" }
            if d == d.rounded() && abs(d) < 1e15,
               let v = Int(exactly: d) { return String(v) }
            return String(format: "%.1f", d)
        case .text(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return Self.unknownTexts.contains(trimmed.lowercased()) ? "—" : (trimmed.isEmpty ? "—" : trimmed)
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

// MARK: - 总览

struct Summary: Decodable {
    var generatedTs: Int64?
    var status: String?
    var reasons: [String]
    var reasonsDropped: Int
    var reasonsPartial: Bool
    var selfInfo: SelfInfo?
    var deeptutor: DeepTutorStatus?
    var vitals: Vitals?
    var services: [ServiceItem]
    var servicesDropped: Int
    var servicesPartial: Bool
    var alerts: SummaryAlerts?
    var llm: SummaryLLM?
    var quietHours: QuietHours?
    var company: SummaryCompany?
    var policy: AlertPolicy?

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
        case company
        case policy
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        let reasonsResult = decodeLossyArray(String.self, c, .reasons)
        reasons = reasonsResult.values
        reasonsDropped = reasonsResult.dropped
        reasonsPartial = reasonsResult.partial
        selfInfo = c.flexOpt(SelfInfo.self, forKey: .selfInfo)
        deeptutor = c.flexOpt(DeepTutorStatus.self, forKey: .deeptutor)
        vitals = c.flexOpt(Vitals.self, forKey: .vitals)
        let servicesResult = decodeLossyArray(ServiceItem.self, c, .services)
        services = servicesResult.values
        servicesDropped = servicesResult.dropped
        servicesPartial = servicesResult.partial
        alerts = c.flexOpt(SummaryAlerts.self, forKey: .alerts)
        llm = c.flexOpt(SummaryLLM.self, forKey: .llm)
        quietHours = c.flexOpt(QuietHours.self, forKey: .quietHours)
        company = c.flexOpt(SummaryCompany.self, forKey: .company)
        policy = c.flexOpt(AlertPolicy.self, forKey: .policy)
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

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastSampleTs = c.flexOpt(Int64.self, forKey: .lastSampleTs)
        sampleAgeS = c.flexOpt(Int.self, forKey: .sampleAgeS)
        stale = c.flexOpt(Bool.self, forKey: .stale)
        lastHealthTs = c.flexOpt(Int64.self, forKey: .lastHealthTs)
        startedTs = c.flexOpt(Int64.self, forKey: .startedTs)
        version = c.flexOpt(String.self, forKey: .version)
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
        ok = Flex.decodeOrNone(c, .ok).bool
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
    var diskPctDisplay: Flex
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
        case diskPctDisplay = "disk_pct_display"
        case netRxBps = "net_rx_bps"
        case netTxBps = "net_tx_bps"
        case netRxTotalMb = "net_rx_total_mb"
        case netTxTotalMb = "net_tx_total_mb"
        case uptimeS = "uptime_s"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.flexOpt(Int64.self, forKey: .ts)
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
        diskPctDisplay = Flex.decodeOrNone(c, .diskPctDisplay)
        netRxBps = Flex.decodeOrNone(c, .netRxBps)
        netTxBps = Flex.decodeOrNone(c, .netTxBps)
        netRxTotalMb = Flex.decodeOrNone(c, .netRxTotalMb)
        netTxTotalMb = Flex.decodeOrNone(c, .netTxTotalMb)
        uptimeS = Flex.decodeOrNone(c, .uptimeS)
        procs = Flex.decodeOrNone(c, .procs)
    }
}

struct ServiceItem: Decodable, Identifiable {
    let id: String
    var serviceId: String?
    var unit: String?
    var label: String?
    var purpose: String?
    var kind: String?
    var core: Bool?
    var danger: String?
    var owner: String?
    var ownerNote: String?
    var keep: String?
    var orphan: Bool?
    var stateHint: String?
    var unitKey: String?
    var activeState: String?
    var subState: String?
    var status: String?
    var memoryMb: Flex
    var restarts: Flex
    var uptimeS: Flex
    var sampleAgeS: Flex
    var ok: Bool?
    var healthOk: Bool?
    var ports: [ServicePort]
    var deps: [String]
    var probes: [ServiceProbe]
    var interfaces: [ServiceInterface]
    var ops: [String]
    var opsNote: String?
    var note: String?
    var registered: Bool?

    // id 在解码时一次性计算并缓存，避免 ForEach 每帧重复 trim/分配

    enum CodingKeys: String, CodingKey {
        case unit, label, purpose, kind, core, danger, owner, keep, orphan, status, ok, ports, deps, probes, interfaces, ops, note, registered
        case serviceId = "id"
        case ownerNote = "owner_note"
        case stateHint = "state_hint"
        case unitKey = "unit_key"
        case activeState = "active_state"
        case subState = "sub_state"
        case memoryMb = "memory_mb"
        case restarts
        case uptimeS = "uptime_s"
        case sampleAgeS = "sample_age_s"
        case healthOk = "health_ok"
        case opsNote = "ops_note"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serviceId = c.flexOpt(String.self, forKey: .serviceId)
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        purpose = c.flexOpt(String.self, forKey: .purpose)
        kind = c.flexOpt(String.self, forKey: .kind)
        core = c.flexOpt(Bool.self, forKey: .core)
        danger = c.flexOpt(String.self, forKey: .danger)
        owner = c.flexOpt(String.self, forKey: .owner)
        ownerNote = c.flexOpt(String.self, forKey: .ownerNote)
        keep = c.flexOpt(String.self, forKey: .keep)
        orphan = c.flexOpt(Bool.self, forKey: .orphan)
        stateHint = c.flexOpt(String.self, forKey: .stateHint)
        unitKey = c.flexOpt(String.self, forKey: .unitKey)
        activeState = try c.decodeIfPresent(String.self, forKey: .activeState)
        subState = try c.decodeIfPresent(String.self, forKey: .subState)
        status = c.flexOpt(String.self, forKey: .status)
        memoryMb = Flex.decodeOrNone(c, .memoryMb)
        restarts = Flex.decodeOrNone(c, .restarts)
        uptimeS = Flex.decodeOrNone(c, .uptimeS)
        sampleAgeS = Flex.decodeOrNone(c, .sampleAgeS)
        ok = Flex.decodeOrNone(c, .ok).bool
        healthOk = Flex.decodeOrNone(c, .healthOk).bool
        ports = decodeLossyArray(ServicePort.self, c, .ports).values
        deps = decodeLossyArray(String.self, c, .deps).values
        probes = decodeLossyArray(ServiceProbe.self, c, .probes).values
        interfaces = decodeLossyArray(ServiceInterface.self, c, .interfaces).values
        ops = decodeLossyArray(String.self, c, .ops).values
        opsNote = c.flexOpt(String.self, forKey: .opsNote)
        note = c.flexOpt(String.self, forKey: .note)
        registered = c.flexOpt(Bool.self, forKey: .registered)
        let trimmedId = [serviceId, unit, label]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
        id = trimmedId ?? "\(purpose ?? "")-\(kind ?? "")-\(UUID().uuidString)"
    }

    enum HealthState: Equatable {
        case healthy
        case unhealthy
        case unknown
    }

    /// 健康三态只反映 healthOk；运行状态继续由旧 isOK 口径承载。
    var healthState: HealthState {
        guard let value = healthOk else { return .unknown }
        return value ? .healthy : .unhealthy
    }

    var isOK: Bool { healthOk == false ? false : (ok ?? (activeState == "active")) }
    var isDangerous: Bool {
        let d = (danger ?? "").lowercased()
        return d == "high" || d == "critical"
    }
    var canOperate: Bool {
        registered != false && ops.contains { $0 == "start" || $0 == "stop" || $0 == "restart" }
    }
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
        let rawActive = decodeLossyArray(AlertStateRow.self, c, .active).values
        var reservedActiveIDs = Set(rawActive.map { item in item.id })
        var seenActiveIDs = Set<String>()
        active = rawActive.map { row in
            var row = row
            if seenActiveIDs.insert(row.id).inserted { return row }
            var suffix = 1
            var candidate = "\(row.id)#\(suffix)"
            while reservedActiveIDs.contains(candidate) || seenActiveIDs.contains(candidate) {
                suffix += 1
                candidate = "\(row.id)#\(suffix)"
            }
            seenActiveIDs.insert(candidate)
            reservedActiveIDs.insert(candidate)
            row.id = candidate
            return row
        }
        let rawRecent = decodeLossyArray(AlertRecordRow.self, c, .recent).values
        var reservedRecentIDs = Set(rawRecent.map { item in item.id })
        var seenRecentIDs = Set<String>()
        recent = rawRecent.map { row in
            var row = row
            if seenRecentIDs.insert(row.id).inserted { return row }
            var suffix = 1
            var candidate = "\(row.id)#\(suffix)"
            while reservedRecentIDs.contains(candidate) || seenRecentIDs.contains(candidate) {
                suffix += 1
                candidate = "\(row.id)#\(suffix)"
            }
            seenRecentIDs.insert(candidate)
            reservedRecentIDs.insert(candidate)
            row.id = candidate
            return row
        }
        pushed24h = Flex.decodeOrNone(c, .pushed24h)
        silenced24h = Flex.decodeOrNone(c, .silenced24h)
        maintenance24h = Flex.decodeOrNone(c, .maintenance24h)
    }
}

struct AlertStateRow: Decodable, Identifiable {
    var id: String
    var alertKey: String?
    var state: String?
    var severity: String?
    var kind: String?
    var firstTs: Int64?
    var lastChangeTs: Int64?
    var message: String?
    var title: String?

    // id 在解码时一次性计算并缓存，避免 ForEach 每帧重复 trim

    enum CodingKeys: String, CodingKey {
        case state, severity, kind, message, title
        case alertKey = "alert_key"
        case firstTs = "first_ts"
        case lastChangeTs = "last_change_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        alertKey = try c.decodeIfPresent(String.self, forKey: .alertKey)
        state = try c.decodeIfPresent(String.self, forKey: .state)
        severity = try c.decodeIfPresent(String.self, forKey: .severity)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        firstTs = c.flexOpt(Int64.self, forKey: .firstTs)
        lastChangeTs = c.flexOpt(Int64.self, forKey: .lastChangeTs)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        let trimmedKey = alertKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        id = trimmedKey.isEmpty ? "\(kind ?? "")-\(firstTs ?? 0)" : trimmedKey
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

    var id: String

    enum CodingKeys: String, CodingKey {
        case ts, kind, severity, event, message, pushed, silenced, maintenance
        case alertKey = "alert_key"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.flexOpt(Int64.self, forKey: .ts)
        alertKey = try c.decodeIfPresent(String.self, forKey: .alertKey)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        severity = try c.decodeIfPresent(String.self, forKey: .severity)
        event = try c.decodeIfPresent(String.self, forKey: .event)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        pushed = Flex.decodeOrNone(c, .pushed)
        silenced = Flex.decodeOrNone(c, .silenced)
        maintenance = Flex.decodeOrNone(c, .maintenance)
        id = "\(ts ?? 0)-\(alertKey ?? "")-\(event ?? "")"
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
        providers = decodeLossyArray(LLMProvider.self, c, .providers).values
    }
}

struct QuietHours: Decodable {
    var inQuiet: Bool?
    var inMaintenance: Bool?
    var start: Int?
    var end: Int?
    /// 后端返回的「不可静默」kind 列表（T09/A10）。为空说明后端没给，不要拿本地硬编码冒充。
    var neverSilenced: [String]
    var silencedKinds: [PolicyKind]
    var policySource: String?
    var memLowNote: String?
    var dedupeMinutes: Flex
    var nonCorePush: Bool?

    enum CodingKeys: String, CodingKey {
        case start, end
        case inQuiet = "in_quiet"
        case inMaintenance = "in_maintenance"
        case neverSilenced = "never_silenced"
        case silencedKinds = "silenced_kinds"
        case policySource = "policy_source"
        case memLowNote = "mem_low_note"
        case dedupeMinutes = "dedupe_minutes"
        case nonCorePush = "non_core_push"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inQuiet = c.flexOpt(Bool.self, forKey: .inQuiet)
        inMaintenance = c.flexOpt(Bool.self, forKey: .inMaintenance)
        start = c.flexOpt(Int.self, forKey: .start)
        end = c.flexOpt(Int.self, forKey: .end)
        neverSilenced = c.flexOpt([String].self, forKey: .neverSilenced) ?? []
        silencedKinds = c.flexOpt([PolicyKind].self, forKey: .silencedKinds) ?? []
        policySource = c.flexOpt(String.self, forKey: .policySource)
        memLowNote = c.flexOpt(String.self, forKey: .memLowNote)
        dedupeMinutes = Flex.decodeOrNone(c, .dedupeMinutes)
        nonCorePush = c.flexOpt(Bool.self, forKey: .nonCorePush)
    }
}

struct PolicyKind: Decodable, Identifiable {
    var kind: String?
    var label: String?
    private let fallbackID = UUID().uuidString

    enum CodingKeys: String, CodingKey { case kind, label }
    var id: String {
        if let kind = kind?.trimmingCharacters(in: .whitespacesAndNewlines), !kind.isEmpty { return kind }
        if let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty { return label }
        return fallbackID
    }
}

/// 后端告警策略（/summary.policy）。设置页优先读它，读不到再退到 quiet_hours。
struct AlertPolicy: Decodable {
    var source: String?
    var neverSilenced: [String]
    var neverSilencedLabels: [PolicyKind]
    var silencedKinds: [PolicyKind]
    var memLowNote: String?
    var dedupeMinutes: Flex
    var quietStart: Int?
    var quietEnd: Int?
    var maintenanceWindow: String?
    var nonCorePush: Bool?
    var recoveryNotify: String?

    enum CodingKeys: String, CodingKey {
        case source, thresholds
        case neverSilenced = "never_silenced"
        case neverSilencedLabels = "never_silenced_labels"
        case silencedKinds = "silenced_kinds"
        case memLowNote = "mem_low_note"
        case dedupeMinutes = "dedupe_minutes"
        case quietStart = "quiet_start"
        case quietEnd = "quiet_end"
        case maintenanceWindow = "maintenance_window"
        case nonCorePush = "non_core_push"
        case recoveryNotify = "recovery_notify"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = c.flexOpt(String.self, forKey: .source)
        neverSilenced = c.flexOpt([String].self, forKey: .neverSilenced) ?? []
        neverSilencedLabels = c.flexOpt([PolicyKind].self, forKey: .neverSilencedLabels) ?? []
        silencedKinds = c.flexOpt([PolicyKind].self, forKey: .silencedKinds) ?? []
        memLowNote = c.flexOpt(String.self, forKey: .memLowNote)
        dedupeMinutes = Flex.decodeOrNone(c, .dedupeMinutes)
        quietStart = c.flexOpt(Int.self, forKey: .quietStart)
        quietEnd = c.flexOpt(Int.self, forKey: .quietEnd)
        maintenanceWindow = c.flexOpt(String.self, forKey: .maintenanceWindow)
        nonCorePush = c.flexOpt(Bool.self, forKey: .nonCorePush)
        recoveryNotify = c.flexOpt(String.self, forKey: .recoveryNotify)
    }
}

/// /summary.company —— 团队数据新鲜度（旧字段保留解码，不在首屏渲染）。
struct SummaryCompany: Decodable {
    var generatedTs: Int64?
    var dataAgeS: Flex
    var stale: Bool?
    var staleReason: String?
    var activeSessions: Flex
    var employeesWorking: String?
    var unknownCount: Flex

    enum CodingKeys: String, CodingKey {
        case stale
        case generatedTs = "generated_ts"
        case dataAgeS = "data_age_s"
        case staleReason = "stale_reason"
        case activeSessions = "active_sessions"
        case employeesWorking = "employees_working"
        case unknownCount = "unknown_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        dataAgeS = Flex.decodeOrNone(c, .dataAgeS)
        stale = c.flexOpt(Bool.self, forKey: .stale)
        staleReason = c.flexOpt(String.self, forKey: .staleReason)
        activeSessions = Flex.decodeOrNone(c, .activeSessions)
        employeesWorking = c.flexOpt(String.self, forKey: .employeesWorking)
        unknownCount = Flex.decodeOrNone(c, .unknownCount)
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
        bucketSeconds = c.flexOpt(Int.self, forKey: .bucketSeconds)
        let decodedCount = c.flexOpt(Int.self, forKey: .count)
        let hasPointsValue = c.contains(.points) && (try? c.decodeNil(forKey: .points)) != true
        let decodedPoints = decodeLossyArray(HistoryPoint.self, c, .points)
        let validPoints = decodedPoints.values.filter { point in point.ts > 0 }
        points = validPoints
        if hasPointsValue {
            let incomplete = decodedPoints.partial || validPoints.count != decodedPoints.values.count
            count = incomplete ? nil : validPoints.count
        } else {
            count = decodedCount
        }
    }
}

struct HistoryPoint: Decodable, Identifiable {
    let date: Date
    var ts: Int64
    var value: Double?
    var rx: Double?
    var tx: Double?

    var id: Int64 { ts }

    enum CodingKeys: String, CodingKey { case ts, value, rx, tx }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let decodedTs = c.flexOpt(Flex.self, forKey: .ts)?.int.map({ Int64($0) }), decodedTs > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .ts, in: c,
                                                   debugDescription: "missing or invalid ts")
        }
        ts = decodedTs
        value = c.flexOpt(Double.self, forKey: .value)
        rx = c.flexOpt(Double.self, forKey: .rx)
        tx = c.flexOpt(Double.self, forKey: .tx)
        date = Date(timeIntervalSince1970: TimeInterval(ts))
    }

    // date 在解码时缓存，避免图表每个点每帧重复创建 Date
}

// MARK: - 服务 + 探活

struct ServicesResponse: Decodable {
    var generatedTs: Int64?
    var collectedTs: Int64?
    var healthTs: Int64?
    var registry: ServiceRegistryInfo?
    var items: [ServiceItem]
    var unregistered: [UnregisteredService]
    var health: [String: ProbeHealth]

    enum CodingKeys: String, CodingKey {
        case registry, items, unregistered, health
        case generatedTs = "generated_ts"
        case collectedTs = "collected_ts"
        case healthTs = "health_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        collectedTs = c.flexOpt(Int64.self, forKey: .collectedTs)
        healthTs = c.flexOpt(Int64.self, forKey: .healthTs)
        registry = c.flexOpt(ServiceRegistryInfo.self, forKey: .registry)
        items = decodeLossyArray(ServiceItem.self, c, .items).values
        unregistered = decodeLossyArray(UnregisteredService.self, c, .unregistered).values
        health = c.flexOpt([String: ProbeHealth].self, forKey: .health) ?? [:]
    }
}

// MARK: - 日志

struct LogsResponse: Decodable {
    var generatedTs: Int64?
    var count: Int?
    var items: [LogItem]
    var source: String?
    var deduped: Flex
    var companyEvents: Flex
    var lastTs: Flex

    enum CodingKeys: String, CodingKey {
        case count, items, source
        case generatedTs = "generated_ts"
        case deduped
        case companyEvents = "company_events"
        case lastTs = "last_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        count = c.flexOpt(Int.self, forKey: .count)
        items = decodeLossyArray(LogItem.self, c, .items).values
        source = c.flexOpt(String.self, forKey: .source)
        deduped = Flex.decodeOrNone(c, .deduped)
        companyEvents = Flex.decodeOrNone(c, .companyEvents)
        lastTs = Flex.decodeOrNone(c, .lastTs)
    }
}

struct LogItem: Decodable, Identifiable {
    let id: String
    let date: Date
    let humanTitle: String
    let whoLabel: String
    var ts: Int64?
    var type: String?
    var kind: String?
    var severity: String?
    var action: String?
    var message: String?
    var pushed: Flex
    var silenced: Flex
    var maintenance: Flex
    /// v1.1：来源与团队事件字段
    var source: String?
    var detail: String?
    var eventId: String?
    var taskId: String?
    var actor: String?
    var status: String?
    var processBypass: Bool?
    var backfilled: Bool?
    var outputs: [String]
    var evidence: [String]
    var notification: String?

    // id/date/humanTitle/whoLabel 在解码时缓存，避免列表 body 重复计算

    enum CodingKeys: String, CodingKey {
        case ts, type, kind, severity, action, message, pushed, silenced, maintenance
        case source, detail, actor, status, outputs, evidence, notification
        case eventId = "event_id"
        case taskId = "task_id"
        case processBypass = "process_bypass"
        case backfilled = "backfilled"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.flexOpt(Int64.self, forKey: .ts)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        severity = try c.decodeIfPresent(String.self, forKey: .severity)
        action = try c.decodeIfPresent(String.self, forKey: .action)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        pushed = Flex.decodeOrNone(c, .pushed)
        silenced = Flex.decodeOrNone(c, .silenced)
        maintenance = Flex.decodeOrNone(c, .maintenance)
        source = c.flexOpt(String.self, forKey: .source)
        detail = c.flexOpt(String.self, forKey: .detail)
        eventId = c.flexOpt(String.self, forKey: .eventId)
        taskId = c.flexOpt(String.self, forKey: .taskId)
        actor = c.flexOpt(String.self, forKey: .actor)
        status = c.flexOpt(String.self, forKey: .status)
        processBypass = c.flexOpt(Bool.self, forKey: .processBypass)
        backfilled = c.flexOpt(Bool.self, forKey: .backfilled)
        outputs = c.flexOpt([String].self, forKey: .outputs) ?? []
        evidence = c.flexOpt([String].self, forKey: .evidence) ?? []
        notification = c.flexOpt(String.self, forKey: .notification)
        let trimmedEventId = eventId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        id = trimmedEventId.isEmpty ? "\(ts ?? 0)-\(type ?? "")-\(kind ?? "")-\(action ?? "")-\(message ?? "")" : trimmedEventId
        date = Date(timeIntervalSince1970: TimeInterval(ts ?? 0))
        let recovered = action == "recovered"
        let alert = type == "alert"
        let company = type == "company"
        let cleanup = kind == "company_cleanup"
        let rawTitle = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawTitle.isEmpty {
            humanTitle = recovered ? "\(rawTitle)（已恢复）" : rawTitle
        } else if recovered {
            humanTitle = "异常已恢复"
        } else if alert {
            humanTitle = "监控告警"
        } else if cleanup {
            humanTitle = "磁盘清理"
        } else if company {
            humanTitle = "团队操作"
        } else {
            humanTitle = "系统事件"
        }
        let rawWho = (actor ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawWho.isEmpty {
            whoLabel = "系统"
        } else if rawWho.lowercased() == "monitor" {
            whoLabel = "监控"
        } else {
            whoLabel = rawWho
        }
    }

    // date 已缓存为存储属性

    var isAlert: Bool { type == "alert" }
    var isCompany: Bool { type == "company" }
    var isCleanup: Bool { kind == "company_cleanup" }
    var isRecovered: Bool { action == "recovered" }
    var isTriggered: Bool { action == "triggered" || action == "renotify" || action == "escalated" }

    // humanTitle 已缓存为存储属性

    // whoLabel 已缓存为存储属性

    var isAnomaly: Bool {
        if isAlert { return true }
        switch (severity ?? "").lowercased() {
        case "critical", "warning", "error": return true
        default: return false
        }
    }

    var isOperation: Bool {
        if isAnomaly { return false }
        return isCompany || isCleanup || type == "event" || kind == "service"
    }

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
        case "company_cleanup": return "trash.slash.fill"
        case "company": return "building.2.fill"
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

    private let fallbackId = UUID().uuidString
    var id: String {
        if let provider = provider, !provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return provider }
        if let label = label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return label }
        return fallbackId
    }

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
        models = decodeLossyArray(String.self, c, .models).values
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
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        readable = c.flexOpt(Bool.self, forKey: .readable)
        statsDate = try c.decodeIfPresent(String.self, forKey: .statsDate)
        stale = Flex.decodeOrNone(c, .stale)
        quotaSource = try c.decodeIfPresent(String.self, forKey: .quotaSource)
        providers = decodeLossyArray(LLMProvider.self, c, .providers).values
        notes = decodeLossyArray(String.self, c, .notes).values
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

    private let fallbackId = UUID().uuidString
    var id: String {
        if let idKey = idKey, !idKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return idKey }
        if let label = label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return label }
        return fallbackId
    }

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
        guard let limit = limitReq.double, limit > 0,
              let remain = remainReq.double else { return nil }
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
            var stale: Flex?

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
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        providers = decodeLossyArray(ApiProvider.self, c, .providers).values
        notes = decodeLossyArray(String.self, c, .notes).values
        let s = c.flexOpt(Sources.self, forKey: .sources)
        newAPIReadable = s?.newapiDb?.readable
        llmStatsDate = s?.llmStats?.statsDate
        llmStatsReadable = s?.llmStats?.readable
        llmStatsStale = s?.llmStats?.stale ?? Flex.none
    }
}

// MARK: - 团队（后端路径仍为 /api/v1/company）

struct CompanyResponse: Decodable {
    var generatedTs: Int64?
    var available: Bool?
    var source: String?
    var sources: CompanySources?
    var dataAgeS: Flex
    var stale: Bool?
    var staleReason: String?
    var employees: [Employee]
    var events: [CompanyEvent]
    var unknown: [String]
    var summary: CompanySummary?
    var cooperation: Cooperation?

    enum CodingKeys: String, CodingKey {
        case available, source, sources, employees, events, unknown, summary, stale, cooperation
        case generatedTs = "generated_ts"
        case dataAgeS = "data_age_s"
        case staleReason = "stale_reason"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        available = c.flexOpt(Bool.self, forKey: .available)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        sources = c.flexOpt(CompanySources.self, forKey: .sources)
        dataAgeS = Flex.decodeOrNone(c, .dataAgeS)
        stale = c.flexOpt(Bool.self, forKey: .stale)
        staleReason = c.flexOpt(String.self, forKey: .staleReason)
        employees = decodeLossyArray(Employee.self, c, .employees).values
        events = decodeLossyArray(CompanyEvent.self, c, .events).values
        unknown = decodeLossyArray(String.self, c, .unknown).values
        summary = c.flexOpt(CompanySummary.self, forKey: .summary)
        cooperation = c.flexOpt(Cooperation.self, forKey: .cooperation)
    }

    /// 数据年龄：优先用后端算好的；明确 unknown 时不拿 generated_ts 冒充新鲜。
    var ageSeconds: Int? {
        if let v = dataAgeS.int, v >= 0 { return v }
        if case .text = dataAgeS { return nil }
        if case .number = dataAgeS { return nil }
        guard let g = generatedTs, g > 0 else { return nil }
        let now = Date().timeIntervalSince1970
        guard now.isFinite, let now64 = Int64(exactly: now.rounded(.towardZero)) else { return nil }
        let (diff, overflow) = now64.subtractingReportingOverflow(g)
        guard !overflow else { return nil }
        return max(0, Int(clamping: diff))
    }

    enum Staleness: Equatable {
        case fresh
        case stale
        case unknown
    }

    /// 新鲜度三态：只有明确通过阈值判定才为 fresh，年龄缺失时为 unknown。
    var staleness: Staleness {
        if stale == true { return .stale }
        guard let age = ageSeconds else { return .unknown }
        return age > 30 ? .stale : .fresh
    }

    var isStale: Bool { staleness == .stale }
    var isFresh: Bool { staleness == .fresh }
}

struct CompanySources: Decodable {
    var ccam: Bool?
    var files: Bool?
    var events: Bool?
    var opc: Bool?

    enum CodingKeys: String, CodingKey { case ccam, files, events, opc }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ccam = Flex.decodeOrNone(c, .ccam).bool
        files = Flex.decodeOrNone(c, .files).bool
        events = Flex.decodeOrNone(c, .events).bool
        opc = Flex.decodeOrNone(c, .opc).bool
    }

    var readableList: [String] {
        var out: [String] = []
        if ccam == true { out.append("ccam") }
        if files == true { out.append("文件") }
        if events == true { out.append("事件账本") }
        if opc == true { out.append("opc") }
        return out
    }
}

struct Employee: Decodable, Identifiable {
    var name: String?
    var role: String?
    /// 后端若下发全称角色（含兼任），优先使用；旧后端缺失时前端按六人名单兜底。
    var roleFull: String?
    var status: String?
    /// 统一状态源字段。后端开始下发后优先于 status，避免状态与任务各说各话。
    var state: String?
    /// 后端状态真值四态：working / resting / waiting / error（优先于 state/status）。
    var stateCanonical: String?
    /// 在线性：online / connection_abnormal / offline（后端按 60/180s 阈值判定）。
    var onlineStatus: String?
    /// 心跳时间戳与年龄（后端算好的秒数，优先于本地时钟推算）。
    var heartbeatTs: Flex
    var heartbeatAgeS: Flex
    var statusSource: String?
    /// 状态判定口径（后端给的一句说明，例如「会话已结束，最近活动 128s 前」）。
    var statusReason: String?
    var also: String?
    var runtime: String?
    var activeSessions: Flex
    var sessionsSeen: Flex
    var lastActivityTs: Flex
    /// 本轮连续工作起点。缺失时从最近一条 in_progress/task_started 事件兜底。
    var workStartedTs: Flex
    var lastActivitySource: String?
    var task: String?
    var taskSource: String?
    var outputs: [EmployeeOutput]
    var outputsTotal: Flex
    var workSeconds: Flex
    var resting: Bool?
    var statusSources: [String]
    var ideaText: String?
    var idea: EmployeeIdea?
    var events: [CompanyEvent]

    private let fallbackId = UUID().uuidString
    var id: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name }
        return fallbackId
    }

    enum CodingKeys: String, CodingKey {
        case name, role, status, state, task, outputs, idea, events, also, runtime, resting
        case roleFull = "role_full"
        case stateCanonical = "state_canonical"
        case onlineStatus = "online_status"
        case heartbeatTs = "heartbeat_ts"
        case heartbeatAgeS = "heartbeat_age_s"
        case statusReason = "status_reason"
        case statusSource = "status_source"
        case activeSessions = "active_sessions"
        case sessionsSeen = "sessions_seen"
        case lastActivityTs = "last_activity_ts"
        case workStartedTs = "work_started_ts"
        case lastActivitySource = "last_activity_source"
        case taskSource = "task_source"
        case outputsTotal = "outputs_total"
        case workSeconds = "work_seconds"
        case statusSources = "status_sources"
        case ideaText = "idea_text"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        role = try c.decodeIfPresent(String.self, forKey: .role)
        roleFull = c.flexOpt(String.self, forKey: .roleFull)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        state = c.flexOpt(String.self, forKey: .state)
        stateCanonical = c.flexOpt(String.self, forKey: .stateCanonical)
        onlineStatus = c.flexOpt(String.self, forKey: .onlineStatus)
        heartbeatTs = Flex.decodeOrNone(c, .heartbeatTs)
        heartbeatAgeS = Flex.decodeOrNone(c, .heartbeatAgeS)
        statusSource = c.flexOpt(String.self, forKey: .statusSource)
        statusReason = c.flexOpt(String.self, forKey: .statusReason)
        also = c.flexOpt(String.self, forKey: .also)
        runtime = c.flexOpt(String.self, forKey: .runtime)
        activeSessions = Flex.decodeOrNone(c, .activeSessions)
        sessionsSeen = Flex.decodeOrNone(c, .sessionsSeen)
        lastActivityTs = Flex.decodeOrNone(c, .lastActivityTs)
        workStartedTs = Flex.decodeOrNone(c, .workStartedTs)
        lastActivitySource = c.flexOpt(String.self, forKey: .lastActivitySource)
        task = c.flexOpt(String.self, forKey: .task)
        taskSource = c.flexOpt(String.self, forKey: .taskSource)
        outputs = decodeLossyArray(EmployeeOutput.self, c, .outputs).values
        outputsTotal = Flex.decodeOrNone(c, .outputsTotal)
        workSeconds = Flex.decodeOrNone(c, .workSeconds)
        resting = c.flexOpt(Bool.self, forKey: .resting)
        statusSources = decodeLossyArray(String.self, c, .statusSources).values
        ideaText = c.flexOpt(String.self, forKey: .ideaText)
        idea = c.flexOpt(EmployeeIdea.self, forKey: .idea)
        events = decodeLossyArray(CompanyEvent.self, c, .events).values
    }

    /// 统一状态：state_canonical（后端真值四态）优先，其次 state，再回退 status。
    /// 四态 working/resting/waiting/error 与旧值 working/idle/error/unknown 都兼容。
    var effectiveStatus: String {
        let candidates = [stateCanonical, state, status]
        for raw in candidates {
            if let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
        }
        return "unknown"
    }

    /// 是否工作中：与后端 state_canonical == "working" 同口径（兼容旧值 "working"）。
    var isWorking: Bool { effectiveStatus == "working" }

    /// 是否休息：后端 resting（旧值 idle/completed/recent）或 resting=true。
    var isResting: Bool {
        if isWorking { return false }
        if resting == true { return true }
        return ["resting", "idle", "completed", "recent"].contains(effectiveStatus)
    }

    /// 在线判定统一阈值（与后端 v22_ops.HB_ONLINE_S / HB_ABNORMAL_S 一致）：
    /// online <=60s、connection_abnormal 60–180s、offline >180s。
    static let onlineWindowS: Double = 60
    static let abnormalWindowS: Double = 180

    /// 心跳年龄（秒）：优先后端 heartbeat_age_s，其次 heartbeat_ts，再回退 last_activity_ts。
    var heartbeatAgeSeconds: Double? {
        if let age = heartbeatAgeS.double, age.isFinite, age >= 0 { return age }
        if case .text = heartbeatAgeS { return nil }
        if let ts = heartbeatTs.double, ts > 0 {
            return max(0, Date().timeIntervalSince1970 - ts)
        }
        if let ts = lastActivityTs.double, ts > 0 {
            return max(0, Date().timeIntervalSince1970 - ts)
        }
        return nil
    }

    /// 在线性：后端 online_status 优先；否则按心跳年龄 60/180s 阈值判定。
    /// 无任何时间证据时返回 "unknown"（不冒充离线/在线）。
    var effectiveOnline: String {
        if let raw = onlineStatus?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           ["online", "connection_abnormal", "offline"].contains(raw) {
            return raw
        }
        guard let age = heartbeatAgeSeconds else { return "unknown" }
        if age <= Self.onlineWindowS { return "online" }
        if age <= Self.abnormalWindowS { return "connection_abnormal" }
        return "offline"
    }

    var isOnline: Bool { effectiveOnline == "online" }

    var onlineLabel: String {
        switch effectiveOnline {
        case "online": return "在线"
        case "connection_abnormal": return "连接异常"
        case "offline": return "离线"
        default: return "在线未知"
        }
    }

    var onlineColor: String {
        switch effectiveOnline {
        case "online": return "green"
        case "connection_abnormal": return "amber"
        case "offline": return "dim"
        default: return "unknown"
        }
    }

    /// 连续工作起点：后端 work_started_ts 优先；旧后端用最近一条进行中事件兜底。
    var workStartTs: Int64? {
        if let ts = workStartedTs.int, ts > 0 { return Int64(ts) }
        let starts = events.compactMap { event -> Int64? in
            guard let ts = event.ts, ts > 0 else { return nil }
            let status = (event.status ?? "").lowercased()
            let type = (event.type ?? "").lowercased()
            let activeStatuses = ["in_progress", "working", "running", "active", "started"]
            if activeStatuses.contains(status) { return ts }
            if ["task_started", "started"].contains(type),
               !["completed", "failed", "cancelled", "canceled", "aborted", "error", "stopped"].contains(status) {
                return ts
            }
            return nil
        }
        return starts.max()
    }

    /// 角色全称（含兼任）。后端 role_full 优先，旧后端按六人名单兜底。
    var roleDisplay: String {
        if let roleFull, !roleFull.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return roleFull
        }
        switch name {
        case "Seraphine Veyr": return "计划者 Chief Strategist"
        case "Isolde Thorne": return "主力工程师（兼 iOS）"
        case "Nyx Valerius": return "代码审查（兼测试）"
        case "Aurelia Noctis": return "架构师（兼无障碍、合规）"
        case "Vesper Kade": return "维修管家（兼 DevOps、安全巡检）"
        case "Odette Lumière": return "研究员（兼设计评审、反方）"
        default:
            let r = role ?? ""
            return r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : r
        }
    }
}

/// 一句话想法（后端约每分钟一次，工作时才调用模型）。
struct EmployeeIdea: Decodable {
    var text: String?
    var state: String?
    var source: String?
    var generatedTs: Int64?
    var model: String?
    var error: String?
    var calls: Flex
    var ageS: Flex

    enum CodingKeys: String, CodingKey {
        case text, state, source, model, error, calls
        case generatedTs = "generated_ts"
        case ageS = "age_s"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = c.flexOpt(String.self, forKey: .text)
        state = c.flexOpt(String.self, forKey: .state)
        source = c.flexOpt(String.self, forKey: .source)
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        model = c.flexOpt(String.self, forKey: .model)
        error = c.flexOpt(String.self, forKey: .error)
        calls = Flex.decodeOrNone(c, .calls)
        ageS = Flex.decodeOrNone(c, .ageS)
    }

    /// 有句子就显示句子；没有就降级显示阶段状态，不刷错误。
    var display: String {
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        switch (state ?? "").lowercased() {
        case "working": return "正在工作，想法稍后生成"
        case "idle", "idle_cached": return "空闲中"
        case "degraded": return "暂时无法总结，先看阶段状态"
        default: return "暂无想法"
        }
    }

    var isPlaceholder: Bool {
        guard let text else { return true }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 想法只在生成后 30 分钟内有效；无时间戳视为过期，不上屏。
    var isFresh: Bool {
        if let age = ageS.int, age >= 0 { return age <= 30 * 60 }
        guard let generatedTs, generatedTs > 0 else { return false }
        let now = Date().timeIntervalSince1970
        guard now.isFinite, let now64 = Int64(exactly: now.rounded(.towardZero)) else { return false }
        let (age, overflow) = now64.subtractingReportingOverflow(generatedTs)
        guard !overflow else { return false }
        return age >= 0 && age <= 30 * 60
    }
}

struct CompanyEvent: Decodable, Identifiable {
    var eventId: String?
    var ts: Int64?
    var actor: String?
    var role: String?
    var type: String?
    var taskId: String?
    var title: String?
    var status: String?
    var summary: String?
    var outputs: [String]
    var evidence: [String]
    var processBypass: Bool?
    var backfilled: Bool?
    var reviewer: String?

    private let fallbackId = UUID().uuidString
    var id: String {
        if let eventId, !eventId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return eventId }
        let key = "\(ts ?? 0)-\(type ?? "")-\(taskId ?? "")-\(actor ?? "")-\(title ?? "")-\(status ?? "")-\(summary ?? "")"
        return key == "0------" ? fallbackId : key
    }

    enum CodingKeys: String, CodingKey {
        case ts, actor, role, type, title, status, summary, outputs, evidence, reviewer
        case eventId = "event_id"
        case taskId = "task_id"
        case processBypass = "process_bypass"
        case backfilled = "backfilled"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eventId = c.flexOpt(String.self, forKey: .eventId)
        ts = c.flexOpt(Int64.self, forKey: .ts)
        actor = c.flexOpt(String.self, forKey: .actor)
        role = c.flexOpt(String.self, forKey: .role)
        type = c.flexOpt(String.self, forKey: .type)
        taskId = c.flexOpt(String.self, forKey: .taskId)
        title = c.flexOpt(String.self, forKey: .title)
        status = c.flexOpt(String.self, forKey: .status)
        summary = c.flexOpt(String.self, forKey: .summary)
        outputs = c.flexOpt([String].self, forKey: .outputs) ?? []
        evidence = c.flexOpt([String].self, forKey: .evidence) ?? []
        processBypass = c.flexOpt(Bool.self, forKey: .processBypass)
        backfilled = c.flexOpt(Bool.self, forKey: .backfilled)
        reviewer = c.flexOpt(String.self, forKey: .reviewer)
    }

    var isCleanup: Bool { type == "cleanup" }
}

struct EmployeeOutput: Decodable, Identifiable {
    var name: String?
    var mtimeTs: Int64?
    var sizeBytes: Int64?
    var kind: String?
    var kindLabel: String?
    var taskId: String?
    var summary: String?
    var eventId: String?
    var path: String?

    private let fallbackId = UUID().uuidString
    var id: String {
        let key = [taskId, eventId, path, name].compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "|")
        return key.isEmpty ? fallbackId : key
    }

    enum CodingKeys: String, CodingKey {
        case name, kind, summary, path
        case mtimeTs = "mtime_ts"
        case sizeBytes = "size_bytes"
        case kindLabel = "kind_label"
        case taskId = "task_id"
        case eventId = "event_id"
    }

    init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: CodingKeys.self)
        name = k.flexOpt(String.self, forKey: .name)
        mtimeTs = k.flexOpt(Int64.self, forKey: .mtimeTs)
        sizeBytes = k.flexOpt(Int64.self, forKey: .sizeBytes)
        kind = k.flexOpt(String.self, forKey: .kind)
        kindLabel = k.flexOpt(String.self, forKey: .kindLabel)
        taskId = k.flexOpt(String.self, forKey: .taskId)
        summary = k.flexOpt(String.self, forKey: .summary)
        eventId = k.flexOpt(String.self, forKey: .eventId)
        path = k.flexOpt(String.self, forKey: .path)
    }
}

struct CompanySummary: Decodable {
    var scope: String?
    var totalSessions: Flex
    var activeSessions: Flex
    var eventsToday: Flex
    var agentsByStatus: [String: Flex]

    enum CodingKeys: String, CodingKey {
        case scope
        case totalSessions = "total_sessions"
        case activeSessions = "active_sessions"
        case eventsToday = "events_today"
        case agentsByStatus = "agents_by_status"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scope = c.flexOpt(String.self, forKey: .scope)
        totalSessions = Flex.decodeOrNone(c, .totalSessions)
        activeSessions = Flex.decodeOrNone(c, .activeSessions)
        eventsToday = Flex.decodeOrNone(c, .eventsToday)
        agentsByStatus = c.flexOpt([String: Flex].self, forKey: .agentsByStatus) ?? [:]
    }
}

// MARK: - 版本检查（追加需求 A）

struct VersionResponse: Decodable {
    var generatedTs: Int64?
    var serverVersion: String?
    var latest: AppVersionInfo?
    var clientVersion: String?
    var updateAvailable: Bool?
    var compare: String?
    var checkNote: String?

    enum CodingKeys: String, CodingKey {
        case latest, compare
        case generatedTs = "generated_ts"
        case serverVersion = "server_version"
        case clientVersion = "client_version"
        case updateAvailable = "update_available"
        case checkNote = "check_note"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = c.flexOpt(Int64.self, forKey: .generatedTs)
        serverVersion = c.flexOpt(String.self, forKey: .serverVersion)
        latest = c.flexOpt(AppVersionInfo.self, forKey: .latest)
        clientVersion = c.flexOpt(String.self, forKey: .clientVersion)
        updateAvailable = c.flexOpt(Bool.self, forKey: .updateAvailable)
        compare = c.flexOpt(String.self, forKey: .compare)
        checkNote = c.flexOpt(String.self, forKey: .checkNote)
    }
}

struct AppVersionInfo: Decodable {
    var latestVersion: String?
    var build: Flex
    var minIos: String?
    var releasedTs: Flex
    var notes: [String]
    var ipa: IPADownload?
    var source: String?

    enum CodingKeys: String, CodingKey {
        case build, notes, ipa, source
        case latestVersion = "latest_version"
        case minIos = "min_ios"
        case releasedTs = "released_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        latestVersion = c.flexOpt(String.self, forKey: .latestVersion)
        build = Flex.decodeOrNone(c, .build)
        minIos = c.flexOpt(String.self, forKey: .minIos)
        releasedTs = Flex.decodeOrNone(c, .releasedTs)
        notes = c.flexOpt([String].self, forKey: .notes) ?? []
        ipa = c.flexOpt(IPADownload.self, forKey: .ipa)
        source = c.flexOpt(String.self, forKey: .source)
    }
}

struct IPADownload: Decodable {
    var filename: String?
    var url: String?
    var sha256: String?
    var sizeBytes: Flex
    var available: Bool?
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case filename, url, sha256, available, notes, ok
        case sizeBytes = "size_bytes"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filename = c.flexOpt(String.self, forKey: .filename)
        url = c.flexOpt(String.self, forKey: .url)
        sha256 = c.flexOpt(String.self, forKey: .sha256)
        sizeBytes = Flex.decodeOrNone(c, .sizeBytes)
        if c.contains(.available) {
            available = Flex.decodeOrNone(c, .available).bool
        } else {
            available = Flex.decodeOrNone(c, .ok).bool
        }
        notes = c.flexOpt(String.self, forKey: .notes)
    }
}

// MARK: - 健康探针

struct HealthResponse: Decodable {
    var ok: Bool?
    var service: String?
    var version: String?
    var ts: Int64?

    enum CodingKeys: String, CodingKey { case ok, service, version, ts }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = Flex.decodeOrNone(c, .ok).bool
        service = c.flexOpt(String.self, forKey: .service)
        version = c.flexOpt(String.self, forKey: .version)
        ts = c.flexOpt(Flex.self, forKey: .ts)?.int.map { Int64($0) }
    }
}
