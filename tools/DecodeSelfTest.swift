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
    check(s.selfInfo?.version != nil, "summary.self.version")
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
    check(llm.providers.first?.callsToday.isUnknown == false, "llm.calls_today 是数字")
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
    check(hl.version != nil, "health.version")
}

print("\n== 退化响应（后端读不到数据 / 字段缺失）==")

let degradedSummary = """
{"generated_ts":1,"status":"yellow","reasons":["DeepTutor 探活数据缺失"],
 "self":{"last_sample_ts":null,"sample_age_s":null,"stale":true,"version":"1.0.0"},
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
