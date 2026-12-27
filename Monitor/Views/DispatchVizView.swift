import SwiftUI
import Charts
import Combine

// MARK: - 调度跟踪一屏（GET /api/v1/superapp/team/dispatch）
//
// 队列积压 / 成员心跳 / 任务时间线 / 路由健康 / 积分曲线，一屏看清调度全貌。
// 全部字段可选解码：缺失保持 nil，界面诚实显示「暂无 / —」，绝不补 0 冒充数据。

// MARK: 柔性字段解码（数字可能是 Int/Double/字符串，布尔可能是字符串）

func flexDouble<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double? {
    if let v = try? c.decodeIfPresent(Double.self, forKey: key), v.isFinite { return v }
    if let s = try? c.decodeIfPresent(String.self, forKey: key), let d = Double(s), d.isFinite { return d }
    return nil
}

func flexInt<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
    guard let d = flexDouble(c, key), d.isFinite else { return nil }
    return Int(exactly: d.rounded())
}

func flexString<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
    if let s = try? c.decodeIfPresent(String.self, forKey: key) { return s }
    if let v = try? c.decodeIfPresent(Double.self, forKey: key), v.isFinite {
        if v == v.rounded(), let i = Int(exactly: v) { return String(i) }
        return String(v)
    }
    return nil
}

func flexBool<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Bool? {
    if let b = try? c.decodeIfPresent(Bool.self, forKey: key) { return b }
    if let s = try? c.decodeIfPresent(String.self, forKey: key) {
        switch s.lowercased() {
        case "true", "1", "yes", "ok": return true
        case "false", "0", "no": return false
        default: return nil
        }
    }
    if let v = try? c.decodeIfPresent(Double.self, forKey: key), v.isFinite, v >= 0 { return v != 0 }
    return nil
}

// MARK: 数据模型

struct DispatchPayload: Decodable {
    let ok: Bool?
    let generatedAt: String?
    let queue: Queue?
    let members: [Member]?
    let orders: [Order]?
    let stats: Stats?
    let routing: Routing?
    let points: Points?

    enum CodingKeys: String, CodingKey {
        case ok, queue, members, orders, stats, routing, points
        case generatedAt = "generated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = flexBool(c, .ok)
        generatedAt = flexString(c, .generatedAt)
        queue = (try? c.decodeIfPresent(Queue.self, forKey: .queue)) ?? nil
        members = (try? c.decodeIfPresent([Member].self, forKey: .members)) ?? nil
        orders = (try? c.decodeIfPresent([Order].self, forKey: .orders)) ?? nil
        stats = (try? c.decodeIfPresent(Stats.self, forKey: .stats)) ?? nil
        routing = (try? c.decodeIfPresent(Routing.self, forKey: .routing)) ?? nil
        points = (try? c.decodeIfPresent(Points.self, forKey: .points)) ?? nil
    }

    struct Queue: Decodable {
        let count: Int?
        let items: [Item]?

        enum CodingKeys: String, CodingKey { case count, items }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            count = flexInt(c, .count)
            items = (try? c.decodeIfPresent([Item].self, forKey: .items)) ?? nil
        }

        struct Item: Decodable {
            let id: String?
            let to: String?
            let title: String?
            let queuedAt: String?
            let ageSeconds: Double?
            let timeoutS: Double?

            var rowId: String {
                if let id = id, !id.isEmpty { return id }
                let titlePart = title ?? ""
                let toPart = to ?? ""
                if !titlePart.isEmpty || !toPart.isEmpty { return titlePart + toPart }
                if let age = ageSeconds, age.isFinite { return toPart + String(age) }
                return toPart + (queuedAt ?? "")
            }

            var titleText: String {
                if let title = title, !title.isEmpty { return title }
                return "未命名排队任务"
            }

