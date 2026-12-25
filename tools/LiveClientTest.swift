import Foundation

// 联调自检：用真实的 APIClient 打真实后端，验证网络层 + 解码 + 错误映射。
// token 从服务器 tokens.json 读，不打印、不落盘。
//
// 用法（在仓库根目录）：
//   swiftc Monitor/Models/Models.swift Monitor/Networking/APIClient.swift \
//          Monitor/Support/Formatters.swift tools/LiveClientTest.swift -o /tmp/live
//   /tmp/live http://127.0.0.1:8420 ~/server-monitor/tokens.json

var failures = 0
var checks = 0

func check(_ ok: Bool, _ label: String, _ detail: String = "") {
    checks += 1
    if ok { print("  ✓ \(label)") } else { failures += 1; print("  ✗ \(label) \(detail)") }
}

let args = CommandLine.arguments
let base = args.count > 1 ? args[1] : "http://127.0.0.1:8420"
let tokensPath = args.count > 2 ? args[2] : "\(NSHomeDirectory())/server-monitor/tokens.json"

func loadToken(_ path: String) -> String? {
    guard let data = FileManager.default.contents(atPath: path),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let tokens = obj["tokens"] as? [String: Any] else { return nil }
    // 优先 ios 客户端 token；退而用 web 做联调
    for key in ["ios", "web"] {
        if let entry = tokens[key] as? [String: Any], let t = entry["token"] as? String {
            return t
        }
        if let t = tokens[key] as? String { return t }
    }
    return nil
}

guard let token = loadToken(tokensPath) else {
    print("读不到 token（\(tokensPath)），跳过联调")
    exit(0)
}

let client = APIClient()
guard let url = ServerConfig.normalize(base) else {
    print("地址无效 \(base)")
    exit(1)
}
let config = ServerConfig(baseURLString: url.absoluteString, token: token)

print("== 免鉴权探针 ==")
var serverVersion: String?
do {
    let h = try await client.health(baseURL: url)
    serverVersion = h.version
    check(h.ok == true, "health.ok")
    check(h.service == nil || h.service == "server-monitor", "health.service 可选", "got \(h.service ?? "nil")")
} catch {
    check(false, "health 请求", "\(error)")
}

print("\n== 带 token 的只读接口 ==")
do {
    let s = try await client.summary(config: config)
    check(s.status != nil, "summary.status", "\(s.status ?? "nil")")
    check(!s.reasons.isEmpty, "summary.reasons")
    check(s.vitals?.cpuPct.double != nil, "summary.vitals.cpu_pct")
    check(!s.services.isEmpty, "summary.services")
    check(s.deeptutor?.overall != nil, "summary.deeptutor.overall")
    print("    状态=\(s.status ?? "?") 原因=\(s.reasons.joined(separator: "; "))")
    check(s.selfInfo?.version == serverVersion, "summary.self.version 与 health 一致")
    check(s.vitals?.diskPctDisplay.int != nil, "disk_pct_display 是整数", s.vitals?.diskPctDisplay.display ?? "nil")
    check(s.company != nil, "summary.company 可解码")
    print("    磁盘 display=\(s.vitals?.diskPctDisplay.display ?? "—")% 精确=\(s.vitals?.diskPct.display ?? "—")")
    print("    公司数据年龄=\(s.company?.dataAgeS.display ?? "—")s 活跃=\(s.company?.employeesWorking ?? "—")")
    print("    CPU=\(Fmt.pct(s.vitals?.cpuPct ?? Flex.none)) 内存=\(Fmt.pct(s.vitals?.memPct ?? Flex.none)) 磁盘=\(Fmt.pct(s.vitals?.diskPct ?? Flex.none))")
} catch {
    check(false, "summary 请求", "\(error)")
}

do {
    let svc = try await client.services(config: config)
    check(svc.items.count >= 4, "services.items", "\(svc.items.count)")
    check(!svc.health.isEmpty, "services.health")
} catch { check(false, "services 请求", "\(error)") }

do {
    let h = try await client.history(config: config, metric: .cpu, range: .h1)
    check(!h.points.isEmpty, "history(cpu,1h).points", "\(h.points.count)")
    check(h.points.count <= 500, "history 点数 ≤500", "\(h.points.count)")
    let n = try await client.history(config: config, metric: .net, range: .h6)
    check(!n.points.isEmpty, "history(net,6h).points", "\(n.points.count)")
} catch { check(false, "history 请求", "\(error)") }

do {
    let l = try await client.logs(config: config, limit: 20)
    check(!l.items.isEmpty, "logs.items", "\(l.items.count)")
    check(l.items.contains { $0.isAlert }, "logs 含 alert 类型")
    check(l.items.contains { $0.isCompany }, "logs 含公司事件")
    if l.items.contains(where: { $0.isCleanup }) {
        check(l.items.filter { $0.isCleanup }.allSatisfy { $0.isCompany }, "清理事件归入公司事件")
    }
    if let last = l.items.first?.ts {
        print("    最后一条 \(Fmt.clock(last)) · 来源 \(l.items.first?.source ?? "?") · 已合并 \(l.deduped.display) 条")
    }
} catch { check(false, "logs 请求", "\(error)") }

