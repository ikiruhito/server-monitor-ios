import Foundation

// 解码自检：用真实后端响应（tools/fixtures/*.json）+ 构造的退化响应，
// 验证所有模型都能解出来，且「unknown / null / 字段缺失」不会炸整页。
//
// 本文件不参与 app 构建（只在 tools/ 下，由 tools/run_selftest.sh 调用）。
// 因为用到顶层语句，运行时会被复制成临时目录下的 main.swift 再编译。

var failures = 0
var checks = 0

func check(_ condition: Bool, _ label: String, _ detail: String = "") {
    checks += 1
    if condition {
        print("  ✓ \(label)")
    } else {
        failures += 1
        print("  ✗ \(label) \(detail)")
    }
}

func load(_ name: String) -> Data {
    let path = "tools/fixtures/\(name).json"
    guard let data = FileManager.default.contents(atPath: path) else {
        print("  ✗ 读不到 fixture \(path)")
        failures += 1
        return Data("{}".utf8)
    }
    return data
}

func decode<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
    do {
        return try JSONDecoder().decode(type, from: load(name))
    } catch {
        print("  ✗ 解码 \(name) 失败：\(error)")
        failures += 1
        return nil
    }
}

print("== 真实响应解码 ==")

if let s = decode(Summary.self, "summary") {
    check(s.status == "green" || s.status == "yellow" || s.status == "red", "summary.status", "got \(s.status ?? "nil")")
    check(!s.reasons.isEmpty, "summary.reasons 非空")
    check(s.selfInfo != nil, "summary.self 解出")
    check(s.selfInfo?.version == "1.1.0", "summary.self.version 是 1.1.0", s.selfInfo?.version ?? "nil")
    check(s.vitals?.diskPctDisplay.int != nil, "vitals.disk_pct_display 是整数")
    check(s.company != nil, "summary.company 存在（公司数据新鲜度）")
    check(s.quietHours?.neverSilenced.isEmpty == false, "quiet_hours.never_silenced 来自后端")
    check(s.policy?.neverSilenced.contains("mem_low") == false, "mem_low 不在不可静默名单")
    check(s.policy?.silencedKinds.contains { $0.kind == "mem_low" } == true, "mem_low 在可静默名单")
    check(s.deeptutor != nil, "summary.deeptutor")
    check(s.deeptutor?.overall == "ok", "deeptutor.overall", "got \(s.deeptutor?.overall ?? "nil")")
    check(s.deeptutor?.frontend?.ok == true, "deeptutor.frontend.ok")
    check(s.deeptutor?.frontend?.latencyMs.double != nil, "deeptutor.frontend.latency_ms 是数字")
    check(s.vitals != nil, "summary.vitals")
    check((s.vitals?.cpuPct.double ?? -1) >= 0, "vitals.cpu_pct")
    check((s.vitals?.memPct.double ?? -1) >= 0, "vitals.mem_pct")
    check((s.vitals?.diskPct.double ?? -1) >= 0, "vitals.disk_pct")
    check(s.vitals?.memAvailablePct.double != nil, "vitals.mem_available_pct")
    check(s.vitals?.uptimeS.double != nil, "vitals.uptime_s")
    check(s.services.count >= 4, "summary.services 数量", "got \(s.services.count)")
    check(s.services.contains { $0.core == true }, "有 core 服务")
    check(s.services.first?.isOK == true, "首个服务 isOK")
    check(s.alerts != nil, "summary.alerts")
    check(s.alerts?.pushed24h.isUnknown == false || s.alerts?.pushed24h.isUnknown == true, "alerts.pushed_24h 可解")
    check(s.llm != nil, "summary.llm")
    check(s.quietHours?.start != nil, "quiet_hours.start")
}

if let svc = decode(ServicesResponse.self, "services") {
    check(svc.items.count >= 4, "services.items", "got \(svc.items.count)")
    check(!svc.health.isEmpty, "services.health", "got \(svc.health.count)")
    check(svc.health["deeptutor_frontend"]?.ok == true, "health.deeptutor_frontend.ok")
    check(svc.health["deeptutor_backend"]?.statusCode.double != nil, "health 状态码")
}