            enum CodingKeys: String, CodingKey {
                case id, to, title
                case queuedAt = "queued_at"
                case ageSeconds = "age_seconds"
                case timeoutS = "timeout_s"
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = flexString(c, .id)
                to = flexString(c, .to)
                title = flexString(c, .title)
                queuedAt = flexString(c, .queuedAt)
                ageSeconds = flexDouble(c, .ageSeconds)
                timeoutS = flexDouble(c, .timeoutS)
            }
        }
    }

    struct Member: Decodable {
        let name: String?
        let status: String?
        let task: String?
        let since: String?
        let heartbeatAt: String?
        let heartbeatAgeSeconds: Double?
        let workingSeconds: Double?

        enum CodingKeys: String, CodingKey {
            case name, status, task, since
            case heartbeatAt = "heartbeat_at"
            case heartbeatAgeSeconds = "heartbeat_age_seconds"
            case workingSeconds = "working_seconds"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = flexString(c, .name)
            status = flexString(c, .status)?.trimmingCharacters(in: .whitespacesAndNewlines)
            task = flexString(c, .task)
            since = flexString(c, .since)
            heartbeatAt = flexString(c, .heartbeatAt)
            heartbeatAgeSeconds = flexDouble(c, .heartbeatAgeSeconds)
            workingSeconds = flexDouble(c, .workingSeconds)
        }

        var isWorking: Bool { (status ?? "").lowercased() == "working" }

        var needsAttention: Bool {
            ["error", "failed", "timeout", "timed_out", "degraded", "stale", "offline", "unhealthy", "blocked", "needs_approval", "waiting_human", "awaiting_human"].contains((status ?? "").lowercased())
        }

        var isPriorityMember: Bool { isWorking || needsAttention }

        var rowId: String {
            [name ?? "", status ?? "", task ?? "", since ?? "", heartbeatAt ?? ""].joined(separator: "|")
        }
    }

    struct Order: Decodable {
        let taskId: String?
        let title: String?
        let member: String?
        let status: String?
        let startedAt: String?
        let finishedAt: String?
        let durationSeconds: Double?
        let summary: String?

        enum CodingKeys: String, CodingKey {
            case title, member, status, summary
            case taskId = "task_id"
            case startedAt = "started_at"
            case finishedAt = "finished_at"
            case durationSeconds = "duration_seconds"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            taskId = flexString(c, .taskId)
            title = flexString(c, .title)
            member = flexString(c, .member)
            status = flexString(c, .status)?.trimmingCharacters(in: .whitespacesAndNewlines)
            startedAt = flexString(c, .startedAt)
            finishedAt = flexString(c, .finishedAt)
            durationSeconds = flexDouble(c, .durationSeconds)
            summary = flexString(c, .summary)
        }

        var rowId: String {
            if let taskId, !taskId.isEmpty { return taskId }
            if let title, !title.isEmpty { return title + (startedAt ?? "") }
            return (startedAt ?? "") + (status ?? "")
        }

        var titleText: String {
            if let title, !title.isEmpty { return title }
            return "未命名任务"
        }
    }

    struct Stats: Decodable {
        let todayTotal: Int?
        let todayCompleted: Int?
        let todayFailed: Int?
        let running: Int?
        let successRate: Double?
        let avgDurationSeconds: Double?

        enum CodingKeys: String, CodingKey {
            case running
            case todayTotal = "today_total"
            case todayCompleted = "today_completed"
            case todayFailed = "today_failed"
            case successRate = "success_rate"
            case avgDurationSeconds = "avg_duration_seconds"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            todayTotal = flexInt(c, .todayTotal)
            todayCompleted = flexInt(c, .todayCompleted)
            todayFailed = flexInt(c, .todayFailed)
            running = flexInt(c, .running)
            successRate = flexDouble(c, .successRate)
            avgDurationSeconds = flexDouble(c, .avgDurationSeconds)
        }

        /// 成功率统一成百分比：0–1 视为比例，>1 视为已是百分比。
        var successPercent: Double? {
            guard let r = successRate else { return nil }
            return r <= 1 ? r * 100 : r
        }
    }

    struct Routing: Decodable {
        let ok: Bool?
        let routerDefault: String?
        let routes: [Route]?
        let providers: [Provider]?
        let wb2apiOk: Bool?
        let dispatchOk: Bool?

        enum CodingKeys: String, CodingKey {
            case ok, routes, providers
            case routerDefault = "router_default"
            case wb2apiOk = "wb2api_ok"
            case dispatchOk = "dispatch_ok"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            ok = flexBool(c, .ok)
            routerDefault = flexString(c, .routerDefault)
            routes = (try? c.decodeIfPresent([Route].self, forKey: .routes)) ?? nil
            providers = (try? c.decodeIfPresent([Provider].self, forKey: .providers)) ?? nil
            wb2apiOk = flexBool(c, .wb2apiOk)
            dispatchOk = flexBool(c, .dispatchOk)
        }

        struct Route: Decodable {
            let slot: String?
            let target: String?

            enum CodingKeys: String, CodingKey { case slot, target }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                slot = flexString(c, .slot)
                target = flexString(c, .target)
            }

            var rowId: String {
                (slot ?? "") + "->" + (target ?? "")
            }
        }

        struct Provider: Decodable {
            let name: String?
            let models: [String]
            let modelsKnown: Bool

            enum CodingKeys: String, CodingKey { case name, models }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                name = flexString(c, .name)
                // models 可能是字符串数组，也可能是 {name/id} 对象数组，两种都认
                let raw = (try? c.decodeIfPresent([SuperAppFlexJSON].self, forKey: .models)) ?? nil
                let parsed = (raw ?? []).compactMap { (item: SuperAppFlexJSON) -> String? in
                    switch item {
                    case .string(let s):
                        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                        return trimmed.isEmpty ? nil : trimmed
                    case .object(let o):
                        if case .string(let s)? = o["name"] {
                            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty { return trimmed }
                        }
                        if case .string(let s)? = o["id"] {
                            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty { return trimmed }
                        }
                        return nil
                    default: return nil
                    }
                }
                modelsKnown = raw != nil && ((raw?.isEmpty ?? true) || !parsed.isEmpty)
                models = parsed
            }

            var rowId: String {
                name ?? models.joined(separator: ",")
            }
        }
    }

    struct Points: Decodable {
        let todayUsed: Double?
        let teamBudget: Double?
        let hourly: [Hourly]?
        let daily: [Daily]?

        enum CodingKeys: String, CodingKey {
            case hourly, daily
            case todayUsed = "today_used"
            case teamBudget = "team_budget"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            todayUsed = flexDouble(c, .todayUsed)
            teamBudget = flexDouble(c, .teamBudget)
            hourly = (try? c.decodeIfPresent([Hourly].self, forKey: .hourly)) ?? nil
            daily = (try? c.decodeIfPresent([Daily].self, forKey: .daily)) ?? nil
        }

        struct Hourly: Decodable {
            let hour: Double?
            let used: Double?
            let cumulative: Double?

            enum CodingKeys: String, CodingKey { case hour, used, cumulative }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                if let h = flexDouble(c, .hour) {
                    hour = h
                } else if let s = flexString(c, .hour) {
                    // 兼容 ISO 时间；"14:00" / "14时" 取小时部分
                    if let date = SuperAppTime.date(s) {
                        hour = Double(Calendar.current.component(.hour, from: date))
                    } else {
                        hour = Double(s.prefix(while: { $0.isNumber }))
                    }
                } else {
                    hour = nil
                }
                used = flexDouble(c, .used)
                cumulative = flexDouble(c, .cumulative)
            }
        }

        struct Daily: Decodable {
            let date: String?
            let used: Double?

            enum CodingKeys: String, CodingKey { case date, used }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                date = flexString(c, .date)
                used = flexDouble(c, .used)
            }

            /// 轴标签：2026-12-20 -> 12-20，其余原样。
            var label: String {
                guard let date, !date.isEmpty else { return "—" }
                guard date.count >= 10 else { return date }
                return String(date.prefix(10).suffix(5))
            }

            var rowId: String {
                if let date, !date.isEmpty { return date }
                if let used, used.isFinite { return "\(label)-\(used)" }
                return label
            }
        }
    }
}

// MARK: - Store

@MainActor
final class DispatchStore: ObservableObject {
    @Published private(set) var payload: DispatchPayload?
    @Published private(set) var error: SuperAppAPIError?
    @Published private(set) var loading = false
    @Published private(set) var lastLoadedAt: Date?

    private var loadGeneration = 0
    private var seenConfigRevision: Int
    private var configRevisionCancellable: AnyCancellable?

    init() {
        seenConfigRevision = AppStore.shared.configRevision
        configRevisionCancellable = AppStore.shared.$configRevision
            .dropFirst()
            .sink { [weak self] revision in
                Task { @MainActor in
                    guard let self, revision != self.seenConfigRevision else { return }
                    self.seenConfigRevision = revision
                    self.resetForAccountChange()
                    await self.refresh()
                }
            }
    }

    private func resetForAccountChange() {
        loadGeneration += 1
        payload = nil
        error = nil
        lastLoadedAt = nil
        loading = false
    }

    func refresh() async {
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            loadGeneration += 1
            payload = nil
            lastLoadedAt = nil
            error = .notConfigured
            loading = false
            return
        }
        guard !loading else { return }
        loadGeneration += 1
        let generation = loadGeneration
        loading = true
        defer { if generation == loadGeneration { loading = false } }
        do {
            let r: (data: DispatchPayload, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.teamDispatch)
            guard generation == loadGeneration else { return }
            if r.data.ok != true {
                if payload == nil {
                    payload = r.data
                    error = nil
                } else {
                    error = .transport("下发数据源未确认完整，已保留上次结果")
                }
                return
            }
            payload = r.data
            error = nil
            lastLoadedAt = Date()
        } catch let e as SuperAppAPIError {
            guard generation == loadGeneration else { return }
            if case .cancelled = e { return }
            error = e  // 保留旧 payload，界面明说刷新失败
        } catch {
            guard generation == loadGeneration else { return }
            if error is CancellationError { return }
            if let urlError = error as? URLError, urlError.code == .cancelled { return }
            self.error = .transport((error as NSError).localizedDescription)
        }
    }
}

