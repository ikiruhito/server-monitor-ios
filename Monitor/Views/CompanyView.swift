import SwiftUI

// MARK: - 团队栏 v2.2：卡片网格 / 合作图 / 最高优先级 / 直聊

struct CompanyView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selected: Employee?
    @State private var showPriority = false
    @State private var showGraph = true

    private var company: CompanyResponse? { store.company.value }
    private var employees: [Employee] {
        let order = ["Selene", "Rhea", "Nova", "Atlas", "Vega", "Lyra"]
        return (company?.employees ?? []).sorted {
            let aw = $0.status == "working", bw = $1.status == "working"
            if aw != bw { return aw }
            return (order.firstIndex(of: $0.name ?? "") ?? 99) < (order.firstIndex(of: $1.name ?? "") ?? 99)
        }
    }

    var body: some View {
        ScreenScaffold(title: "团队") {
            await store.loadCompany()
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                PriorityButton { showPriority = true }
                if let err = store.company.error, employees.isEmpty {
                    GlassPanel { ErrorStateView(error: err) { Task { await store.loadCompany() } } }
                }
                if employees.isEmpty && store.company.isLoading {
                    GlassPanel { LoadingRow(text: "读取团队状态…") }
                }
                SectionHeader(title: "成员", trailing: "\(employees.filter { $0.status == "working" }.count) 工作中 · \(employees.filter { $0.status != "working" }.count) 休息", symbol: "person.3.fill")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(employees) { e in
                        EmployeeMiniCard(employee: e).onTapGesture { selected = e }
                    }
                }
                HStack {
                    SectionHeader(title: "合作图", symbol: "point.3.connected.trianglepath.dotted")
                    Button(showGraph ? "收起" : "展开") { withAnimation { showGraph.toggle() } }
                        .font(Typo.mono(10.5)).foregroundStyle(Palette.blue)
                }
                if showGraph { CollaborationGraph(employees: employees) }
                if company?.isStale == true {
                    Text("团队数据已过期，状态可能不是最新的").font(Typo.mono(10)).foregroundStyle(Palette.amber)
                }
            }
        }
        .sheet(item: $selected) { e in EmployeeDetail(employee: e) }
        .sheet(isPresented: $showPriority) { PrioritySheet(employees: employees) }
    }
}

func teamRole(_ e: Employee) -> String {
    switch e.name {
    case "Selene": return "产品经理 · 分配师"
    case "Rhea": return "主力工程师"
    case "Nova": return "维修工程师兼管家"
    case "Atlas": return "插件 / 框架工程师"
    case "Vega": return "代码审查与结对工程师"
    case "Lyra": return "研究员"
    default: return e.role ?? "—"
    }
}
func teamAccent(_ name: String?) -> Color {
    switch name {
    case "Selene": return Palette.purple
    case "Rhea": return Palette.cyan
    case "Nova": return Palette.green
    case "Atlas": return Palette.blue
    case "Vega": return Palette.amber
    case "Lyra": return Palette.red
    default: return Palette.blue
    }
}
func workDuration(_ e: Employee, now: Date) -> String? {
    guard e.status == "working" else { return nil }
    let start = e.workStartedTs.int.map(Int64.init) ?? e.lastActivityTs.int.map(Int64.init)
    guard let s = start, s > 0 else { return "工作中" }
    let sec = max(0, Int(now.timeIntervalSince1970) - Int(s))
    if sec < 3600 { return "已连续工作 \(max(1, sec / 60)) 分钟" }
    return "已连续工作 \(sec / 3600) 小时 \((sec % 3600) / 60) 分钟"
}

struct PriorityButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: "bolt.fill")
                VStack(alignment: .leading, spacing: 1) {
                    Text("最高优先级").font(Typo.ui(15, .bold))
                    Text("全员 + 所有可用模型额度").font(Typo.mono(9.5)).opacity(0.85)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .foregroundStyle(.white).padding(14)
            .background(LinearGradient(colors: [Palette.red, Palette.amber], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }.buttonStyle(.plain)
    }
}