if let llm = decode(LLMResponse.self, "llm") {
    check(llm.providers.count >= 3, "llm.providers", "got \(llm.providers.count)")
    check(llm.readable == true, "llm.readable")
    check(llm.providers.first?.callsToday.isUnknown == true, "过期统计下 calls_today 是 unknown")
    check(llm.providers.first?.callsInFile.double != nil, "calls_in_file 仍保留")
    check(llm.providers.first?.callsToday.display == "—", "过期统计显示破折号")
    check(llm.providers.contains { $0.limitReq.double != nil }, "至少一个 provider 有 limit_req")
    check(llm.providers.first?.errorRate.isUnknown == true, "error_rate 为 unknown 时标 isUnknown")
}

if let pv = decode(ProvidersResponse.self, "api_providers") {
    check(pv.providers.count >= 4, "providers 数量", "got \(pv.providers.count)")
    check(pv.providers.contains { $0.isChannel }, "含 newapi_channel")
    check(pv.providers.contains { !$0.isChannel }, "含 fallback_provider")
    check(pv.newAPIReadable == true, "sources.newapi_db.readable")
    let zhipu = pv.providers.first { $0.idKey == "zhipu" }
    check(zhipu?.callsToday.isUnknown == true, "zhipu.calls_today 是 unknown 字符串")
    let ch = pv.providers.first { $0.isChannel }
    check(ch?.usedQuota.double != nil, "channel.used_quota 是数字")
}

if let co = decode(CompanyResponse.self, "company") {
    check(co.available == true, "company.available")
    check(!co.employees.isEmpty, "company.employees")
    check(co.employees.first?.outputs.isEmpty == false, "employee.outputs")
    check(co.summary?.totalSessions.double != nil, "company.summary.total_sessions")
    check(co.employees.first?.lastActivityTs.double != nil, "employee.last_activity_ts")
    // v1.1
    check(co.dataAgeS.int != nil, "company.data_age_s")
    check(co.sources?.ccam == true, "company.sources.ccam")
    check(co.isStale == false, "company 新鲜时不标 stale")
    check(co.summary?.scope != nil, "company.summary.scope 口径")
    check(co.employees.first?.lastActivitySource != nil, "employee.last_activity_source")
    check(co.employees.first?.outputs.first?.kindLabel != nil, "output.kind_label")
    check(co.employees.first?.outputs.first?.path != nil, "output.path")
    check(co.events.contains { $0.isCleanup }, "company.events 含清理事件")
    let cleanup = co.events.first { $0.isCleanup }
    check(cleanup?.processBypass == true, "cleanup.process_bypass")
    check(cleanup?.backfilled == true, "cleanup.backfilled")
    check(cleanup?.evidence.isEmpty == false, "cleanup.evidence 非空")
    check(co.employees.contains { $0.idea != nil }, "employee.idea 存在")
}

if let ver = decode(VersionResponse.self, "version") {
    check(ver.latest?.latestVersion != nil, "version.latest.latest_version")
    check(ver.latest?.ipa != nil, "version.latest.ipa")
    check(ver.updateAvailable == false, "1.1 对 1.1 无更新")
}

if let h = decode(HistorySeries.self, "history_cpu") {
    check(!h.points.isEmpty, "history_cpu.points", "got \(h.points.count)")
    check(h.points.first?.value != nil, "history_cpu 点有 value")
    check(h.bucketSeconds != nil, "history.bucket_seconds")
}

if let hn = decode(HistorySeries.self, "history_net") {
    check(!hn.points.isEmpty, "history_net.points", "got \(hn.points.count)")
    check(hn.points.first?.rx != nil, "history_net 点有 rx")
    check(hn.points.first?.tx != nil, "history_net 点有 tx")
}

if let lg = decode(LogsResponse.self, "logs") {
    check(!lg.items.isEmpty, "logs.items", "got \(lg.items.count)")
    check(lg.items.contains { $0.isAlert }, "logs 含 alert")
    check(lg.items.contains { !$0.isAlert }, "logs 含 event")
    let alert = lg.items.first { $0.isAlert }
    check(alert?.pushed.bool != nil, "log.pushed 可转 bool")
    check(alert?.symbol.isEmpty == false, "log.symbol 有值")
}

if let hl = decode(HealthResponse.self, "health") {
    check(hl.ok == true, "health.ok")
    check(hl.version == "1.1.0", "health.version 是 1.1.0", hl.version ?? "nil")
}

print("\n== 退化响应（后端读不到数据 / 字段缺失）==")

