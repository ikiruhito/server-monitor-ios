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
    check(s.alerts?.pushed24h.int != nil || s.alerts?.pushed24h.isUnknown == true, "alerts.pushed_24h 数字或 unknown 可解")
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
    check(co.employees.count == 6, "六人成员表", "got \(co.employees.count)")
    check(co.employees.map { $0.name ?? "" } == ["Selene", "Rhea", "Vega", "Atlas", "Nova", "Lyra"],
          "成员顺序由后端驱动")
    check(co.employees.first?.roleDisplay.contains("兼") == true, "角色全称含兼任")
    let rhea = co.employees.first { $0.name == "Rhea" }
    check(rhea?.effectiveStatus == "working", "Rhea 统一状态 working")
    check(rhea?.workStartTs != nil, "Rhea 连续工作起点可解")
    check(co.employees.first { $0.name == "Selene" }?.isResting == true, "Selene 休息态")
    check(co.employees.first { $0.name == "Lyra" }?.effectiveStatus == "unknown", "Lyra unknown 不冒充休息")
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

let servicesV22 = """
{"generated_ts":1,"registry":{"policy":{"write_gateway_enabled":false,"danger_extra_warning":["nginx"]}},
 "items":[{"id":"demo","label":"Demo","purpose":"演示","kind":"service","core":true,"danger":"high",
           "unit":"demo.service","active_state":"active","status":"ok","ops":["status","restart"],
           "ops_note":"只读","ports":[{"port":8080,"bind":"127.0.0.1","role":"HTTP"}],
           "probes":[{"name":"p","label":"探针","ok":true,"status_code":200,"latency_ms":1.2}],
           "interfaces":[{"id":"i","kind":"http","public":"https://x","auth":"none"}],"registered":true}],
 "unregistered":[{"id":"mystery","unit":"mystery.service","active_state":"active","ops":[],"registered":false}],
 "health":{}}
""".data(using: .utf8)!
do {
    let s = try JSONDecoder().decode(ServicesResponse.self, from: servicesV22)
    check(s.items.first?.serviceId == "demo", "services v2 id")
    check(s.items.first?.danger == "high" && s.items.first?.isDangerous == true, "services danger")
    check(s.items.first?.ops.contains("restart") == true, "services ops")
    check(s.items.first?.ports.first?.port.int == 8080, "services ports")
    check(s.registry?.policy?.writeGatewayEnabled == false, "write_gateway_enabled 如实解码")
    check(s.unregistered.first?.registered == false, "未登记服务只读")
} catch { check(false, "services v2 解码", "\(error)") }

let cooperationJSON = """
{"employees":[
  {"name":"Selene","status":"working","work_started_ts":100,"resting":false,"outputs":[],"events":[]},
  {"name":"Rhea","status":"idle","resting":true,"outputs":[],"events":[]}],
 "cooperation":{"nodes":[{"name":"Selene","role":"PM"},{"name":"Rhea","role":"工程师"}],
 "edges":[{"from":"Selene","to":"Rhea","kind":"assigns","task":"任务 A","ts":10},
          {"from":"Selene","to":"Rhea","kind":"collaborates","task":"任务 B","ts":11}]}}
""".data(using: .utf8)!
do {
    let c = try JSONDecoder().decode(CompanyResponse.self, from: cooperationJSON)
    check(c.employees.first?.workStartTs == 100, "work_started_ts")
    check(c.employees.last?.isResting == true, "resting=true 灰显")
    check(c.cooperation?.edges.count == 2, "cooperation edges")
    check(c.cooperation?.edges.first?.humanKind == "分配", "边类型人话")
    check(c.cooperation?.edges.last?.isBidirectional == true, "共同协作双向")
} catch { check(false, "cooperation 解码", "\(error)") }

let interfacesV22 = """
{"interfaces":[{"service_id":"demo","service":"Demo","id":"demo-web","kind":"http",
 "public":"https://x","upstream":"http://127.0.0.1:1","auth":"无鉴权","status":"ok"}],
 "counts":{"total":1,"no_auth":1,"unknown_auth":0},
 "bark":{"send_entry":{"type":"unix_socket","path":"/run/bark.sock","exists":true,"connectable":true,"credential_exposed":false},
 "callers":[{"caller":"server-monitor","label":"告警","via":"helper"}],
 "ledger_readonly":true,"ledger_summary":{"ok":3,"skip":1,"fail":0,"window":"最近 4 条"},
 "ledger":[],"failures":[],"ledger_problems":[]}}
""".data(using: .utf8)!
do {
    let i = try JSONDecoder().decode(InterfacesResponse.self, from: interfacesV22)
    check(i.interfaces.first?.publicEntry == "https://x", "interfaces public")
    check(i.bark?.sendEntry?.credentialExposed == false, "Bark 不暴露凭据")
    check(i.counts?.noAuth.int == 1, "interfaces counts")
} catch { check(false, "interfaces 解码", "\(error)") }