struct EmployeeMiniCard: View {
    let employee: Employee
    private var working: Bool { employee.status == "working" }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    ZStack {
                        Circle().fill(teamAccent(employee.name).opacity(working ? 0.2 : 0.08)).frame(width: 32, height: 32)
                        Text(String((employee.name ?? "?").prefix(1))).font(Typo.mono(14, .semibold))
                            .foregroundStyle(working ? teamAccent(employee.name) : Palette.dim)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(employee.name ?? "—").font(Typo.ui(13.5, .semibold)).foregroundStyle(working ? Palette.text : Palette.dim)
                        Text(teamRole(employee)).font(Typo.mono(8.5)).foregroundStyle(Palette.dim).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 4) {
                    Image(systemName: working ? "circle.fill" : "moon.zzz.fill").font(.system(size: 8))
                    Text(working ? (workDuration(employee, now: ctx.date) ?? "工作中") : "休息中")
                        .font(Typo.mono(9.5, .medium)).lineLimit(1)
                }.foregroundStyle(working ? Palette.green : Palette.dim)
                if let idea = employee.idea?.display, employee.idea?.isPlaceholder != true {
                    Text(idea).font(Typo.ui(11)).foregroundStyle(Palette.text.opacity(0.9)).lineLimit(2)
                } else if let task = employee.task, !task.isEmpty, task != "unknown" {
                    Text(task).font(Typo.mono(9.5)).foregroundStyle(Palette.dim).lineLimit(2)
                } else {
                    Text(working ? "正在干活" : "暂无任务").font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                }
                Spacer(minLength: 0)
            }
            .padding(11).frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .background(Palette.panel.opacity(working ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(working ? teamAccent(employee.name).opacity(0.4) : Palette.stroke, lineWidth: 0.8))
            .opacity(working ? 1 : 0.75)
        }
    }
}

// MARK: 合作图
struct CollaborationGraph: View {
    let employees: [Employee]
    private var names: [String] { ["Selene", "Rhea", "Nova", "Atlas", "Vega", "Lyra"] }
    private func emp(_ n: String) -> Employee? { employees.first { $0.name == n } }
    private func working(_ n: String) -> Bool { emp(n)?.status == "working" }
    private var edges: [(String, String, String)] {
        var e: [(String, String, String)] = []
        for n in names where n != "Selene" && working(n) { e.append(("Selene", n, "分配")) }
        if working("Vega") && working("Rhea") { e.append(("Vega", "Rhea", "审查")) }
        if working("Lyra") { e.append(("Lyra", "Selene", "挑刺验收")) }
        if working("Nova") { e.append(("Nova", "Rhea", "盯进度")) }
        if working("Atlas") && working("Rhea") { e.append(("Atlas", "Rhea", "框架协作")) }
        return e
    }
    var body: some View {
        GlassPanel(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                    let r = min(geo.size.width, geo.size.height) / 2 - 34
                    let pos: [String: CGPoint] = Dictionary(uniqueKeysWithValues: names.enumerated().map { i, n in
                        let a = Double(i) / Double(names.count) * 2 * .pi - .pi / 2
                        return (n, CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
                    })
                    ZStack {
                        ForEach(Array(edges.enumerated()), id: \.offset) { _, e in
                            if let a = pos[e.0], let b = pos[e.1] {
                                Path { p in p.move(to: a); p.addLine(to: b) }
                                    .stroke(Palette.cyan.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                                Text(e.2).font(Typo.mono(8)).foregroundStyle(Palette.cyan)
                                    .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                                    .background(Palette.bg.opacity(0.8))
                            }
                        }
                        ForEach(names, id: \.self) { n in
                            VStack(spacing: 1) {
                                ZStack {
                                    Circle().fill(teamAccent(n).opacity(working(n) ? 0.25 : 0.06)).frame(width: 40, height: 40)
                                    Circle().strokeBorder(working(n) ? teamAccent(n) : Palette.stroke, lineWidth: 1.2).frame(width: 40, height: 40)
                                    Text(String(n.prefix(1))).font(Typo.mono(15, .semibold))
                                        .foregroundStyle(working(n) ? teamAccent(n) : Palette.dim)
                                }
                                Text(n).font(Typo.mono(9, .semibold)).foregroundStyle(working(n) ? Palette.text : Palette.dim)
                                Text(working(n) ? "工作中" : "休息").font(Typo.mono(8)).foregroundStyle(working(n) ? Palette.green : Palette.dim)
                            }.position(pos[n] ?? c)
                        }
                    }
                }.frame(height: 300)
                Text("连线只画真实协作：分配 / 审查 / 挑刺验收 / 盯进度 / 框架协作。休息者灰显无连线。")
                    .font(Typo.mono(9)).foregroundStyle(Palette.dim)
            }
        }
    }
}