let degradedSummary = """
{"generated_ts":1,"status":"yellow","reasons":["DeepTutor 探活数据缺失"],
 "self":{"last_sample_ts":null,"sample_age_s":null,"stale":true,"version":"1.1.0"},
 "deeptutor":{"overall":"unknown","frontend":{"status":"unknown"},"backend":{"status":"unknown"}},
 "vitals":{"ts":1,"cpu_pct":null,"mem_total_mb":"unknown","swap_pct":0,"disk_pct":"unknown"},
 "services":[],"alerts":{"active":[],"recent":[],"pushed_24h":null,"silenced_24h":null},
 "llm":{"summary":"unknown","providers":[],"stats_date":"unknown","stale":"unknown"},
 "quiet_hours":{"in_quiet":false,"in_maintenance":false,"start":23,"end":6}}
""".data(using: .utf8)!

do {
    let s = try JSONDecoder().decode(Summary.self, from: degradedSummary)
    check(s.deeptutor?.overall == "unknown", "deeptutor=unknown 能解（不带 ok 字段）")
    check(s.deeptutor?.frontend == nil || s.deeptutor?.frontend?.ok == nil, "frontend 只有 status 字段时不炸")
    check(s.vitals?.cpuPct.double == nil, "cpu_pct=null 变 nil")
    check(s.vitals?.memTotalMb.isUnknown == true, "mem_total_mb=\"unknown\" 标 isUnknown")
    check(s.vitals?.diskPct.display == "—", "disk_pct=\"unknown\" 显示破折号")
    check(s.alerts?.pushed24h.isUnknown == true, "pushed_24h=null 标 isUnknown")
    check(s.llm?.stale.bool == nil, "stale=\"unknown\" 不是 bool")
} catch {
    check(false, "退化 summary 解码", "\(error)")
}

let emptyObject = "{}".data(using: .utf8)!
do {
    let s = try JSONDecoder().decode(Summary.self, from: emptyObject)
    check(s.reasons.isEmpty && s.services.isEmpty, "空对象 summary 不抛错")
} catch {
    check(false, "空对象 summary 解码", "\(error)")
}

let extraFields = """
{"status":"green","reasons":["ok"],"brand_new_field":{"a":1},"vitals":{"cpu_pct":1.5,"future_metric":9}}
""".data(using: .utf8)!
do {
    let s = try JSONDecoder().decode(Summary.self, from: extraFields)
    check(s.status == "green", "未知新字段不影响解码（字段只加不删）")
} catch {
    check(false, "额外字段解码", "\(error)")
}

print("\n== 公司页五类场景 ==")

// 1) 活跃 Selene + 完成 Luna
let activeSelene = """
{"generated_ts":1797205000,"available":true,"data_age_s":3,"stale":false,
 "sources":{"ccam":true,"files":true,"events":true,"opc":true},
 "employees":[
   {"name":"Selene","role":"产品经理","status":"working","active_sessions":1,"sessions_seen":3,
    "last_activity_ts":1797204990,"last_activity_source":"ccam.last_activity",
    "task":"[T01-T12] Monitor v1.1 任务拆解","task_source":"event:ev-1",
    "idea":{"text":"正在核对 v1.1 验收清单","state":"working","model":"glm-5.3-flash","generated_ts":1797204980},
    "outputs":[{"name":"monitor-v11-tasks.md","kind":"task","kind_label":"任务","task_id":"T01",
                "mtime_ts":1797203860,"size_bytes":26913,"path":"~/monitor-v11-tasks.md"}],
    "outputs_total":13,"events":[]},
   {"name":"Luna","role":"工程师","status":"recent","active_sessions":0,"sessions_seen":5,
    "last_activity_ts":1797204000,"idea":{"text":null,"state":"idle_cached"},
    "outputs":[],"outputs_total":0,"events":[]}],
 "events":[],"unknown":[],
 "summary":{"scope":"全公司","total_sessions":63,"active_sessions":1,"events_today":3318,
            "agents_by_status":{"working":1,"completed":75}}}
""".data(using: .utf8)!
do {
    let c = try JSONDecoder().decode(CompanyResponse.self, from: activeSelene)
    check(c.employees.first?.status == "working", "活跃 Selene 解为 working")
    check(c.employees.first?.idea?.text != nil, "活跃 Selene 有想法")
    check(c.employees.first?.idea?.isPlaceholder == false, "想法不是占位")
    check(c.employees.last?.status == "recent", "完成 Luna 解为 recent")
    check(c.employees.last?.idea?.display == "空闲中", "Luna 无想法时降级为阶段状态",
          c.employees.last?.idea?.display ?? "nil")
    check(c.employees.last?.idea?.isPlaceholder == true, "Luna 想法标占位")
    check(c.employees.first?.statusReason == nil, "无 status_reason 时不崩（字段可缺）")
} catch { check(false, "活跃场景解码", "\(error)") }