do {
    for src in [LogSource.company, .cleanup, .alerts, .system] {
        let l = try await client.logs(config: config, limit: 20, source: src)
        check(l.source == src.rawValue, "logs?source=\(src.rawValue) 生效", l.source ?? "nil")
        let ok = src == .cleanup ? l.items.allSatisfy { $0.isCleanup }
            : (src == .alerts ? l.items.allSatisfy { $0.isAlert }
               : (src == .company ? l.items.allSatisfy { $0.isCompany }
                  : l.items.allSatisfy { !$0.isAlert && !$0.isCompany }))
        check(ok, "logs?source=\(src.rawValue) 过滤正确", "\(l.items.count) 条")
    }
} catch { check(false, "logs 来源筛选", "\(error)") }

do {
    let llm = try await client.llm(config: config)
    check(!llm.providers.isEmpty, "llm.providers", "\(llm.providers.count)")
} catch { check(false, "llm 请求", "\(error)") }

do {
    let p = try await client.providers(config: config)
    check(!p.providers.isEmpty, "providers", "\(p.providers.count)")
    if p.providers.contains(where: { $0.isChannel }) {
        check(true, "providers 含渠道（可选）")
    }
} catch { check(false, "providers 请求", "\(error)") }

do {
    let c = try await client.company(config: config)
    check(!c.employees.isEmpty, "company.employees", "\(c.employees.count)")
    check(c.ageSeconds != nil, "company.data_age_s", "\(c.ageSeconds ?? -1)")
    check(c.employees.count >= 6, "company.employees ≥6", "\(c.employees.count)")
    let teamNames = Set(c.employees.compactMap { $0.name })
    let required = Set(["Selene", "Rhea", "Vega", "Atlas", "Nova", "Lyra"])
    check(required.isSubset(of: teamNames), "团队六人齐全", teamNames.sorted().joined(separator: ","))
    if let age = c.ageSeconds { print("    公司数据年龄=\(age)s（仅展示，不强制新鲜）") }
    if let sources = c.sources { print("    团队数据源=\(sources.readableList.joined(separator: ","))") }
    if let coop = c.cooperation {
        check(coop.nodes.count >= 6, "cooperation.nodes ≥6", "\(coop.nodes.count)")
        check(coop.edges.allSatisfy { $0.from != nil && $0.to != nil }, "cooperation.edges 方向完整", "\(coop.edges.count) 条")
    } else {
        check(false, "cooperation 可解码")
    }
    for e in c.employees {
        print("    \(e.name ?? "?") · \(e.status ?? "?") · active=\(e.activeSessions.display) · 最近活动 \(Fmt.clock(e.lastActivityTs.int.map(Int64.init))) · 产出 \(e.outputs.count)/\(e.outputsTotal.display)")
        print("      想法：\(e.idea?.display ?? "无")")
        check(e.outputs.allSatisfy { $0.kindLabel != nil }, "\(e.name ?? "?") 产出带类型")
    }
    if let cleanup = c.events.first(where: { $0.isCleanup }) {
        check(cleanup.processBypass == true, "清理事件标 process_bypass")
        check(cleanup.backfilled == true, "清理事件标 backfilled")
        print("    清理：\(cleanup.title ?? "") · \(cleanup.actor ?? "") · 证据 \(cleanup.evidence.count) 条")
    } else {
        print("    清理补录事件未下发（可选）")
    }
} catch { check(false, "company 请求", "\(error)") }

print("\n== v2.2 只读管理面 ==")
do {
    let svc = try await client.services(config: config)
    check(svc.registry != nil, "services.registry 可解码")
    check(svc.registry?.policy?.writeGatewayEnabled != nil, "registry.policy.write_gateway_enabled 可解码")
    check(svc.items.allSatisfy { !$0.id.isEmpty }, "services.items 都有稳定 id")
    check(svc.items.contains { !$0.ops.isEmpty }, "services.items 含 ops 声明")
    check(svc.unregistered.allSatisfy { $0.ops.isEmpty }, "未登记服务只读")
} catch { check(false, "v2.2 services", "\(error)") }

do {
    let data = try await client.interfaces(config: config)
    check(!data.interfaces.isEmpty, "interfaces.items", "\(data.interfaces.count)")
    check(data.bark != nil, "interfaces.bark 可解码")
    check(data.secrets != nil, "interfaces.secrets 掩码可解码")
} catch { check(false, "interfaces 请求", "\(error)") }

do {
    let data = try await client.timers(config: config)
    check(!data.timers.isEmpty, "timers.items", "\(data.timers.count)")
    check(!data.cron.isEmpty, "timers.cron", "\(data.cron.count)")
    check(data.writeEnabled != nil, "timers.write_enabled 可解码")
} catch { check(false, "timers 请求", "\(error)") }