// MARK: - 格式化小工具

private enum DispatchFmt {
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayClockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    static func clock(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, let d = SuperAppTime.date(raw) else { return nil }
        return clockFormatter.string(from: d)
    }

    private static let yearClockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    static func dayClock(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, let d = SuperAppTime.date(raw) else { return nil }
        if Calendar.current.isDateInToday(d) { return clockFormatter.string(from: d) }
        if Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) {
            return dayClockFormatter.string(from: d)
        }
        return yearClockFormatter.string(from: d)
    }

    static func timeRange(start: String?, finish: String?) -> String? {
        guard let startDate = SuperAppTime.date(start) else { return nil }
        let startFull = Calendar.current.isDate(startDate, equalTo: Date(), toGranularity: .year)
            ? dayClockFormatter.string(from: startDate)
            : yearClockFormatter.string(from: startDate)
        let startText = Calendar.current.isDateInToday(startDate) ? clockFormatter.string(from: startDate) : startFull
        guard let finishDate = SuperAppTime.date(finish) else { return "始于 \(startText)" }
        if Calendar.current.isDate(startDate, inSameDayAs: finishDate) {
            return "\(startText) → \(clockFormatter.string(from: finishDate))"
        }
        let finishFull = Calendar.current.isDate(finishDate, equalTo: Date(), toGranularity: .year)
            ? dayClockFormatter.string(from: finishDate)
            : yearClockFormatter.string(from: finishDate)
        return "\(startFull) → \(finishFull)"
    }

    /// 秒数 -> 45秒 / 12分钟 / 1小时5分钟 / 2天3小时
    static func duration(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        guard let total = Int(exactly: seconds.rounded()) else { return nil }
        if total < 60 { return "\(total)秒" }
        if total < 3600 { return "\(total / 60)分钟" }
        if total < 86400 {
            let h = total / 3600
            let m = (total % 3600) / 60
            return m == 0 ? "\(h)小时" : "\(h)小时\(m)分钟"
        }
        let d = total / 86400
        let h = (total % 86400) / 3600
        return h == 0 ? "\(d)天" : "\(d)天\(h)小时"
    }

    static func ago(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        if seconds < 5 { return "刚刚" }
        guard let d = duration(seconds) else { return nil }
        return "\(d)前"
    }

    /// 心跳年龄：优先后端给的 age，其次用 heartbeat_at 与现在差。
    static func heartbeatAge(ageSeconds: Double?, at raw: String?) -> String? {
        if let age = ageSeconds, age.isFinite, age >= 0 {
            if let text = ago(age) { return text }
        }
        if let d = SuperAppTime.date(raw) {
            let delta = Date().timeIntervalSince(d)
            if delta >= 0 { return ago(delta) }
        }
        return nil
    }

    static func points(_ v: Double?) -> String {
        guard let v, v.isFinite, v >= 0 else { return "—" }
        if v == v.rounded(), let i = Int(exactly: v) { return String(i) }
        return String(format: "%.1f", v)
    }
}

// MARK: - 脉冲状态点

private struct PulseDot: View {
    var color: Color
    var pulse: Bool = false
    var size: CGFloat = 10

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - 主视图

struct DispatchVizView: View {
    private enum MemberFilter: String, CaseIterable, Identifiable {
        case working, standby, timeout, failure, human
        var id: String { rawValue }
        var title: String {
            switch self {
            case .working: return "干活"
            case .standby: return "待命"
            case .timeout: return "超时"
            case .failure: return "异常"
            case .human: return "等人工"
            }
        }
    }

    @Environment(\.superAppTabActive) private var superAppTabActive
    @StateObject private var store = DispatchStore()
    @State private var selectedMemberFilter: MemberFilter?