// 1.1) V11-02 状态机：working/recent/completed/idle 四态 + status_reason 口径
let statusMachine = """
{"generated_ts":1797205000,"available":true,"data_age_s":2,"stale":false,
 "employees":[
   {"name":"Selene","status":"completed","status_reason":"会话已结束，最近活动 128s 前",
    "active_sessions":0,"sessions_seen":2,"last_activity_ts":1797204872,"outputs":[],"outputs_total":0,"events":[]},
   {"name":"Luna","status":"recent","status_reason":"最近活动 20s 前，仍在结束宽限 60s 内",
    "active_sessions":0,"sessions_seen":4,"last_activity_ts":1797204980,"outputs":[],"outputs_total":0,"events":[]},
   {"name":"Nova","status":"idle","status_reason":"无活跃会话，最近活动 9000s 前",
    "active_sessions":0,"sessions_seen":1,"last_activity_ts":1797196000,"outputs":[],"outputs_total":0,"events":[]}],
 "events":[],"unknown":[]}
""".data(using: .utf8)!
do {
    let c = try JSONDecoder().decode(CompanyResponse.self, from: statusMachine)
    check(c.employees.count == 3, "状态机三员工解出")
    check(c.employees.first?.status == "completed", "completed 解出")
    check(c.employees.first?.statusReason?.contains("会话已结束") == true,
          "completed 带 status_reason", c.employees.first?.statusReason ?? "nil")
    check(c.employees[1].status == "recent", "recent 解出")
    check(c.employees[1].statusReason?.contains("宽限") == true, "recent 带宽限说明")
    check(c.employees[2].status == "idle", "idle 解出")
    check(c.employees.allSatisfy { !($0.statusReason ?? "").isEmpty }, "每人都带口径说明")
} catch { check(false, "状态机场景解码", "\(error)") }

// 2) stale
let staleCompany = """
{"generated_ts":1797100000,"available":true,"data_age_s":86400,"stale":true,
 "stale_reason":"公司快照已 86400 秒未更新","employees":[],"events":[],"unknown":[]}
""".data(using: .utf8)!
do {
    let c = try JSONDecoder().decode(CompanyResponse.self, from: staleCompany)
    check(c.isStale, "stale=true 被识别")
    check(c.staleReason?.isEmpty == false, "stale 带原因")
    check(c.employees.isEmpty, "stale 时员工可为空")
} catch { check(false, "stale 场景解码", "\(error)") }

// 3) 缺 ccam（available=false，状态 unknown）
let noCcam = """
{"generated_ts":1797205000,"available":false,"data_age_s":5,"stale":true,
 "stale_reason":"ccam-monitor 不可读，员工活跃状态为 unknown",
 "sources":{"ccam":false,"files":true,"events":true,"opc":true},
 "employees":[{"name":"Luna","status":"unknown","active_sessions":"unknown","sessions_seen":"unknown",
               "last_activity_ts":null,"outputs":[],"outputs_total":0,"events":[]}],
 "events":[],"unknown":["ccam-monitor 会话数据不可读"]}
""".data(using: .utf8)!
do {
    let c = try JSONDecoder().decode(CompanyResponse.self, from: noCcam)
    check(c.available == false, "缺 ccam: available=false")
    check(c.employees.first?.status == "unknown", "缺 ccam: 状态 unknown 而非 idle")
    check(c.employees.first?.activeSessions.isUnknown == true, "缺 ccam: active_sessions 是 unknown")
    check(c.unknown.isEmpty == false, "缺 ccam: unknown[] 有说明")
    check(c.sources?.ccam == false, "缺 ccam: sources.ccam=false")
} catch { check(false, "缺 ccam 场景解码", "\(error)") }