// MARK: 成员详情 + 直聊 + 产出折叠
struct EmployeeDetail: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let employee: Employee
    @State private var message = ""
    @State private var result = ""
    @State private var sending = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Text(String((employee.name ?? "?").prefix(1))).font(Typo.mono(22, .bold))
                            .foregroundStyle(teamAccent(employee.name))
                        VStack(alignment: .leading) {
                            Text(employee.name ?? "—").font(Typo.ui(18, .semibold)).foregroundStyle(Palette.text)
                            Text(teamRole(employee)).font(Typo.mono(10.5)).foregroundStyle(Palette.dim)
                            Text(employee.status == "working" ? (workDuration(employee, now: Date()) ?? "工作中") : "休息中")
                                .font(Typo.mono(10.5)).foregroundStyle(employee.status == "working" ? Palette.green : Palette.dim)
                        }
                    }
                    if let idea = employee.idea?.display, employee.idea?.isPlaceholder != true {
                        GlassPanel { Text(idea).font(Typo.ui(13)).foregroundStyle(Palette.text) }
                    }
                    if let task = employee.task, !task.isEmpty, task != "unknown" {
                        GlassPanel { VStack(alignment: .leading, spacing: 4) {
                            Text("当前任务").font(Typo.mono(10)).foregroundStyle(Palette.dim)
                            Text(task).font(Typo.mono(11.5)).foregroundStyle(Palette.text)
                        } }
                    }
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("直接发消息").font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                            TextField("给 \(employee.name ?? "") 的指令…", text: $message, axis: .vertical)
                                .textFieldStyle(.roundedBorder).lineLimit(2...4)
                            Button { Task { await send() } } label: {
                                Label(sending ? "发送中…" : "发送", systemImage: "paperplane.fill")
                            }.buttonStyle(.borderedProminent).disabled(message.isEmpty || sending)
                            if !result.isEmpty { Text(result).font(Typo.mono(10)).foregroundStyle(Palette.dim) }
                        }
                    }
                    if !employee.outputs.isEmpty {
                        DisclosureGroup("产出（\(employee.outputs.count)）") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(employee.outputs) { o in
                                    HStack { Text(o.name ?? "—").font(Typo.mono(10.5)).lineLimit(1)
                                        Spacer(); Text(Fmt.ago(o.mtimeTs)).font(Typo.mono(9.5)).foregroundStyle(Palette.dim) }
                                }
                            }.padding(.top, 6)
                        }.font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                    }
                }.padding(16)
            }
            .background(Palette.bg)
            .navigationTitle(employee.name ?? "成员").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
        }.preferredColorScheme(.dark)
    }
    private func send() async {
        sending = true; defer { sending = false }
        do {
            result = try await store.client.postAction(config: store.config, path: "/api/v1/team/message",
                body: ["to": employee.name ?? "", "text": message, "message": message])
            message = ""
        } catch { result = (error as? APIError)?.message ?? error.localizedDescription }
    }
}

