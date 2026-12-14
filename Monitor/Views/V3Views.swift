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
                                    Text(e.message ?? "—").font(.subheadline)
                                }
                                Text("\(e.eventType ?? "—") · \(e.source ?? "—")\(e.agentId.map{" · "+$0.capitalized} ?? "")")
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
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    V3Card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("正在消耗什么").font(.headline)
                            Text("口径: 精确=官方接口 · 本地=请求记录 · 估算=推算 · 未知=无法确认 · 过期=超有效期。未知不补 0。")
                                .font(.caption).foregroundStyle(Palette.dim)
                        }
                    }
                    NavigationLink("AI Provider / 额度 / Key") { APIView() }
                    NavigationLink("服务注册表 / 启停") { ServicesView() }
                    NavigationLink("定时任务 / 接口") { TimersView() }
                }.padding()
            }
            .background(Palette.bg)
            .navigationTitle("资源")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
        }
    }
}

struct SettingsLink: View {
    var body: some View {
        NavigationLink { SettingsView() } label: { Image(systemName: "slider.horizontal.3") }
    }
}