// 4) 清理补录事件
let cleanupOnly = """
{"generated_ts":1797205000,"available":true,"data_age_s":2,"stale":false,"employees":[],"unknown":[],
 "events":[{"event_id":"ev-clean","ts":1797202592,"actor":"Selene","type":"cleanup",
            "title":"磁盘清理（绕过 Luna，补录）","status":"completed",
            "summary":"85% → 48%，释放约 14G","outputs":["/tmp 9.5G"],"evidence":["journal 06:55:16"],
            "process_bypass":true,"backfilled":true}]}
""".data(using: .utf8)!
do {
    let c = try JSONDecoder().decode(CompanyResponse.self, from: cleanupOnly)
    let ev = c.events.first
    check(ev?.isCleanup == true, "清理事件类型")
    check(ev?.processBypass == true && ev?.backfilled == true, "清理事件补录/绕过标识")
    check(ev?.outputs.count == 1 && ev?.evidence.count == 1, "清理事件输出与证据")
} catch { check(false, "清理场景解码", "\(error)") }

// 5) 空对象 / 字段缺失不炸
do {
    let c = try JSONDecoder().decode(CompanyResponse.self, from: "{}".data(using: .utf8)!)
    check(c.employees.isEmpty && c.events.isEmpty, "空对象 company 不抛错")
    check(c.ageSeconds == nil, "无 generated_ts 时 age 为 nil")
} catch { check(false, "空对象 company", "\(error)") }

print("\n== 日志去重与来源 ==")

let logsMixed = """
{"generated_ts":1797205000,"count":4,"deduped":1,"company_events":2,
 "items":[
   {"ts":1797202592,"type":"company","kind":"company_cleanup","severity":"warning",
    "action":"cleanup","message":"磁盘清理（绕过 Luna，补录）","source":"company_events",
    "event_id":"ev-clean","actor":"Selene","task_id":null,"process_bypass":true,"backfilled":true,
    "outputs":["/tmp 9.5G"],"evidence":["journal"]},
   {"ts":1797204186,"type":"company","kind":"company","severity":"info","action":"task_started",
    "message":"Monitor v1.1 实现","source":"company_events","event_id":"ev-luna","actor":"Luna","task_id":"T01"},
   {"ts":1797180496,"type":"alert","kind":"service_down","severity":"critical","action":"recovered",
    "message":"Nginx inactive","source":"alerts","pushed":1,"silenced":0,"maintenance":0},
   {"ts":1797180406,"type":"alert","kind":"service_down","severity":"critical","action":"triggered",
    "message":"Nginx inactive","source":"alerts","pushed":1,"silenced":0,"maintenance":0}]}
""".data(using: .utf8)!
do {
    let l = try JSONDecoder().decode(LogsResponse.self, from: logsMixed)
    check(l.items.count == 4, "logs 条数", "\(l.items.count)")
    check(l.deduped.int == 1, "logs.deduped 可解")
    check(l.items.filter { $0.isCleanup }.count == 1, "含 1 条清理")
    check(l.items.filter { $0.isCompany }.count == 2, "含 2 条公司事件")
    check(l.items.filter { $0.isAlert }.count == 2, "含 2 条告警")
    check(l.items.first { $0.isCleanup }?.processBypass == true, "清理条目标补录/绕过")
    check(l.items.first { $0.isCompany }?.actor != nil, "公司条目带 actor")
    check(l.items.first { $0.isCleanup }?.id == "ev-clean", "公司条目用 event_id 作 id")
} catch { check(false, "logs 混合场景解码", "\(error)") }

print("\n== 版本检查 ==")

let versionNew = """
{"generated_ts":1797205000,"server_version":"1.1.0","client_version":"1.1.0",
 "update_available":true,"compare":"client<latest",
 "latest":{"latest_version":"1.2.0","build":3,"notes":["修复 A","新增 B"],
           "ipa":{"filename":"Monitor-1.2.0.ipa","url":"/downloads/Monitor-1.2.0.ipa",
                  "sha256":"abc123","size_bytes":1234567,"available":true}}}
""".data(using: .utf8)!
do {
    let v = try JSONDecoder().decode(VersionResponse.self, from: versionNew)
    check(v.updateAvailable == true, "有新版本标记")
    check(v.latest?.latestVersion == "1.2.0", "最新版本号")
    check(v.latest?.ipa?.available == true, "IPA 可下载")
    check(v.latest?.ipa?.url == "/downloads/Monitor-1.2.0.ipa", "IPA 相对路径")
    check(v.latest?.notes.count == 2, "更新说明")
} catch { check(false, "新版场景解码", "\(error)") }

