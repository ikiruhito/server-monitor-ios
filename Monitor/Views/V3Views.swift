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
    @Published var error: String?
    @Published var loading = false
    func load(_ store: AppStore) async {
        loading = true; defer { loading = false }
        do {
            cockpit = try await store.client.v3Cockpit(config: store.config)
            tasks = try await store.client.v3Tasks(config: store.config).items
            events = try await store.client.v3Events(config: store.config).items
            approvals = try await store.client.v3Approvals(config: store.config).items
            error = nil
        } catch { self.error = (error as? APIError)?.message ?? "加载失败，保留上次数据" }
    }
    func search(_ store: AppStore, _ q: String) async {
        guard !q.isEmpty else { searchResults = []; return }
        searchResults = (try? await store.client.v3Search(config: store.config, q: q))?.items ?? []
    }
}

struct TasksView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var v3 = V3Store()
    @State private var newTitle = ""
    @State private var assignee = "selene"
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let e = v3.error { V3Card { Text(e).foregroundStyle(Palette.amber) } }
                    V3Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("正在做什么").font(.headline)
                            Text("执行中 \(v3.tasks.filter{$0.state=="running"}.count) · 待验收 \(v3.tasks.filter{$0.state=="awaiting_acceptance"}.count) · 失败 \(v3.tasks.filter{$0.state=="failed"}.count)")
                                .foregroundStyle(Palette.dim)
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
                                HStack { Text(t.title).font(.headline); Spacer()
                                    Text(t.stateLabel).font(.caption.bold())
                                        .foregroundStyle(t.state == "failed" ? Palette.red : t.state == "completed" ? Palette.green : Palette.cyan) }
                                Text("\(t.assignee?.capitalized ?? "未分配") · 优先级 \(t.priority ?? "—") · Run \(t.runs?.count ?? 0) 次")
                                    .font(.caption).foregroundStyle(Palette.dim)
                                if let deps = t.dependsOn, !deps.isEmpty {
                                    Text("依赖 \(deps.count) 项").font(.caption).foregroundStyle(Palette.amber)
                                }
                                if let arts = t.artifacts, !arts.isEmpty {
                                    Text("产物: " + arts.compactMap(\.name).joined(separator: ", ")).font(.caption)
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
                    if v3.tasks.isEmpty && !v3.loading { Text("暂无任务").foregroundStyle(Palette.dim) }
                }.padding()
            }
            .background(Palette.bg)
            .navigationTitle("任务")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await v3.load(store) }
            .task { await v3.load(store) }
        }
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
                            HStack {
                                TextField("全局搜索: 任务/事件/成员/服务", text: $query).textFieldStyle(.roundedBorder)
                                Button("搜") { Task { await v3.search(store, query) } }
                            }
                            ForEach(v3.searchResults, id: \.stableId) { r in
                                HStack { Text(r.kind).font(.caption.bold()).foregroundStyle(Palette.cyan)
                                    VStack(alignment: .leading) { Text(r.title ?? "—"); Text(r.subtitle ?? "").font(.caption).foregroundStyle(Palette.dim) } }
                            }
                            Button("AI 运维分析（只读）") {
                                Task { v3.analysis = (try? await store.client.v3Analysis(config: store.config, q: query))?.answer }
                            }
                            if let a = v3.analysis { Text(a).font(.caption).foregroundStyle(Palette.dim) }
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
                    ForEach(filtered) { e in
                        V3Card {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Circle().fill(sevColor(e.severity)).frame(width: 8, height: 8)
                                    Text(e.title ?? e.message ?? "—").font(.subheadline)
                                    Spacer()
                                    if let n = e.count, n > 1 {
                                        Text("×\(n)").font(.caption.bold()).foregroundStyle(Palette.amber)
                                    }
                                }
                                Text("\(e.sourceLabel ?? "系统")\(e.agentId.map{" · "+$0.capitalized} ?? "")")
                                    .font(.caption).foregroundStyle(Palette.dim)
                            }
                        }
                    }
                }.padding()
            }
            .background(Palette.bg)
            .navigationTitle("事件")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await v3.load(store) }
            .task { await v3.load(store) }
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
                                .font(.caption2).foregroundStyle(Palette.dim.opacity(0.8))
                        }
                    }
                    if let e = resError { V3Card { Text(e).foregroundStyle(Palette.amber).font(.caption) } }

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
                                    metric("Token", tokenText(p.tokensToday))
                                    metric("缓存命中", cacheText(p.cacheHitRate))
                                    metric("剩余", remainText(p.remaining))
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
                }.padding()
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
