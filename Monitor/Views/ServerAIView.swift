import SwiftUI

// MARK: - 3 服务器和AI资源（AllTime 步骤4：只读合并页）
//
// 骨架（她批准推荐版）：同页分段「服务器监控 / AI资源与调度」，只读。
// 数据全部复用统一接口现成路由，不新增后端：
//   服务器监控 = monitor/overview（vitals/核心服务/告警计数）
//              + monitor/services（服务列表）+ monitor/alerts（告警）
//   AI资源与调度 = team/cluster（ClusterStatusPanel，10 秒轮询）
//              + team/dispatch（队列/订单统计/积分/路由）
//              + monitor/resources（providers/NewAPI 渠道/wb2api 余额）
// 不做服务启停/重启等写操作（她没批）。本页 30 秒轮询，集群保持 10 秒。
// 失败如实显示错误，不把失败显示成 0。

// MARK: 数据模型

struct MonitorVitals: Decodable {
    let cpuPct: Double?
    let memPct: Double?
    let diskPct: Double?
    let swapPct: Double?
    enum CodingKeys: String, CodingKey {
        case cpuPct = "cpu_pct"
        case memPct = "mem_pct"
        case diskPct = "disk_pct"
        case swapPct = "swap_pct"
    }
}

struct MonitorServicesStats: Decodable {
    let total: Int?
    let okCount: Int?
    let downCount: Int?
    let unknownCount: Int?
    let disabledCount: Int?
    let downLabels: [String]?
    enum CodingKeys: String, CodingKey {
        case total
        case okCount = "ok_count"
        case downCount = "down_count"
        case unknownCount = "unknown_count"
        case disabledCount = "disabled_count"
        case downLabels = "down_labels"
    }
}

struct MonitorAlertsSummary: Decodable {
    let active: Int?
    let unacked: Int?
}

struct MonitorOverviewData: Decodable {
    let ok: Bool?
    let status: String?
    let coreOk: Int?
    let coreTotal: Int?
    let vitals: MonitorVitals?
    let services: MonitorServicesStats?
    let alerts: MonitorAlertsSummary?
    let sampleAgeSeconds: Double?
    let reasons: [String]?
    enum CodingKeys: String, CodingKey {
        case ok, status, vitals, services, alerts, reasons
        case coreOk = "core_ok"
        case coreTotal = "core_total"
        case sampleAgeSeconds = "sample_age_seconds"
    }
}

struct MonitorServiceItem: Decodable, Identifiable {
    let id: String?
    let label: String?
    let status: String?
    let core: Bool?
    let memoryMb: Double?
    let restarts: Int?
    var rowId: String {
        if let id, !id.isEmpty { return id }
        if let label, !label.isEmpty { return "svc:\(label)" }
        let mem = memoryMb.map { (value: Double) -> String in String(value) } ?? "-"
        let restart = restarts.map { (value: Int) -> String in String(value) } ?? "-"
        return "svc:\(status ?? "unknown"):\(mem):\(restart)"
    }
    enum CodingKeys: String, CodingKey {
        case id, label, status, core, restarts
        case memoryMb = "memory_mb"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = flexString(c, .id)
        label = flexString(c, .label)
        status = flexString(c, .status)
        core = flexBool(c, .core)
        memoryMb = flexDouble(c, .memoryMb)
        restarts = flexInt(c, .restarts)
    }
}

struct MonitorServicesData: Decodable {
    let items: [MonitorServiceItem]?
    let stats: MonitorServicesStats?
}

struct MonitorAlertItem: Decodable, Identifiable {
    let alertId: String?
    let severity: String?
    let state: String?
    let message: String?
    let lastAt: String?
    var id: String {
        if let alertId, !alertId.isEmpty { return alertId }
        if let message, !message.isEmpty { return "alert:\(message):\(lastAt ?? ""):\(severity ?? ""):\(state ?? "")" }
        return "alert:\(severity ?? ""):\(state ?? ""):\(lastAt ?? "")"
    }
    enum CodingKeys: String, CodingKey {
        case severity, state, message
        case alertId = "alert_id"
        case lastAt = "last_at"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        severity = flexString(c, .severity)
        state = flexString(c, .state)
        message = flexString(c, .message)
        alertId = flexString(c, .alertId)
        lastAt = flexString(c, .lastAt)
    }
}

struct MonitorAlertsData: Decodable {
    let items: [MonitorAlertItem]?
    let active: Int?
    let unacked: Int?
}

struct ResourceCount: Decodable {
    let total: Int?
    let unknownCount: Int?
    let enabledCount: Int?
    enum CodingKeys: String, CodingKey {
        case total
        case unknownCount = "unknown_count"
        case enabledCount = "enabled_count"
    }
}

struct Wb2apiBalance: Decodable {
    let ok: Bool?
    let balance: Double?
    let unit: String?
    let quality: String?
    let source: String?
    let updatedAt: String?
    let updatedTs: Int?
    enum CodingKeys: String, CodingKey {
        case ok, balance, unit, quality, source
        case updatedAt = "updated_at"
        case updatedTs = "updated_ts"
    }
}

struct MonitorResourcesData: Decodable {
    let ok: Bool?
    let providers: ResourceCount?
    let newApiChannels: ResourceCount?
    let wb2api: Wb2apiBalance?
    enum CodingKeys: String, CodingKey {
        case ok, providers, wb2api
        case newApiChannels = "new_api_channels"
    }
}

struct DispatchQueueItem: Decodable, Identifiable {
    let id: String?
    let to: String?
    let title: String?
    let ageSeconds: Int?
    var rowId: String {
        if let id, !id.isEmpty { return id }
        let age = ageSeconds.map { (value: Int) -> String in String(value) } ?? "-"
        if let title, !title.isEmpty { return "q:\(title):\(to ?? ""):\(age)" }
        return "q:\(to ?? ""):\(age)"
    }
    var titleText: String {
        let text = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "排队任务" : text
    }
    enum CodingKeys: String, CodingKey {
        case id, to, title
        case ageSeconds = "age_seconds"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = flexString(c, .id)
        to = flexString(c, .to)
        title = flexString(c, .title)
        ageSeconds = flexInt(c, .ageSeconds)
    }
}

struct TeamDispatchQueue: Decodable {
    let count: Int?
    let items: [DispatchQueueItem]?
}

struct DispatchStats: Decodable {
    let todayTotal: Int?
    let todayCompleted: Int?
    let todayFailed: Int?
    let running: Int?
    enum CodingKeys: String, CodingKey {
        case running
        case todayTotal = "today_total"
        case todayCompleted = "today_completed"
        case todayFailed = "today_failed"
    }
}

struct DispatchPoints: Decodable {
    let todayUsed: Double?
    let teamBudget: Double?
    enum CodingKeys: String, CodingKey {
        case todayUsed = "today_used"
        case teamBudget = "team_budget"
    }
}

struct DispatchRouting: Decodable {
    let ok: Bool?
    let wb2apiOk: Bool?
    let dispatchOk: Bool?
    let routerDefault: String?
    enum CodingKeys: String, CodingKey {
        case ok
        case wb2apiOk = "wb2api_ok"
        case dispatchOk = "dispatch_ok"
        case routerDefault = "router_default"
    }
}

