import SwiftUI

// NekoMoni 3.0: 任务 / 事件 / 资源(复用 API+服务) / 审批 / 全局搜索
// 信息减法: 首屏一结论; 未知显示 —, 不补 0。

struct V3Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Palette.stroke, lineWidth: 1))
    }
}

@MainActor
final class V3Store: ObservableObject {
    @Published var cockpit: V3Cockpit?
    @Published var tasks: [V3Task] = []
    @Published var events: [V3Event] = []
    @Published var approvals: [V3Approval] = []
    @Published var searchResults: [V3SearchItem] = []
    @Published var analysis: String?
    @Published var analysisError: String?
    @Published var searchError: String?
    @Published var searched = false
    @Published var tasksGeneratedTs: Int64?
    @Published var eventsGeneratedTs: Int64?
    @Published var error: String?
    @Published var loading = false
    @Published var loadedOnce = false
    func load(_ store: AppStore) async {
        loading = true; defer { loading = false }
        do {
            cockpit = try await store.client.v3Cockpit(config: store.config)
            let tr = try await store.client.v3Tasks(config: store.config)
            tasks = tr.items; tasksGeneratedTs = tr.generatedTs
            let er = try await store.client.v3Events(config: store.config)
            events = er.items; eventsGeneratedTs = er.generatedTs
            approvals = try await store.client.v3Approvals(config: store.config).items
            error = nil
        } catch { self.error = (error as? APIError)?.message ?? "加载失败，保留上次数据" }
        loadedOnce = true
    }
    func search(_ store: AppStore, _ q: String) async {
        let query = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { searchResults = []; searched = false; searchError = nil; return }
        do {
            searchResults = try await store.client.v3Search(config: store.config, q: query).items
            searchError = nil
        } catch {
            searchResults = []
            searchError = (error as? APIError)?.message ?? "搜索失败"
        }
        searched = true
    }
}