let timersV22 = """
{"timers":[{"unit":"x.timer","activates":"x.service","next_ts":200,"last_ts":100,"control":"read-only","registered":true,"ops":["status"]}],
 "counts":{"timers":1,"controllable_safe":0,"controllable_danger":0,"read_only":1,"unregistered":0,"cron":1},
 "cron":[{"source":"crontab","line":"* * * * * x","control":"read-only","ops":["status"]}],
 "external":[{"source":"muse","available":false,"note":"未提供"}],"write_enabled":false,"problems":[]}
""".data(using: .utf8)!
do {
    let t = try JSONDecoder().decode(TimersResponse.self, from: timersV22)
    check(t.timers.first?.nextTs.int == 200, "timers next_ts")
    check(t.writeEnabled == false, "timers write_enabled=false")
    check(t.external.first?.available == false, "external timer 未提供")
} catch { check(false, "timers 解码", "\(error)") }

let keysV22 = """
{"monitor_tokens":[{"name":"ios","disabled":false,"masked":"••••••••abcd","scope":"read","managed":false}],
 "external_keys":[{"id":1,"name":"test","disabled":false,"remain_quota":-413,"used_quota":413,"expired_time":-1,"masked":"••••••••wxyz"}],
 "external_readonly":true}
""".data(using: .utf8)!
do {
    let k = try JSONDecoder().decode(KeysResponse.self, from: keysV22)
    check(k.externalRows.first?.tailDisplay == "••••••••wxyz", "外部 Key 掩码")
    check(k.externalRows.first?.expiredTime.int == -1, "Key 过期字段")
    check(k.monitorTokens.first?.name == "ios", "客户端 token 列表")
    check(k.monitorTokens.first?.tailDisplay == "••••••••abcd", "客户端 token 尾号")
    check(k.externalReadonly == true, "外部 Key 只读")
} catch { check(false, "keys 解码", "\(error)") }

let priorityV22 = """
{"tasks":[{"id":"pri-1","title":"集中加速","status":"running","created_ts":100,
 "allocation":[{"member":"Selene","model":"m1","provider":"WorkBuddy","subtask":"拆解","reason":"主力"}],
 "progress":"1/6","members":{"Selene":{"status":"replied","model":"m1","reply":"完成","done_ts":101}},
 "quota_snapshot_ts":99,"quota_before":{"workbuddy":10},
 "quota_report":{"generated_ts":102,"entries":{"workbuddy":{"before":10,"after":13,"delta":3}},"note":"ok"},
 "paused":["普通任务",{"kind":"chat_queue","note":"直聊暂停"}],
 "resumed":[{"kind":"priority_task","id":"p2","title":"普通任务2"}]}]}
""".data(using: .utf8)!
do {
    let p = try JSONDecoder().decode(PriorityResponse.self, from: priorityV22)
    check(p.activeTask?.allocation.first?.model == "m1", "priority allocation")
    check(p.activeTask?.progress.display == "1/6", "priority 整体进度")
    check(p.activeTask?.members["Selene"]?.reply == "完成", "priority 成员回复")
    check(p.activeTask?.quotaReport.first?.key == "workbuddy", "quota report key 保留")
    check(p.activeTask?.quotaReport.first?.delta.int == 3, "quota delta")
    check(p.activeTask?.paused.first?.display == "普通任务", "暂停清单字符串")
    check(p.activeTask?.paused.last?.display == "直聊暂停 · chat_queue", "暂停清单对象")
    check(p.activeTask?.resumed.first?.display == "普通任务2", "恢复清单对象")
} catch { check(false, "priority 解码", "\(error)") }

