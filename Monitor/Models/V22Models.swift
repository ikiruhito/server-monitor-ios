import Foundation

// MARK: - v2.2 第二批模型
//
// 后端仍在并行推进第二段，所有新字段一律可选解码；缺字段时 UI 显示
// “未下发 / 未知”，不把缺失值补成 0，也不让整页解码失败。

// MARK: 写操作回执

struct WriteResponse: Decodable {
    var ok: Bool?
    var error: String?
    var detail: String?
    var confirmId: String?
    var confirmCode: String?
    var nonce: String?
    var expiresIn: Int?
    var action: String?
    var actionLabel: String?
    var result: String?
    var note: String?
    var danger: String?
    var impact: String?
    var extraWarning: String?
    var networkScope: String?
    var confirmTextExpected: String?
    var simulate: Bool?
    var simulated: Bool?
    var rebooted: Bool?
    var rebootEnabled: Bool?
    var state: String?
    var scope: String?
    var id: Flex
    var name: String?
    var to: String?
    var status: String?
    var task: PriorityTask?
    var keyOnce: String?

    enum CodingKeys: String, CodingKey {
        case ok, error, detail, action, result, note, id, name, to, status, task
        case danger, impact, simulate, simulated, rebooted, state, scope
        case confirmId = "confirm_id"
        case confirmCode = "confirm_code"
        case nonce
        case expiresIn = "expires_in"
        case actionLabel = "action_label"
        case extraWarning = "extra_warning"
        case networkScope = "network_scope"
        case confirmTextExpected = "confirm_text_expected"
        case rebootEnabled = "reboot_enabled"
        case keyOnce = "key_once"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.flexOpt(Bool.self, forKey: .ok)
        error = c.flexOpt(String.self, forKey: .error)
        detail = c.flexOpt(String.self, forKey: .detail)
        confirmId = c.flexOpt(String.self, forKey: .confirmId)
        confirmCode = c.flexOpt(String.self, forKey: .confirmCode)
        nonce = c.flexOpt(String.self, forKey: .nonce)
        expiresIn = (try? c.decodeIfPresent(Int.self, forKey: .expiresIn)) ?? (try? c.decodeIfPresent(String.self, forKey: .expiresIn)).flatMap { Int($0) }
        action = c.flexOpt(String.self, forKey: .action)
        actionLabel = c.flexOpt(String.self, forKey: .actionLabel)
        result = c.flexOpt(String.self, forKey: .result)
        note = c.flexOpt(String.self, forKey: .note)
        danger = c.flexOpt(String.self, forKey: .danger)
        impact = c.flexOpt(String.self, forKey: .impact)
        extraWarning = c.flexOpt(String.self, forKey: .extraWarning)
        networkScope = c.flexOpt(String.self, forKey: .networkScope)
        confirmTextExpected = c.flexOpt(String.self, forKey: .confirmTextExpected)
        simulate = c.flexOpt(Bool.self, forKey: .simulate)
        simulated = c.flexOpt(Bool.self, forKey: .simulated)
        rebooted = c.flexOpt(Bool.self, forKey: .rebooted)
        rebootEnabled = c.flexOpt(Bool.self, forKey: .rebootEnabled)
        state = c.flexOpt(String.self, forKey: .state)
        scope = c.flexOpt(String.self, forKey: .scope)
        id = Flex.decodeOrNone(c, .id)
        name = c.flexOpt(String.self, forKey: .name)
        to = c.flexOpt(String.self, forKey: .to)
        status = c.flexOpt(String.self, forKey: .status)
        task = c.flexOpt(PriorityTask.self, forKey: .task)
        keyOnce = c.flexOpt(String.self, forKey: .keyOnce)
    }

    var humanError: String {
        let parts = [error, detail]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? "操作失败" : parts.joined(separator: " / ")
    }
}

// MARK: 服务注册表

struct ServicePort: Decodable, Identifiable {
    var port: Flex
    var bind: String?
    var role: String?

    enum CodingKeys: String, CodingKey { case port, bind, role }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        port = Flex.decodeOrNone(c, .port)
        bind = c.flexOpt(String.self, forKey: .bind)
        role = c.flexOpt(String.self, forKey: .role)
    }

    var id: String { "\(bind ?? "")-\(port.display)-\(role ?? "")" }
}

struct ServiceProbe: Decodable, Identifiable {
    var name: String?
    var label: String?
    var type: String?
    var state: String?
    var ok: Bool?
    var statusCode: Flex
    var latencyMs: Flex
    var error: String?

    private let fallbackID = UUID().uuidString
    var id: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? label.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackID }

    enum CodingKeys: String, CodingKey {
        case name, label, type, state, ok, error
        case statusCode = "status_code"
        case latencyMs = "latency_ms"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.flexOpt(String.self, forKey: .name)
        label = c.flexOpt(String.self, forKey: .label)
        type = c.flexOpt(String.self, forKey: .type)
        state = c.flexOpt(String.self, forKey: .state)
        ok = c.flexOpt(Bool.self, forKey: .ok)
        statusCode = Flex.decodeOrNone(c, .statusCode)
        latencyMs = Flex.decodeOrNone(c, .latencyMs)
        error = c.flexOpt(String.self, forKey: .error)
    }
}