struct TasksView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var v3 = V3Store()
    @State private var newTitle = ""
    @State private var assignee = "selene"
    @State private var focusedTask: V3Task?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if v3.loading && !v3.loadedOnce {
                        V3Card { DataStateView(kind: .loading, text: "读取任务…") }
                    } else if let e = v3.error {
                        V3Card { DataStateView(kind: .offline,
                            text: v3.tasks.isEmpty ? "任务读取失败：\(e)" : "刷新失败，保留上次任务",
                            retry: { Task { await v3.load(store) } }) }
                    }
                    V3Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("正在做什么").font(.headline)
                            Text("执行中 \(v3.tasks.filter{$0.state=="running"}.count) 个 · 待验收 \(v3.tasks.filter{$0.state=="awaiting_acceptance"}.count) 个 · 失败 \(v3.tasks.filter{$0.state=="failed"}.count) 个")
                                .foregroundStyle(Palette.dim)
                            UpdatedStamp(ts: v3.tasksGeneratedTs)
                            HStack {
                                TextField("新任务", text: $newTitle).textFieldStyle(.roundedBorder)
                                Picker("", selection: $assignee) {
                                    ForEach(["selene","rhea","nova","atlas","vega","lyra"], id: \.self) { Text($0.capitalized).tag($0) }
                                }.labelsHidden()
                                Button("创建") {
                                    Task { _ = try? await store.client.v3CreateTask(config: store.config, title: newTitle, assignee: assignee); newTitle = ""; await v3.load(store) }
                                }.disabled(newTitle.isEmpty)
                            }
                        }
                    }
                    ForEach(v3.tasks) { t in
                        V3Card {
                            VStack(alignment: .leading, spacing: 6) {
                                NavigationLink {
                                    TaskDetailView(task: t, allTasks: v3.tasks) { transition(t, $0) }
                                } label: {
                                    HStack { Text(t.title).font(.headline)
                                            .foregroundStyle(Palette.text)
                                            .multilineTextAlignment(.leading); Spacer()
                                        Text(t.stateLabel).font(.caption.bold())
                                            .foregroundStyle(t.state == "failed" ? Palette.red : t.state == "completed" ? Palette.green : Palette.cyan)
                                        Image(systemName: "chevron.right").font(.caption2)
                                            .foregroundStyle(Palette.dim) }
                                }.buttonStyle(.plain)
                                Text("\(t.assignee?.capitalized ?? "未分配") · 优先级 \(t.priorityLabel) · Run \(t.runs?.count ?? 0) 次")
                                    .font(.caption).foregroundStyle(Palette.dim)
                                if let deps = t.dependsOn, !deps.isEmpty {
                                    Text("依赖 \(deps.count) 项").font(.caption).foregroundStyle(Palette.amber)
                                }
                                if let arts = t.artifacts, !arts.isEmpty {
                                    Text("产物 \(arts.count) 个: " + arts.map(\.display).joined(separator: ", ")).font(.caption)
                                }
                                HStack(spacing: 10) {
                                    if t.state == "assigned" || t.state == "queued" {
                                        Button("开始") { transition(t, "running") }
                                    }
                                    if t.state == "running" {
                                        Button("提交验收") { transition(t, "awaiting_acceptance") }
                                        Button("失败") { transition(t, "failed") }.foregroundStyle(Palette.red)
                                    }
                                    if t.state == "awaiting_acceptance" {
                                        Button("验收通过") { transition(t, "completed") }.foregroundStyle(Palette.green)
                                        Button("退回") { transition(t, "running") }
                                    }
                                    if t.state == "failed" { Button("重试") { transition(t, "queued") } }
                                }.font(.caption.bold())
                            }
                        }
                    }
                    if v3.tasks.isEmpty && v3.loadedOnce && v3.error == nil {
                        V3Card { DataStateView(kind: .empty, text: "暂无任务") }
                    }
                }.padding(.horizontal).padding(.top).padding(.bottom, 92)
            }
            .background(Palette.bg)
            .navigationTitle("任务")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await v3.load(store) }
            .task { await v3.load(store); openFocused() }
            .onChange(of: store.focusTaskId) { _, _ in openFocused() }
            .sheet(item: $focusedTask) { t in
                NavigationStack {
                    TaskDetailView(task: t, allTasks: v3.tasks) { transition(t, $0) }
                }
            }
        }
    }
    func openFocused() {
        guard let id = store.focusTaskId else { return }
        if let t = v3.tasks.first(where: { $0.taskId == id }) { focusedTask = t }
        store.focusTaskId = nil
    }
    func transition(_ t: V3Task, _ s: String) {
        Task { _ = try? await store.client.v3Transition(config: store.config, taskId: t.taskId, toState: s); await v3.load(store) }
    }
}