let batchV22 = """
{"range":"24h","bucket_seconds":60,"series":{"cpu":[{"ts":1,"value":null},{"ts":2,"value":10},{"ts":3,"value":20},{"ts":4,"value":null},{"ts":5,"value":30}]},
 "series_meta":{"cpu":{"unit":"%","buckets":5,"buckets_with_data":3,"points":5,"gaps":[{"start_ts":1,"end_ts":1,"missing_buckets":1}]}},
 "coverage":{"sample_interval_s":30,"retention_days":7,"sample_count":3,"covered_seconds":180,"requested_seconds":300,"partial":true,"empty":false,"stale":false,"age_s":2},
 "interpolated":false}
""".data(using: .utf8)!
do {
    let b = try JSONDecoder().decode(HistoryBatchResponse.self, from: batchV22)
    check(b.series["cpu"]?.count == 5, "batch series")
    check(b.series["cpu"]?.filter { $0.value == nil }.count == 2, "gap 保留为 nil")
    check(b.coverage?.partial == true && b.interpolated == false, "coverage 如实 / 不插值")
    check(b.seriesMeta["cpu"]?.gaps.first?.missingBuckets.int == 1, "gap meta")
} catch { check(false, "history batch 解码", "\(error)") }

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

do {
    _ = try JSONDecoder().decode(ServicesResponse.self, from: emptyObject)
    _ = try JSONDecoder().decode(InterfacesResponse.self, from: emptyObject)
    _ = try JSONDecoder().decode(TimersResponse.self, from: emptyObject)
    _ = try JSONDecoder().decode(KeysResponse.self, from: emptyObject)
    _ = try JSONDecoder().decode(PriorityResponse.self, from: emptyObject)
    _ = try JSONDecoder().decode(HistoryBatchResponse.self, from: emptyObject)
    check(true, "v2.2 新模型空对象不抛错")
} catch { check(false, "v2.2 新模型空对象", "\(error)") }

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
let workNow = Date(timeIntervalSince1970: 1797207200)
check(Fmt.workDuration(since: 1797200000, now: workNow) == "2小时0分钟", "连续工作 小时+分钟")
check(Fmt.workDuration(since: 1797207000, now: workNow) == "3分钟", "连续工作 不足1小时")
check(Fmt.workDuration(since: nil, now: workNow) == "—", "连续工作缺起点显示破折号")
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
    .conflict("c"), .confirmationExpired, .faceIDRequired, .faceIDUnavailable("x"),
    .server(code: 500, detail: "e"), .badResponse("b"), .decoding("c"),
    .tls("t"), .cancelled, .unknown("u")
]
for e in allErrors {
    let text = e.message + e.hint
    check(!text.lowercased().contains("bearer"), "错误文案不含 Authorization", e.message)
    check(!text.contains("/home/"), "错误文案不含服务器路径", e.message)
}