do {
    let data = try await client.keys(config: config)
    check(!data.monitorTokens.isEmpty, "keys.monitor_tokens", "\(data.monitorTokens.count)")
    check(data.monitorTokens.allSatisfy { !$0.tailDisplay.isEmpty }, "客户端 Token 有掩码尾号")
    check(data.externalReadonly == true, "外部 Key 只读声明")
    print("    客户端 Token=\(data.monitorTokens.count) 外部 Key=\(data.externalRows.count)")
} catch { check(false, "keys 请求", "\(error)") }

do {
    let data = try await client.priority(config: config)
    check(!data.tasks.isEmpty, "priority.tasks", "\(data.tasks.count)")
    if let task = data.activeTask ?? data.tasks.first {
        check(task.allocation.allSatisfy { $0.member != nil }, "priority.allocation 成员完整")
        check(!task.quotaBefore.isEmpty || task.quotaSnapshotTs != nil, "priority 额度快照可解码")
        if !task.members.isEmpty {
            check(task.members.values.contains { !($0.reply ?? "").isEmpty }, "priority.members 回复可解码")
        }
        check(task.paused.allSatisfy { !$0.display.isEmpty }, "priority.paused 混合结构可解码")
        check(task.resumed.allSatisfy { !$0.display.isEmpty }, "priority.resumed 混合结构可解码")
        print("    任务=\(task.title ?? "?") 状态=\(task.status ?? "?") 进度=\(task.progress.display)")
    }
} catch { check(false, "priority 请求", "\(error)") }

do {
    let data = try await client.teamMessages(config: config)
    check(data.count != nil, "team.messages.count 可解码")
    check(data.messages.allSatisfy { $0.status != nil || $0.text != nil }, "team.messages 条目可解码")
} catch { check(false, "team messages 请求", "\(error)") }

do {
    let data = try await client.historyBatch24h(config: config)
    let keys = ["cpu", "mem", "disk", "swap"]
    check(keys.allSatisfy { data.series[$0] != nil }, "24h 四指标齐全", data.series.keys.sorted().joined(separator: ","))
    let points = data.series.values.flatMap { $0 }
    check(points.count > 0, "24h 有点位", "\(points.count)")
    check(data.interpolated == false, "24h 不插值")
    check(data.coverage != nil, "24h coverage 可解码")
    check(points.contains { $0.value == nil } || data.coverage?.partial != true, "24h 缺口以 nil 表示")
} catch { check(false, "history batch 请求", "\(error)") }

do {
    let v = try await client.version(config: config, current: "1.1.0")
    check(v.latest?.latestVersion != nil, "version.latest", v.latest?.latestVersion ?? "nil")
    check(v.updateAvailable != nil, "version.update_available 可解码", "\(v.updateAvailable.map(String.init) ?? "nil")")
    check(v.serverVersion == serverVersion, "version.server_version 与 health 一致")
} catch { check(false, "version 请求", "\(error)") }

print("\n== 校验连通性（设置页同一条路径）==")
do {
    let v = try await client.validate(baseURL: url, token: token)
    check(v.reachable && v.authorized, "validate 通过")
    check(v.latencyMs >= 0, "validate 耗时", "\(v.latencyMs)ms")
    check(v.version == serverVersion, "版本一致", "\(v.version ?? "nil") vs \(serverVersion ?? "nil")")
    print("    \(v.version.map { "v\($0)" } ?? "?") · \(v.latencyMs)ms · 整体 \(v.status ?? "?")")
} catch { check(false, "validate", "\(error)") }

print("\n== 错误路径 ==")

do {
    let bad = ServerConfig(baseURLString: url.absoluteString, token: "x")
    _ = try await client.summary(config: bad)
    check(false, "错误 token 应当 401")
} catch let e as APIError {
    check(e.isAuthError, "错误 token → 401", "got \(e.message)")
    check(!e.hint.isEmpty, "401 有可读提示")
} catch { check(false, "错误 token", "\(error)") }

do {
    // 404 路径：基址后面拼一个不存在的端点
    let probe = APIClient()
    let bad = ServerConfig(baseURLString: "http://127.0.0.1:9", token: token)
    _ = try await probe.summary(config: bad)
    check(false, "不可达端口应当报错")
} catch let e as APIError {
    check(e == .timeout || { if case .offline = e { return true }; return false }(),
          "端口不通 → 断网/超时", "got \(e.message)")
    check(!e.hint.isEmpty, "断网有可读提示", e.hint)
} catch { check(false, "不可达端口", "\(error)") }

do {
    _ = try await client.summary(config: ServerConfig(baseURLString: "not a url ", token: token))
    check(false, "非法地址应当报错")
} catch let e as APIError {
    if case .invalidServerURL = e { check(true, "非法地址 → invalidServerURL") }
    else { check(false, "非法地址", "got \(e.message)") }
} catch { check(false, "非法地址", "\(error)") }

print("\n==================================")
print(failures == 0 ? "联调全部通过：\(checks) 项" : "失败 \(failures) / \(checks) 项")
exit(failures == 0 ? 0 : 1)