struct EventsView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var v3 = V3Store()
    @State private var query = ""
    @State private var filter = "all"
    var filtered: [V3Event] {
        v3.events.filter { filter == "all" || ($0.severity == filter) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    V3Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("刚才发生了什么").font(.headline)
                            UpdatedStamp(ts: v3.eventsGeneratedTs)
                            HStack {
                                TextField("全局搜索: 任务/事件/成员/服务", text: $query).textFieldStyle(.roundedBorder)
                                Button("搜") { Task { await v3.search(store, query) } }
                            }
                            if let se = v3.searchError {
                                DataStateView(kind: .offline, text: "搜索失败：\(se)",
                                              retry: { Task { await v3.search(store, query) } })
                            } else if v3.searched && v3.searchResults.isEmpty {
                                DataStateView(kind: .empty, text: "没有找到相关任务、事件、成员或服务")
                            }
                            ForEach(v3.searchResults, id: \.stableId) { r in
                                searchRow(r)
                            }
                            Button("AI 运维分析（只读）") {
                                Task {
                                    do {
                                        v3.analysis = try await store.client.v3Analysis(config: store.config, q: query).answer
                                        v3.analysisError = v3.analysis == nil ? "AI 分析暂无结论" : nil
                                    } catch {
                                        v3.analysis = nil
                                        v3.analysisError = "AI 分析暂不可用，不影响事件查看"
                                    }
                                }
                            }
                            if let a = v3.analysis { Text(a).font(.caption).foregroundStyle(Palette.dim) }
                            if let ae = v3.analysisError {
                                DataStateView(kind: .unknown, text: ae)
                            }
                        }
                    }
                    Picker("", selection: $filter) {
                        Text("全部").tag("all"); Text("严重").tag("critical"); Text("错误").tag("error"); Text("警告").tag("warning")
                    }.pickerStyle(.segmented)
                    if !v3.approvals.filter({$0.state=="pending"}).isEmpty {
                        V3Card {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("等待审批").font(.headline).foregroundStyle(Palette.amber)
                                ForEach(v3.approvals.filter{$0.state=="pending"}) { a in
                                    HStack { VStack(alignment: .leading) { Text(a.title ?? "—"); Text("风险 \(a.risk ?? "—")").font(.caption).foregroundStyle(Palette.dim) }
                                        Spacer()
                                        Button("批准") { decide(a, true) }.foregroundStyle(Palette.green)
                                        Button("拒绝") { decide(a, false) }.foregroundStyle(Palette.red) }
                                }
                            }
                        }
                    }
                    if v3.loading && !v3.loadedOnce {
                        V3Card { DataStateView(kind: .loading, text: "读取事件…") }
                    } else if let e = v3.error {
                        V3Card { DataStateView(kind: .offline,
                            text: v3.events.isEmpty ? "事件读取失败：\(e)" : "刷新失败，保留上次事件",
                            retry: { Task { await v3.load(store) } }) }
                    } else if filtered.isEmpty && v3.loadedOnce {
                        V3Card { DataStateView(kind: .empty, text: "暂无符合筛选的事件") }
                    }
                    ForEach(filtered) { e in
                        NavigationLink {
                            EventDetailView(event: e, tasks: v3.tasks)
                        } label: {
                            V3Card {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Circle().fill(sevColor(e.severity)).frame(width: 8, height: 8)
                                        Text(e.title ?? e.message ?? "—").font(.subheadline)
                                            .foregroundStyle(Palette.text)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        if let n = e.count, n > 1 {
                                            Text("×\(n) 次").font(.caption.bold()).foregroundStyle(Palette.amber)
                                        }
                                        Image(systemName: "chevron.right").font(.caption2)
                                            .foregroundStyle(Palette.dim)
                                    }
                                    Text("\(e.sourceLabel ?? "系统")\(e.agentId.map{" · "+$0.capitalized} ?? "") · \(Fmt.ago(e.lastTs ?? e.ts))")
                                        .font(.caption).foregroundStyle(Palette.dim)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal).padding(.top).padding(.bottom, 92)
            }
            .background(Palette.bg)
            .navigationTitle("事件")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await v3.load(store) }
            .task { await v3.load(store) }
        }
    }
    @ViewBuilder
    func searchRow(_ r: V3SearchItem) -> some View {
        let label = HStack {
            Text(r.kindLabel).font(.caption.bold()).foregroundStyle(Palette.cyan)
                .frame(width: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.title ?? "—").foregroundStyle(Palette.text).lineLimit(2)
                if let sub = r.subtitle, !sub.isEmpty {
                    Text(sub).font(.caption).foregroundStyle(Palette.dim).lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Palette.dim)
        }
        if r.kind == "task", let t = v3.tasks.first(where: { $0.taskId == r.id }) {
            NavigationLink { TaskDetailView(task: t, allTasks: v3.tasks) { state in
                Task { _ = try? await store.client.v3Transition(config: store.config, taskId: t.taskId, toState: state); await v3.load(store) }
            } } label: { label }
                .buttonStyle(.plain)
        } else if r.kind == "event", let e = v3.events.first(where: { $0.eventId == r.id }) {
            NavigationLink { EventDetailView(event: e, tasks: v3.tasks) } label: { label }
                .buttonStyle(.plain)
        } else {
            Button {
                switch r.kind {
                case "task": store.focusTaskId = r.id; store.selectedTab = 1
                case "agent": store.focusAgentName = r.title ?? r.id; store.selectedTab = 2
                case "service": store.selectedTab = 3
                default: store.selectedTab = 4
                }
            } label: { label }
            .buttonStyle(.plain)
        }
    }
    func sevColor(_ s: String?) -> Color {
        switch s { case "critical", "error": return Palette.red; case "warning": return Palette.amber; default: return Palette.cyan }
    }
    func decide(_ a: V3Approval, _ ok: Bool) {
        Task { _ = try? await store.client.v3Decide(config: store.config, approvalId: a.approvalId, approve: ok); await v3.load(store) }
    }
}