struct MonitorProcessItem: Decodable, Identifiable {
    let pid: Int?
    let name: String?
    let rssMb: Double?
    let cpuPct: Double?
    var id: String {
        let pidText = pid.map { (value: Int) -> String in String(value) } ?? "unknown"
        return "\(pidText)-\(name ?? "")"
    }
    enum CodingKeys: String, CodingKey {
        case pid, name
        case rssMb = "rss_mb"
        case cpuPct = "cpu_pct"
    }
}

struct MonitorProcessesData: Decodable {
    let ok: Bool?
    let topCpu: [MonitorProcessItem]?
    let topMemory: [MonitorProcessItem]?
    enum CodingKeys: String, CodingKey {
        case ok
        case topCpu = "top_cpu"
        case topMemory = "top_memory"
    }
}

struct TeamDispatchData: Decodable {
    let ok: Bool?
    let queue: TeamDispatchQueue?
    let stats: DispatchStats?
    let points: DispatchPoints?
    let routing: DispatchRouting?
}

// MARK: Store

@MainActor
final class ServerAIStore: ObservableObject {
    private struct Snapshot {
        var overview: MonitorOverviewData?
        var services: [MonitorServiceItem] = []
        var servicesLoaded = false
        var sortedServices: [MonitorServiceItem] = []
        var priorityServices: [MonitorServiceItem] = []
        var servicesStats: MonitorServicesStats?
        var alerts: MonitorAlertsData?
        var activeAlerts: [MonitorAlertItem] = []
        var resources: MonitorResourcesData?
        var dispatch: TeamDispatchData?
        var processes: MonitorProcessesData?
        var errors: [String: String] = [:]
        var errorRows: [(key: String, label: String, message: String)] = []
        var fetchedAt: Date?
    }

    @Published private var snapshot = Snapshot()
    @Published private(set) var inFlight = false

    var overview: MonitorOverviewData? { snapshot.overview }
    var services: [MonitorServiceItem] { snapshot.services }
    var servicesLoaded: Bool { snapshot.servicesLoaded }
    var sortedServices: [MonitorServiceItem] { snapshot.sortedServices }
    var priorityServices: [MonitorServiceItem] { snapshot.priorityServices }
    var servicesStats: MonitorServicesStats? { snapshot.servicesStats }
    var alerts: MonitorAlertsData? { snapshot.alerts }
    var activeAlerts: [MonitorAlertItem] { snapshot.activeAlerts }
    var resources: MonitorResourcesData? { snapshot.resources }
    var dispatch: TeamDispatchData? { snapshot.dispatch }
    var processes: MonitorProcessesData? { snapshot.processes }
    var errors: [String: String] { snapshot.errors }
    var errorRows: [(key: String, label: String, message: String)] { snapshot.errorRows }
    var fetchedAt: Date? { snapshot.fetchedAt }