    var body: some View {
        Group {
            if let payload = store.payload {
                content(payload)
            } else if let error = store.error, !store.loading {
                ATCard {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(Typo.ui(14, .semibold))
                            .foregroundStyle(Palette.warn)
                            .accessibilityHidden(true)
                        Text("暂时读不到调度数据")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.text)
                        Spacer(minLength: Space.xs)
                        Button("重试") {
                            Task { await store.refresh() }
                        }
                        .font(Typo.ui(13, .semibold))
                        .foregroundStyle(store.loading ? Palette.dim : Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .buttonStyle(.plain)
                        .disabled(store.loading)
                        .accessibilityHint(store.loading ? "正在重新读取" : error.message)
                    }
                    .frame(minHeight: 36)
                }
            } else {
                ATCard {
                    ATLoadingRow(text: "正在读取调度数据…")
                }
            }
        }
        .task(id: superAppTabActive) {
            guard superAppTabActive else { return }
            await store.refresh()
            // 调度页停留期间每 30 秒自动刷新；隐藏 tab 时 task 取消即停
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { break }
                await store.refresh()
            }
        }
    }

    @ViewBuilder
    private func content(_ p: DispatchPayload) -> some View {
        LazyVStack(alignment: .leading, spacing: Space.md) {
            header(p)
            if p.ok != true {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Palette.warn)
                    Text("调度数据未确认完整，以下是已返回的部分。")
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Typo.auxText)
                .accessibilityElement(children: .combine)
            }
            if store.error != nil {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                        .foregroundStyle(Palette.warn)
                    Text("刷新失败，当前显示上次读取的数据。")
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Typo.auxText)
                .accessibilityElement(children: .combine)
            }
            statusBand(p)
            if let items = p.queue?.items, !items.isEmpty {
                queueCard(items)
                if let count = p.queue?.count, count > items.count {
                    let stale = store.error != nil || p.ok != true
                    Text((stale ? "上次读取：" : "") + "队列共 \(count) 项，仅返回 \(items.count) 项明细。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ATCard {
                    Label(queueEmptyText(queueForEmpty(p)), systemImage: "tray")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            membersCard(p.ok == true ? p.members : (p.members?.isEmpty == true ? nil : p.members))
            timelineCard(p.ok == true ? p.orders : (p.orders?.isEmpty == true ? nil : p.orders), stats: p.stats)
            routingCard(p.routing)
            pointsCard(p.points)
        }
        .padding(.bottom, 112)
    }

    private func queueForEmpty(_ p: DispatchPayload) -> DispatchPayload.Queue? {
        guard p.ok == true else {
            if let count = p.queue?.count {
                if count > 0 { return p.queue }
                return nil
            }
            if p.queue?.items == nil { return p.queue }
            return nil
        }
        return p.queue
    }

    private func queueEmptyText(_ queue: DispatchPayload.Queue?) -> String {
        let oldPrefix = (store.error == nil && store.payload?.ok == true) ? "" : "上次读取："
        if let count = queue?.count {
            if count > 0 {
                return oldPrefix + "队列中有 \(count) 项积压，明细还没拿到。"
            }
            if count == 0 {
                return oldPrefix + "当前队列为空。"
            }
            return oldPrefix + "还没拿到队列数据。"
        }
        if let items = queue?.items, items.isEmpty {
            return oldPrefix + "当前队列为空。"
        }
        return oldPrefix + "还没拿到队列数据。"
    }

    private func header(_ p: DispatchPayload) -> some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            Text("调度跟踪")
                .font(Typo.moduleTitle)
                .foregroundStyle(Palette.text)
            if let updated = DispatchFmt.dayClock(p.generatedAt) {
                Text("\(store.error == nil && p.ok == true ? "更新于" : "上次更新于") \(updated)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Palette.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.sm)
            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .opacity(store.loading ? 0.35 : 1)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.loading)
            .accessibilityLabel("刷新调度数据")
        }
        .padding(.horizontal, Space.xxs)
    }

    // MARK: 顶部状态带

    private func statusBand(_ p: DispatchPayload) -> some View {
        let queueCount: Int? = p.queue.flatMap { queue -> Int? in
            if let reported = queue.count {
                guard reported >= 0 else { return nil }
                let count = max(reported, queue.items?.count ?? 0)
                if p.ok != true && count == 0 { return nil }
                return count
            }
            guard let items = queue.items else { return nil }
            if items.isEmpty { return p.ok == true ? 0 : nil }
            return p.ok == true ? items.count : nil
        }
        let stats = p.stats
        let runningCount: Int? = stats?.running.flatMap { value -> Int? in value >= 0 && (p.ok == true || value > 0) ? value : nil }
        let todayCompletedCount: Int? = stats?.todayCompleted.flatMap { value -> Int? in value >= 0 && (p.ok == true || value > 0) ? value : nil }
        let todayTotalCount: Int? = stats?.todayTotal.flatMap { value -> Int? in value >= 0 && (p.ok == true || value > 0) ? value : nil }
        let successPercentValue: Double? = stats?.successPercent.flatMap { value -> Double? in value.isFinite && value >= 0 && (p.ok == true || value > 0) ? value : nil }
        let avgDurationValue: Double? = stats?.avgDurationSeconds.flatMap { value -> Double? in value.isFinite && value >= 0 && (p.ok == true || value > 0) ? value : nil }
        let memberWorking = p.members.flatMap { list -> Int? in
            if list.isEmpty { return p.ok == true ? 0 : nil }
            guard list.allSatisfy({ member in
                let status = (member.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !status.isEmpty && status != "unknown"
            }) else { return nil }
            let working = list.filter(\.isWorking).count
            if p.ok != true && working == 0 { return nil }
            return working
        }
        let memberIdle: Int? = p.members.flatMap { list -> Int? in
            guard !list.isEmpty, list.allSatisfy({ member in
                let status = (member.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !status.isEmpty && status != "unknown"
            }) else { return nil }
            let idle = list.filter { !$0.isWorking }.count
            if p.ok != true && idle == 0 { return nil }
            return idle
        }
        let attention = p.members?.filter(\.needsAttention).count
        return ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack(alignment: .top, spacing: Space.sm) {
                    statCell(label: "执行中任务", value: runningCount.map(Double.init),
                             color: (runningCount ?? 0) > 0 ? Palette.accent : Palette.text)
                    statCell(label: "干活成员", value: memberWorking.map(Double.init),
                             color: (memberWorking ?? 0) > 0 ? Palette.accent : Palette.text)
                    statCell(label: "队列积压", value: queueCount.map(Double.init),
                             color: (queueCount ?? 0) > 0 ? Palette.warn : Palette.text)
                    statCell(label: "今日完成", value: todayCompletedCount.map(Double.init),
                             color: (todayCompletedCount ?? 0) > 0 ? Palette.ok : Palette.text)
                }
                if let memberIdle, let attention {
                    let summary = memberIdle > 0
                        ? (attention > 0
                           ? "另有 \(memberIdle) 名成员未在干活，其中 \(attention) 名需要处理。"
                           : "另有 \(memberIdle) 名成员未在干活，包含待命、空闲或状态未分类成员。")
                        : (attention == 0 && (memberWorking ?? 0) > 0 ? "所有已上报成员都在干活。" : "状态未知")
                    Text((store.error == nil && store.payload?.ok == true) ? summary : "上次读取：\(summary)")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider().overlay(Palette.stroke.opacity(0.6))
                HStack(alignment: .top, spacing: Space.sm) {
                    statCell(label: "成功率", value: successPercentValue,
                             decimals: 1, suffix: "%",
                             color: (successPercentValue ?? 0) > 0 ? Palette.accent : Palette.text,
                             compact: true)
                    statCell(label: "今日总计", value: todayTotalCount.map(Double.init), compact: true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("平均时长")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        Text(DispatchFmt.duration(avgDurationValue) ?? "暂无")
                            .font(Typo.ui(20, .semibold))
                            .monospacedDigit()
                            .foregroundStyle(avgDurationValue == nil ? Palette.dim : Palette.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func statCell(label: String, value: Double?, decimals: Int = 0,
                          suffix: String = "", color: Color = Palette.text,
                          compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
            RollingNumber(value: value, decimals: decimals, suffix: suffix,
                          font: Typo.mono(compact ? 20 : 22, .semibold), color: color)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: 队列积压明细

    private func queueCard(_ items: [DispatchPayload.Queue.Item]) -> some View {
        ATCard {
            LazyVStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(title: "排队中",
                              trailing: {
                                  let stale = store.error != nil || store.payload?.ok != true
                                  if items.isEmpty && stale { return "上次读取：暂未获取" }
                                  let countText = items.count > 50 ? "\(items.count) 条（显示前 50）" : "\(items.count) 条"
                                  return (stale ? "上次读取：" : "") + countText
                              }(),
                              symbol: "hourglass")
                let shown = Array(items.prefix(50))
                ForEach(Array(shown.enumerated()), id: \.offset) { _, item in
                    let overdueKnown = (item.ageSeconds ?? -1) >= 0 && (item.timeoutS ?? -1) >= 0
                    let overdue = overdueKnown && (item.ageSeconds ?? 0) > (item.timeoutS ?? .infinity)
                    HStack(alignment: .top, spacing: Space.sm) {
                        PulseDot(color: overdue ? Palette.danger : (overdueKnown ? Palette.accent : Palette.inactive), size: 8)
                            .padding(.top, Space.xs)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(item.titleText)
                                .font(Typo.bodyText)
                                .foregroundStyle(Palette.text)
                                .lineLimit(2)
                            Text(queueMeta(item))
                                .font(Typo.mono(12))
                                .monospacedDigit()
                                .foregroundStyle(overdue ? Palette.danger : Palette.dim)
                            Text(overdue ? "已超时" : (overdueKnown ? "正常排队" : "超时状态未知"))
                                .font(Typo.ui(11, .semibold))
                                .foregroundStyle(overdue ? Palette.danger : (overdueKnown ? Palette.accent : Palette.dim))
                        }
                        Spacer(minLength: Space.sm)
                        if let age = DispatchFmt.duration(item.ageSeconds) {
                            Text("已等 \(age)")
                                .font(Typo.mono(11, .medium))
                                .foregroundStyle(overdue ? Palette.danger : Palette.dim)
                        }
                    }
                    .frame(minHeight: 44, alignment: .top)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func queueMeta(_ item: DispatchPayload.Queue.Item) -> String {
        var parts: [String] = []
        if let to = item.to, !to.isEmpty { parts.append("→ \(to)") }
        if let at = DispatchFmt.dayClock(item.queuedAt) { parts.append("入队 \(at)") }
        if let timeout = DispatchFmt.duration(item.timeoutS) { parts.append("超时 \(timeout)") }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    // MARK: 成员卡

    private func membersCard(_ members: [DispatchPayload.Member]?) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(
                    title: "成员",
                    trailing: members.flatMap { list -> String? in
                        guard !list.isEmpty else { return nil }
                        let oldPrefix = (store.error == nil && store.payload?.ok == true) ? "" : "上次读取："
                        let known = list.filter { member in
                            let status = (member.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            return !status.isEmpty && status != "unknown"
                        }
                        guard !known.isEmpty else { return oldPrefix + "状态未知" }
                        if store.payload?.ok != true { return oldPrefix + "部分成员状态暂未确认" }
                        let unknownCount = list.filter { member in
                            let status = (member.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            return status.isEmpty || status == "unknown"
                        }.count
                        if unknownCount == list.count { return oldPrefix + "状态未知" }
                        let attention = list.filter(\.needsAttention).count
                        if attention > 0 {
                            return oldPrefix + (unknownCount > 0 ? "\(attention) 名成员需要处理，\(unknownCount) 名状态未确认" : "\(attention) 名成员需要处理")
                        }
                        let working = list.filter(\.isWorking).count
                        if working > 0 {
                            return oldPrefix + (unknownCount > 0 ? "\(working) 名成员正在工作，\(unknownCount) 名状态未确认" : "\(working) 名成员正在工作")
                        }
                        let standby = list.filter { ["idle", "standby", "available", "ready"].contains(($0.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }.count
                        if standby == list.count { return oldPrefix + "成员当前均在待命或空闲" }
                        return oldPrefix + (unknownCount > 0 ? "部分成员状态暂未确认" : "部分成员未在干活")
                    },
                    symbol: "person.3.fill"
                )
                if let members, !members.isEmpty {
                    HStack(spacing: Space.xs) {
                        ForEach(MemberFilter.allCases) { filter in
                            memberFilterCell(filter, members: members)
                        }
                    }

                    let priorityMembers = members.filter { $0.isPriorityMember && matchesMemberFilter($0, selectedMemberFilter) }
                    let working = priorityMembers.filter(\.needsAttention) + priorityMembers.filter { !$0.needsAttention }
                    let notWorking = members.filter { !$0.isPriorityMember && matchesMemberFilter($0, selectedMemberFilter) }
                    let commonHeartbeat = commonHeartbeatText(notWorking)
                    let hasUnknownStatus = members.contains { member in
                        let status = (member.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        return status.isEmpty || status == "unknown"
                    }
                    if working.isEmpty && notWorking.isEmpty {
                        let emptyText = (hasUnknownStatus || store.payload?.ok != true) ? "状态未知" : "该筛选下暂无成员"
                        Text((store.error == nil && store.payload?.ok == true) ? emptyText : "上次读取：\(emptyText)")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .frame(minHeight: 32, alignment: .leading)
                    }
                    ForEach(Array(working.enumerated()), id: \.offset) { pair in
                        memberRow(pair.element)
                        if pair.offset < working.count - 1 || !notWorking.isEmpty {
                            Divider().overlay(Palette.stroke.opacity(0.45))
                        }
                    }
                    if !notWorking.isEmpty, selectedMemberFilter != nil {
                        ForEach(Array(notWorking.enumerated()), id: \.offset) { pair in
                            memberRow(pair.element)
                            if pair.offset < notWorking.count - 1 {
                                Divider().overlay(Palette.stroke.opacity(0.45))
                            }
                        }
                    }
                    if !notWorking.isEmpty, selectedMemberFilter == nil {
                        DisclosureGroup {
                            LazyVStack(alignment: .leading, spacing: Space.sm) {
                                ForEach(Array(notWorking.enumerated()), id: \.offset) { pair in
                                    memberRow(pair.element, showMeta: commonHeartbeat == nil)
                                    if pair.offset < notWorking.count - 1 {
                                        Divider().overlay(Palette.stroke.opacity(0.45))
                                    }
                                }
                            }
                            .padding(.top, Space.xs)
                        } label: {
                            HStack(spacing: Space.xs) {
                                PulseDot(color: Palette.inactive, size: 8)
                                Text(notWorkingGroupLabel(notWorking))
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: Space.xs)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .tint(Palette.accent)
                    }
                } else {
                    let stale = store.error != nil || store.payload?.ok != true
                    let unavailable = members == nil || store.payload?.ok != true
                    let emptyText = unavailable ? "成员数据暂未获取" : "暂无成员上报"
                    Label(stale ? "上次读取：\(emptyText)" : emptyText, systemImage: "person.3")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(minHeight: 32, alignment: .leading)
                }
            }
        }
    }

    private func memberFilterCell(_ filter: MemberFilter, members: [DispatchPayload.Member]) -> some View {
        let statusesKnown = store.payload?.ok == true && store.error == nil && members.allSatisfy { member in
            let status = (member.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !status.isEmpty && status != "unknown"
        }
        let count: Int? = statusesKnown ? members.filter { matchesMemberFilter($0, filter) }.count : nil
        let countText = count.map { String($0) } ?? "—"
        let color: Color
        if let count {
            color = count == 0 ? Palette.dim : (filter == .failure ? Palette.danger : (filter == .working ? Palette.accent : Palette.text))
        } else {
            color = Palette.dim
        }
        let selected = selectedMemberFilter == filter
        return Button {
            selectedMemberFilter = selected ? nil : filter
        } label: {
            VStack(spacing: Space.xxs) {
                Text(countText)
                    .font(Typo.ui(16, .semibold))
                    .foregroundStyle(color)
                Text(filter.title)
                    .font(Typo.ui(11))
                    .foregroundStyle(Palette.dim)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(selected ? Palette.accent.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(filter.title) \(countText) 人")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func matchesMemberFilter(_ m: DispatchPayload.Member, _ filter: MemberFilter?) -> Bool {
        guard let filter else { return true }
        let status = (m.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch filter {
        case .working: return m.isWorking
        case .standby: return ["idle", "standby", "available", "ready"].contains(status)
        case .timeout: return ["timeout", "timed_out"].contains(status)
        case .failure: return m.needsAttention
        case .human: return ["needs_approval", "waiting_human", "awaiting_human"].contains(status)
        }
    }

    private func commonHeartbeatText(_ members: [DispatchPayload.Member]) -> String? {
        guard !members.isEmpty else { return nil }
        let ages = members.map { DispatchFmt.heartbeatAge(ageSeconds: $0.heartbeatAgeSeconds, at: $0.heartbeatAt) }
        guard let first = ages.first ?? nil, ages.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    private func notWorkingGroupLabel(_ members: [DispatchPayload.Member]) -> String {
        let unknownCount = members.filter { member in
            let status = (member.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return status.isEmpty || status == "unknown"
        }.count
        let base: String
        if unknownCount == 0 {
            base = "其余 \(members.count) 名成员未在干活"
        } else if unknownCount == members.count {
            base = "其余 \(members.count) 名成员状态未知"
        } else {
            base = "其余 \(members.count) 名成员中有 \(members.count - unknownCount) 名未在干活，\(unknownCount) 名状态未知"
        }
        guard let heartbeat = commonHeartbeatText(members) else { return base }
        return "\(base) · 心跳均 \(heartbeat)"
    }

    private func memberRow(_ m: DispatchPayload.Member, showMeta: Bool = true) -> some View {
        let color = StatusPalette.color(for: m.status)
        return HStack(alignment: .top, spacing: Space.sm) {
            PulseDot(color: color, pulse: m.isWorking)
                .padding(.top, Space.xs)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xs) {
                    Text((m.name ?? "").isEmpty ? "未命名成员" : (m.name ?? ""))
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(StatusPalette.teamLabel(for: m.status))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(color)
                        .padding(.horizontal, Space.xs)
                        .padding(.vertical, Space.xxs)
                        .background(color.opacity(0.12), in: Capsule())
                }
                if m.isWorking {
                    Text(memberTaskText(m))
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .lineLimit(2)
                }
                if let meta = memberMeta(m, showHeartbeat: showMeta) {
                    Text(meta)
                        .font(Typo.mono(11))
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if m.isWorking {
                Spacer(minLength: Space.sm)
                VStack(alignment: .trailing, spacing: Space.xxs) {
                    Text("已工作")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    let workingText = DispatchFmt.duration(m.workingSeconds)
                    Text(workingText ?? "—")
                        .font(Typo.mono(12, .semibold))
                        .foregroundStyle(workingText == nil ? Palette.dim : Palette.text)
                }
            }
        }
        .frame(minHeight: 44, alignment: .top)
        .accessibilityElement(children: .combine)
    }

    private func memberTaskText(_ m: DispatchPayload.Member) -> String {
        if let task = m.task, !task.isEmpty { return task }
        return m.isWorking ? "状态上报为工作中，任务内容暂未获取" : "当前无任务上报"
    }

    private func memberMeta(_ m: DispatchPayload.Member, showHeartbeat: Bool = true) -> String? {
        var parts: [String] = []
        if let since = DispatchFmt.dayClock(m.since) { parts.append("始于 \(since)") }
        if showHeartbeat {
            if let age = DispatchFmt.heartbeatAge(ageSeconds: m.heartbeatAgeSeconds, at: m.heartbeatAt) {
                parts.append("心跳 \(age)")
            } else {
                parts.append("心跳暂无")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: 任务时间线

    private func timelineCard(_ orders: [DispatchPayload.Order]?,
                              stats: DispatchPayload.Stats?) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(
                    title: "任务时间线",
                    trailing: orders.map { list in
                        let stale = store.error != nil || store.payload?.ok != true
                        if list.isEmpty && store.payload?.ok != true { return "上次读取：任务记录暂未获取" }
                        return (stale ? "上次读取：" : "") + "共 \(list.count) 条"
                    },
                    symbol: "timeline.selection"
                )
                if let orders, !orders.isEmpty {
                    let shown = Array(orders.prefix(20))
                    ZStack(alignment: .topLeading) {
                        Rectangle()
                            .fill(Palette.stroke)
                            .frame(width: 2)
                            .offset(x: 8)
                            .padding(.vertical, Space.sm)
                        LazyVStack(alignment: .leading, spacing: Space.md) {
                            ForEach(Array(shown.enumerated()), id: \.offset) { _, order in
                                timelineRow(order)
                            }
                        }
                    }
                    if orders.count > shown.count {
                        let stale = store.error != nil || store.payload?.ok != true
                        Text((stale ? "上次读取：" : "") + "仅显示前 \(shown.count) 条，共 \(orders.count) 条")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                } else {
                    let stale = store.error != nil || store.payload?.ok != true
                    let unavailable = orders == nil || store.error != nil || store.payload?.ok != true
                    let emptyText = unavailable ? "任务记录暂未获取" : "暂时没有任务记录"
                    Label(stale ? "上次读取：\(emptyText)" : emptyText, systemImage: "timeline.selection")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(minHeight: 32, alignment: .leading)
                }
            }
        }
    }

    private func timelineRow(_ o: DispatchPayload.Order) -> some View {
        let color = orderColor(o.status)
        return HStack(alignment: .top, spacing: Space.sm) {
            PulseDot(color: color, pulse: isRunning(o.status))
                .frame(width: 18)
                .padding(.top, Space.xxs)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(o.titleText)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                Text(orderMeta(o))
                    .font(Typo.mono(11))
                    .monospacedDigit()
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if let summary = o.summary, !summary.isEmpty {
                    DisclosureGroup {
                        Text(summary)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    } label: {
                        Text("查看任务摘要")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .tint(Palette.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44, alignment: .top)
    }

    private func orderMeta(_ o: DispatchPayload.Order) -> String {
        var parts: [String] = []
        if let member = o.member, !member.isEmpty { parts.append(member) }
        parts.append(orderLabel(o.status))
        if let range = DispatchFmt.timeRange(start: o.startedAt, finish: o.finishedAt) {
            parts.append(range)
        }
        if let duration = DispatchFmt.duration(o.durationSeconds) {
            parts.append("耗时 \(duration)")
        }
        return parts.joined(separator: " · ")
    }

    private func isRunning(_ status: String?) -> Bool {
        ["running", "working", "executing", "in_progress"].contains((status ?? "").lowercased())
    }

    private func orderColor(_ status: String?) -> Color {
        switch (status ?? "").lowercased() {
        case "failed", "error", "timeout", "timed_out": return Palette.danger
        case "completed", "success", "succeeded", "done": return Palette.ok
        case "running", "working", "executing", "in_progress": return Palette.accent
        case "queued", "pending", "waiting", "assigned": return Palette.warn
        case "cancelled", "canceled": return Palette.dim
        default: return Palette.dim
        }
    }

    private func orderLabel(_ status: String?) -> String {
        switch (status ?? "").lowercased() {
        case "failed", "error": return "失败"
        case "timeout", "timed_out": return "超时"
        case "completed", "success", "succeeded", "done": return "已完成"
        case "running", "working", "executing", "in_progress": return "运行中"
        case "queued", "pending": return "排队中"
        case "waiting": return "等待中"
        case "assigned": return "已分配"
        case "cancelled", "canceled": return "已取消"
        case "": return "状态未知"
        default: return "状态未知"
        }
    }

    // MARK: 路由健康

    private func routingCard(_ routing: DispatchPayload.Routing?) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(
                    title: "路由健康",
                    trailing: routingHealthLabel(routing),
                    symbol: "arrow.triangle.branch"
                )
                if let routing {
                    HStack(spacing: Space.md) {
                        healthItem(name: "wb2api", ok: routing.wb2apiOk)
                        healthItem(name: "调度", ok: routing.dispatchOk)
                        Spacer(minLength: 0)
                    }
                    let defaultRoute = (routing.routerDefault ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    MetricRow(label: "默认路由", value: ((store.error == nil && store.payload?.ok == true) ? "" : "上次读取：") + (defaultRoute.isEmpty ? "—" : defaultRoute))
                    if let routes = routing.routes, !routes.isEmpty {
                        Divider().overlay(Palette.stroke.opacity(0.45))
                        ForEach(Array(routes.enumerated()), id: \.offset) { pair in
                            let slotText = (pair.element.slot ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let targetText = (pair.element.target ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            HStack(spacing: Space.xs) {
                                Text(slotText.isEmpty ? "—" : slotText)
                                    .font(Typo.mono(11.5))
                                    .foregroundStyle(Palette.dim)
                                Image(systemName: "arrow.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Palette.dim)
                                    .accessibilityHidden(true)
                                Text(targetText.isEmpty ? "—" : targetText)
                                    .font(.caption.monospacedDigit().weight(.medium))
                                    .foregroundStyle(Palette.text)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .monospacedDigit()
                            .frame(minHeight: 44, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                    } else {
                        let oldPrefix = (store.error == nil && store.payload?.ok == true) ? "" : "上次读取："
                        let missing = routing.routes == nil || store.error != nil || routing.ok != true || routing.wb2apiOk != true || routing.dispatchOk != true || store.payload?.ok != true
                        Label(oldPrefix + (missing ? "路由表暂未获取" : "暂无路由配置"), systemImage: "arrow.triangle.branch")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .frame(minHeight: 32, alignment: .leading)
                    }
                    if let providers = routing.providers, !providers.isEmpty {
                        Divider().overlay(Palette.stroke.opacity(0.45))
                        ForEach(Array(providers.enumerated()), id: \.offset) { pair in
                            let oldPrefix = (store.error == nil && store.payload?.ok == true) ? "" : "上次读取："
                            let modelsText: String = {
                                if !pair.element.models.isEmpty {
                                    return pair.element.models.joined(separator: "、")
                                }
                                if !pair.element.modelsKnown || store.error != nil || store.payload?.ok != true || routing.ok != true || routing.wb2apiOk != true || routing.dispatchOk != true {
                                    return "模型列表暂未获取"
                                }
                                return "还没有模型列表"
                            }()
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text((pair.element.name ?? "").isEmpty ? "未命名服务商" : (pair.element.name ?? ""))
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                Text(oldPrefix + modelsText)
                                    .font(Typo.mono(11))
                                    .foregroundStyle(Palette.dim)
                                    .lineLimit(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } else {
                        let oldPrefix = (store.error == nil && store.payload?.ok == true) ? "" : "上次读取："
                        let missing = routing.providers == nil || store.error != nil || routing.ok != true || routing.wb2apiOk != true || routing.dispatchOk != true || store.payload?.ok != true
                        Label(oldPrefix + (missing ? "服务商信息暂未获取" : "暂无服务商信息"), systemImage: "cube")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .frame(minHeight: 32, alignment: .leading)
                    }
                } else {
                    let oldPrefix = (store.error == nil && store.payload?.ok == true) ? "" : "上次读取："
                    Label(oldPrefix + "路由数据暂未获取", systemImage: "arrow.triangle.branch")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(minHeight: 32, alignment: .leading)
                }
            }
        }
    }

    private func healthItem(name: String, ok: Bool?) -> some View {
        let label = healthLabel(ok)
        let text = (store.error != nil || store.payload?.ok != true) ? "上次\(label)" : label
        return ATStatusDot(color: healthColor(ok), text: "\(name) · \(text)")
            .accessibilityLabel("\(name) 状态：\(text)")
    }

    private func routingHealthLabel(_ routing: DispatchPayload.Routing?) -> String {
        let stale = store.error != nil || store.payload?.ok != true
        guard let routing else { return stale ? "上次未知" : "未知" }
        let flags = [routing.ok, routing.wb2apiOk, routing.dispatchOk]
        let label: String
        if flags.contains(where: { $0 == false }) {
            label = "异常"
        } else if flags.allSatisfy({ $0 == true }) {
            label = "正常"
        } else {
            label = "未知"
        }
        return stale ? "上次\(label)" : label
    }

    private func healthLabel(_ ok: Bool?) -> String {
        guard let ok else { return "未知" }
        return ok ? "正常" : "异常"
    }

    private func healthColor(_ ok: Bool?) -> Color {
        guard let ok else { return Palette.dim }
        return ok ? Palette.ok : Palette.danger
    }

    // MARK: 积分曲线

    private func pointsHeaderTrailing(_ points: DispatchPayload.Points?, budget: Double?) -> String {
        guard let points = points else {
            let stale = store.error != nil || store.payload?.ok != true
            return (stale ? "上次读取：" : "") + "暂未获取"
        }
        let confirmed = store.payload?.ok == true
        let todayUsed = points.todayUsed.flatMap { value -> Double? in
            value.isFinite && value >= 0 && (confirmed || value > 0) ? value : nil
        }
        let todayText = todayUsed.map { DispatchFmt.points($0) } ?? "—"
        var text = "今日 \(todayText)"
        if let limit = budget { text += " / 预算 \(DispatchFmt.points(limit))" }
        if let used = todayUsed, let limit = budget, used > limit { text += " · 已超预算" }
        let stale = store.error != nil || !confirmed
        return stale ? "上次读取：\(text)" : text
    }

    private func hourlySeriesUnknown(_ points: DispatchPayload.Points?, cumulativeEmpty: Bool) -> Bool {
        guard let hourly = points?.hourly else { return true }
        if !hourly.isEmpty && cumulativeEmpty { return true }
        if (store.error != nil || store.payload?.ok != true) && hourly.isEmpty { return true }
        return false
    }

    private func dailySeriesUnknown(_ points: DispatchPayload.Points?, recentDaily: [DispatchPayload.Points.Daily]) -> Bool {
        guard let daily = points?.daily else { return true }
        let confirmed = store.payload?.ok == true
        if !recentDaily.isEmpty && recentDaily.allSatisfy({ item in
            guard let used = item.used else { return true }
            return !used.isFinite || used < 0 || (!confirmed && used == 0)
        }) { return true }
        if (store.error != nil || !confirmed) && daily.isEmpty { return true }
        return false
    }

    private func pointsCard(_ points: DispatchPayload.Points?) -> some View {
        let confirmed = store.payload?.ok == true
        let budget = points?.teamBudget.flatMap { value -> Double? in
            value.isFinite && value >= 0 && (confirmed || value > 0) ? value : nil
        }
        let cumulative = cumulativeSeries(points)
        let sortedDaily = (points?.daily ?? []).sorted { ($0.date ?? "") < ($1.date ?? "") }
        let recentDaily = Array(sortedDaily.suffix(7))
        let daily = recentDaily.filter { item in
            guard let used = item.used else { return false }
            return used.isFinite && used >= 0 && (confirmed || used > 0)
        }
        let hourlyUnknown = hourlySeriesUnknown(points, cumulativeEmpty: cumulative.isEmpty)
        let dailyUnknown = dailySeriesUnknown(points, recentDaily: recentDaily)
        return ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(
                    title: "积分",
                    trailing: pointsHeaderTrailing(points, budget: budget),
                    symbol: "chart.line.uptrend.xyaxis"
                )
                if points == nil {
                    let stale = store.error != nil || store.payload?.ok != true
                    Label((stale ? "上次读取：" : "") + "积分数据暂未获取", systemImage: "chart.line.uptrend.xyaxis")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(minHeight: 32, alignment: .leading)
                } else {
                    let oldPrefix = (store.error == nil && store.payload?.ok == true) ? "" : "上次读取："
                    cumulativeChart(cumulative, budget: budget, emptyMessage: oldPrefix + (hourlyUnknown ? "今日积分曲线暂未获取" : "暂无今日积分曲线数据"))
                    Divider().overlay(Palette.stroke.opacity(0.45))
                    Text("近 7 天")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    dailyChart(daily, emptyMessage: oldPrefix + (dailyUnknown ? "近 7 天积分数据暂未获取" : "暂无近 7 天积分数据"))
                }
            }
        }
    }

    private struct CumulativePoint: Identifiable {
        let hour: Double
        let cumulative: Double
        var id: Double { hour }
    }

    private func cumulativeSeries(_ points: DispatchPayload.Points?) -> [CumulativePoint] {
        let raw = (points?.hourly ?? [])
            .compactMap { h -> (hour: Double, used: Double?, cumulative: Double?)? in
                guard let hour = h.hour, hour.isFinite, hour >= 0, hour < 24 else { return nil }
                return (hour: hour, used: h.used, cumulative: h.cumulative)
            }
            .sorted { $0.hour < $1.hour }
        var mergedByHour: [Double: (hour: Double, used: Double?, cumulative: Double?)] = [:]
        for r in raw {
            if let old = mergedByHour[r.hour] {
                mergedByHour[r.hour] = (hour: r.hour, used: r.used ?? old.used, cumulative: r.cumulative ?? old.cumulative)
            } else {
                mergedByHour[r.hour] = r
            }
        }
        let uniqueRaw = mergedByHour.values.sorted { $0.hour < $1.hour }
        let confirmed = store.payload?.ok == true
        if uniqueRaw.contains(where: { $0.cumulative != nil }) {
            return uniqueRaw.compactMap { r -> CumulativePoint? in
                guard let cumulative = r.cumulative, cumulative.isFinite, cumulative >= 0,
                      (confirmed || cumulative > 0) else { return nil }
                return CumulativePoint(hour: r.hour, cumulative: cumulative)
            }
        }
        // 后端仅给每小时 used 时按小时累加，避免有数据却显示「暂无」；任一小时用量未知或负值则不累加，避免把未知当 0
        guard uniqueRaw.allSatisfy({ r in
            guard let used = r.used else { return false }
            return used.isFinite && used >= 0 && (confirmed || used > 0)
        }) else { return [] }
        var running = 0.0
        return uniqueRaw.compactMap { r -> CumulativePoint? in
            guard let used = r.used, used.isFinite, used >= 0, (confirmed || used > 0) else { return nil }
            running += used
            return CumulativePoint(hour: r.hour, cumulative: running)
        }
    }

    @ViewBuilder
    private func cumulativeChart(_ series: [CumulativePoint], budget: Double?, emptyMessage: String) -> some View {
        let peak: Double = max(1, max(budget ?? 0, series.map { $0.cumulative }.max() ?? 0))
        if series.isEmpty {
            ATEmptyState(symbol: "chart.line.uptrend.xyaxis", message: emptyMessage, actionTitle: nil, action: nil)
        } else {
            Chart {
                ForEach(series) { point in
                    AreaMark(
                        x: .value("小时", point.hour),
                        y: .value("累计积分", point.cumulative)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Palette.accent.opacity(0.32), Palette.accent.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                ForEach(series) { point in
                    LineMark(
                        x: .value("小时", point.hour),
                        y: .value("累计积分", point.cumulative)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
                }
                if let budget {
                    RuleMark(y: .value("预算", budget))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        .foregroundStyle(Palette.warn.opacity(0.85))
                        .annotation(position: .top, alignment: .leading) {
                            Text("预算 \(DispatchFmt.points(budget))")
                                .font(Typo.mono(11, .medium))
                                .foregroundStyle(Palette.text)
                        }
                }
            }
            .chartXScale(domain: 0.0...24.0)
            .chartYScale(domain: 0.0...(peak * 1.15))
            .chartXAxis {
                AxisMarks(values: [0.0, 6.0, 12.0, 18.0, 24.0]) { value in
                    AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.35))
                    AxisValueLabel {
                        if let h = value.as(Double.self), h.isFinite,
                           let hi = Int(exactly: h.rounded(.towardZero)) {
                            Text("\(hi)时")
                                .font(Typo.mono(11))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.5))
                    AxisValueLabel {
                        if let v = value.as(Double.self), v.isFinite {
                            Text(v, format: .number.precision(.fractionLength(0...1)))
                                .font(Typo.mono(11))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .frame(height: 150)
            .accessibilityLabel("今日累计积分曲线")
            .accessibilityValue("预算 \(budget.map { DispatchFmt.points($0) } ?? "—")，当前累计 \(DispatchFmt.points(series.last?.cumulative))")
        }
    }

    @ViewBuilder
    private func dailyChart(_ series: [DispatchPayload.Points.Daily], emptyMessage: String) -> some View {
        if series.isEmpty {
            ATEmptyState(symbol: "chart.bar", message: emptyMessage, actionTitle: nil, action: nil)
        } else {
            Chart {
                ForEach(Array(series.enumerated()), id: \.offset) { pair in
                    let item = pair.element
                    if let used = item.used {
                        BarMark(
                            x: .value("日期", item.label),
                            y: .value("积分", used)
                        )
                        .foregroundStyle(Palette.accent.opacity(0.85))
                        .annotation(position: .top) {
                            Text(DispatchFmt.points(used))
                                .font(Typo.mono(11))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.5))
                    AxisValueLabel {
                        if let v = value.as(Double.self), v.isFinite {
                            Text(v, format: .number.precision(.fractionLength(0...1)))
                                .font(Typo.mono(11))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let label = value.as(String.self) {
                            Text(label)
                                .font(Typo.mono(11))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .frame(height: 120)
            .accessibilityLabel("近 7 天积分柱状图")
            .accessibilityValue("共 \(series.count) 天数据，最近一日 \(DispatchFmt.points(series.last?.used))")
        }
    }

}