struct ResourceView: View {
    @EnvironmentObject var store: AppStore
    @State private var res: V3Resources?
    @State private var resError: String?
    @State private var loading = false

    private var providers: [V3Provider] { res?.providers ?? [] }
    private var channels: [V3Channel] { res?.channels ?? [] }
    private var services: [ServiceItem] { store.services.value?.items ?? [] }
    private var timers: [TimerItem] {
        (store.timers.value?.timers ?? []).sorted {
            ($0.nextTs.double ?? .greatestFiniteMagnitude) < ($1.nextTs.double ?? .greatestFiniteMagnitude)
        }
    }
    private var runningCount: Int { services.filter { $0.ok == true }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    V3Card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("正在消耗什么").font(.headline)
                            Text("今日 \(providers.count) 个 Provider · \(channels.count) 个 New API 渠道 · 服务 \(runningCount)/\(services.count) 运行 · 定时 \(timers.count) 个")
                                .font(.caption).foregroundStyle(Palette.dim)
                            Text("口径: 精确=官方接口 · 本地=请求记录 · 估算=推算 · 未知=无法确认。未知不补 0。")
                                .font(.caption2).foregroundStyle(Palette.dim)
                            UpdatedStamp(ts: res?.generatedTs)
                        }
                    }
                    if loading && res == nil {
                        V3Card { DataStateView(kind: .loading, text: "读取资源…") }
                    } else if let e = resError {
                        V3Card { DataStateView(kind: .offline,
                            text: res == nil ? "资源读取失败：\(e)" : "刷新失败，保留上次资源数据",
                            retry: { Task { await load() } }) }
                    }

                    SectionHeader(title: "AI Provider", trailing: "\(providers.count) 个", symbol: "cpu.fill")
                    if providers.isEmpty {
                        V3Card { Text(loading ? "加载中…" : "暂无 Provider 数据").foregroundStyle(Palette.dim).font(.caption) }
                    }
                    ForEach(providers) { p in
                        V3Card {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(p.name ?? p.providerId ?? "—").font(.subheadline.bold())
                                    Spacer()
                                    Text(p.callsToday?.label ?? "未知").font(.caption2.bold())
                                        .foregroundStyle(Palette.cyan)
                                }
                                HStack(spacing: 10) {
                                    metric("今日调用", callsText(p.callsToday))
                                    metric("Token（个）", tokenText(p.tokensToday))
                                    metric("缓存命中", cacheText(p.cacheHitRate))
                                    metric("剩余额度", remainText(p.remaining))
                                }
                                if let ms = p.models, !ms.isEmpty {
                                    Text(ms.prefix(4).joined(separator: " · "))
                                        .font(.caption2).foregroundStyle(Palette.dim).lineLimit(1)
                                }
                            }
                        }
                    }

                    SectionHeader(title: "New API 渠道", trailing: "\(channels.count) 个", symbol: "point.3.connected.trianglepath.dotted")
                    if channels.isEmpty {
                        V3Card { Text(loading ? "加载中…" : "渠道不可读").foregroundStyle(Palette.dim).font(.caption) }
                    }
                    ForEach(channels) { c in
                        V3Card {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Circle().fill(c.enabled == true ? Palette.green : Palette.dim)
                                        .frame(width: 8, height: 8)
                                    Text(c.name ?? "—").font(.subheadline.bold())
                                    Spacer()
                                    Text(c.enabled == true ? "启用" : "停用").font(.caption2)
                                        .foregroundStyle(c.enabled == true ? Palette.green : Palette.dim)
                                    Text("精确").font(.caption2.bold()).foregroundStyle(Palette.cyan)
                                }
                                if let ms = c.models, !ms.isEmpty {
                                    Text(ms.joined(separator: " · "))
                                        .font(.caption2).foregroundStyle(Palette.dim).lineLimit(2)
                                }
                            }
                        }
                    }
                    NavigationLink { APIView() } label: { linkRow("额度 / Key 详情") }

                    SectionHeader(title: "服务注册表", trailing: "\(runningCount)/\(services.count) 运行", symbol: "server.rack")
                    if services.isEmpty {
                        V3Card { Text(loading ? "加载中…" : "暂无服务数据").foregroundStyle(Palette.dim).font(.caption) }
                    } else {
                        V3Card {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(services.prefix(12)) { s in
                                    HStack(spacing: 7) {
                                        Circle().fill(s.ok == true ? Palette.green : Palette.red)
                                            .frame(width: 7, height: 7)
                                        Text(s.label ?? s.unit ?? s.serviceId ?? "—")
                                            .font(.caption).lineLimit(1)
                                        Spacer()
                                        if !s.memoryMb.isUnknown {
                                            Text("\(s.memoryMb.display) MB").font(.caption2).foregroundStyle(Palette.dim)
                                        }
                                        Text(s.activeState ?? s.status ?? "未知").font(.caption2)
                                            .foregroundStyle(s.ok == true ? Palette.green : Palette.red)
                                    }
                                }
                                if services.count > 12 {
                                    Text("还有 \(services.count - 12) 个，点下方查看全部")
                                        .font(.caption2).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                    NavigationLink { ServicesView() } label: { linkRow("服务启停管理") }

                    SectionHeader(title: "定时任务", trailing: "\(timers.count) 个", symbol: "timer")
                    if timers.isEmpty {
                        V3Card { Text(loading ? "加载中…" : "暂无定时任务").foregroundStyle(Palette.dim).font(.caption) }
                    } else {
                        V3Card {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(timers.prefix(10)) { t in
                                    HStack(spacing: 7) {
                                        Image(systemName: "timer").font(.caption2).foregroundStyle(Palette.cyan)
                                        Text(t.unit ?? "—").font(.caption).lineLimit(1)
                                        Spacer()
                                        Text(nextText(t)).font(.caption2).foregroundStyle(Palette.dim)
                                    }
                                }
                                if timers.count > 10 {
                                    Text("还有 \(timers.count - 10) 个").font(.caption2).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                    NavigationLink { TimersView() } label: { linkRow("定时任务详情") }
                }.padding(.horizontal).padding(.top).padding(.bottom, 92)
            }
            .background(Palette.bg)
            .navigationTitle("资源")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(Palette.dim)
            Text(value).font(.caption.bold()).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func linkRow(_ title: String) -> some View {
        HStack { Text(title).font(.caption.bold()); Spacer()
            Image(systemName: "chevron.right").font(.caption2) }
            .foregroundStyle(Palette.cyan).padding(.vertical, 2)
    }
    private func callsText(_ q: V3Quality?) -> String {
        guard let q, !q.value.isUnknown else { return "未知" }
        return "\(q.value.display) 次"
    }
    private func tokenText(_ q: V3Quality?) -> String {
        guard let q, !q.value.isUnknown else { return "未知" }
        return Fmt.tokens(q.value)
    }
    private func cacheText(_ q: V3Quality?) -> String {
        guard let q, let v = q.value.double else { return "未知" }
        return v <= 1 ? String(format: "%.1f%%", v * 100) : String(format: "%.1f%%", v)
    }
    private func remainText(_ q: V3Quality?) -> String {
        guard let q, !q.value.isUnknown else { return "未知" }
        return q.value.display
    }
    private func nextText(_ t: TimerItem) -> String {
        guard let ts = t.nextTs.double, ts > 0 else { return "下次 未知" }
        let d = Date(timeIntervalSince1970: ts)
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm"
        return "下次 " + f.string(from: d)
    }
    private func load() async {
        loading = true; defer { loading = false }
        async let a: Void = store.loadServices()
        async let b: Void = store.loadTimers()
        async let c: Void = store.loadProviders()
        do {
            res = try await store.client.v3Resources(config: store.config)
            resError = nil
        } catch {
            resError = (error as? APIError)?.message ?? "资源接口加载失败，显示已有数据"
        }
        _ = await (a, b, c)
    }
}

struct SettingsLink: View {
    var body: some View {
        NavigationLink { SettingsView() } label: { Image(systemName: "slider.horizontal.3") }
    }
}

// MARK: - 总览待处理（一屏结论，点行跳对应栏）

struct PendingOverviewCard: View {
    @EnvironmentObject var store: AppStore
    @State private var cockpit: V3Cockpit?
    @State private var loading = true
    @State private var loadError: String?

    private var pending: V3Cockpit.Pending? { cockpit?.pending }
    private var total: Int? {
        guard let p = pending else { return nil }
        let vals = [p.approvals, p.failedTasks, p.awaitingAcceptance, p.unackedAlerts]
        guard vals.allSatisfy({ $0 != nil }) else { return nil }
        return vals.compactMap { $0 }.reduce(0, +)
    }

    var body: some View {
        GlassPanel(tint: (total ?? 0) > 0 ? Palette.amber : Palette.green) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    SectionHeader(title: "待处理事项", symbol: "tray.full.fill")
                    UpdatedStamp(ts: cockpit?.generatedTs)
                }
                if loading && cockpit == nil {
                    DataStateView(kind: .loading, text: "读取待处理事项…")
                } else if let loadError, cockpit == nil {
                    DataStateView(kind: .offline, text: "待处理事项读取失败：\(loadError)",
                                  retry: { Task { await load() } })
                } else if let total {
                    Text(total == 0 ? "无待处理事项" : "待处理 \(total) 项")
                        .font(Typo.ui(16, .semibold))
                        .foregroundStyle(total == 0 ? Palette.green : Palette.amber)
                    HStack(spacing: 8) {
                        pendingChip("审批", pending?.approvals, tab: 4)
                        pendingChip("失败任务", pending?.failedTasks, tab: 1)
                        pendingChip("待验收", pending?.awaitingAcceptance, tab: 1)
                        pendingChip("未确认告警", pending?.unackedAlerts, tab: 4)
                    }
                    if loadError != nil {
                        DataStateView(kind: .stale, text: "刷新失败，显示上次数据")
                    }
                } else {
                    DataStateView(kind: .unknown, text: "待处理数量未知（后端未下发完整计数）")
                }
            }
        }
        .task { await load() }
    }

    private func pendingChip(_ label: String, _ value: Int?, tab: Int) -> some View {
        Button { store.selectedTab = tab } label: {
            VStack(spacing: 2) {
                Text(value.map { "\($0) 项" } ?? "未知")
                    .font(Typo.mono(12, .semibold))
                    .foregroundStyle((value ?? 0) > 0 ? Palette.amber : Palette.text)
                Text(label).font(Typo.mono(9)).foregroundStyle(Palette.dim)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(Palette.bgRaised.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        loading = true; defer { loading = false }
        do {
            cockpit = try await store.client.v3Cockpit(config: store.config)
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.message ?? "加载失败"
        }
    }
}

// MARK: - 任务详情（依赖 / Run / 产物 / 验收）

struct TaskDetailView: View {
    let task: V3Task
    let allTasks: [V3Task]
    var onTransition: (String) -> Void = { _ in }

    private var deps: [V3Task] {
        (task.dependsOn ?? []).compactMap { id in allTasks.first(where: { $0.taskId == id }) }
    }
    private var unresolvedDepCount: Int {
        max(0, (task.dependsOn?.count ?? 0) - deps.count)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .top) {
                            Text(task.title).font(.headline)
                            Spacer()
                            Text(task.stateLabel).font(.caption.bold())
                                .foregroundStyle(task.state == "failed" ? Palette.red
                                                 : task.state == "completed" ? Palette.green : Palette.cyan)
                        }
                        if let goal = task.goal, !goal.isEmpty {
                            Text(goal).font(.subheadline).foregroundStyle(Palette.dim)
                        }
                        HStack(spacing: 8) {
                            if let a = task.assignee {
                                TeamAvatarView(name: a.capitalized, size: 24, resting: false)
                                Text(a.capitalized).font(.caption.bold())
                            } else {
                                Text("未分配").font(.caption).foregroundStyle(Palette.dim)
                            }
                            Text("优先级 \(task.priorityLabel)").font(.caption).foregroundStyle(Palette.dim)
                        }
                        Text("创建 \(Fmt.dayTime(task.createdTs)) · 更新 \(Fmt.dayTime(task.updatedTs))（\(Fmt.ago(task.updatedTs))）")
                            .font(.caption2).foregroundStyle(Palette.dim)
                        if let stop = task.stopCondition, !stop.isEmpty {
                            Text("停止条件：\(stop)").font(.caption).foregroundStyle(Palette.amber)
                        }
                        actionRow
                    }
                }

                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("依赖 \((task.dependsOn?.count ?? 0)) 项").font(.subheadline.bold())
                        if (task.dependsOn ?? []).isEmpty {
                            Text("无依赖").font(.caption).foregroundStyle(Palette.dim)
                        }
                        ForEach(deps) { dep in
                            NavigationLink {
                                TaskDetailView(task: dep, allTasks: allTasks, onTransition: onTransition)
                            } label: {
                                HStack {
                                    Text(dep.title).font(.caption)
                                        .foregroundStyle(Palette.text).lineLimit(1)
                                    Spacer()
                                    Text(dep.stateLabel).font(.caption2.bold())
                                        .foregroundStyle(dep.state == "completed" ? Palette.green : Palette.amber)
                                    Image(systemName: "chevron.right").font(.caption2)
                                        .foregroundStyle(Palette.dim)
                                }
                            }.buttonStyle(.plain)
                        }
                        if unresolvedDepCount > 0 {
                            DataStateView(kind: .unknown,
                                          text: "另有 \(unresolvedDepCount) 项依赖不在当前任务列表，状态未知")
                        }
                    }
                }

                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("执行记录 Run \((task.runs?.count ?? 0)) 次").font(.subheadline.bold())
                        if (task.runs ?? []).isEmpty {
                            Text("尚未执行").font(.caption).foregroundStyle(Palette.dim)
                        }
                        ForEach(task.runs ?? []) { run in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(run.stateLabel).font(.caption.bold())
                                        .foregroundStyle(run.state == "failed" ? Palette.red
                                                         : run.state == "completed" ? Palette.green : Palette.cyan)
                                    if let a = run.agentId {
                                        Text(a.capitalized).font(.caption2).foregroundStyle(Palette.dim)
                                    }
                                    Spacer()
                                    Text(runDuration(run)).font(.caption2).foregroundStyle(Palette.dim)
                                }
                                Text("\(Fmt.dayTime(run.startedTs)) → \(run.endedTs == nil ? "进行中" : Fmt.dayTime(run.endedTs))")
                                    .font(.caption2).foregroundStyle(Palette.dim)
                                if let sum = run.summary, !sum.isEmpty {
                                    Text(sum).font(.caption).lineLimit(3)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("产物 \((task.artifacts?.count ?? 0)) 个").font(.subheadline.bold())
                        if (task.artifacts ?? []).isEmpty {
                            Text("暂无产物").font(.caption).foregroundStyle(Palette.dim)
                        }
                        ForEach(Array((task.artifacts ?? []).enumerated()), id: \.offset) { _, art in
                            HStack {
                                Image(systemName: "doc").font(.caption2).foregroundStyle(Palette.cyan)
                                Text(art.display).font(.caption).lineLimit(1)
                                Spacer()
                                if let ts = art.ts {
                                    Text(Fmt.dayTime(ts)).font(.caption2).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                        Divider().overlay(Palette.stroke)
                        Text("验收").font(.subheadline.bold())
                        Text(task.acceptance?.isEmpty == false ? task.acceptance!
                             : task.state == "awaiting_acceptance" ? "等待验收确认"
                             : task.state == "completed" ? "已验收通过" : "尚未进入验收")
                            .font(.caption).foregroundStyle(Palette.dim)
                    }
                }
            }
            .padding(.horizontal).padding(.top).padding(.bottom, 92)
        }
        .background(Palette.bg)
        .navigationTitle("任务详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var actionRow: some View {
        HStack(spacing: 12) {
            if task.state == "assigned" || task.state == "queued" {
                Button("开始") { onTransition("running") }
            }
            if task.state == "running" {
                Button("提交验收") { onTransition("awaiting_acceptance") }
                Button("标记失败") { onTransition("failed") }.foregroundStyle(Palette.red)
            }
            if task.state == "awaiting_acceptance" {
                Button("验收通过") { onTransition("completed") }.foregroundStyle(Palette.green)
                Button("退回执行") { onTransition("running") }
            }
            if task.state == "failed" { Button("重试") { onTransition("queued") } }
        }
        .font(.caption.bold())
    }

    private func runDuration(_ run: V3Task.Run) -> String {
        guard let s = run.startedTs else { return "时长未知" }
        let end = run.endedTs ?? Int64(Date().timeIntervalSince1970)
        let mins = max(0, Int(end - s) / 60)
        return mins >= 60 ? "\(mins / 60) 小时 \(mins % 60) 分钟" : "\(mins) 分钟"
    }
}