// 3.0.10 额度真实化：v3/resources 新字段（真实后端响应 fixture）
print("\n== v3 resources 额度 ==")
if let r = decode(V3Resources.self, "v3_resources") {
    let ps = r.providers ?? []; let cs = r.channels ?? []
    check(ps.count == 5, "5 个 provider", "\(ps.count)")
    check(cs.count == 3, "3 个渠道", "\(cs.count)")
    if let wb = ps.first(where: { $0.providerId == "workbuddy" }) {
        check((wb.remaining?.value.double ?? 0) > 2000, "WorkBuddy 剩余积分有值")
        check(wb.remainingUnit == "积分", "WorkBuddy 剩余单位=积分", wb.remainingUnit ?? "nil")
        check(wb.cacheReadTokens != nil && (wb.cachePromptTokens ?? 0) > 0, "缓存带分子分母")
        check(wb.yesterday?.cacheHitRate != nil, "昨日缓存对比有值")
        check(wb.collectedTs != nil, "provider 采集时间有值")
    } else { check(false, "WorkBuddy 存在") }
    if let g = ps.first(where: { $0.providerId == "gemini" }) {
        check(g.perModel == true && g.perModelLimit == 20, "Gemini 每模型上限 20")
        check(g.remaining?.value.double != nil, "Gemini 剩余有值（非未知）")
        check(g.cacheHitRate?.isUnknownValue == true && g.cacheNote != nil, "Gemini 缓存未知带原因")
    } else { check(false, "Gemini 存在") }
    if let sf = ps.first(where: { $0.providerId == "siliconflow" }) {
        check(sf.callsToday?.value.double == 0, "硅基今日真实 0（不显示未知）")
        check(sf.remaining?.isUnknownValue == true && sf.remaining?.reason != nil, "硅基剩余未知带原因")
        check(sf.lastActive?.date != nil, "硅基昨日活动有值")
    } else { check(false, "硅基存在") }
    if let oc = ps.first(where: { $0.providerId == "opencode" }) {
        check(oc.callsToday?.value.double == 0, "OpenCode 今日真实 0")
        check(oc.remaining?.reason != nil, "OpenCode 剩余未知带原因")
    } else { check(false, "OpenCode 存在") }
    if let sn = cs.first(where: { $0.name == "SambaNova" }) {
        check(sn.enabled == true && sn.verification == "unverified", "SambaNova 启用未验证")
        check(sn.balance == nil && sn.balanceNote != nil, "SambaNova 余额未知带原因（不显示 0）")
    } else { check(false, "SambaNova 存在") }
    check(cs.allSatisfy { $0.callsToday != nil && $0.callsTotal != nil }, "渠道今日/累计用量齐全")
    check(r.dataQuality?.caliber != nil, "口径说明下发")

    // 卡面剩余指示条口径：阈值 >=50 绿 / 20–50 黄 / <20 红；无总上限斜纹未知；真实 0 与未知区分
    print("\n== 卡面剩余指示条口径 ==")
    if let wb = ps.first(where: { $0.providerId == "workbuddy" }) {
        let spec = QuotaBarSpec.provider(wb)
        let expected = Int(((wb.remaining?.value.double ?? 0) / (wb.remainingDetail?.sizeCredits ?? 1) * 100).rounded(.down))
        check(spec.isKnownRatio && spec.percent == expected, "WorkBuddy 按积分快照总量算百分比", "\(spec.percent ?? -1) vs \(expected)")
        check(spec.prefix == "快照", "WorkBuddy 标快照口径", spec.prefix)
    }
    if let g = ps.first(where: { $0.providerId == "gemini" }) {
        let spec = QuotaBarSpec.provider(g)
        let pct = Int(((g.remaining?.value.double ?? 0) / (g.perModelLimit ?? 1) * 100).rounded(.down))
        check(spec.percent == pct && spec.tier == .sufficient, "Gemini \(g.remaining?.value.double ?? 0)/20 = \(pct)% 绿", "\(spec.percent ?? -1)")
        check(spec.prefix == "≤", "Gemini 每模型口径标 ≤", spec.prefix)
    }
    if let gr = ps.first(where: { $0.providerId == "groq" }) {
        let spec = QuotaBarSpec.provider(gr)
        check(spec.percent == 99 && spec.tier == .sufficient, "Groq 999/1000 = 99% 绿", "\(spec.percent ?? -1)")
        check(spec.prefix == "≈", "Groq 估算口径标 ≈", spec.prefix)
    }
    for id in ["siliconflow", "opencode"] {
        if let p = ps.first(where: { $0.providerId == id }) {
            let spec = QuotaBarSpec.provider(p)
            check(!spec.isKnownRatio && spec.percent == nil, "\(id) 未知不编百分比")
            check(spec.unknownReason?.contains("无总上限") == true, "\(id) 斜纹注明无总上限原因", spec.unknownReason ?? "nil")
            check(!spec.isRealZero, "\(id) 未知不是真实 0")
        }
    }
    for c in cs {
        let spec = QuotaBarSpec.channel(c)
        check(!spec.isKnownRatio && spec.percent == nil, "\(c.name ?? "?") 渠道余额未知不编百分比")
        check(spec.unknownReason?.contains("无总上限") == true, "\(c.name ?? "?") 渠道斜纹注明原因", spec.unknownReason ?? "nil")
    }
    // 分档边界：49% 黄、20% 黄、19% 红、50% 绿
    let t49 = QuotaBarSpec.make(remaining: 49, unknownReason: nil, total: 100)
    let t20 = QuotaBarSpec.make(remaining: 20, unknownReason: nil, total: 100)
    let t19 = QuotaBarSpec.make(remaining: 19, unknownReason: nil, total: 100)
    let t50 = QuotaBarSpec.make(remaining: 50, unknownReason: nil, total: 100)
    check(t49.tier == .low && t20.tier == .low, "20–50% 黄档")
    check(t19.tier == .critical, "<20% 红档")
    check(t50.tier == .sufficient, ">=50% 绿档")
    // 真实 0：有总上限 = 0% 红；无总上限 = 斜纹但标真实 0
    let z = QuotaBarSpec.make(remaining: 0, unknownReason: nil, total: 100)
    check(z.isRealZero && z.percent == 0 && z.tier == .critical, "真实 0/100 = 0% 红")
    let zNoTotal = QuotaBarSpec.make(remaining: 0, unknownReason: nil, total: nil)
    check(zNoTotal.isRealZero && !zNoTotal.isKnownRatio, "真实 0 无总上限仍标真实 0（非未知）")
    let unk = QuotaBarSpec.make(remaining: nil, unknownReason: "无官方额度接口", total: 100)
    check(!unk.isRealZero && unk.unknownReason == "无官方额度接口", "未知与真实 0 区分")
    check(QuotaBarSpec.shortReason("balance=0 且从未刷新 (balance_updated_time=0), 真实余额未知, 不显示 0") == "未刷新",
          "渠道长原因折叠为短因")
}


