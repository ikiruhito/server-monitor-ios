import SwiftUI

// MARK: - 团队栏（后端 /api/v1/company 驱动）

struct CompanyView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selected: Employee?
    @State private var mode: TeamViewMode = .cards
    @State private var showPriority = false
    @State private var priorityToOpen: PriorityTask?

    private var company: CompanyResponse? { store.company.value }
    private var employees: [Employee] { company?.employees ?? [] }

    private let columns = [
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top)
    ]

    var body: some View {
        ScreenScaffold(title: "团队") {
            await store.loadCompany()
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                if let err = store.company.error, employees.isEmpty {
                    GlassPanel {
                        ErrorStateView(error: err) { Task { await store.loadCompany() } }
                    }
                }

                if employees.isEmpty && store.company.isLoading {
                    GlassPanel { LoadingRow(text: "读取团队…") }
                }

                if let company, company.isStale, !employees.isEmpty {
                    TeamStaleBanner(company: company)
                }

                PriorityEntryButton { showPriority = true }

                if let active = store.priority.value?.activeTask {
                    PriorityStatusCard(task: active) { priorityToOpen = active }
                }

                if !employees.isEmpty {
                    Picker("团队视图", selection: $mode) {
                        ForEach(TeamViewMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    if mode == .cards {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(employees) { employee in
                                Button {
                                    selected = employee
                                } label: {
                                    TeamMemberCard(employee: employee)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        CollaborationGraphView(
                            employees: employees,
                            cooperation: company?.cooperation,
                            selected: $selected
                        )
                    }
                }

                if employees.isEmpty, store.company.hasLoadedOnce, store.company.error == nil {
                    GlassPanel {
                        EmptyStateView(
                            symbol: "person.3",
                            title: "没有成员数据",
                            detail: "后端尚未返回团队名册。"
                        )
                    }
                }
            }
        }
        .sheet(item: $selected) { employee in
            TeamMemberDetailView(employee: employee)
                .environmentObject(store)
        }
        .sheet(isPresented: $showPriority) {
            HighestPrioritySheet()
                .environmentObject(store)
        }
        .sheet(item: $priorityToOpen) { task in
            NavigationStack {
                PriorityProgressView(task: task)
            }
            .environmentObject(store)
        }
        .task {
            await store.loadCompany()
            await store.loadPriority()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { break }
                await store.loadCompany()
                await store.loadPriority()
            }
        }
    }
}

enum TeamViewMode: String, CaseIterable, Identifiable {
    case cards = "卡片"
    case graph = "合作图"
    var id: String { rawValue }
}

// MARK: - 真人头像（打包在 Assets.xcassets，休息保留彩色+月亮角标，禁止灰度）

struct TeamAvatarView: View {
    let name: String?
    var size: CGFloat = 34
    var resting: Bool = false
    var ring: Color = Palette.cyan

    private var assetName: String? {
        guard let name, !name.isEmpty else { return nil }
        return "avatar-\(name.lowercased())"
    }

    var body: some View {
        Group {
            if let assetName {
                Image(assetName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .opacity(resting ? 0.88 : 1)
            } else {
                ZStack {
                    Circle().fill(ring.opacity(0.14)).frame(width: size, height: size)
                    Text(String((name ?? "?").prefix(1)))
                        .font(Typo.mono(size * 0.42, .semibold))
                        .foregroundStyle(resting ? Palette.dim : ring)
                }
            }
        }
        .overlay(
            Circle().strokeBorder(resting ? Palette.dim.opacity(0.35) : ring.opacity(0.7), lineWidth: resting ? 1 : 1.5)
                .frame(width: size, height: size)
        )
        .overlay(alignment: .bottomTrailing) {
            if resting {
                Image(systemName: "moon.fill")
                    .font(.system(size: max(8, size * 0.28), weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(max(2, size * 0.07))
                    .background(Palette.blue, in: Circle())
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
                    .offset(x: size * 0.06, y: size * 0.06)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 小卡

struct TeamMemberCard: View {
    let employee: Employee

    private var status: String { employee.effectiveStatus }
    private var resting: Bool { employee.isResting }

    private var accent: Color {
        switch employee.name {
        case "Selene": return Palette.purple
        case "Rhea": return Palette.cyan
        case "Vega": return Palette.blue
        case "Atlas": return Palette.green
        case "Nova": return Palette.amber
        case "Lyra": return Palette.purple
        default: return Palette.blue
        }
    }

    private var ideaText: String {
        if let idea = employee.idea, !idea.isPlaceholder {
            return idea.display
        }
        if resting { return "休息中，暂无想法" }
        return employee.idea?.display ?? "暂无想法"
    }

    private var ideaIsPlaceholder: Bool {
        employee.idea?.isPlaceholder ?? true
    }

    private var taskLine: String {
        if employee.isWorking {
            guard let task = employee.task,
                  !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  task != "unknown" else { return "任务同步中" }
            return task
        }
        if resting { return "当前无任务" }
        return "任务未知"
    }

    var body: some View {
        GlassPanel(tint: resting ? Palette.dim : accent, padding: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 8) {
                    TeamAvatarView(name: employee.name, size: 38, resting: resting, ring: accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(employee.name ?? "—")
                            .font(Typo.ui(14, .semibold))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                        Text(employee.roleDisplay)
                            .font(Typo.mono(9.2))
                            .foregroundStyle(Palette.dim)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 5) {
                    Image(systemName: StatusPalette.teamSymbol(for: status))
                        .font(.system(size: 9, weight: .semibold))
                    Text(StatusPalette.teamLabel(for: status))
                        .font(Typo.mono(10, .medium))
                    Spacer(minLength: 2)
                    if employee.isWorking {
                        WorkDurationText(startTs: employee.workStartTs)
                    } else if resting {
                        Text("连续工作 已清零")
                            .font(Typo.mono(8.5))
                            .foregroundStyle(Palette.dim.opacity(0.75))
                    }
                }
                .foregroundStyle(StatusPalette.teamColor(for: status))

                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.system(size: 8))
                        .foregroundStyle((resting ? Palette.dim : accent).opacity(0.85))
                        .padding(.top, 2)
                    Text(ideaText)
                        .font(Typo.ui(11.5))
                        .foregroundStyle(ideaIsPlaceholder ? Palette.dim : Palette.text.opacity(0.92))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Palette.dim)
                        .padding(.top, 2)
                    Text(taskLine)
                        .font(Typo.mono(9.5))
                        .foregroundStyle(employee.isWorking ? Palette.text.opacity(0.9) : Palette.dim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
            .opacity(resting ? 0.58 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(employee.name ?? "成员")，\(StatusPalette.teamLabel(for: status))，\(taskLine)")
    }
}

// MARK: - 连续工作时长（每分钟走表）

struct WorkDurationText: View {
    let startTs: Int64?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            HStack(spacing: 3) {
                Image(systemName: "clock.fill")
                    .font(.system(size: 8))
                Text("连续工作 \(Fmt.workDuration(since: startTs, now: context.date))")
                    .font(Typo.mono(8.5))
            }
            .foregroundStyle(Palette.green.opacity(0.9))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }
}

// MARK: - 过期提示（只在过期时占一行）

struct TeamStaleBanner: View {
    let company: CompanyResponse

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 10, weight: .semibold))
            Text(company.staleReason ?? "团队数据已过期，状态可能不是最新")
                .font(Typo.mono(9.5))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.amber)
        .padding(.horizontal, 4)
    }
}

// MARK: - 详情（产出与事件折叠在这里）

struct TeamMemberDetailView: View {
    let employee: Employee
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @State private var messageText = ""
    @State private var sending = false
    @State private var showSendConfirm = false
    @State private var messageError: String?

    private var status: String { employee.effectiveStatus }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GlassPanel(tint: StatusPalette.teamColor(for: status)) {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(alignment: .top, spacing: 10) {
                                TeamAvatarView(name: employee.name, size: 52, resting: employee.isResting, ring: StatusPalette.teamColor(for: status))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(employee.name ?? "—")
                                        .font(Typo.ui(20, .semibold))
                                        .foregroundStyle(Palette.text)
                                    Text(employee.roleDisplay)
                                        .font(Typo.mono(10.5))
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                HStack(spacing: 5) {
                                    Image(systemName: StatusPalette.teamSymbol(for: status))
                                        .font(.system(size: 10, weight: .semibold))
                                    Text(StatusPalette.teamLabel(for: status))
                                        .font(Typo.mono(11, .medium))
                                }
                                .foregroundStyle(StatusPalette.teamColor(for: status))
                            }

                            if employee.isWorking {
                                WorkDurationText(startTs: employee.workStartTs)
                            } else if employee.isResting {
                                Text("连续工作已清零")
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(Palette.dim)
                            }

                            if let reason = employee.statusReason, !reason.isEmpty {
                                Text(reason)
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(Palette.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    GlassPanel {
                        VStack(alignment: .leading, spacing: 7) {
                            SectionHeader(title: "一句话想法", symbol: "quote.bubble.fill")
                            Text(employee.idea?.display ?? "暂无想法")
                                .font(Typo.ui(13))
                                .foregroundStyle((employee.idea?.isPlaceholder ?? true) ? Palette.dim : Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    GlassPanel {
                        VStack(alignment: .leading, spacing: 7) {
                            SectionHeader(title: "当前任务", symbol: "checklist")
                            Text(currentTaskText)
                                .font(Typo.mono(11))
                                .foregroundStyle(employee.isWorking ? Palette.text : Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    GlassPanel(tint: Palette.cyan) {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "直接对话", trailing: employee.isResting ? "休息中" : nil, symbol: "bubble.left.and.bubble.right.fill")
                            TextField("给 \(employee.name ?? "成员") 下指令…", text: $messageText, axis: .vertical)
                                .font(Typo.ui(12))
                                .lineLimit(2...5)
                                .padding(8)
                                .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            HStack(spacing: 8) {
                                Text("异步执行；Face ID 确认后发送，回复在下方查看。")
                                    .font(Typo.mono(8.8))
                                    .foregroundStyle(Palette.dim)
                                Spacer()
                                Button {
                                    showSendConfirm = true
                                } label: {
                                    HStack(spacing: 5) {
                                        if sending { ProgressView().controlSize(.mini).tint(Palette.bg) }
                                        else { Image(systemName: "faceid") }
                                        Text(sending ? "发送中" : "发送")
                                    }
                                    .font(Typo.ui(11, .semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Palette.cyan)
                                .disabled(sending || messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            if let messageError { V22WriteError(text: messageError) }
                            if !conversation.isEmpty {
                                Divider().overlay(Palette.stroke)
                                ForEach(conversation.suffix(8)) { msg in
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(msg.from ?? "—")
                                                .font(Typo.mono(9, .semibold))
                                                .foregroundStyle(msg.from == "Liliana" ? Palette.cyan : Palette.purple)
                                            Text(msg.status ?? "")
                                                .font(Typo.mono(8))
                                                .foregroundStyle(msg.status == "failed" ? Palette.red : Palette.dim)
                                            Spacer()
                                            Text(Fmt.clock(msg.ts)).font(Typo.mono(8)).foregroundStyle(Palette.dim)
                                        }
                                        Text(msg.text ?? "—")
                                            .font(Typo.ui(11))
                                            .foregroundStyle(Palette.text.opacity(0.9))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }

                    if !employee.outputs.isEmpty {
                        GlassPanel {
                            VStack(alignment: .leading, spacing: 9) {
                                SectionHeader(
                                    title: "产出",
                                    trailing: "\(employee.outputs.count)/\(employee.outputsTotal.display)",
                                    symbol: "doc.on.doc.fill"
                                )
                                ForEach(employee.outputs) { output in
                                    TeamOutputRow(output: output)
                                }
                            }
                        }
                    }

                    if !employee.events.isEmpty {
                        GlassPanel {
                            VStack(alignment: .leading, spacing: 9) {
                                SectionHeader(title: "最近事件", symbol: "clock.arrow.circlepath")
                                ForEach(employee.events) { event in
                                    TeamEventRow(event: event)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(employee.name ?? "成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(Palette.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await store.loadTeamMessages() }
        .alert("发送给 \(employee.name ?? "成员")？", isPresented: $showSendConfirm) {
            Button("取消", role: .cancel) {}
            Button("Face ID 确认") { Task { await send() } }
        } message: {
            Text("消息会异步执行并写入审计；额度与超时由后端控制。")
        }
    }

    private var conversation: [TeamMessage] {
        let name = employee.name ?? ""
        let all = store.teamMessages.value?.messages ?? []
        return all.filter { msg in
            (msg.from == name && msg.to == "Liliana") ||
            (msg.from == "Liliana" && msg.to == name)
        }.sorted { ($0.ts ?? 0) < ($1.ts ?? 0) }
    }

    private func send() async {
        guard let name = employee.name, !sending else { return }
        let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        messageError = nil
        defer { sending = false }
        do {
            _ = try await store.sendTeamMessage(to: name, text: text)
            messageText = ""
        } catch {
            messageError = AppStore.apiError(error).message
        }
    }

    private var currentTaskText: String {
        if employee.isWorking {
            guard let task = employee.task, !task.isEmpty, task != "unknown" else { return "任务同步中" }
            return task
        }
        if employee.isResting { return "休息中，当前无任务" }
        return "任务未知"
    }
}

struct TeamOutputRow: View {
    let output: EmployeeOutput

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                    .font(.system(size: 9))
                    .foregroundStyle(Palette.blue.opacity(0.85))
                Text(output.name ?? "—")
                    .font(Typo.mono(10.5))
                    .foregroundStyle(Palette.text.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if let kind = output.kindLabel, !kind.isEmpty {
                    TagChip(text: kind, color: Palette.blue)
                }
                Text(Fmt.ago(output.mtimeTs))
                    .font(Typo.mono(9))
                    .foregroundStyle(Palette.dim)
            }
            if let summary = output.summary, !summary.isEmpty {
                Text(summary)
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 15)
            }
        }
    }
}

struct TeamEventRow: View {
    let event: CompanyEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(event.title ?? "事件")
                    .font(Typo.ui(11.5, .medium))
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Text(Fmt.clock(event.ts))
                    .font(Typo.mono(9))
                    .foregroundStyle(Palette.dim)
            }
            if let summary = event.summary, !summary.isEmpty {
                Text(summary)
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