// MARK: - 事件详情（关联任务 / 成员 / 服务可跳转）

struct EventDetailView: View {
    @EnvironmentObject var store: AppStore
    let event: V3Event
    let tasks: [V3Task]

    private var relatedTask: V3Task? {
        guard let id = event.taskId else { return nil }
        return tasks.first(where: { $0.taskId == id })
    }
    private var severityLabel: String {
        ["critical": "严重", "error": "错误", "warning": "警告", "info": "信息"][event.severity ?? ""]
            ?? (event.severity ?? "未知")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(event.title ?? event.message ?? "系统事件").font(.headline)
                        HStack(spacing: 8) {
                            Text(severityLabel).font(.caption.bold())
                                .foregroundStyle(event.severity == "warning" ? Palette.amber
                                                 : (event.severity == "error" || event.severity == "critical")
                                                   ? Palette.red : Palette.cyan)
                            if let n = event.count, n > 1 {
                                Text("重复 \(n) 次").font(.caption).foregroundStyle(Palette.amber)
                            }
                            Spacer()
                            Text("\(Fmt.dayTime(event.lastTs ?? event.ts)) · \(Fmt.ago(event.lastTs ?? event.ts))")
                                .font(.caption2).foregroundStyle(Palette.dim)
                        }
                        if let first = event.firstTs, let last = event.lastTs, first != last {
                            Text("首次 \(Fmt.dayTime(first))，最近 \(Fmt.dayTime(last))")
                                .font(.caption2).foregroundStyle(Palette.dim)
                        }
                    }
                }

                V3Card {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("关联").font(.subheadline.bold())
                        if let t = relatedTask {
                            NavigationLink {
                                TaskDetailView(task: t, allTasks: tasks)
                            } label: {
                                relatedRow(icon: "checklist", label: "任务",
                                           value: "\(t.title)（\(t.stateLabel)）")
                            }.buttonStyle(.plain)
                        } else if event.taskId != nil {
                            relatedRow(icon: "checklist", label: "任务",
                                       value: "关联任务不在当前列表，详情未知")
                        }
                        if let a = event.agentId, !a.isEmpty {
                            Button {
                                store.focusAgentName = a.capitalized
                                store.selectedTab = 2
                            } label: {
                                HStack(spacing: 8) {
                                    TeamAvatarView(name: a.capitalized, size: 26, resting: false)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("成员").font(.caption2).foregroundStyle(Palette.dim)
                                        Text(a.capitalized).font(.caption.bold())
                                            .foregroundStyle(Palette.text)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption2)
                                        .foregroundStyle(Palette.dim)
                                }
                            }.buttonStyle(.plain)
                        }
                        Button { store.selectedTab = 3 } label: {
                            relatedRow(icon: "server.rack", label: "服务 / 来源",
                                       value: event.serviceId ?? event.sourceLabel ?? event.source ?? "未知")
                        }.buttonStyle(.plain)
                        if relatedTask == nil && event.taskId == nil && event.agentId == nil {
                            Text("无关联任务或成员").font(.caption).foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .padding(.horizontal).padding(.top).padding(.bottom, 92)
        }
        .background(Palette.bg)
        .navigationTitle("事件详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func relatedRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.caption).foregroundStyle(Palette.cyan)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption2).foregroundStyle(Palette.dim)
                Text(value).font(.caption.bold()).foregroundStyle(Palette.text).lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Palette.dim)
        }
    }
}