let versionNoIpa = """
{"latest":{"latest_version":"1.2.0","ipa":{"filename":"x.ipa","available":false,"notes":"尚未上传"}}}
""".data(using: .utf8)!
do {
    let v = try JSONDecoder().decode(VersionResponse.self, from: versionNoIpa)
    check(v.latest?.ipa?.available == false, "IPA 不可用时标 false")
    check(v.updateAvailable == nil, "缺 update_available 时为 nil 而不是 false")
} catch { check(false, "无 IPA 场景解码", "\(error)") }

print("\n== 纯函数 ==")

check(ServerConfig.normalize("deeptutor-server.tail5a78ba.ts.net:8443")?.absoluteString
      == "https://deeptutor-server.tail5a78ba.ts.net:8443", "地址补 https")
check(ServerConfig.normalize("https://x.ts.net:8443/")?.absoluteString
      == "https://x.ts.net:8443", "去掉末尾斜杠")
check(ServerConfig.normalize("https://x.ts.net:8443/api/v1")?.absoluteString
      == "https://x.ts.net:8443", "剥掉 /api/v1 前缀")
check(ServerConfig.normalize("") == nil, "空串返回 nil")
check(ServerConfig.normalize("   ") == nil, "空白返回 nil")

check(Fmt.pct(Flex.number(74.5)) == "74.5%", "pct 格式", Fmt.pct(Flex.number(74.5)))
check(Fmt.pct(Flex.none) == "—", "pct(nil) 是破折号")
check(Fmt.mb(Flex.number(2048)) == "2.0 GB", "mb 进位", Fmt.mb(Flex.number(2048)))
check(Fmt.mb(Flex.number(512)) == "512 MB", "mb 保持", Fmt.mb(Flex.number(512)))
check(Fmt.tokens(Flex.number(1_380_888)) == "1.38M", "tokens 缩写", Fmt.tokens(Flex.number(1_380_888)))
check(Fmt.rate(131_050.6).hasSuffix("KB/s"), "rate KB/s", Fmt.rate(131_050.6))
check(Fmt.uptime(Flex.number(41241)) == "11时27分", "uptime", Fmt.uptime(Flex.number(41241)))
check(Fmt.uptime(Flex.number(275274)) == "3天4时", "uptime 天", Fmt.uptime(Flex.number(275274)))
check(Flex.number(3).display == "3", "整数不带小数")
check(Flex.text("unknown").display == "—", "unknown 显示破折号")
check(Flex.number(0).bool == false && Flex.number(1).bool == true, "0/1 转 bool")
check(Flex.text("enabled").bool == nil, "字符串不瞎转 bool")
check(AppVersion.marketing.isEmpty == false, "AppVersion 从 Bundle 读（无 Bundle 时回退 unknown）", AppVersion.marketing)

let apiErr: APIError = .server(code: 500, detail: "internal_error / internal error")
check(apiErr.message.contains("500"), "5xx 文案带状态码")
check(!apiErr.hint.isEmpty, "5xx 有下一步提示")
check(APIError.unauthorized.isAuthError, "401 识别为鉴权错误")
check(APIError.offline("x").symbol == "wifi.slash", "断网图标")

// 错误文案不能泄漏凭据或路径
let allErrors: [APIError] = [
    .notConfigured, .invalidServerURL("https://a"), .offline("d"), .timeout,
    .unauthorized, .forbidden, .notFound("/api/v1/x"), .rateLimited,
    .server(code: 500, detail: "e"), .badResponse("b"), .decoding("c"),
    .tls("t"), .cancelled, .unknown("u")
]
for e in allErrors {
    let text = e.message + e.hint
    check(!text.lowercased().contains("bearer"), "错误文案不含 Authorization", e.message)
    check(!text.contains("/home/"), "错误文案不含服务器路径", e.message)
}

print("\n==================================")
if failures == 0 {
    print("全部通过：\(checks) 项检查")
} else {
    print("失败 \(failures) / \(checks) 项")
}
exit(failures == 0 ? 0 : 1)