// 4.2 状态真值与失败归档：后端 /v3/tasks 新形状 + 旧数据兼容
print("\n== v4.2 失败归档口径 ==")
let tasksNew = """
{"generated_ts":1797410000,"count":2,"audit_view":false,
 "by_state":{"failed":2,"running":1},
 "items":[
   {"task_id":"t1","title":"真失败一","state":"failed","updated_ts":1797410001,
    "archived":false,"failure_classification":"needs_attention","archived_reason":"无报告产物","evidence":["账本L725"],"superseded_by":null},
   {"task_id":"t2","title":"真失败二","state":"failed","updated_ts":1797410002}],
 "failure_summary":{"historical_raw_failed_total":42,"historical_archived_count":40,"needs_attention_count":2,
    "archived_retry_attempts_count":2,"categories":{"retried_succeeded":15,"superseded_by_delivery":13,"false_positive":1,"early_attempt_superseded":11,"needs_attention":2},
    "caliber":"默认视图排除归档","needs_attention":[{"task_id":"t1","title":"真失败一","reason":"r","evidence":"e"}]},
 "archived_failures":[
   {"task_id":"a1","title":"归档一","state":"failed","updated_ts":1797341182,"archived":true,
    "category":"retried_succeeded","failure_classification":"retried_succeeded",
    "reason":"重试成功","archived_reason":"重试成功","evidence":["账本L586"],"superseded_by":"order-x"}],
 "archived_retry_attempts":[{"task_id":"r1","title":"订单重试","state":"failed","archived":true,"failure_classification":"retried_succeeded","evidence":"单字符串"}]}
""".data(using: .utf8)!
do {
    let tr = try JSONDecoder().decode(V3TasksResponse.self, from: tasksNew)
    check(tr.items.count == 2, "v3tasks 默认只含真失败 2 条", "\(tr.items.count)")
    check(tr.items.first?.archived == false, "V3Task 扁平 archived 解码")
    check(tr.items.first?.failureClassification == "needs_attention", "V3Task failure_classification 解码")
    check(tr.items.first?.archivedReason == "无报告产物", "V3Task archived_reason 解码")
    check(tr.items.first?.evidence == ["账本L725"], "V3Task evidence 字符串数组解码")
    check(tr.items.first?.classificationLabel == "需处理", "分类标签中文")
    check(tr.items.last?.archived == nil, "旧数据缺归档字段为 nil 不崩")
    check(tr.failureSummary?.historicalRawFailedTotal == 42, "failure_summary 历史总数 42")
    check(tr.failureSummary?.historicalArchivedCount == 40, "failure_summary 归档 40")
    check(tr.failureSummary?.needsAttentionCount == 2, "failure_summary 真需处理 2")
    check(tr.failureSummary?.archivedRetryAttemptsCount == 2, "failure_summary 重试归档 2")
    check(tr.failureSummary?.categories?["retried_succeeded"] == 15, "failure_summary 分类计数")
    check(tr.failureSummary?.caliber == "默认视图排除归档", "failure_summary 口径")
    check(tr.failureSummary?.needsAttention?.first?.taskId == "t1", "failure_summary needs_attention 可解")
    check(tr.failureSummary?.needsAttention?.first?.evidence == ["e"], "needs_attention 字符串 evidence 兼容为数组")
    check(tr.archivedFailures?.count == 1, "archived_failures 可解")
    check(tr.archivedFailures?.first?.classificationLabel == "重试成功", "归档分类标签")
    check(tr.archivedFailures?.first?.archiveReasonText == "重试成功", "归档依据")
    check(tr.archivedFailures?.first?.supersededBy == "order-x", "superseded_by 解码")
    check(tr.archivedRetryAttempts?.first?.evidence == ["单字符串"], "旧字符串 evidence 兼容包成数组")
    check(tr.auditView == false, "audit_view 解码")
} catch { check(false, "v4.2 v3tasks 新形状解码", "\(error)") }