// MARK: 最高优先级
struct PrioritySheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let employees: [Employee]
    @State private var mode = 0
    @State private var text = ""
    @State private var picked = ""
    @State private var confirm = false
    @State private var result = ""
    @State private var sending = false
    private var tasks: [String] { employees.compactMap { e in
        guard let t = e.task, !t.isEmpty, t != "unknown" else { return nil }
        return "\(e.name ?? "")：\(t)"
    } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label("最高优先级", systemImage: "bolt.fill").font(Typo.ui(20, .bold)).foregroundStyle(Palette.red)
                    Text("利用所有人员和所有可用模型额度。Selene 先读额度，再自己判断谁用什么模型。其他非必要任务暂停让路，DeepTutor 保底。")
                        .font(Typo.ui(12.5)).foregroundStyle(Palette.dim)
                    Picker("入口", selection: $mode) {
                        Text("直接发送消息").tag(0)
                        Text("选择进行中任务").tag(1)
                    }.pickerStyle(.segmented)
                    if mode == 0 {
                        TextField("要集中资源做什么…", text: $text, axis: .vertical)
                            .textFieldStyle(.roundedBorder).lineLimit(3...6)
                    } else if tasks.isEmpty {
                        Text("当前没有进行中任务可加速").font(Typo.mono(11)).foregroundStyle(Palette.dim)
                    } else {
                        ForEach(tasks, id: \.self) { t in
                            Button { picked = t } label: {
                                HStack { Image(systemName: picked == t ? "checkmark.circle.fill" : "circle")
                                    Text(t).font(Typo.mono(11)).lineLimit(2); Spacer() }
                                    .foregroundStyle(picked == t ? Palette.cyan : Palette.text).padding(10)
                                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                    GlassPanel(padding: 11) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("额度快照（分配依据）").font(Typo.mono(10.5, .semibold)).foregroundStyle(Palette.dim)
                            ForEach(store.providers.value?.providers ?? []) { p in
                                HStack { Text(p.label ?? p.id).font(Typo.mono(10.5))
                                    Spacer()
                                    Text(p.remainReq.isUnknown ? "今日 \(p.callsToday.display) 次" : "剩 \(p.remainReq.display)/\(p.limitReq.display)")
                                        .font(Typo.mono(10.5)).foregroundStyle(Palette.cyan) }
                            }
                            Text("OpenCode 免费池为公共额度，可分配给任何人；估算口径，不显示假精确。")
                                .font(Typo.mono(9)).foregroundStyle(Palette.dim)
                        }
                    }
                    Button(role: .destructive) { confirm = true } label: {
                        Label(sending ? "启动中…" : "启动最高优先级", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }.buttonStyle(.borderedProminent).tint(Palette.red)
                        .disabled(sending || (mode == 0 ? text.isEmpty : picked.isEmpty))
                    if !result.isEmpty { Text(result).font(Typo.mono(11)).foregroundStyle(Palette.text) }
                }.padding(16)
            }
            .background(Palette.bg)
            .navigationTitle("最高优先级").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
            .alert("确认启动最高优先级？", isPresented: $confirm) {
                Button("取消", role: .cancel) {}
                Button("启动", role: .destructive) { Task { await run() } }
            } message: { Text("全员全额度集中此任务，其他非必要任务暂停，完成后自动恢复并出额度报告。") }
        }.preferredColorScheme(.dark)
    }
    private func run() async {
        sending = true; defer { sending = false }
        do {
            let content = mode == 0 ? text : picked
            result = try await store.client.postAction(config: store.config, path: "/api/v1/priority",
                body: ["mode": mode == 0 ? "message" : "task",
                       "title": String(content.prefix(60)), "text": content,
                       "task": content, "message": content])
            // 回执后轮询进度，让 app 能看到六人派活和结果
            for _ in 0..<12 {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if let summary = try? await store.client.prioritySummary(config: store.config) {
                    result = summary
                    if summary.contains("状态：completed") || summary.contains("状态：cancelled") { break }
                }
            }
        } catch { result = (error as? APIError)?.message ?? error.localizedDescription }
    }
}