    func load() async {
        guard !Task.isCancelled, !inFlight else { return }
        inFlight = true
        defer { inFlight = false }
        var next = snapshot
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            next.errors = [
                "all": "尚未配置服务器", "overview": "尚未配置服务器", "services": "尚未配置服务器",
                "alerts": "尚未配置服务器", "dispatch": "尚未配置服务器",
                "resources": "尚未配置服务器", "processes": "尚未配置服务器"
            ]
            next.errorRows = Self.makeErrorRows(next.errors)
            snapshot = next
            return
        }
        var newErrors: [String: String] = [:]
        if Task.isCancelled { return }
        do {
            let r: (data: MonitorOverviewData, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.monitorOverview)
            if r.data.ok != true {
                let reason = (r.data.reasons ?? [])
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "；")
                newErrors["overview"] = reason.isEmpty ? "服务器概览异常" : reason
            } else {
                next.overview = r.data
            }
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { return }
            newErrors["overview"] = Self.message(error, "读取服务器概览失败")
        }
        if Task.isCancelled { return }
        do {
            let r: (data: MonitorServicesData, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.monitorServices,
                                  query: [URLQueryItem(name: "limit", value: "50")])
            if let items = r.data.items {
                next.services = items
                next.servicesLoaded = true
                next.servicesStats = r.data.stats
                next.sortedServices = Self.sortServices(next.services)
                next.priorityServices = Self.makePriorityServices(next.sortedServices)
            } else {
                newErrors["services"] = "服务列表暂未获取"
            }
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { return }
            newErrors["services"] = Self.message(error, "读取服务列表失败")
        }
        if Task.isCancelled { return }
        do {
            let r: (data: MonitorAlertsData, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.monitorAlerts,
                                  query: [URLQueryItem(name: "limit", value: "20")])
            if let items = r.data.items {
                next.alerts = r.data
                next.activeAlerts = Self.filterActiveAlerts(items)
            } else {
                newErrors["alerts"] = "告警列表暂未获取"
            }
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { return }
            newErrors["alerts"] = Self.message(error, "读取告警失败")
        }
        if Task.isCancelled { return }
        do {
            let r: (data: TeamDispatchData, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.teamDispatch)
            if r.data.ok != true {
                newErrors["dispatch"] = "调度数据不可用"
            } else {
                next.dispatch = r.data
            }
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { return }
            newErrors["dispatch"] = Self.message(error, "读取调度状态失败")
        }
        if Task.isCancelled { return }
        do {
            let r: (data: MonitorResourcesData, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.monitorResources)
            if r.data.ok != true {
                newErrors["resources"] = "AI 资源探测未通过"
            } else {
                next.resources = r.data
            }
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { return }
            newErrors["resources"] = Self.message(error, "读取 AI 资源失败")
        }
        if Task.isCancelled { return }
        do {
            let r: (data: MonitorProcessesData, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.base + "/monitor/processes")
            if r.data.ok != true {
                newErrors["processes"] = "进程列表探测未通过"
            } else if r.data.topCpu == nil && r.data.topMemory == nil {
                newErrors["processes"] = "进程列表暂未获取"
            } else {
                next.processes = r.data
            }
        } catch {
            if Task.isCancelled || Self.isCancellation(error) { return }
            newErrors["processes"] = Self.message(error, "读取进程列表失败")
        }
        if Task.isCancelled { return }
        next.errors = newErrors
        next.errorRows = Self.makeErrorRows(newErrors)
        if newErrors.isEmpty { next.fetchedAt = Date() }
        snapshot = next
    }

    func poll() async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(nanoseconds: 30_000_000_000)
        }
    }

    private static func message(_ error: Error, _ fallback: String) -> String {
        if let e = error as? SuperAppAPIError {
            let text = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? fallback : text
        }
        let desc = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return desc.isEmpty ? fallback : desc
    }
    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let e = error as? SuperAppAPIError, case .cancelled = e { return true }
        return false
    }

    private static let serviceStatusOrder = ["down": 0, "warn": 1, "warning": 1, "degraded": 1, "unknown": 2, "ok": 3, "disabled": 4]

    private static func sortServices(_ services: [MonitorServiceItem]) -> [MonitorServiceItem] {
        let order = serviceStatusOrder
        return services.sorted {
            let sa = ($0.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let sb = ($1.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let a = order[sa] ?? (sa.isEmpty ? 2 : 4)
            let b = order[sb] ?? (sb.isEmpty ? 2 : 4)
            if a != b { return a < b }
            if ($0.core ?? false) != ($1.core ?? false) { return ($0.core ?? false) }
            let la = $0.label ?? ""
            let lb = $1.label ?? ""
            if la != lb { return la < lb }
            return ($0.id ?? "") < ($1.id ?? "")
        }
    }

    private static func makePriorityServices(_ sorted: [MonitorServiceItem]) -> [MonitorServiceItem] {
        Array(sorted.filter {
            $0.status == "down" || ["warn", "warning", "degraded"].contains($0.status ?? "") || ($0.core ?? false)
        }.prefix(12))
    }

    private static func filterActiveAlerts(_ items: [MonitorAlertItem]) -> [MonitorAlertItem] {
        items.filter {
            let state = $0.state?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return state == "active" || state == "firing"
        }
    }

    private static func makeErrorRows(_ errors: [String: String]) -> [(key: String, label: String, message: String)] {
        if let all = errors["all"] {
            return [(key: "all", label: "全部", message: all)]
        }
        let labels: [String: String] = [
            "overview": "概览",
            "services": "服务",
            "alerts": "告警",
            "dispatch": "调度",
            "resources": "AI 资源",
            "processes": "进程"
        ]
        return errors
            .map { (key: $0.key, label: labels[$0.key] ?? $0.key, message: $0.value) }
            .sorted { $0.key < $1.key }
    }
}

// MARK: 页面

struct ServerAIModuleView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = ServerAIStore()
    @SceneStorage("perf3.serverAI.showAllServices") private var showAllServices = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.groupGap) {
                    unifiedRefreshRow
                    vitalsPanel
                    alertsPanel
                    servicesPanel
                    processesPanel
                    ClusterStatusPanel()
                    resourcesPanel
                    dispatchPanel
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, 108)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("基础设施")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await store.load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(Typo.ui(13, .semibold))
                            .foregroundStyle(Palette.accent)
                            .opacity(store.inFlight ? 0.35 : 1)
                            .scaleEffect(store.inFlight ? 0.86 : 1)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("刷新数据")
                    .disabled(store.inFlight)
                }
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .task(id: active) {
            guard active else { return }
            await store.poll()
        }
    }

    private var active: Bool {
        scenePhase == .active
    }

    private static var timeFormatter: DateFormatter {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }

    private var unifiedRefreshRow: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "clock")
                .font(Typo.ui(12))
                .foregroundStyle(Palette.dim)
                .accessibilityHidden(true)
            Text(store.fetchedAt.map { "\(store.errors.isEmpty ? "更新于" : "上次成功更新于") \(Self.timeFormatter.string(from: $0)) · 每 30 秒自动刷新" } ?? "尚未更新 · 每 30 秒自动刷新")
                .font(Typo.auxText)
                .monospacedDigit()
                .foregroundStyle(Palette.dim)
            if !store.errors.isEmpty {
                Circle()
                    .fill(Palette.warn)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(store.errors["all"] != nil || store.errors.count >= 6 ? "本次刷新未成功，可在对应卡片重试" : "部分模块未刷新，可在对应卡片重试")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func luxuryPanel<Content: View>(delay: Double, @ViewBuilder _ content: () -> Content) -> some View {
        ATCard {
            content()
        }
    }

    // MARK: 服务器监控

    private var vitalsPanel: some View {
        luxuryPanel(delay: 0.08) {
            VStack(alignment: .leading, spacing: Space.md) {
                if let ov = store.overview, store.errors["overview"] == nil {
                    let health = healthState(for: ov)
                    statusHeader(health)
                    let nonCoreDown = nonCoreFailureCount(ov)
                    let reportedServiceTotal: Int? = {
                        let serviceTotalValue = (store.errors["services"] == nil ? store.servicesStats?.total : nil).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
                        let overviewTotalValue = (ov.services?.total).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
                        if let serviceTotalValue, let overviewTotalValue { return max(serviceTotalValue, overviewTotalValue) }
                        return serviceTotalValue ?? overviewTotalValue
                    }()
                    let servicesTruncated = reportedServiceTotal.map { total in total != store.services.count } ?? false
                    let servicesTotalUnknown = reportedServiceTotal == nil
                    let listedCoreDown: Int? = (store.errors["services"] == nil && store.servicesLoaded)
                        ? store.services.filter { $0.status == "down" && $0.core == true }.count
                        : nil
                    let knownOverviewDownCount = ov.services?.downCount.flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
                    let overviewOnlyDownNote: String? = {
                        guard health != .healthy,
                              nonCoreDown == nil || nonCoreDown == 0,
                              listedCoreDown == nil || listedCoreDown == 0,
                              let knownOverviewDownCount,
                              knownOverviewDownCount > 0 else { return nil }
                        return "概览报告 \(knownOverviewDownCount) 个服务已停"
                    }()
                    let auxParts = [
                        nonCoreDown.flatMap { (count: Int) -> String? in
                            guard count > 0 else { return nil }
                            return servicesTruncated ? "非核心服务失败至少 \(count) 项" : (servicesTotalUnknown ? "已返回服务中非核心失败 \(count) 项" : "非核心服务失败 \(count) 项")
                        },
                        degradedReminderCount.flatMap { (count: Int) -> String? in
                            guard count > 0 else { return nil }
                            return servicesTruncated ? "服务健康提醒至少 \(count) 项" : (servicesTotalUnknown ? "已返回服务中健康提醒 \(count) 项" : "服务健康提醒 \(count) 项")
                        },
                        overviewOnlyDownNote,
                        coreServiceStatusText(ov),
                        sampleAgeText(ov)
                    ].compactMap { (value: String?) -> String? in value }
                    if !auxParts.isEmpty {
                        Text(auxParts.joined(separator: " · "))
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: Space.md) {
                        summaryMetric("核心服务", coreServiceCountText(ov))
                        summaryMetric("活跃告警", activeAlertCount(ov).map(String.init) ?? "—")
                    }
                    if let v = ov.vitals {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.md), GridItem(.flexible(), spacing: Space.md)], spacing: Space.md) {
                            vitalMetric("CPU", v.cpuPct)
                            vitalMetric("内存", v.memPct)
                            vitalMetric("磁盘", v.diskPct)
                            vitalMetric("交换内存", v.swapPct)
                        }
                    } else {
                        Text("资源指标暂未获取").font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                } else if store.errors["overview"] != nil {
                    HStack(spacing: Space.sm) {
                        Circle().fill(Palette.warn).frame(width: 8, height: 8)
                        Text("服务器状态暂时读不到")
                            .font(Typo.bodyText).foregroundStyle(Palette.text)
                        Spacer(minLength: 0)
                        Button("重试") { Task { await store.load() } }
                            .font(Typo.bodyText).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                            .disabled(store.inFlight)
                    }
                } else {
                    ATLoadingRow(text: "读取服务器状态…")
                }
            }
        }
    }

    private func activeAlertCount(_ ov: MonitorOverviewData) -> Int? {
        let overviewActive = (store.errors["overview"] == nil ? ov.alerts?.active : nil).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        if store.errors["alerts"] != nil {
            return overviewActive.flatMap { (value: Int) -> Int? in value > 0 ? value : nil }
        }
        let alertsActive = (store.alerts?.active).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        if let reported = alertsActive ?? overviewActive {
            return max(max(reported, overviewActive ?? 0), store.activeAlerts.count)
        }
        if !store.activeAlerts.isEmpty { return store.activeAlerts.count }
        return nil
    }

    private var degradedReminderCount: Int? {
        guard store.errors["services"] == nil, store.servicesLoaded else { return nil }
        let count = store.services.filter { ["warn", "warning", "degraded"].contains($0.status ?? "") }.count
        if count > 0 { return count }
        let serviceTotalValue = store.servicesStats?.total
        let overviewTotalValue = store.errors["overview"] == nil ? store.overview?.services?.total : nil
        let reportedTotal: Int? = {
            if let serviceTotalValue, let overviewTotalValue { return max(serviceTotalValue, overviewTotalValue) }
            return serviceTotalValue ?? overviewTotalValue
        }()
        if store.services.isEmpty {
            return reportedTotal == 0 ? 0 : nil
        }
        guard let reportedTotal, reportedTotal >= 0, reportedTotal == store.services.count else { return nil }
        return 0
    }

    private enum ServerHealthState {
        case healthy, degraded, down
        var title: String {
            switch self {
            case .healthy: return "HEALTHY"
            case .degraded: return "DEGRADED"
            case .down: return "DOWN"
            }
        }
        var chinese: String {
            switch self {
            case .healthy: return "服务器"
            case .degraded: return "需要关注"
            case .down: return "异常"
            }
        }
        var color: Color {
            switch self {
            case .healthy: return Palette.ok
            case .degraded: return Palette.warn
            case .down: return Palette.danger
            }
        }
        var symbol: String {
            switch self {
            case .healthy: return "checkmark.circle.fill"
            case .degraded: return "exclamationmark.triangle.fill"
            case .down: return "xmark.octagon.fill"
            }
        }
    }

    private func healthState(for ov: MonitorOverviewData) -> ServerHealthState {
        let hasServiceList = store.errors["services"] == nil && !store.services.isEmpty
        let reportedTotal: Int? = {
            let serviceTotalValue = (store.errors["services"] == nil ? store.servicesStats?.total : nil).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
            let overviewTotalValue = (ov.services?.total).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
            if let serviceTotalValue, let overviewTotalValue { return max(serviceTotalValue, overviewTotalValue) }
            return serviceTotalValue ?? overviewTotalValue
        }()
        let serviceTotal: Int? = hasServiceList ? max(reportedTotal ?? store.services.count, store.services.count) : ov.services?.total
        let listedDownCount = hasServiceList ? store.services.filter { $0.status == "down" }.count : 0
        let servicesTruncated = reportedTotal.map { total in total != store.services.count } ?? false
        let reportedDown = (store.errors["services"] == nil ? store.servicesStats?.downCount : nil)
            .flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } ?? (ov.services?.downCount).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        let downCount: Int? = hasServiceList ? ((servicesTruncated || reportedTotal == nil) ? max(listedDownCount, reportedDown ?? listedDownCount) : listedDownCount) : reportedDown
        let downKnown = reportedDown != nil || (hasServiceList && reportedTotal != nil && !servicesTruncated)
        if let serviceTotal, let downCount, serviceTotal > 0, reportedTotal != nil, downCount > 0, downCount * 2 >= serviceTotal {
            return .down
        }
        if store.errors["services"] == nil,
           store.services.contains(where: { $0.core == true && $0.status != "ok" }) {
            return .degraded
        }
        let activeAlerts = activeAlertCount(ov)
        if (activeAlerts ?? 0) > 0 {
            return .degraded
        }
        let coreCounts = coreServiceCounts(ov)
        if let coreCounts = coreCounts, coreCounts.ok < coreCounts.total {
            return .degraded
        }
        let reportedUnknownServices = (store.errors["services"] == nil ? store.servicesStats?.unknownCount : nil)
            .flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } ?? (ov.services?.unknownCount).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        let serviceListComplete = store.errors["services"] == nil
            && reportedTotal != nil
            && (reportedTotal.map { total in total == store.services.count } ?? false)
        let unknownCountKnown = reportedUnknownServices != nil || serviceListComplete
        let hasUnknownService = (reportedUnknownServices ?? 0) > 0
            || (store.errors["services"] == nil && store.services.contains(where: { statusLabel($0.status) == "未知" }))
            || !unknownCountKnown
        let serviceListMissing = store.errors["services"] == nil
            && store.services.isEmpty
            && (reportedTotal == nil || (reportedTotal ?? 0) > 0 || (ov.services?.total ?? 0) > 0)
        if (downCount ?? -1) > 0 || (degradedReminderCount.map { (count: Int) -> Bool in count > 0 } ?? true) || !serviceListComplete || activeAlerts == nil || coreCounts == nil
            || !downKnown || hasUnknownService || serviceListMissing
            || store.errors["services"] != nil || store.errors["alerts"] != nil {
            return .degraded
        }
        if ov.ok == false {
            return .degraded
        }
        return .healthy
    }

    private func statusHeader(_ state: ServerHealthState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Image(systemName: state.symbol)
                .font(Typo.ui(20, .semibold))
                .foregroundStyle(state.color)
                .accessibilityHidden(true)
            Text(state.chinese)
                .font(Typo.moduleTitle)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func coreServiceCounts(_ ov: MonitorOverviewData) -> (ok: Int, total: Int)? {
        if store.errors["services"] == nil, !store.services.isEmpty {
            let reportedTotal: Int? = {
                let serviceTotalValue = store.servicesStats?.total
                let overviewTotalValue = store.errors["overview"] == nil ? ov.services?.total : nil
                if let serviceTotalValue, let overviewTotalValue { return max(serviceTotalValue, overviewTotalValue) }
                return serviceTotalValue ?? overviewTotalValue
            }()
            let coversAllServices = reportedTotal.map { total in total >= 0 && total == store.services.count } ?? false
            let allCores = store.services.filter { service in service.core == true }
            let hasStandbyCore = allCores.contains(where: { service in service.status == "standby" })
            let cores = allCores.filter { service in service.status != "standby" }
            let hasUnknownCoreStatus = cores.contains(where: { service in statusLabel(service.status) == "未知" })
            if coversAllServices, !allCores.isEmpty, !hasUnknownCoreStatus, !hasStandbyCore {
                if cores.isEmpty { return nil }
                return (cores.filter { service in service.status == "ok" }.count, cores.count)
            }
            if hasStandbyCore {
                return nil
            }
        }
        guard store.errors["overview"] == nil,
              let ok = ov.coreOk,
              let total = ov.coreTotal,
              ok >= 0,
              total > 0 else { return nil }
        return (ok, total)
    }

    private func coreServiceCountText(_ ov: MonitorOverviewData) -> String {
        if store.errors["services"] == nil,
           store.services.contains(where: { $0.core == true && $0.status != "ok" }),
           let counts = coreServiceCounts(ov), counts.ok >= counts.total {
            return "—/—"
        }
        guard let counts = coreServiceCounts(ov) else { return "—/—" }
        return "\(counts.ok)/\(counts.total)"
    }

    private func coreServiceStatusText(_ ov: MonitorOverviewData) -> String? {
        if store.errors["services"] == nil {
            let cores = store.services.filter { service in service.core == true }
            let hasAbnormal = cores.contains(where: { service in statusLabel(service.status) != "未知" && service.status != "ok" })
            if hasAbnormal { return "核心服务未全部正常" }
            if cores.contains(where: { service in statusLabel(service.status) == "未知" }) {
                if let counts = coreServiceCounts(ov), counts.ok < counts.total {
                    return "核心服务未全部正常"
                }
                return "核心服务状态未知"
            }
        }
        guard let counts = coreServiceCounts(ov) else { return nil }
        if counts.total == 0 { return nil }
        if counts.ok >= counts.total { return "核心服务正常" }
        return "核心服务未全部正常"
    }

    private func sampleAgeText(_ ov: MonitorOverviewData) -> String? {
        guard let age = ov.sampleAgeSeconds, age.isFinite, age >= 0 else { return nil }
        let seconds = age >= Double(Int.max) ? Int.max : Int(age)
        return "采样 \(seconds) 秒前"
    }

    private func nonCoreFailureCount(_ ov: MonitorOverviewData) -> Int? {
        guard store.errors["services"] == nil, store.servicesLoaded else { return nil }
        let serviceTotalValue = store.servicesStats?.total
        let overviewTotalValue = store.errors["overview"] == nil ? ov.services?.total : nil
        let reportedTotal: Int? = {
            if let serviceTotalValue, let overviewTotalValue { return max(serviceTotalValue, overviewTotalValue) }
            return serviceTotalValue ?? overviewTotalValue
        }()
        let downCount = store.services.filter { service in service.status == "down" && service.core != true }.count
        if downCount > 0 { return downCount }
        if store.services.isEmpty {
            return reportedTotal == 0 ? 0 : nil
        }
        guard let reportedTotal, reportedTotal >= 0, reportedTotal == store.services.count else { return nil }
        return 0
    }

    private func metricText(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(Typo.mono(18, .semibold))
                .monospacedDigit()
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }

    private func summaryMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .lineLimit(1)
            Text(value)
                .font(Typo.mono(22, .semibold))
                .monospacedDigit()
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func vitalMetric(_ label: String, _ pct: Double?) -> some View {
        let levelColor: Color? = pct.flatMap { value in
            guard value.isFinite, value >= 0 else { return nil }
            if value >= 95 { return Palette.danger }
            if value >= 85 { return Palette.warn }
            return nil
        }
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .lineLimit(1)
            HStack(spacing: Space.xs) {
                Text(pct.flatMap { ($0.isFinite && $0 >= 0) ? String(format: "%.1f%%", $0) : nil } ?? "—")
                    .font(Typo.mono(24, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let levelColor {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(Typo.ui(11, .semibold))
                        .foregroundStyle(levelColor)
                        .accessibilityHidden(true)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.stroke.opacity(0.5))
                    if let pct, pct.isFinite, pct >= 0 {
                        Capsule()
                            .fill(levelColor ?? Palette.accent)
                            .frame(width: geo.size.width * CGFloat(min(max(pct, 0), 100) / 100))
                    }
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(pct.flatMap { ($0.isFinite && $0 >= 0) ? String(format: "%.1f%%", $0) : nil } ?? "暂无数据")
    }

    @State private var serviceSearchText = ""

    private var servicesPanel: some View {
        let liveOverviewServices = store.errors["overview"] == nil ? store.overview?.services : nil
        let sorted = store.sortedServices
        let query = serviceSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searching = !query.isEmpty
        let matches: [MonitorServiceItem] = searching ? sorted.filter { serviceName($0).localizedCaseInsensitiveContains(query) } : []
        let visible: [MonitorServiceItem] = searching ? matches : (showAllServices ? sorted : Array(sorted.prefix(7)))
        let reportedTotal: Int? = {
            let serviceTotalValue = store.errors["services"] == nil ? (store.servicesStats?.total).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } : nil
            let overviewTotalValue = (liveOverviewServices?.total).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
            if let serviceTotalValue, let overviewTotalValue { return max(serviceTotalValue, overviewTotalValue) }
            return serviceTotalValue ?? overviewTotalValue
        }()
        let servicesTruncated = reportedTotal.map { total in total != sorted.count } ?? false
        return luxuryPanel(delay: 0.12) {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(Typo.ui(14, .semibold))
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                    Text("服务")
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)
                    Spacer(minLength: 0)
                }
                if !sorted.isEmpty && store.errors["services"] == nil {
                    HStack(spacing: Space.sm) {
                        Text(reportedTotal.map { total in total > sorted.count ? "已返回 \(sorted.count)/\(total)" : (total == sorted.count ? "共 \(sorted.count)" : "已返回 \(sorted.count)") } ?? "已返回 \(sorted.count)").foregroundStyle(Palette.dim)
                        let okCount = sorted.filter { $0.status == "ok" }.count
                        if okCount > 0 {
                            Text("正常 \(okCount)").foregroundStyle(Palette.text)
                        }
                        let downCount = sorted.filter { $0.status == "down" }.count
                        if downCount > 0 {
                            Text("已停 \(downCount)").foregroundStyle(Palette.danger)
                        }
                        if servicesTruncated || reportedTotal == nil {
                            Text("计数仅含已返回").foregroundStyle(Palette.dim)
                        }
                    }
                    .font(Typo.auxText)
                    .monospacedDigit()
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    HStack(spacing: Space.sm) {
                        let knownStatuses = ["ok", "down", "disabled", "standby", "warn", "warning", "degraded"]
                        let attentionCount = sorted.filter { ["warn", "warning", "degraded"].contains($0.status ?? "") }.count
                        if attentionCount > 0 {
                            Text("需关注 \(attentionCount)").foregroundStyle(Palette.text)
                        }
                        let unknownCount = sorted.filter { !knownStatuses.contains($0.status ?? "") }.count
                        if unknownCount > 0 {
                            Text("未知 \(unknownCount)").foregroundStyle(Palette.text)
                        }
                        let disabledCount = sorted.filter { $0.status == "disabled" }.count
                        if disabledCount > 0 {
                            Text("停用 \(disabledCount)").foregroundStyle(Palette.dim)
                        }
                    }
                    .font(Typo.auxText)
                    .monospacedDigit()
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                }
                if store.errors["services"] != nil {
                    HStack(spacing: Space.sm) {
                        Circle().fill(Palette.warn).frame(width: 8, height: 8)
                        Text("服务列表暂时读不到").font(Typo.bodyText).foregroundStyle(Palette.text)
                        Spacer(minLength: 0)
                        Button("重试") { Task { await store.load() } }
                            .font(Typo.bodyText).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                            .disabled(store.inFlight)
                    }
                } else if store.services.isEmpty && !store.servicesLoaded {
                    ATLoadingRow(text: "读取服务列表…")
                } else if store.services.isEmpty {
                    if let total = reportedTotal, total > 0 {
                        HStack(spacing: Space.sm) {
                            Circle().fill(Palette.warn).frame(width: 8, height: 8)
                            Text("有 \(total) 个服务，但没拿到列表").font(Typo.bodyText).foregroundStyle(Palette.text)
                            Spacer(minLength: 0)
                            Button("重试") { Task { await store.load() } }
                                .font(Typo.bodyText).foregroundStyle(Palette.accent)
                                .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                                .disabled(store.inFlight)
                        }
                    } else if reportedTotal == nil {
                        HStack(spacing: Space.sm) {
                            Circle().fill(Palette.warn).frame(width: 8, height: 8)
                            Text("服务列表为空，服务总数暂未获取").font(Typo.bodyText).foregroundStyle(Palette.text)
                            Spacer(minLength: 0)
                            Button("重试") { Task { await store.load() } }
                                .font(Typo.bodyText).foregroundStyle(Palette.accent)
                                .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                                .disabled(store.inFlight)
                        }
                    } else {
                        ATEmptyState(symbol: "list.bullet.rectangle", message: "还没有服务数据", actionTitle: nil, action: nil)
                    }
                } else {
                    serviceSearchField
                    if visible.isEmpty {
                        ATEmptyState(symbol: "list.bullet.rectangle", message: searching ? ((servicesTruncated || reportedTotal == nil) ? "已返回的服务中没有匹配项" : "没有匹配的服务") : ((servicesTruncated || reportedTotal == nil) ? "已返回的服务中没有核心或异常服务" : "没有核心或异常服务"), actionTitle: nil, action: nil)
                    } else {
                        LazyVStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(Array(visible.enumerated()), id: \.offset) { entry in
                                serviceRow(entry.element)
                            }
                        }
                    }
                    if !searching && (sorted.count > visible.count || showAllServices) {
                        Button(showAllServices ? "收起" : ((servicesTruncated || reportedTotal == nil) ? "展开已返回的 \(sorted.count) 个" : "展开全部 \(sorted.count) 个")) {
                            showAllServices.toggle()
                        }
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityLabel(showAllServices ? "收起服务列表" : ((servicesTruncated || reportedTotal == nil) ? "展开已返回的 \(sorted.count) 个服务" : "展开全部 \(sorted.count) 个服务"))
                    }
                }
            }
        }
    }

    private func statusColor(_ status: String?) -> Color {
        switch status {
        case "ok": return Palette.ok
        case "down": return Palette.danger
        case "warn", "warning", "degraded": return Palette.warn
        case "disabled", "unknown": return Palette.dim
        default: return Palette.dim
        }
    }

    private func statusLabel(_ status: String?) -> String {
        switch status {
        case "ok": return "正常"
        case "down": return "已停"
        case "warn", "warning", "degraded": return "部分功能异常"
        case "unknown": return "未知"
        case "standby": return "待命"
        case "disabled": return "停用"
        default: return "未知"
        }
    }

    private func serviceName(_ svc: MonitorServiceItem) -> String {
        let label = svc.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return label.isEmpty ? "未命名服务" : label
    }

    private func serviceRow(_ svc: MonitorServiceItem) -> some View {
        HStack(spacing: Space.sm) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xxs) {
                    Text(serviceName(svc))
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .layoutPriority(1)
                        .truncationMode(.tail)
                    if svc.core == true {
                        Text("核心")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, Space.xs)
                            .padding(.vertical, 2)
                            .background(Palette.accent.opacity(0.12), in: Capsule())
                    }
                }
                if let mem = svc.memoryMb, mem.isFinite, mem >= 0 {
                    Text(String(format: "%.0f MB", mem))
                        .font(Typo.mono(12))
                        .foregroundStyle(Palette.dim)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            ATStatusDot(color: statusColor(svc.status), text: statusLabel(svc.status))
        }
        .frame(minHeight: 44, alignment: .center)
        .accessibilityElement(children: .combine)
    }

    private var serviceSearchField: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .font(Typo.ui(13))
                .foregroundStyle(Palette.dim)
                .accessibilityHidden(true)
            TextField("搜索服务", text: $serviceSearchText)
                .accessibilityLabel("搜索服务")
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !serviceSearchText.isEmpty {
                Button {
                    serviceSearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(Typo.ui(13))
                        .foregroundStyle(Palette.dim)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, Space.sm)
        .frame(minHeight: 44)
        .background(Palette.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Palette.fieldBorder, lineWidth: 1))
    }

    private var alertsPanel: some View {
        let alertsFailed = store.errors["alerts"] != nil
        let active: [MonitorAlertItem] = alertsFailed ? [] : store.activeAlerts
        let overviewActive = store.errors["overview"] == nil ? store.overview?.alerts?.active : nil
        let alertActive = (alertsFailed ? nil : store.alerts?.active).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        let validOverviewActive = overviewActive.flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        let reportedActive: Int?
        if let alertActive {
            reportedActive = max(max(alertActive, active.count), validOverviewActive ?? 0)
        } else if let validOverviewActive {
            reportedActive = max(validOverviewActive, active.count)
        } else {
            reportedActive = active.isEmpty ? nil : active.count
        }
        let shouldShow = alertsFailed || (reportedActive.map { value in value > 0 } ?? true)
        return Group {
            if alertsFailed {
                luxuryPanel(delay: 0.16) {
                    HStack(spacing: Space.sm) {
                        Circle().fill(Palette.warn).frame(width: 8, height: 8)
                        Text("告警暂时读不到").font(Typo.bodyText).foregroundStyle(Palette.text)
                        Spacer(minLength: 0)
                        Button("重试") { Task { await store.load() } }
                            .font(Typo.bodyText).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                            .disabled(store.inFlight)
                    }
                }
            } else if shouldShow {
                luxuryPanel(delay: 0.16) {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        SectionHeader(title: "告警",
                                      trailing: reportedActive.map { value in "\(value) 条活跃" } ?? "活跃数暂未获取",
                                      trailingColor: reportedActive == nil ? Palette.dim : Palette.danger,
                                      symbol: "bell.badge")
                        if !active.isEmpty, let reportedActive, active.count < reportedActive {
                            Text("仅显示已返回的 \(active.count) 条明细")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                        if active.isEmpty {
                            if let reportedActive {
                                Text(store.alerts?.items == nil ? "有 \(reportedActive) 条活跃告警，活跃明细暂未返回" : "有 \(reportedActive) 条活跃告警，已返回列表中暂无匹配明细")
                                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                            } else {
                                Text(store.alerts?.items == nil ? "活跃告警数与明细暂未获取" : "活跃告警数暂未获取")
                                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                        } else {
                            LazyVStack(alignment: .leading, spacing: Space.sm) {
                                ForEach(Array(active.enumerated()), id: \.offset) { _, alert in
                                    let severity = alert.severity?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                                    let isCritical = severity == "critical" || severity == "fatal" || severity == "error"
                                    let hasKnownSeverity = !severity.isEmpty && severity != "unknown"
                                    HStack(spacing: Space.sm) {
                                        ATStatusDot(
                                            color: isCritical ? Palette.danger : (hasKnownSeverity ? Palette.warn : Palette.dim),
                                            text: isCritical ? "严重" : (hasKnownSeverity ? "警告" : "未知")
                                        )
                                        Text(alertMessage(alert))
                                            .font(Typo.bodyText).foregroundStyle(Palette.text)
                                            .lineLimit(2)
                                            .truncationMode(.tail)
                                        Spacer(minLength: Space.xs)
                                        if let relative = alertRelativeTime(alert.lastAt) {
                                            Text(relative)
                                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(minHeight: 44, alignment: .center)
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func alertRelativeTime(_ raw: String?) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        var date = iso.date(from: raw)
        if date == nil {
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            date = iso.date(from: raw)
        }
        guard let date else { return nil }
        let rawSeconds = Int(Date().timeIntervalSince(date))
        guard rawSeconds >= 0 else { return humanTime(raw) }
        let seconds = rawSeconds
        if seconds < 60 { return "\(seconds) 秒前" }
        if seconds < 3600 { return "\(seconds / 60) 分钟前" }
        if seconds < 86_400 { return "\(seconds / 3600) 小时前" }
        return humanTime(raw)
    }

    private func alertMessage(_ alert: MonitorAlertItem) -> String {
        let raw = alert.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = raw.isEmpty ? "告警内容暂未提供" : raw
        return text
            .replacingOccurrences(of: "degraded", with: "降级提醒", options: .caseInsensitive)
            .replacingOccurrences(of: "unreachable", with: "无法连接", options: .caseInsensitive)
            .replacingOccurrences(of: "timeout", with: "响应超时", options: .caseInsensitive)
    }

    private var processesPanel: some View {
        luxuryPanel(delay: 0.20) {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(title: "进程占用排行", trailing: "按内存", symbol: "memorychip")
                if store.errors["processes"] != nil || (store.processes != nil && store.processes?.ok == false) {
                    HStack(spacing: Space.sm) {
                        Circle().fill(Palette.warn).frame(width: 8, height: 8)
                        Text("进程数据暂时读不到").font(Typo.bodyText).foregroundStyle(Palette.text)
                        Spacer(minLength: 0)
                        Button("重试") { Task { await store.load() } }
                            .font(Typo.bodyText).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                            .disabled(store.inFlight)
                    }
                } else if let top = store.processes?.topMemory, !top.isEmpty {
                    ForEach(Array(top.prefix(5).enumerated()), id: \.offset) { _, proc in
                        HStack(spacing: Space.xs) {
                            Text(proc.name.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } ?? "未知进程")
                                .font(Typo.bodyText).foregroundStyle(Palette.text).lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if let cpu = proc.cpuPct, cpu.isFinite, cpu >= 0 {
                                Text(String(format: "CPU %.1f%%", cpu))
                                    .font(Typo.mono(11)).monospacedDigit().foregroundStyle(Palette.dim)
                            }
                            Text(proc.rssMb.flatMap { (value: Double) -> String? in
                                guard value.isFinite, value >= 0 else { return nil }
                                return String(format: "%.0fMB", value)
                            } ?? "—")
                                .font(Typo.mono(12, .medium)).monospacedDigit().foregroundStyle(Palette.text)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .frame(minHeight: 44, alignment: .center)
                        .accessibilityElement(children: .combine)
                    }
                } else if store.processes == nil {
                    ATLoadingRow(text: "读取进程列表…")
                } else if store.processes?.topMemory == nil || (store.processes?.topMemory?.isEmpty == true && (store.processes?.topCpu == nil || store.processes?.topCpu?.isEmpty == false)) {
                    Text("进程列表暂未获取")
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                } else {
                    ATEmptyState(symbol: "memorychip", message: "还没有进程数据", actionTitle: nil, action: nil)
                }
            }
        }
    }

    // MARK: AI资源与调度

    private var dispatchPanel: some View {
        luxuryPanel(delay: 0.24) {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(title: "调度",
                              trailing: nil,
                              symbol: "arrow.triangle.branch")
                if let d = store.dispatch, d.ok == true, store.errors["dispatch"] == nil {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: Space.md), GridItem(.flexible(), spacing: Space.md)],
                        alignment: .leading,
                        spacing: Space.md
                    ) {
                        metricText("队列", queueCountValue(d.queue).map(String.init) ?? "—")
                        metricText("运行中", d.stats?.running.flatMap { (value: Int) -> String? in value >= 0 ? String(value) : nil } ?? "—")
                        metricText("今日订单", d.stats?.todayTotal.flatMap { (value: Int) -> String? in value >= 0 ? String(value) : nil } ?? "—")
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("完成/失败").font(Typo.auxText).foregroundStyle(Palette.dim)
                            HStack(spacing: Space.xxs) {
                                Text(d.stats?.todayCompleted.flatMap { (value: Int) -> String? in value >= 0 ? String(value) : nil } ?? "—")
                                    .font(Typo.mono(16, .semibold)).foregroundStyle(Palette.text)
                                Text("/").font(Typo.mono(16, .semibold)).foregroundStyle(Palette.dim)
                                Text(d.stats?.todayFailed.flatMap { (value: Int) -> String? in value >= 0 ? String(value) : nil } ?? "—")
                                    .font(Typo.mono(16, .semibold))
                                    .foregroundStyle(d.stats?.todayFailed.flatMap { (value: Int) -> Color? in value >= 0 ? (value > 0 ? Palette.danger : Palette.text) : nil } ?? Palette.dim)
                            }
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                    let pointsUsed = d.points?.todayUsed
                    let pointsBudget = d.points?.teamBudget
                    let usedValid = pointsUsed.map { (value: Double) -> Bool in value.isFinite && value >= 0 } ?? false
                    let budgetValid = pointsBudget.map { (value: Double) -> Bool in value.isFinite && value >= 0 } ?? false
                    let budgetPositive = budgetValid && (pointsBudget ?? 0) > 0
                    let budgetZero = budgetValid && (pointsBudget ?? 0) == 0
                    if let used = pointsUsed, let budget = pointsBudget, usedValid, budgetPositive {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            HStack {
                                Text("今日积分").font(Typo.auxText).foregroundStyle(Palette.dim)
                                Spacer()
                                Text(String(format: "%.2f / %.0f", used, budget))
                                    .font(Typo.mono(11)).monospacedDigit().foregroundStyle(Palette.text)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Palette.stroke.opacity(0.5))
                                    Capsule().fill(Palette.accent)
                                        .frame(width: geo.size.width * CGFloat(min(max(used / budget, 0), 1)))
                                }
                            }
                            .frame(height: 8)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("今日积分")
                        .accessibilityValue("已使用 " + String(format: "%.2f", used) + "，总额 " + String(format: "%.0f", budget))
                    } else if let used = pointsUsed, let budget = pointsBudget, usedValid, budgetZero {
                        metricText("今日积分", String(format: "%.2f / %.0f", used, budget))
                    } else if let used = pointsUsed, usedValid {
                        metricText("今日积分", String(format: "%.2f / —", used))
                    } else if let budget = pointsBudget, budgetValid {
                        metricText("今日积分", String(format: "— / %.0f", budget))
                    }
                    HStack(spacing: Space.sm) {
                        metricText("路由", d.routing?.ok.map { $0 ? "正常" : "异常" } ?? "—")
                        metricText("余额服务", d.routing?.wb2apiOk.map { $0 ? "正常" : "异常" } ?? "—")
                        metricText("调度器", d.routing?.dispatchOk.map { $0 ? "正常" : "异常" } ?? "—")
                    }
                    if let total = queueCountValue(d.queue), total > 0 {
                        let shown = min(d.queue?.items?.count ?? 0, 5)
                        if shown == 0 {
                            Text("队列明细暂未获取")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        } else if total > shown {
                            Text((d.queue?.count ?? -1) >= 0 ? "队列共 \(total) 条，仅显示 \(shown) 条" : "已返回 \(total) 条，仅显示 \(shown) 条")
                                .font(Typo.auxText).foregroundStyle(Palette.dim).monospacedDigit()
                        }
                    }
                    if let queue = d.queue {
                        let queueCount = queueCountValue(queue)
                        if queue.items == nil || queue.items?.isEmpty == true {
                            if queueCount == 0 {
                                ATEmptyState(symbol: "arrow.triangle.branch", message: "现在没有任务在排队", actionTitle: nil, action: nil)
                            } else if queueCount == nil {
                                Text("队列明细暂未获取")
                                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                        }
                    }
                    ForEach(Array((d.queue?.items ?? []).prefix(5).enumerated()), id: \.offset) { _, item in
                        HStack(spacing: Space.xs) {
                            Image(systemName: "clock").font(Typo.ui(11)).foregroundStyle(Palette.accent).accessibilityHidden(true)
                            Text(item.titleText)
                                .font(Typo.bodyText).foregroundStyle(Palette.text).lineLimit(1)
                            Spacer()
                        }
                        .frame(minHeight: 44, alignment: .center)
                        .accessibilityElement(children: .combine)
                    }
                } else if store.dispatch != nil || store.errors["dispatch"] != nil {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "arrow.triangle.branch")
                            .foregroundStyle(Palette.dim)
                            .accessibilityHidden(true)
                        Text("调度信息暂时读不到")
                            .font(Typo.bodyText).foregroundStyle(Palette.text)
                        Spacer(minLength: 0)
                        Button("重试") { Task { await store.load() } }
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(.plain)
                            .disabled(store.inFlight)
                    }
                }
                else {
                    ATLoadingRow(text: "读取调度状态…")
                }
            }
        }
    }

    private func queueCountValue(_ queue: TeamDispatchQueue?) -> Int? {
        guard let queue else { return nil }
        if let reported = queue.count, reported >= 0 {
            return max(reported, queue.items?.count ?? 0)
        }
        guard let items = queue.items, !items.isEmpty else { return nil }
        return items.count
    }

    private func balanceText(_ wb: Wb2apiBalance?) -> String {
        guard let value = wb?.balance, value.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let number = formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
        let unit = wb?.unit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return unit.isEmpty ? number : "\(number) \(unit)"
    }

    private func humanTime(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        var date = iso.date(from: value)
        if date == nil {
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            date = iso.date(from: value)
        }
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
        } else if Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) {
            formatter.dateFormat = "M月d日 HH:mm"
        } else {
            formatter.dateFormat = "yyyy年M月d日 HH:mm"
        }
        return formatter.string(from: date)
    }

  
    private var resourcesPanel: some View {
        luxuryPanel(delay: 0.28) {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(title: "AI 资源", trailing: nil, symbol: "sparkles")

                if let r = store.resources, r.ok == true, store.errors["resources"] == nil {
                    let providerUnknown = (r.providers?.unknownCount).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
                    let channelUnknown = (r.newApiChannels?.unknownCount).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: Space.sm), GridItem(.flexible(), spacing: Space.sm), GridItem(.flexible(), spacing: Space.sm)],
                        alignment: .leading,
                        spacing: Space.md
                    ) {
                        metricText("服务商", (r.providers?.total).flatMap { (value: Int) -> String? in value >= 0 ? String(value) : nil } ?? "—")
                        metricText("渠道已启用", "\((r.newApiChannels?.enabledCount).flatMap { (value: Int) -> String? in value >= 0 ? String(value) : nil } ?? "—")/\((r.newApiChannels?.total).flatMap { (value: Int) -> String? in value >= 0 ? String(value) : nil } ?? "—")")
                        metricText("wb2api 余额", r.wb2api?.ok == true ? balanceText(r.wb2api) : "—")
                    }
                    if let providerUnknown, providerUnknown > 0 {
                        unknownResourceRow(kind: "provider", title: "\(providerUnknown) 个服务商用量未知")
                    }
                    if let channelUnknown, channelUnknown > 0 {
                        unknownResourceRow(kind: "channel", title: "\(channelUnknown) 个渠道运行状态未确认")
                    }
                    if (r.providers != nil && providerUnknown == nil) || (r.newApiChannels != nil && channelUnknown == nil) {
                        Text("部分用量或状态未知项数暂未获取")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                    if r.wb2api?.ok != true || r.wb2api?.balance?.isFinite != true {
                        HStack(spacing: Space.sm) {
                            Text("余额暂未获取").font(Typo.auxText).foregroundStyle(Palette.dim)
                            Button("重试") { Task { await store.load() } }
                                .font(Typo.auxText).foregroundStyle(Palette.accent)
                                .buttonStyle(.plain)
                                .frame(minWidth: 44, minHeight: 44)
                                .disabled(store.inFlight)
                        }
                    }
                    let updatedDate: Date? = {
                        if let raw = r.wb2api?.updatedAt?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                            let iso = ISO8601DateFormatter()
                            if let date = iso.date(from: raw) { return date }
                            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                            if let date = iso.date(from: raw) { return date }
                        }
                        if let ts = r.wb2api?.updatedTs, ts > 0 {
                            return Date(timeIntervalSince1970: TimeInterval(ts))
                        }
                        return nil
                    }()
                    let updated = r.wb2api?.ok == true ? updatedDate.flatMap { (date: Date) -> String? in humanTime(ISO8601DateFormatter().string(from: date)) } : nil
                    let updatedParts: [String] = updated.map { (value: String) -> [String] in ["更新于 \(value)"] } ?? (r.wb2api?.ok == true ? ["更新时间暂未获取"] : [])
                    let qualityRaw = r.wb2api?.quality?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                    let sourceRaw = r.wb2api?.source?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                    let staleMarkers = ["stale", "old", "expired", "cached", "cache"]
                    let markerStale = staleMarkers.contains { (marker: String) -> Bool in
                        qualityRaw.contains(marker) || sourceRaw.contains(marker)
                    }
                    let updatedTsStale: Bool = r.wb2api?.updatedTs.map { (ts: Int) -> Bool in
                        ts > 0 && Date().timeIntervalSince1970 - TimeInterval(ts) > 600
                    } ?? false
                    let updatedDateStale: Bool = updatedDate.map { (date: Date) -> Bool in
                        Date().timeIntervalSince(date) > 600
                    } ?? false
                    let isStale = r.wb2api?.ok == true && (markerStale || updatedTsStale || updatedDateStale)
                    let staleParts: [String] = isStale ? ["数据可能已过期"] : []
                    if r.wb2api?.ok == true {
                        Text((["来源 wb2api 控制台（直连）"] + updatedParts + staleParts).joined(separator: " · "))
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if store.resources != nil || store.errors["resources"] != nil {
                    HStack(spacing: Space.sm) {
                        Circle().fill(Palette.warn).frame(width: 8, height: 8)
                        Text("AI 资源暂时读不到")
                            .font(Typo.bodyText).foregroundStyle(Palette.text)
                        Spacer(minLength: 0)
                        Button("重试") { Task { await store.load() } }
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(.plain)
                            .disabled(store.inFlight)
                    }
                } else {
                    ATLoadingRow(text: "读取 AI 资源…")
                }
            }
        }
    }

    private func unknownResourceRow(kind: String, title: String) -> some View {
        HStack(spacing: Space.xs) {
            Circle().fill(Palette.warn).frame(width: 6, height: 6)
            Text(title).font(Typo.bodyText).foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            Text("名单暂未提供").font(Typo.auxText).foregroundStyle(Palette.dim)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}