let tasksLegacy = """
{"generated_ts":1,"count":1,"items":[{"task_id":"old","title":"旧任务","state":"failed"}]}
""".data(using: .utf8)!
do {
    let tr = try JSONDecoder().decode(V3TasksResponse.self, from: tasksLegacy)
    check(tr.items.count == 1 && tr.failureSummary == nil && tr.archivedFailures == nil,
          "旧版 /v3/tasks 无 failure_summary/archived_failures 兼容")
    check(tr.items.first?.classificationKey == "" && tr.items.first?.evidenceList.isEmpty == true,
          "旧任务归档辅助字段为空不崩")
} catch { check(false, "旧版 v3tasks 兼容解码", "\(error)") }

let cockpitNew = """
{"generated_ts":1,"version":"4.2",
 "pending":{"approvals":0,"failed_tasks":2,"failed_archived":40,"raw_failed_total":42,"order_retry_archived":2,"awaiting_acceptance":0,"unacked_alerts":0},
 "needs_you":{"total":2,"failed_tasks":2,"items":[{"kind":"failed","title":"真失败一","detail":"needs_attention：r","task_id":"t1","approval_id":null,"ts":1797354634}]}}
""".data(using: .utf8)!
do {
    let cp = try JSONDecoder().decode(V3Cockpit.self, from: cockpitNew)
    check(cp.pending?.failedArchived == 40, "cockpit pending.failed_archived")
    check(cp.pending?.rawFailedTotal == 42, "cockpit pending.raw_failed_total")
    check(cp.pending?.orderRetryArchived == 2, "cockpit pending.order_retry_archived")
    check(cp.needsYou?.items?.first?.taskId == "t1" && cp.needsYou?.items?.first?.kind == "failed",
          "cockpit needs_you items 保留解码")
} catch { check(false, "cockpit 新字段解码", "\(error)") }

// Employee 状态真值字段 + 60/180s 在线阈值
let empCanonical = """
{"name":"Isolde Thorne","status":"idle","state":"idle","state_canonical":"working","online_status":"online",
 "heartbeat_ts":1797410000,"heartbeat_age_s":5,"task":"状态真值 iOS","outputs":[],"events":[]}
""".data(using: .utf8)!
do {
    let e = try JSONDecoder().decode(Employee.self, from: empCanonical)
    check(e.effectiveStatus == "working", "state_canonical 优先于 state/status")
    check(e.isWorking && !e.isResting, "canonical working 同口径")
    check(e.heartbeatAgeS.int == 5 && e.heartbeatTs.int == 1797410000, "heartbeat_ts/age_s 解码")
    check(e.effectiveOnline == "online" && e.onlineLabel == "在线", "online_status 优先")
} catch { check(false, "Employee canonical 解码", "\(error)") }

let empThresholds = """
{"name":"A","status":"idle","state":"resting","last_activity_ts":1000,"outputs":[],"events":[]}
""".data(using: .utf8)!
do {
    let e = try JSONDecoder().decode(Employee.self, from: empThresholds)
    check(e.effectiveStatus == "resting" && e.isResting && !e.isWorking, "resting canonical 兼容")
    check(e.onlineStatus == nil && e.heartbeatAgeS.int == nil, "无新字段回退 last_activity_ts")
    check(Employee.onlineWindowS == 60 && Employee.abnormalWindowS == 180, "在线阈值 60/180s")
    check(e.effectiveOnline == "offline", "很旧 last_activity 判 offline")
} catch { check(false, "Employee 阈值回退解码", "\(error)") }

let empNoData = """
{"name":"B","status":"unknown","outputs":[],"events":[]}
""".data(using: .utf8)!
do {
    let e = try JSONDecoder().decode(Employee.self, from: empNoData)
    check(e.effectiveStatus == "unknown" && !e.isWorking && !e.isResting, "unknown 不冒充工作/休息")
    check(e.effectiveOnline == "unknown", "无时间证据 online unknown")
} catch { check(false, "Employee unknown 解码", "\(error)") }

print("\n==================================")
if failures == 0 {
    print("全部通过：\(checks) 项检查")
} else {
    print("失败 \(failures) / \(checks) 项")
}
exit(failures == 0 ? 0 : 1)