struct ServiceInterface: Decodable, Identifiable {
    private var rawID: String?
    var id: String { rawID.flatMap { $0.isEmpty ? nil : $0 } ?? "\(kind ?? "")-\(publicEntry ?? "")-\(upstream ?? "")-\(auth ?? "")-\(note ?? "")" }
    var kind: String?
    var publicEntry: String?
    var upstream: String?
    var auth: String?
    var note: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, upstream, auth, note
        case publicEntry = "public"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawID = c.flexOpt(String.self, forKey: .id)
        kind = c.flexOpt(String.self, forKey: .kind)
        publicEntry = c.flexOpt(String.self, forKey: .publicEntry)
        upstream = c.flexOpt(String.self, forKey: .upstream)
        auth = c.flexOpt(String.self, forKey: .auth)
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct ServiceRegistryPolicy: Decodable {
    var writeGatewayEnabled: Bool?
    var unregisteredReadonly: Bool?
    var coreOpsBlocked: Bool?
    var coreOpsAllow: [String]
    var rebootEnabled: Bool?
    var dangerTailscaleOnly: Bool?
    var rebootCooldownS: Flex
    var dangerExtraWarning: [String]
    var note: String?

    enum CodingKeys: String, CodingKey {
        case note
        case writeGatewayEnabled = "write_gateway_enabled"
        case unregisteredReadonly = "unregistered_readonly"
        case coreOpsBlocked = "core_ops_blocked"
        case coreOpsAllow = "core_ops_allow"
        case rebootEnabled = "reboot_enabled"
        case dangerTailscaleOnly = "danger_tailscale_only"
        case rebootCooldownS = "reboot_cooldown_s"
        case dangerExtraWarning = "danger_extra_warning"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        writeGatewayEnabled = c.flexOpt(Bool.self, forKey: .writeGatewayEnabled)
        unregisteredReadonly = c.flexOpt(Bool.self, forKey: .unregisteredReadonly)
        coreOpsBlocked = c.flexOpt(Bool.self, forKey: .coreOpsBlocked)
        coreOpsAllow = c.flexOpt([String].self, forKey: .coreOpsAllow) ?? []
        rebootEnabled = c.flexOpt(Bool.self, forKey: .rebootEnabled)
        dangerTailscaleOnly = c.flexOpt(Bool.self, forKey: .dangerTailscaleOnly)
        rebootCooldownS = Flex.decodeOrNone(c, .rebootCooldownS)
        dangerExtraWarning = c.flexOpt([String].self, forKey: .dangerExtraWarning) ?? []
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct ServiceRegistryInfo: Decodable {
    var updatedTs: Int64?
    var updatedBy: String?
    var degraded: Bool?
    var problems: [String]
    var policy: ServiceRegistryPolicy?

    enum CodingKeys: String, CodingKey {
        case degraded, problems, policy
        case updatedTs = "updated_ts"
        case updatedBy = "updated_by"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updatedTs = (try? c.decodeIfPresent(Int64.self, forKey: .updatedTs)) ?? (try? c.decodeIfPresent(String.self, forKey: .updatedTs)).flatMap { Int64($0) }
        updatedBy = c.flexOpt(String.self, forKey: .updatedBy)
        degraded = c.flexOpt(Bool.self, forKey: .degraded)
        problems = c.flexOpt([String].self, forKey: .problems) ?? []
        policy = c.flexOpt(ServiceRegistryPolicy.self, forKey: .policy)
    }
}

struct UnregisteredService: Decodable, Identifiable {
    private var rawID: String?
    var id: String { stableID }
    var unit: String?
    var activeState: String?
    var subState: String?
    var memoryMb: Flex
    var restarts: Flex
    var ops: [String]
    var note: String?
    var registered: Bool?

    private let fallbackID = UUID().uuidString

    var stableID: String { rawID.flatMap { $0.isEmpty ? nil : $0 } ?? unit.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackID }

    enum CodingKeys: String, CodingKey {
        case id, unit, restarts, ops, note, registered
        case activeState = "active_state"
        case subState = "sub_state"
        case memoryMb = "memory_mb"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawID = c.flexOpt(String.self, forKey: .id)
        unit = c.flexOpt(String.self, forKey: .unit)
        activeState = c.flexOpt(String.self, forKey: .activeState)
        subState = c.flexOpt(String.self, forKey: .subState)
        memoryMb = Flex.decodeOrNone(c, .memoryMb)
        restarts = Flex.decodeOrNone(c, .restarts)
        ops = c.flexOpt([String].self, forKey: .ops) ?? []
        note = c.flexOpt(String.self, forKey: .note)
        registered = c.flexOpt(Bool.self, forKey: .registered)
    }
}

// MARK: 统一接口 / 定时任务

struct InterfaceItem: Decodable, Identifiable {
    var serviceId: String?
    var service: String?
    var owner: String?
    var core: Bool?
    var danger: String?
    private var rawID: String?
    var id: String { stableID }
    var kind: String?
    var publicEntry: String?
    var upstream: String?
    var auth: String?
    var note: String?
    var activeState: String?
    var status: String?

    private let fallbackID = UUID().uuidString
    var stableID: String {
        if let raw = rawID, !raw.isEmpty { return raw }
        let parts = [serviceId, publicEntry, kind, upstream, auth, note].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? fallbackID : parts.joined(separator: "-")
    }

    enum CodingKeys: String, CodingKey {
        case service, owner, core, danger, id, kind, upstream, auth, note, status
        case serviceId = "service_id"
        case publicEntry = "public"
        case activeState = "active_state"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serviceId = c.flexOpt(String.self, forKey: .serviceId)
        service = c.flexOpt(String.self, forKey: .service)
        owner = c.flexOpt(String.self, forKey: .owner)
        core = c.flexOpt(Bool.self, forKey: .core)
        danger = c.flexOpt(String.self, forKey: .danger)
        rawID = c.flexOpt(String.self, forKey: .id)
        kind = c.flexOpt(String.self, forKey: .kind)
        publicEntry = c.flexOpt(String.self, forKey: .publicEntry)
        upstream = c.flexOpt(String.self, forKey: .upstream)
        auth = c.flexOpt(String.self, forKey: .auth)
        note = c.flexOpt(String.self, forKey: .note)
        activeState = c.flexOpt(String.self, forKey: .activeState)
        status = c.flexOpt(String.self, forKey: .status)
    }
}

struct BarkCaller: Decodable, Identifiable {
    var caller: String?
    var label: String?
    var via: String?
    var endpoint: String?
    var note: String?

    private let fallbackID = UUID().uuidString

    var id: String { caller.flatMap { $0.isEmpty ? nil : $0 } ?? label.flatMap { $0.isEmpty ? nil : $0 } ?? endpoint.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackID }

    enum CodingKeys: String, CodingKey { case caller, label, via, endpoint, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        caller = c.flexOpt(String.self, forKey: .caller)
        label = c.flexOpt(String.self, forKey: .label)
        via = c.flexOpt(String.self, forKey: .via)
        endpoint = c.flexOpt(String.self, forKey: .endpoint)
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct BarkLedgerEntry: Decodable, Identifiable {
    var ts: Int64?
    var source: String?
    var result: String?
    var ok: Bool?
    var skipped: Bool?
    var detail: String?

    var id: String { "\(ts ?? 0)-\(source ?? "")-\(result ?? "")-\(ok.map { $0 ? "1" : "0" } ?? "")-\(skipped.map { $0 ? "1" : "0" } ?? "")-\(detail ?? "")" }

    enum CodingKeys: String, CodingKey { case ts, source, result, ok, skipped, detail }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = (try? c.decodeIfPresent(Int64.self, forKey: .ts)) ?? (try? c.decodeIfPresent(String.self, forKey: .ts)).flatMap { Int64($0) }
        source = c.flexOpt(String.self, forKey: .source)
        result = c.flexOpt(String.self, forKey: .result)
        ok = c.flexOpt(Bool.self, forKey: .ok)
        skipped = c.flexOpt(Bool.self, forKey: .skipped)
        detail = c.flexOpt(String.self, forKey: .detail)
    }
}

struct BarkInfo: Decodable {
    var sendEntry: BarkSendEntry?
    var callers: [BarkCaller]
    var ledgerReadonly: Bool?
    var ledgerSummary: BarkLedgerSummary?
    var ledger: [BarkLedgerEntry]
    var failures: [BarkLedgerEntry]
    var ledgerProblems: [String]
    var note: String?

    enum CodingKeys: String, CodingKey {
        case callers, ledger, failures, note
        case sendEntry = "send_entry"
        case ledgerReadonly = "ledger_readonly"
        case ledgerSummary = "ledger_summary"
        case ledgerProblems = "ledger_problems"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sendEntry = c.flexOpt(BarkSendEntry.self, forKey: .sendEntry)
        callers = c.flexOpt([BarkCaller].self, forKey: .callers) ?? []
        ledgerReadonly = c.flexOpt(Bool.self, forKey: .ledgerReadonly)
        ledgerSummary = c.flexOpt(BarkLedgerSummary.self, forKey: .ledgerSummary)
        ledger = c.flexOpt([BarkLedgerEntry].self, forKey: .ledger) ?? []
        failures = c.flexOpt([BarkLedgerEntry].self, forKey: .failures) ?? []
        ledgerProblems = c.flexOpt([String].self, forKey: .ledgerProblems) ?? []
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct BarkSendEntry: Decodable {
    var type: String?
    var path: String?
    var exists: Bool?
    var connectable: Bool?
    var auth: String?
    var credentialExposed: Bool?
    var testPushEndpoint: String?
    var testPushLimit: String?

    enum CodingKeys: String, CodingKey {
        case type, path, exists, connectable, auth
        case credentialExposed = "credential_exposed"
        case testPushEndpoint = "test_push_endpoint"
        case testPushLimit = "test_push_limit"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.flexOpt(String.self, forKey: .type)
        path = c.flexOpt(String.self, forKey: .path)
        exists = c.flexOpt(Bool.self, forKey: .exists)
        connectable = c.flexOpt(Bool.self, forKey: .connectable)
        auth = c.flexOpt(String.self, forKey: .auth)
        credentialExposed = c.flexOpt(Bool.self, forKey: .credentialExposed)
        testPushEndpoint = c.flexOpt(String.self, forKey: .testPushEndpoint)
        testPushLimit = c.flexOpt(String.self, forKey: .testPushLimit)
    }
}

struct BarkLedgerSummary: Decodable {
    var ok: Flex
    var skip: Flex
    var fail: Flex
    var lastOkTs: Flex
    var lastFailTs: Flex
    var window: String?

    enum CodingKeys: String, CodingKey {
        case ok, skip, fail, window
        case lastOkTs = "last_ok_ts"
        case lastFailTs = "last_fail_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = Flex.decodeOrNone(c, .ok)
        skip = Flex.decodeOrNone(c, .skip)
        fail = Flex.decodeOrNone(c, .fail)
        lastOkTs = Flex.decodeOrNone(c, .lastOkTs)
        lastFailTs = Flex.decodeOrNone(c, .lastFailTs)
        window = c.flexOpt(String.self, forKey: .window)
    }
}

struct InterfacesResponse: Decodable {
    var generatedTs: Int64?
    var interfaces: [InterfaceItem]
    var counts: InterfacesCounts?
    var bark: BarkInfo?
    var secrets: SecretMaskState?
    var problems: [String]
    var degraded: Bool?
    var interfacesDecoded: Bool
    var problemsDecoded: Bool

    enum CodingKeys: String, CodingKey {
        case interfaces, counts, bark, secrets, problems, degraded
        case generatedTs = "generated_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = (try? c.decodeIfPresent(Int64.self, forKey: .generatedTs)) ?? (try? c.decodeIfPresent(String.self, forKey: .generatedTs)).flatMap { Int64($0) }
        let decodedInterfaces = c.flexOpt([InterfaceItem].self, forKey: .interfaces)
        interfaces = decodedInterfaces ?? []
        interfacesDecoded = decodedInterfaces != nil
        counts = c.flexOpt(InterfacesCounts.self, forKey: .counts)
        bark = c.flexOpt(BarkInfo.self, forKey: .bark)
        secrets = c.flexOpt(SecretMaskState.self, forKey: .secrets)
        let decodedProblems = c.flexOpt([String].self, forKey: .problems)
        problems = decodedProblems ?? []
        problemsDecoded = decodedProblems != nil
        degraded = c.flexOpt(Bool.self, forKey: .degraded)
    }
}

struct SecretMaskState: Decodable {
    var readable: Bool?
    var clients: [SecretMaskClient]
    var clientsDecoded: Bool

    enum CodingKeys: String, CodingKey { case readable, clients }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        readable = c.flexOpt(Bool.self, forKey: .readable)
        let decodedClients = c.flexOpt([SecretMaskClient].self, forKey: .clients)
        clients = decodedClients ?? []
        clientsDecoded = decodedClients != nil
    }
}

struct SecretMaskClient: Decodable, Identifiable {
    var client: String?
    var scope: String?
    var configured: Bool?
    var masked: String?

    private let fallbackID = UUID().uuidString

    var id: String { client.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackID }

    enum CodingKeys: String, CodingKey { case client, scope, configured, masked }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        client = c.flexOpt(String.self, forKey: .client)
            ?? c.flexOpt(Int64.self, forKey: .client).map { value in String(value) }
        scope = c.flexOpt(String.self, forKey: .scope)
        configured = c.flexOpt(Bool.self, forKey: .configured)
        masked = c.flexOpt(String.self, forKey: .masked)
    }
}

struct InterfacesCounts: Decodable {
    var total: Flex
    var noAuth: Flex
    var unknownAuth: Flex

    enum CodingKeys: String, CodingKey {
        case total
        case noAuth = "no_auth"
        case unknownAuth = "unknown_auth"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = Flex.decodeOrNone(c, .total)
        noAuth = Flex.decodeOrNone(c, .noAuth)
        unknownAuth = Flex.decodeOrNone(c, .unknownAuth)
    }
}

struct TimerItem: Decodable, Identifiable {
    var unit: String?
    var activates: String?
    var nextTs: Flex
    var lastTs: Flex
    var nextAt: String?
    var lastAt: String?
    var control: String?
    var registered: Bool?
    var owner: String?
    var note: String?
    var ops: [String]
    var missing: Bool?

    private let fallbackID = UUID().uuidString

    var id: String { unit.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackID }

    enum CodingKeys: String, CodingKey {
        case unit, activates, control, registered, owner, note, ops, missing
        case nextTs = "next_ts"
        case lastTs = "last_ts"
        case nextAt = "next_at"
        case lastAt = "last_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = c.flexOpt(String.self, forKey: .unit)
        activates = c.flexOpt(String.self, forKey: .activates)
        nextTs = Flex.decodeOrNone(c, .nextTs)
        lastTs = Flex.decodeOrNone(c, .lastTs)
        nextAt = c.flexOpt(String.self, forKey: .nextAt)
        lastAt = c.flexOpt(String.self, forKey: .lastAt)
        control = c.flexOpt(String.self, forKey: .control)
        registered = c.flexOpt(Bool.self, forKey: .registered)
        owner = c.flexOpt(String.self, forKey: .owner)
        note = c.flexOpt(String.self, forKey: .note)
        ops = c.flexOpt([String].self, forKey: .ops) ?? []
        missing = c.flexOpt(Bool.self, forKey: .missing)
    }
}

struct CronItem: Decodable, Identifiable {
    var source: String?
    var line: String?
    var control: String?
    var owner: String?
    var note: String?

    var id: String { "\(source ?? "")-\(line ?? "")" }

    enum CodingKeys: String, CodingKey { case source, line, control, owner, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = c.flexOpt(String.self, forKey: .source)
        line = c.flexOpt(String.self, forKey: .line)
        control = c.flexOpt(String.self, forKey: .control)
        owner = c.flexOpt(String.self, forKey: .owner)
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct ExternalTimer: Decodable, Identifiable {
    var source: String?
    var available: Bool?
    var note: String?

    private let fallbackID = UUID().uuidString

    var id: String { source.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackID }

    enum CodingKeys: String, CodingKey { case source, available, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = c.flexOpt(String.self, forKey: .source)
        available = c.flexOpt(Bool.self, forKey: .available)
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct TimersResponse: Decodable {
    var generatedTs: Int64?
    var timers: [TimerItem]
    var counts: TimersCounts?
    var cron: [CronItem]
    var external: [ExternalTimer]
    var writeEnabled: Bool?
    var problems: [String]
    var note: String?

    enum CodingKeys: String, CodingKey {
        case timers, counts, cron, external, problems, note
        case generatedTs = "generated_ts"
        case writeEnabled = "write_enabled"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedTs = (try? c.decodeIfPresent(Int64.self, forKey: .generatedTs)) ?? (try? c.decodeIfPresent(String.self, forKey: .generatedTs)).flatMap { Int64($0) }
        timers = c.flexOpt([TimerItem].self, forKey: .timers) ?? []
        counts = c.flexOpt(TimersCounts.self, forKey: .counts)
        cron = c.flexOpt([CronItem].self, forKey: .cron) ?? []
        external = c.flexOpt([ExternalTimer].self, forKey: .external) ?? []
        writeEnabled = c.flexOpt(Bool.self, forKey: .writeEnabled)
        problems = c.flexOpt([String].self, forKey: .problems) ?? []
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct TimersCounts: Decodable {
    var timers: Flex
    var controllableSafe: Flex
    var controllableDanger: Flex
    var readOnly: Flex
    var unregistered: Flex
    var cron: Flex

    enum CodingKeys: String, CodingKey {
        case timers, cron, unregistered
        case controllableSafe = "controllable_safe"
        case controllableDanger = "controllable_danger"
        case readOnly = "read_only"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        timers = Flex.decodeOrNone(c, .timers)
        controllableSafe = Flex.decodeOrNone(c, .controllableSafe)
        controllableDanger = Flex.decodeOrNone(c, .controllableDanger)
        readOnly = Flex.decodeOrNone(c, .readOnly)
        unregistered = Flex.decodeOrNone(c, .unregistered)
        cron = Flex.decodeOrNone(c, .cron)
    }
}

// MARK: Key 管理

struct MonitorTokenRow: Decodable, Identifiable {
    var name: String?
    var scope: String?
    var masked: String?
    var disabled: Bool?
    var deleted: Bool?
    var managed: Bool?
    var createdTs: Int64?
    var disabledTs: Int64?
    var deletedTs: Int64?

    private let fallbackID = UUID().uuidString

    var id: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? masked.flatMap { $0.isEmpty ? nil : $0 } ?? createdTs.map { String($0) } ?? fallbackID }

    enum CodingKeys: String, CodingKey {
        case name, scope, masked, disabled, deleted, managed
        case createdTs = "created_ts"
        case disabledTs = "disabled_ts"
        case deletedTs = "deleted_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.flexOpt(String.self, forKey: .name)
        scope = c.flexOpt(String.self, forKey: .scope)
        masked = c.flexOpt(String.self, forKey: .masked)
        disabled = c.flexOpt(Bool.self, forKey: .disabled)
        deleted = c.flexOpt(Bool.self, forKey: .deleted)
        managed = c.flexOpt(Bool.self, forKey: .managed)
        createdTs = c.flexOpt(Int64.self, forKey: .createdTs)
        disabledTs = c.flexOpt(Int64.self, forKey: .disabledTs)
        deletedTs = c.flexOpt(Int64.self, forKey: .deletedTs)
    }

    var tailDisplay: String {
        if let masked, !masked.isEmpty { return masked }
        return name.flatMap { $0.isEmpty ? nil : $0 }.map { "ID \($0)" } ?? "尾号未下发"
    }
}

struct NewAPIKeyRow: Decodable, Identifiable {
    private var rawID: Flex
    var sourceTag: String?
    var id: String { stableID }
    var name: String?
    var disabled: Bool?
    var remainQuota: Flex
    var usedQuota: Flex
    var expiredTime: Flex
    var suffix: String?
    var keySuffix: String?
    var tail: String?
    var masked: String?

    private let fallbackID = UUID().uuidString

    var stableID: String {
        let prefix = sourceTag.map { "\($0)-" } ?? ""
        let idPart = rawID.isUnknown ? "" : rawID.display.trimmingCharacters(in: .whitespacesAndNewlines)
        if !idPart.isEmpty { return prefix + idPart }
        let namePart = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tailPart = [masked, keySuffix, suffix, tail].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty }) ?? ""
        let parts = [idPart, namePart, tailPart].filter { !$0.isEmpty }
        return parts.isEmpty ? fallbackID : prefix + parts.joined(separator: "-")
    }

    enum CodingKeys: String, CodingKey {
        case id, name, disabled, suffix, tail, masked
        case remainQuota = "remain_quota"
        case usedQuota = "used_quota"
        case expiredTime = "expired_time"
        case keySuffix = "key_suffix"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawID = Flex.decodeOrNone(c, .id)
        name = c.flexOpt(String.self, forKey: .name)
        disabled = c.flexOpt(Bool.self, forKey: .disabled)
        remainQuota = Flex.decodeOrNone(c, .remainQuota)
        usedQuota = Flex.decodeOrNone(c, .usedQuota)
        expiredTime = Flex.decodeOrNone(c, .expiredTime)
        suffix = c.flexOpt(String.self, forKey: .suffix)
        keySuffix = c.flexOpt(String.self, forKey: .keySuffix)
        tail = c.flexOpt(String.self, forKey: .tail)
        masked = c.flexOpt(String.self, forKey: .masked)
    }

    var tailDisplay: String {
        if let masked, !masked.isEmpty { return masked }
        if let s = [keySuffix, suffix, tail].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            return s.count <= 8 ? s : String(s.suffix(8))
        }
        return rawID.isUnknown ? "尾号未下发" : "ID #\(rawID.display)"
    }
}

struct KeysResponse: Decodable {
    var monitorTokens: [MonitorTokenRow]
    var externalKeys: [NewAPIKeyRow]
    var newapiTokens: [NewAPIKeyRow]
    var externalReadonly: Bool?
    var quotaReportPresent: Bool?
    var quotaReportKnown: Bool?
    var externalError: String?
    var newapiError: String?
    var note: String?

    enum CodingKeys: String, CodingKey {
        case monitorTokens = "monitor_tokens"
        case externalKeys = "external_keys"
        case newapiTokens = "newapi_tokens"
        case externalReadonly = "external_readonly"
        case quotaReportPresent = "quota_report_present"
        case quotaReportKnown = "quota_report_known"
        case externalError = "external_error"
        case newapiError = "newapi_error"
        case note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monitorTokens = c.flexOpt([MonitorTokenRow].self, forKey: .monitorTokens) ?? []
        externalKeys = (c.flexOpt([NewAPIKeyRow].self, forKey: .externalKeys) ?? []).map { row in
            var copy = row
            copy.sourceTag = "external"
            return copy
        }
        newapiTokens = (c.flexOpt([NewAPIKeyRow].self, forKey: .newapiTokens) ?? []).map { row in
            var copy = row
            copy.sourceTag = "newapi"
            return copy
        }
        externalReadonly = c.flexOpt(Bool.self, forKey: .externalReadonly)
        quotaReportPresent = c.flexOpt(Bool.self, forKey: .quotaReportPresent)
        quotaReportKnown = c.flexOpt(Bool.self, forKey: .quotaReportKnown)
        externalError = c.flexOpt(String.self, forKey: .externalError)
        newapiError = c.flexOpt(String.self, forKey: .newapiError)
        note = c.flexOpt(String.self, forKey: .note)
    }

    var externalRows: [NewAPIKeyRow] { externalKeys + newapiTokens }
    var externalErrorText: String? {
        func nonEmpty(_ raw: String?) -> String? {
            guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        return nonEmpty(externalError) ?? nonEmpty(newapiError)
    }
}

// MARK: 团队直聊

struct TeamMessage: Decodable, Identifiable {
    private var rawID: String?
    var id: String { rawID.flatMap { $0.isEmpty ? nil : $0 } ?? stableID }
    var ts: Int64?
    var from: String?
    var to: String?
    var text: String?
    var status: String?
    var inReplyTo: String?

    var stableID: String { rawID.flatMap { $0.isEmpty ? nil : $0 } ?? "\(ts ?? 0)-\(from ?? "")-\(text ?? "")" }

    enum CodingKeys: String, CodingKey {
        case id, ts, from, to, text, status
        case inReplyTo = "in_reply_to"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawID = c.flexOpt(String.self, forKey: .id)
        ts = c.flexOpt(Int64.self, forKey: .ts)
        from = c.flexOpt(String.self, forKey: .from)
        to = c.flexOpt(String.self, forKey: .to)
        text = c.flexOpt(String.self, forKey: .text)
        status = c.flexOpt(String.self, forKey: .status)
        inReplyTo = c.flexOpt(String.self, forKey: .inReplyTo)
    }
}

struct TeamMessagesResponse: Decodable {
    var messages: [TeamMessage]
    var count: Int?

    enum CodingKeys: String, CodingKey { case messages, count }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messages = c.flexOpt([TeamMessage].self, forKey: .messages) ?? []
        count = c.flexOpt(Int.self, forKey: .count)
    }
}

// MARK: 最高优先级

struct PriorityAllocation: Decodable, Identifiable {
    var member: String?
    var model: String?
    var provider: String?
    var subtask: String?
    var reason: String?
    var progress: Flex
    var quota: [String: Flex]
    var status: String?
    var note: String?

    fileprivate var ordinal: Int = 0
    fileprivate var baseID: String {
        let parts = [member, model, provider, subtask]
            .compactMap { value in value.flatMap { text in text.isEmpty ? nil : text } }
        return parts.isEmpty ? "allocation" : parts.joined(separator: "|")
    }
    var id: String { ordinal == 0 ? baseID : "\(baseID)#\(ordinal)" }

    enum CodingKeys: String, CodingKey {
        case member, model, provider, subtask, reason, progress, quota, status, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        member = c.flexOpt(String.self, forKey: .member)
        model = c.flexOpt(String.self, forKey: .model)
        provider = c.flexOpt(String.self, forKey: .provider)
        subtask = c.flexOpt(String.self, forKey: .subtask)
        reason = c.flexOpt(String.self, forKey: .reason)
        progress = Flex.decodeOrNone(c, .progress)
        quota = c.flexOpt([String: Flex].self, forKey: .quota) ?? [:]
        status = c.flexOpt(String.self, forKey: .status)
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct QuotaDelta: Decodable, Identifiable {
    var key: String
    var before: Flex
    var after: Flex
    var delta: Flex

    var id: String { key }

    init(key: String, before: Flex, after: Flex, delta: Flex) {
        self.key = key
        self.before = before
        self.after = after
        self.delta = delta
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        key = c.flexOpt(String.self, forKey: .key).flatMap { $0.isEmpty ? nil : $0 } ?? "unknown"
        before = Flex.decodeOrNone(c, .before)
        after = Flex.decodeOrNone(c, .after)
        delta = Flex.decodeOrNone(c, .delta)
    }

    private enum Keys: String, CodingKey { case key, before, after, delta }
}

struct PriorityMemberState: Decodable {
    var status: String?
    var subtask: String?
    var model: String?
    var reply: String?
    var doneTs: Int64?

    enum CodingKeys: String, CodingKey {
        case status, subtask, model, reply
        case doneTs = "done_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.flexOpt(String.self, forKey: .status)
        subtask = c.flexOpt(String.self, forKey: .subtask)
        model = c.flexOpt(String.self, forKey: .model)
        reply = c.flexOpt(String.self, forKey: .reply)
        doneTs = c.flexOpt(Int64.self, forKey: .doneTs)
    }
}

/// 后端的暂停/恢复清单既有字符串也有对象，统一解成可展示条目。
struct PriorityStateItem: Decodable, Identifiable {
    var kind: String?
    var itemId: String?
    var title: String?
    var note: String?
    var text: String?
    fileprivate var ordinal: Int = 0

    fileprivate var baseID: String {
        let kindPart = kind.flatMap { value in value.isEmpty ? nil : value }
        let identity = itemId.flatMap { value in value.isEmpty ? nil : value }
            ?? title.flatMap { value in value.isEmpty ? nil : value }
            ?? text.flatMap { value in value.isEmpty ? nil : value }
        let parts = [kindPart, identity].compactMap { value in value }
        return parts.isEmpty ? "state-item" : parts.joined(separator: "|")
    }

    var id: String { ordinal == 0 ? baseID : "\(baseID)#\(ordinal)" }

    var display: String {
        let label = [title, text, note, itemId]
            .compactMap { item in item?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { item in !item.isEmpty }) ?? "未命名条目"
        return label
    }

    enum CodingKeys: String, CodingKey { case kind, id, title, note, text }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(String.self) {
            kind = nil
            itemId = nil
            title = nil
            note = nil
            text = value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.flexOpt(String.self, forKey: .kind)
        itemId = c.flexOpt(String.self, forKey: .id)
        title = c.flexOpt(String.self, forKey: .title)
        note = c.flexOpt(String.self, forKey: .note)
        text = c.flexOpt(String.self, forKey: .text)
    }
}

struct PriorityTask: Decodable, Identifiable {
    var taskId: String?
    var title: String?
    var text: String?
    var existingTaskId: String?
    var status: String?
    var createdTs: Int64?
    var endedTs: Int64?
    var allocation: [PriorityAllocation]
    var progress: Flex
    var members: [String: PriorityMemberState]
    var quotaSnapshotTs: Int64?
    var quotaBefore: [String: Flex]
    var quotaReport: [QuotaDelta]
    var quotaReportPresent: Bool = false
    var quotaReportKnown: Bool = false
    var paused: [PriorityStateItem]
    var resumed: [PriorityStateItem]
    var result: String?

    var stableID: String { taskId.flatMap { $0.isEmpty ? nil : $0 } ?? "\(createdTs ?? 0)-\(title ?? "")" }
    var id: String { stableID }

    enum CodingKeys: String, CodingKey {
        case id, title, text, status, allocation, progress, members, paused, resumed, result
        case existingTaskId = "existing_task_id"
        case createdTs = "created_ts"
        case endedTs = "ended_ts"
        case quotaSnapshotTs = "quota_snapshot_ts"
        case quotaBefore = "quota_before"
        case quotaReport = "quota_report"
        case quotaReportPresent = "quota_report_present"
        case quotaReportKnown = "quota_report_known"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taskId = c.flexOpt(String.self, forKey: .id)
            ?? c.flexOpt(Int64.self, forKey: .id).map { value in String(value) }
        title = c.flexOpt(String.self, forKey: .title)
        text = c.flexOpt(String.self, forKey: .text)
        existingTaskId = c.flexOpt(String.self, forKey: .existingTaskId)
            ?? c.flexOpt(Int64.self, forKey: .existingTaskId).map { value in String(value) }
        status = c.flexOpt(String.self, forKey: .status)
        createdTs = c.flexOpt(Int64.self, forKey: .createdTs)
        endedTs = c.flexOpt(Int64.self, forKey: .endedTs)
        let allocationItems = c.flexOpt([PriorityAllocation].self, forKey: .allocation) ?? []
        var allocationSeen: [String: Int] = [:]
        allocation = allocationItems.map { item in
            var copy = item
            let base = copy.baseID
            let count = allocationSeen[base, default: 0]
            copy.ordinal = count
            allocationSeen[base] = count + 1
            return copy
        }
        progress = Flex.decodeOrNone(c, .progress)
        members = c.flexOpt([String: PriorityMemberState].self, forKey: .members) ?? [:]
        quotaSnapshotTs = c.flexOpt(Int64.self, forKey: .quotaSnapshotTs)
        quotaBefore = c.flexOpt([String: Flex].self, forKey: .quotaBefore) ?? [:]
        let reportPresent = c.contains(.quotaReport)
        if let arrayReport = c.flexOpt([QuotaDelta].self, forKey: .quotaReport) {
            quotaReport = arrayReport.sorted { a, b in a.key < b.key }
            quotaReportKnown = true
        } else if let envelopeReport = c.flexOpt(QuotaReportEnvelope.self, forKey: .quotaReport) {
            quotaReport = envelopeReport.entries.map { key, value in
                QuotaDelta(key: key, before: value.before, after: value.after, delta: value.delta)
            }.sorted { a, b in a.key < b.key }
            quotaReportKnown = true
        } else if let dictReport = c.flexOpt([String: QuotaDelta].self, forKey: .quotaReport) {
            quotaReport = dictReport.map { key, value in
                QuotaDelta(key: key, before: value.before, after: value.after, delta: value.delta)
            }.sorted { a, b in a.key < b.key }
            quotaReportKnown = true
        } else {
            quotaReport = []
            quotaReportKnown = false
        }
        quotaReportPresent = c.flexOpt(Bool.self, forKey: .quotaReportPresent) ?? reportPresent
        quotaReportKnown = c.flexOpt(Bool.self, forKey: .quotaReportKnown) ?? quotaReportKnown
        func assignStateOrdinals(_ items: [PriorityStateItem]) -> [PriorityStateItem] {
            var seen: [String: Int] = [:]
            return items.map { item in
                var copy = item
                let base = copy.baseID
                let count = seen[base, default: 0]
                copy.ordinal = count
                seen[base] = count + 1
                return copy
            }
        }
        paused = assignStateOrdinals(c.flexOpt([PriorityStateItem].self, forKey: .paused) ?? [])
        resumed = assignStateOrdinals(c.flexOpt([PriorityStateItem].self, forKey: .resumed) ?? [])
        result = c.flexOpt(String.self, forKey: .result)
    }

    var isRunning: Bool { (status ?? "").lowercased() == "running" }
    var isFinished: Bool {
        let s = (status ?? "").lowercased()
        return ["completed", "success", "succeeded", "failed", "error", "cancelled", "canceled", "done", "finished", "stopped"].contains(s)
    }
}

private struct QuotaReportEnvelope: Decodable {
    var entries: [String: QuotaDelta]

    enum CodingKeys: String, CodingKey { case entries }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = try c.decode([String: QuotaDelta].self, forKey: .entries)
    }
}

struct RebootStatus: Decodable {
    var state: String?
    var updatedTs: Int64?
    var actor: String?
    var cooldownRemainingS: Flex
    var cooldownS: Flex
    var enabled: Bool?
    var simulateDefault: Bool?
    var networkScope: String?
    var note: String?

    enum CodingKeys: String, CodingKey {
        case state, actor, enabled, note
        case updatedTs = "updated_ts"
        case cooldownRemainingS = "cooldown_remaining_s"
        case cooldownS = "cooldown_s"
        case simulateDefault = "simulate_default"
        case networkScope = "network_scope"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = c.flexOpt(String.self, forKey: .state)
        updatedTs = c.flexOpt(Int64.self, forKey: .updatedTs)
        actor = c.flexOpt(String.self, forKey: .actor)
        cooldownRemainingS = Flex.decodeOrNone(c, .cooldownRemainingS)
        cooldownS = Flex.decodeOrNone(c, .cooldownS)
        enabled = c.flexOpt(Bool.self, forKey: .enabled)
        simulateDefault = c.flexOpt(Bool.self, forKey: .simulateDefault)
        networkScope = c.flexOpt(String.self, forKey: .networkScope)
        note = c.flexOpt(String.self, forKey: .note)
    }
}

struct PriorityResponse: Decodable {
    var tasks: [PriorityTask]

    enum CodingKeys: String, CodingKey { case tasks }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tasks = c.flexOpt([PriorityTask].self, forKey: .tasks) ?? []
    }

    var activeTask: PriorityTask? {
        tasks.first(where: { $0.isRunning })
    }
}

// MARK: 合作图

struct CooperationNode: Decodable, Identifiable {
    var name: String?
    var role: String?
    fileprivate var ordinal: Int = 0

    fileprivate var baseID: String {
        let namePart = name.flatMap { value in value.isEmpty ? nil : value }
        let rolePart = role.flatMap { value in value.isEmpty ? nil : value }
        return namePart ?? rolePart ?? "node"
    }

    var id: String { ordinal == 0 ? baseID : "\(baseID)#\(ordinal)" }

    enum CodingKeys: String, CodingKey { case name, role }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.flexOpt(String.self, forKey: .name)
        role = c.flexOpt(String.self, forKey: .role)
    }
}

struct CooperationEdge: Decodable, Identifiable {
    var from: String?
    var to: String?
    var kind: String?
    var task: String?
    var ts: Int64?

    fileprivate var ordinal: Int = 0
    fileprivate var baseID: String { "\(from ?? "")-\(to ?? "")-\(kind ?? "")-\(task ?? "")-\(ts ?? 0)" }
    var id: String { ordinal == 0 ? baseID : "\(baseID)#\(ordinal)" }

    enum CodingKeys: String, CodingKey { case from, to, kind, task, ts }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        from = c.flexOpt(String.self, forKey: .from)
        to = c.flexOpt(String.self, forKey: .to)
        kind = c.flexOpt(String.self, forKey: .kind)
        task = c.flexOpt(String.self, forKey: .task)
        ts = c.flexOpt(Int64.self, forKey: .ts)
    }

    var humanKind: String {
        switch (kind ?? "").lowercased() {
        case "assigns", "assign", "assigned": return "分配"
        case "collaborates", "collaborate", "coop": return "共同协作"
        case "reviews", "review", "accepts", "acceptance": return "审查验收"
        case "reports", "report": return "汇报"
        case "watches", "watch", "progress": return "盯进度"
        default: return kind.flatMap { $0.isEmpty ? nil : $0 } ?? "关系"
        }
    }

    var isBidirectional: Bool {
        ["collaborates", "collaborate", "coop"].contains((kind ?? "").lowercased())
    }
}

struct Cooperation: Decodable {
    var edges: [CooperationEdge]
    var nodes: [CooperationNode]

    enum CodingKeys: String, CodingKey { case edges, nodes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let edgeItems = c.flexOpt([CooperationEdge].self, forKey: .edges) ?? []
        var edgeSeen: [String: Int] = [:]
        edges = edgeItems.map { item in
            var copy = item
            let base = copy.baseID
            let count = edgeSeen[base, default: 0]
            copy.ordinal = count
            edgeSeen[base] = count + 1
            return copy
        }
        let nodeItems = c.flexOpt([CooperationNode].self, forKey: .nodes) ?? []
        var nodeSeen: [String: Int] = [:]
        nodes = nodeItems.map { item in
            var copy = item
            let base = copy.baseID
            let count = nodeSeen[base, default: 0]
            copy.ordinal = count
            nodeSeen[base] = count + 1
            return copy
        }
    }
}

// MARK: 24h 批量曲线

struct HistoryBatchResponse: Decodable {
    var range: String?
    var bucketSeconds: Int?
    var requestedStartTs: Int64?
    var requestedEndTs: Int64?
    var series: [String: [HistoryPoint]]
    var seriesMeta: [String: HistorySeriesMeta]
    var coverage: HistoryCoverage?
    var interpolated: Bool?
    var generatedTs: Int64?

    enum CodingKeys: String, CodingKey {
        case range, series, coverage, interpolated
        case bucketSeconds = "bucket_seconds"
        case requestedStartTs = "requested_start_ts"
        case requestedEndTs = "requested_end_ts"
        case seriesMeta = "series_meta"
        case generatedTs = "generated_ts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        range = c.flexOpt(String.self, forKey: .range)
        bucketSeconds = c.flexOpt(Int.self, forKey: .bucketSeconds)
        requestedStartTs = c.flexOpt(Int64.self, forKey: .requestedStartTs)
        requestedEndTs = c.flexOpt(Int64.self, forKey: .requestedEndTs)
        series = (c.flexOpt([String: [HistoryPoint]].self, forKey: .series) ?? [:]).mapValues { $0.filter { $0.ts > 0 } }
        seriesMeta = c.flexOpt([String: HistorySeriesMeta].self, forKey: .seriesMeta) ?? [:]
        coverage = c.flexOpt(HistoryCoverage.self, forKey: .coverage)
        interpolated = c.flexOpt(Bool.self, forKey: .interpolated)
        generatedTs = (try? c.decodeIfPresent(Int64.self, forKey: .generatedTs)) ?? (try? c.decodeIfPresent(String.self, forKey: .generatedTs)).flatMap { Int64($0) }
    }
}

struct HistorySeriesMeta: Decodable {
    var unit: String?
    var buckets: Flex
    var bucketsWithData: Flex
    var points: Flex
    var gaps: [HistoryGap]

    enum CodingKeys: String, CodingKey {
        case unit, buckets, points, gaps
        case bucketsWithData = "buckets_with_data"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = c.flexOpt(String.self, forKey: .unit)
        buckets = Flex.decodeOrNone(c, .buckets)
        bucketsWithData = Flex.decodeOrNone(c, .bucketsWithData)
        points = Flex.decodeOrNone(c, .points)
        gaps = c.flexOpt([HistoryGap].self, forKey: .gaps) ?? []
    }
}

struct HistoryGap: Decodable, Identifiable {
    var startTs: Int64?
    var endTs: Int64?
    var missingBuckets: Flex

    var id: String { "\(startTs ?? 0)-\(endTs ?? 0)" }

    enum CodingKeys: String, CodingKey {
        case startTs = "start_ts"
        case endTs = "end_ts"
        case missingBuckets = "missing_buckets"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startTs = c.flexOpt(Int64.self, forKey: .startTs)
        endTs = c.flexOpt(Int64.self, forKey: .endTs)
        missingBuckets = Flex.decodeOrNone(c, .missingBuckets)
    }
}

struct HistoryCoverage: Decodable {
    var sampleIntervalS: Flex
    var retentionDays: Flex
    var sampleCount: Flex
    var actualStartTs: Int64?
    var actualEndTs: Int64?
    var coveredSeconds: Flex
    var requestedSeconds: Flex
    var partial: Bool?
    var empty: Bool?
    var stale: Bool?
    var ageS: Flex

    enum CodingKeys: String, CodingKey {
        case partial, empty, stale
        case sampleIntervalS = "sample_interval_s"
        case retentionDays = "retention_days"
        case sampleCount = "sample_count"
        case actualStartTs = "actual_start_ts"
        case actualEndTs = "actual_end_ts"
        case coveredSeconds = "covered_seconds"
        case requestedSeconds = "requested_seconds"
        case ageS = "age_s"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sampleIntervalS = Flex.decodeOrNone(c, .sampleIntervalS)
        retentionDays = Flex.decodeOrNone(c, .retentionDays)
        sampleCount = Flex.decodeOrNone(c, .sampleCount)
        actualStartTs = c.flexOpt(Int64.self, forKey: .actualStartTs)
        actualEndTs = c.flexOpt(Int64.self, forKey: .actualEndTs)
        coveredSeconds = Flex.decodeOrNone(c, .coveredSeconds)
        requestedSeconds = Flex.decodeOrNone(c, .requestedSeconds)
        partial = c.flexOpt(Bool.self, forKey: .partial)
        empty = c.flexOpt(Bool.self, forKey: .empty)
        stale = c.flexOpt(Bool.self, forKey: .stale)
        ageS = Flex.decodeOrNone(c, .ageS)
    }
}
