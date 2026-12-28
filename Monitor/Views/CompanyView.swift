import SwiftUI
import UIKit

// MARK: - Agent Card 数据源（3.0.7）
// 优先后端：合作接口 agent_cards / watch_edges，或 GET /api/v1/v3/agent-cards。
// 后端未下发时用静态定义兜底，UI 标注「静态定义」，不冒充后端数据。
@MainActor
final class AgentCardStore: ObservableObject {
    static let shared = AgentCardStore()
    @Published private(set) var backendCards: [V3AgentCard] = []
    @Published private(set) var backendWatchEdges: [V3CooperationEdge]?
    @Published private(set) var loadFailed = false
    private(set) var loadAttempted = false

    var isBackend: Bool { !backendCards.isEmpty || backendWatchEdges != nil }
    var sourceLabel: String {
        if !backendCards.isEmpty {
            return loadFailed ? "上次后端 Agent Card（刷新失败）" : "后端 Agent Card"
        }
        if loadFailed { return "静态定义（后端读取失败）" }
        if !loadAttempted { return "静态定义（后端状态暂未获取）" }
        return "静态定义（后端未下发）"
    }

    func card(for name: String?) -> V3AgentCard? {
        guard let name else { return nil }
        if let hit = backendCards.first(where: {
            $0.displayName.lowercased() == name.lowercased()
        }) { return hit }
        return TeamAgentCards.card(for: name)
    }

    /// 生效的 Watch 触发边：后端边 > 后端 Card 的 watches 反推 > 静态定义。
    var watchEdges: [V3CooperationEdge] {
        if let backendWatchEdges { return backendWatchEdges }
        let derived = TeamAgentCards.watchEdges(fromCards: backendCards)
        if !derived.isEmpty { return derived }
        return TeamAgentCards.watchEdges
    }
    var watchIsBackend: Bool {
        backendWatchEdges != nil
            || !TeamAgentCards.watchEdges(fromCards: backendCards).isEmpty
    }

    /// 合作接口顺带下发的 Card/触发边直接入账，不再多打一枪。
    func ingest(cooperation resp: V3CooperationResponse) {
        if resp.agentCards != nil || resp.backendWatchEdges != nil {
            loadFailed = false
        }
        if let cards = resp.agentCards {
            backendCards = cards.filter(\.isValid)
        }
        if let edges = resp.backendWatchEdges {
            let members = Set(TeamAgentCards.all.map { $0.displayName.lowercased() })
            let filtered = edges.filter {
                members.contains($0.fromName.lowercased())
                    && members.contains($0.toName.lowercased())
            }
            backendWatchEdges = filtered
        }
        if resp.agentCards != nil || resp.backendWatchEdges != nil {
            loadAttempted = true
        }
    }

    func loadIfNeeded(_ store: AppStore) async {
        guard !loadAttempted, store.isConfigured else { return }
        if let resp = try? await store.client.v3AgentCards(config: store.config) {
            loadAttempted = true
            let validCards = resp.cards.filter(\.isValid)
            backendCards = validCards
            // 只保留六人之间的触发边（* / Liliana / Etherea 不是图节点）。
            let members = Set(TeamAgentCards.all.map { $0.displayName.lowercased() })
            let edges = resp.watchEdges.filter {
                members.contains($0.fromName.lowercased())
                    && members.contains($0.toName.lowercased())
            }
            backendWatchEdges = edges
            loadFailed = false
        } else {
            loadFailed = true
            loadAttempted = false
        }
        // 404/未上线：静默保持静态定义，来源标注会说清。
    }
}

// MARK: - 团队栏（后端 /api/v1/company 驱动）

struct CompanyView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var agentCards = AgentCardStore.shared
    @Environment(\.superAppTabActive) private var tabActive
    @State private var selected: Employee?
    @SceneStorage("perf3.company.mode") private var modeRaw: String = TeamViewMode.cards.rawValue
    @State private var showPriority = false
    @State private var priorityExpanded = false
    @State private var priorityToOpen: PriorityTask?
    @State private var focusLoadTask: Task<Void, Never>?

    private var mode: TeamViewMode { TeamViewMode(rawValue: modeRaw) ?? .cards }
    private var modeBinding: Binding<TeamViewMode> {
        Binding(get: { mode }, set: { modeRaw = $0.rawValue })
    }

    private var company: CompanyResponse? { store.company.value }
    private var employees: [Employee] { company?.employees ?? [] }
    /// 工作中置顶，其次未知/需关注，空闲在后；同组保持名册顺序。
    private var sortedEmployees: [Employee] {
        employees.enumerated().sorted { a, b in
            func rank(_ e: Employee) -> Int {
                if e.isWorking && !e.isResting && !StatusPalette.teamLabel(for: e.effectiveStatus).contains("待命") { return 0 }
                if e.isResting { return 2 }
                return 1
            }
            return rank(a.element) == rank(b.element) ? a.offset < b.offset : rank(a.element) < rank(b.element)
        }.map(\.element)
    }

    private let columns = [
        GridItem(.flexible(), spacing: Space.sm, alignment: .top),
        GridItem(.flexible(), spacing: Space.sm, alignment: .top)
    ]

    var body: some View {
        ScreenScaffold(title: "团队") {
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                if let err = store.company.error, employees.isEmpty, !store.company.isLoading {
                    ATCard {
                        ErrorStateView(error: err) { Task { await store.loadCompany() } }
                    }
                }

                if employees.isEmpty && store.company.isLoading {
                    ATCard {
                        ATLoadingRow(text: "读取团队…")
                    }
                }

                if let company, company.isStale, store.company.error == nil {
                    TeamStaleBanner(company: company)
                }

                if store.company.error != nil, !employees.isEmpty {
                    Text("团队数据刷新失败，以下为上次读取的信息")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !employees.isEmpty { TeamConclusionStrip(employees: employees) }

                if !employees.isEmpty {
                    Picker("团队视图", selection: modeBinding) {
                        ForEach(TeamViewMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    .accessibilityHint("切换卡片或合作图视图")

                    if mode == .cards {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: Space.sm) {
                            ForEach(sortedEmployees) { employee in
                                Button {
                                    focusLoadTask?.cancel()
                                    store.focusAgentName = nil
                                    selected = employee
                                } label: {
                                    TeamMemberCard(employee: employee, stale: company?.isStale == true || store.company.error != nil)
                                }
                                .buttonStyle(.plain)
                                .contentShape(Rectangle())
                                .accessibilityLabel("打开\(employee.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "成员")详情，\(StatusPalette.teamLabel(for: employee.effectiveStatus))")
                                .accessibilityHint("查看状态、想法、任务与对话")
                            }
                        }
                    } else {
                        CollaborationGraphView(
                            employees: employees,
                            selected: $selected
                        )
                    }
                }

                DisclosureGroup(isExpanded: $priorityExpanded) {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        PriorityEntryButton { showPriority = true }
                        if let active = store.priority.value?.activeTask {
                            if store.priority.error != nil {
                                Text("优先级状态刷新失败，以下为上次读取")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            PriorityStatusCard(task: active) { priorityToOpen = active }
                        } else if store.priority.error != nil {
                            Text(store.priority.value == nil
                                 ? "优先级状态读取失败，当前状态未知"
                                 : "优先级状态刷新失败，上次读取无活跃任务")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if store.priority.value == nil {
                            Text("优先级状态暂未获取")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, Space.sm)
                } label: {
                    Label("优先级管理", systemImage: "flag.fill")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                        .frame(minHeight: 44)
                }
                .tint(Palette.accent)

                if employees.isEmpty, store.company.hasLoadedOnce, store.company.error == nil, !store.company.isLoading, company == nil {
                    ATCard {
                        ATEmptyState(
                            symbol: "person.3",
                            message: "团队名册状态暂未获取",
                            actionTitle: nil,
                            action: nil
                        )
                    }
                }

                if employees.isEmpty, store.company.hasLoadedOnce, store.company.error == nil, !store.company.isLoading, company?.isStale == false {
                    ATCard {
                        ATEmptyState(
                            symbol: "person.3",
                            message: "团队名册暂时为空",
                            actionTitle: nil,
                            action: nil
                        )
                    }
                }
            }
        }
        .sheet(item: $selected) { employee in
            TeamMemberDetailView(initialEmployee: employee)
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
            await agentCards.loadIfNeeded(store)
            await store.loadCompany()
            await store.loadPriority()
            if let name = store.focusAgentName,
               let emp = employees.first(where: { $0.name?.lowercased() == name.lowercased() }) {
                selected = emp
                store.focusAgentName = nil
            }
        }
        .task(id: tabActive) {
            guard tabActive else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { break }
                await store.loadCompany()
                await store.loadPriority()
            }
        }
        .onChange(of: store.focusAgentName) { _, name in
            focusLoadTask?.cancel()
            guard let name else { return }
            if let emp = employees.first(where: { $0.name?.lowercased() == name.lowercased() }) {
                selected = emp
                store.focusAgentName = nil
                return
            }
            focusLoadTask = Task { @MainActor in
                await store.loadCompany()
                guard !Task.isCancelled,
                      store.focusAgentName?.lowercased() == name.lowercased(),
                      let emp = (store.company.value?.employees ?? []).first(where: { $0.name?.lowercased() == name.lowercased() })
                else { return }
                selected = emp
                store.focusAgentName = nil
            }
        }
        .onChange(of: employees.count) { _, _ in
            guard let name = store.focusAgentName,
                  let emp = employees.first(where: { $0.name?.lowercased() == name.lowercased() }) else { return }
            selected = emp
            store.focusAgentName = nil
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
    var ring: Color = Palette.accent

    private var assetName: String? {
        guard let name, !name.isEmpty else { return nil }
        if name == "Seraphine Veyr" { return "avatar-selene" }
        if name == "Isolde Thorne" { return "avatar-rhea" }
        if name == "Odette Lumière" { return "avatar-lyra" }
        if name == "Aurelia Noctis" { return "avatar-atlas" }
        if name == "Vesper Kade" { return "avatar-nova" }
        if name == "Nyx Valerius" { return "avatar-vega" }
        let dynamic = "avatar-\(name.lowercased())"
        return UIImage(named: dynamic) != nil ? dynamic : nil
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
                    Text(name?.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0) } ?? "?")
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
                    .font(Typo.ui(max(8, size * 0.28), .semibold))
                    .foregroundStyle(Palette.bgRaised)
                    .padding(max(2, size * 0.07))
                    .background(Palette.accent, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.stroke.opacity(0.5), lineWidth: 0.5))
                    .offset(x: size * 0.06, y: size * 0.06)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 小卡

struct TeamMemberCard: View {
    let employee: Employee
    var stale: Bool = false
    @ObservedObject private var agentCards = AgentCardStore.shared

    private var status: String { employee.effectiveStatus }
    private var resting: Bool { employee.isResting }

    private var accent: Color {
        switch employee.name {
        case "Seraphine Veyr": return Palette.purple
        case "Isolde Thorne": return Palette.accent
        case "Nyx Valerius": return Palette.blue
        case "Aurelia Noctis": return Palette.ok
        case "Vesper Kade": return Palette.warn
        case "Odette Lumière": return Palette.purple
        default: return Palette.blue
        }
    }

    /// 双维状态：在线性来自后端 online_status / 心跳年龄（60/180s 阈值，与后端一致），
    /// 工作状态来自 state_canonical；两者同源 /api/v1/company。
    private var heartbeatText: String? {
        guard let age = employee.heartbeatAgeSeconds, age.isFinite else { return nil }
        let s = age >= Double(Int.max) ? Int.max
            : (age <= Double(Int.min) ? Int.min : Int(age))
        if s < 60 { return "心跳 刚刚" }
        if s < 3600 { return "心跳 \(s / 60) 分钟前" }
        if s < 86400 { return "心跳 \(s / 3600) 小时前" }
        return "心跳 \(s / 86400) 天前"
    }
    private var onlineLabel: String { employee.onlineLabel }

    private var ideaText: String {
        // 只显示最近 30 分钟内的想法；旧想法不上屏。想法只作想法展示，不替代状态/任务。
        if let idea = employee.idea, !idea.isPlaceholder {
            if idea.isFresh {
                return TeamTextClean.oneLine(idea.display, limit: 60)
            }
            return "想法已过期"
        }
        return "暂无想法"
    }

    private var ideaIsPlaceholder: Bool {
        !(employee.idea?.isFresh ?? false) || (employee.idea?.isPlaceholder ?? true)
    }

    /// 任务行：工作中显示真实 task 标题；无任务才显示「当前无任务」；
    /// 其余（等待/异常/未知）不冒充无任务。
    private var taskLine: String {
        let realTask = employee.task?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if resting { return "当前无任务" }
        if employee.isWorking && !StatusPalette.teamLabel(for: status).contains("待命") {
            guard !realTask.isEmpty, realTask != "unknown" else { return "任务同步中" }
            return realTask
        }
        return "任务未知"
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(alignment: .top, spacing: Space.sm) {
                    TeamAvatarView(name: employee.name, size: 38, resting: resting, ring: accent)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(employee.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "—")
                            .font(Typo.moduleTitle)
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                        Text(employee.roleDisplay)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .lineLimit(1)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: Space.xs) {
                    ATStatusDot(color: StatusPalette.color(for: status), text: "\(onlineLabel) · \(StatusPalette.teamLabel(for: status))")
                    Spacer(minLength: Space.xxs)
                    if employee.isWorking && !resting && !StatusPalette.teamLabel(for: status).contains("待命") {
                        WorkDurationText(startTs: employee.workStartTs, stale: stale)
                    } else if let hb = heartbeatText {
                        Text(hb)
                            .font(Typo.mono(11))
                            .foregroundStyle(Palette.dim)
                    }
                }
                .monospacedDigit()

                HStack(alignment: .top, spacing: Space.xs) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.caption2)
                        .foregroundStyle((resting ? Palette.dim : accent).opacity(0.85))
                        .padding(.top, 2)
                    Text(ideaText)
                        .font(Typo.auxText)
                        .foregroundStyle(ideaIsPlaceholder ? Palette.dim : Palette.text.opacity(0.92))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: Space.xs) {
                    Image(systemName: "checklist")
                        .font(.caption2)
                        .foregroundStyle(Palette.dim)
                        .padding(.top, 2)
                    Text(taskLine)
                        .font(Typo.bodyText)
                        .foregroundStyle(employee.isWorking && !resting && !StatusPalette.teamLabel(for: status).contains("待命") ? Palette.text : Palette.dim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(employee.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "成员")，\(StatusPalette.teamLabel(for: status))，\(taskLine)")
    }
}

// MARK: - 团队一屏结论（3.0.8：谁在工作/谁空闲/谁需关注，先结论后卡片）
struct TeamConclusionStrip: View {
    let employees: [Employee]
    private var working: [Employee] {
        employees.filter { $0.isWorking && !$0.isResting && !StatusPalette.teamLabel(for: $0.effectiveStatus).contains("待命") }
    }
    private var attention: [Employee] {
        employees.filter { !$0.isResting && !($0.isWorking && !StatusPalette.teamLabel(for: $0.effectiveStatus).contains("待命")) }
    }
    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(working.isEmpty
                     ? (attention.isEmpty ? "现在没人在工作" : "需关注 \(attention.count) 人")
                     : "\(working.count) 人工作中")
                    .font(Typo.moduleTitle)
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .accessibilityAddTraits(.isHeader)
                Text(conclusionLine)
                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
    private var conclusionLine: String {
        var parts: [String] = []
        if !working.isEmpty {
            parts.append(working.map { $0.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "—" }.joined(separator: "、") + " 工作中")
        }
        if !attention.isEmpty { parts.append("需关注 " + attention.map { "\($0.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "—")（\(StatusPalette.teamLabel(for: $0.effectiveStatus))）" }.joined(separator: "、")) }
        // 与卡片同一 isWorking 口径：有工作成员时不把任何人算进「空闲 N 人」造成自相矛盾。
        let idleCount = employees.filter(\.isResting).count
        if idleCount > 0 {
            parts.append(working.isEmpty ? "空闲 \(idleCount) 人" : "其余空闲 \(idleCount) 人")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Agent Card 摘要（详情：技能 / Constraints / Watch 各一行）

struct AgentCardSummaryView: View {
    let employeeName: String?
    @ObservedObject private var agentCards = AgentCardStore.shared

    private var card: V3AgentCard? { agentCards.card(for: employeeName) }
    private var incoming: [V3CooperationEdge] {
        agentCards.watchEdges.filter { $0.toName.lowercased() == (employeeName ?? "").lowercased() }
    }
    private var outgoing: [V3CooperationEdge] {
        agentCards.watchEdges.filter { $0.fromName.lowercased() == (employeeName ?? "").lowercased() }
    }
    private var watchLine: String {
        var parts: [String] = []
        if !incoming.isEmpty {
            parts.append(incoming.map { "\($0.fromName)\($0.displayLabel.map { "（\($0)）" } ?? "")" }
                .joined(separator: "、") + " 触发我")
        }
        if !outgoing.isEmpty {
            parts.append("我触发 " + outgoing.map(\.toName).joined(separator: "、"))
        }
        return parts.joined(separator: "；")
    }

    private var cardSourceLabel: String {
        let inBackend = agentCards.backendCards.contains(where: { $0.displayName.lowercased() == (employeeName ?? "").lowercased() })
        if inBackend {
            return agentCards.loadFailed ? "上次后端 Agent Card（刷新失败）" : "后端 Agent Card"
        }
        if agentCards.loadFailed { return "静态定义（后端读取失败）" }
        if !agentCards.loadAttempted { return "静态定义（后端状态暂未获取）" }
        return "静态定义（后端未下发）"
    }

    var body: some View {
        if let card {
            ATCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ATSectionHeader(title: "Agent Card", symbol: "person.text.rectangle")
                    Text(cardSourceLabel)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    if !card.skillsLine.isEmpty {
                        summaryRow(label: "技能", value: card.skillsLine)
                    }
                    if !card.constraintsLine.isEmpty {
                        summaryRow(label: "约束", value: card.constraintsLine)
                    }
                    if !watchLine.isEmpty {
                        summaryRow(label: "Watch", value: agentCards.watchIsBackend ? (agentCards.loadFailed ? "上次后端 Watch（刷新失败） · \(watchLine)" : watchLine) : (agentCards.loadFailed ? "静态定义（后端读取失败） · \(watchLine)" : (agentCards.loadAttempted ? "静态定义 · \(watchLine)" : "静态定义（后端状态暂未获取） · \(watchLine)")))
                    }
                }
            }
        }
    }

    private func summaryRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 连续工作时长（每分钟走表）

struct WorkDurationText: View {
    let startTs: Int64?
    var stale: Bool = false
    @Environment(\.superAppTabActive) private var tabActive

    var body: some View {
        if tabActive {
            if stale {
                HStack(spacing: Space.xxs) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.caption2)
                        .accessibilityHidden(true)
                    Text("连续工作数据已过期")
                        .font(Typo.auxText)
                }
                .foregroundStyle(Palette.warn)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            } else if let startTs {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    HStack(spacing: Space.xxs) {
                        Image(systemName: "clock.fill")
                            .font(.caption2)
                            .accessibilityHidden(true)
                        Text("连续工作 \(Fmt.workDuration(since: startTs, now: context.date))")
                            .font(Typo.auxText)
                    }
                    .foregroundStyle(Palette.ok)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
            } else {
                HStack(spacing: Space.xxs) {
                    Image(systemName: "clock.fill")
                        .font(.caption2)
                        .accessibilityHidden(true)
                    Text("连续工作数据未知")
                        .font(Typo.auxText)
                }
                .foregroundStyle(Palette.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
    }
}

// MARK: - 过期提示（只在过期时占一行）

struct TeamStaleBanner: View {
    let company: CompanyResponse

    var body: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(Typo.ui(12, .semibold))
                .foregroundStyle(Palette.warn)
            Text((company.staleReason?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "团队数据已过期，状态可能不是最新")
                .font(Typo.bodyText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.text)
        .padding(Space.sm)
        .background(Palette.warn.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 详情（产出与事件折叠在这里）

struct TeamMemberDetailView: View {
    let initialEmployee: Employee
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    private var employee: Employee {
        guard let name = initialEmployee.name, !name.isEmpty else { return initialEmployee }
        return (store.company.value?.employees ?? []).first(where: { $0.name == name }) ?? initialEmployee
    }
    @SceneStorage("perf3.company.messageDraft") private var messageText = ""
    @SceneStorage("perf3.company.messageDraftOwner") private var messageDraftOwner = ""
    @State private var sending = false
    @State private var showSendConfirm = false
    @State private var messageError: String?

    private var status: String { employee.effectiveStatus }

    private var memberMissingFromLatestRoster: Bool {
        guard let name = initialEmployee.name, !name.isEmpty,
              let company = store.company.value else { return false }
        return !company.employees.contains(where: { member in member.name == name })
    }

    var body: some View {
        let conv = conversation
        let outputs = sortedOutputs
        let events = sortedEvents
        let cutoff = Int64(Date().timeIntervalSince1970) - 24 * 60 * 60
        let recent = events.filter { event in
            guard let ts = event.ts else { return false }
            return ts >= cutoff
        }
        let older = Array(events.dropFirst(min(3, recent.count)))
        let stale = (store.company.value?.isStale == true) || (store.company.error != nil)
        let dataStale = (store.company.value?.isStale == true) || (store.company.error != nil) || memberMissingFromLatestRoster || store.company.value == nil
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    if stale, let company = store.company.value, store.company.error == nil {
                        TeamStaleBanner(company: company)
                    } else if stale {
                        Text("团队数据刷新失败，以下为上次读取的信息")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if store.company.value == nil {
                        Text("团队名册状态暂未获取，以下为上次读取的信息")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if memberMissingFromLatestRoster {
                        Text("该成员已不在最新名册，以下为上次读取的信息")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            HStack(alignment: .top, spacing: Space.sm) {
                                TeamAvatarView(name: employee.name, size: 52, resting: employee.isResting, ring: StatusPalette.color(for: status))
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(employee.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "—")
                                        .font(Typo.moduleTitle)
                                        .foregroundStyle(Palette.text)
                                    Text(employee.roleDisplay)
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: Space.xs)
                                ATStatusDot(color: StatusPalette.color(for: status), text: "\(employee.onlineLabel) · \(StatusPalette.teamLabel(for: status))")
                            }

                            if employee.isWorking && !employee.isResting && !StatusPalette.teamLabel(for: status).contains("待命") {
                                WorkDurationText(startTs: employee.workStartTs, stale: dataStale)
                            } else if employee.isResting {
                                Text(dataStale ? "连续工作数据已过期" : "连续工作已清零")
                                    .font(Typo.auxText)
                                    .foregroundStyle(dataStale ? Palette.warn : Palette.dim)
                            }

                        }
                    }

                    AgentCardSummaryView(employeeName: employee.name)

                    ATCard {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ATSectionHeader(title: "一句话想法", symbol: "quote.bubble.fill")
                            Text(detailIdeaText)
                                .font(Typo.bodyText)
                                .foregroundStyle(detailIdeaIsPlaceholder ? Palette.dim : Palette.text)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    ATCard {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ATSectionHeader(title: "当前任务", symbol: "checklist")
                            Text(TeamTextClean.oneLine(currentTaskText, limit: 90))
                                .font(Typo.ui(16, .semibold))
                                .foregroundStyle(employee.isWorking && !employee.isResting && !StatusPalette.teamLabel(for: status).contains("待命") ? Palette.text : Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    ATCard {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            SectionHeader(title: "直接对话", trailing: employee.isResting ? "空闲" : nil, symbol: "bubble.left.and.bubble.right.fill")
                            LuxuryTextField("给 \(employee.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "成员") 下指令…", text: $messageText, icon: "bubble.left.and.bubble.right.fill")
                            HStack(spacing: Space.sm) {
                                Spacer()
                                Button {
                                    showSendConfirm = true
                                } label: {
                                    HStack(spacing: Space.xs) {
                                        if sending { ProgressView().controlSize(.mini).tint(Palette.bg) }
                                        else { Image(systemName: "paperplane.fill") }
                                        Text(sending ? "发送中" : "发送")
                                    }
                                    .font(Typo.ui(14, .semibold))
                                    .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(LuxuryButtonStyle())
                                .accessibilityLabel(sending ? "正在发送消息" : "发送消息")
                                .disabled(sending || (employee.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            if let messageError { V22WriteError(text: messageError) }
                            if conv.isEmpty, store.teamMessages.isLoading, !(employee.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                ATLoadingRow(text: "读取对话…")
                            } else if conv.isEmpty, store.teamMessages.error != nil, !(employee.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                ATEmptyState(
                                    symbol: "bubble.left.and.bubble.right",
                                    message: (store.teamMessages.value?.messages != nil && !(employee.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                        ? "对话刷新失败，上次读取无对话记录"
                                        : "对话加载失败，请稍后重试",
                                    actionTitle: "重试",
                                    action: { Task { await store.loadTeamMessages() } }
                                )
                            } else if conv.isEmpty, (employee.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                ATEmptyState(
                                    symbol: "bubble.left.and.bubble.right",
                                    message: "成员信息未知，暂无法读取对话",
                                    actionTitle: nil,
                                    action: nil
                                )
                            } else if conv.isEmpty, store.teamMessages.value?.messages != nil {
                                ATEmptyState(
                                    symbol: "bubble.left.and.bubble.right",
                                    message: "还没有对话记录",
                                    actionTitle: nil,
                                    action: nil
                                )
                            } else if conv.isEmpty {
                                ATEmptyState(
                                    symbol: "bubble.left.and.bubble.right",
                                    message: "对话状态暂未获取",
                                    actionTitle: nil,
                                    action: nil
                                )
                            }
                            if !conv.isEmpty, store.teamMessages.error != nil {
                                Text("对话刷新失败，以下为上次成功读取的记录")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !conv.isEmpty {
                                Divider().overlay(Palette.stroke)
                                ForEach(Array(conv.suffix(5).enumerated()), id: \.offset) { _, msg in
                                    VStack(alignment: .leading, spacing: Space.xs) {
                                        HStack(spacing: Space.xs) {
                                            Text(msg.from ?? "—")
                                                .font(Typo.mono(11, .semibold))
                                                .foregroundStyle(msg.from == "Liliana" ? Palette.accent : Palette.purple)
                                            Text(TeamTextClean.messageStatus(msg.status))
                                                .font(Typo.mono(11))
                                                .foregroundStyle(TeamTextClean.messageStatus(msg.status) == "未完成" ? Palette.warn : Palette.dim)
                                            Spacer(minLength: Space.xs)
                                            Text(Fmt.dayTime(msg.ts)).font(Typo.mono(11)).monospacedDigit().foregroundStyle(Palette.dim)
                                        }
                                        Text(TeamTextClean.messageText(msg.text, multiline: true))
                                            .font(Typo.bodyText)
                                            .foregroundStyle(Palette.text)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.vertical, Space.xxs)
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                    }

                    if conv.count > 5 {
                        ATCard {
                            DisclosureGroup {
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    if store.teamMessages.error != nil {
                                        Text("对话刷新失败，以下为上次成功读取的记录")
                                            .font(Typo.auxText)
                                            .foregroundStyle(Palette.warn)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    ForEach(Array(conv.dropLast(5).suffix(10).enumerated()), id: \.offset) { _, msg in
                                        HStack(spacing: Space.xs) {
                                            Text(msg.from ?? "—")
                                                .font(Typo.mono(11, .semibold))
                                                .foregroundStyle(Palette.dim)
                                            Text(TeamTextClean.messageText(msg.text))
                                                .font(Typo.auxText)
                                                .foregroundStyle(Palette.text)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(Fmt.dayTime(msg.ts)).font(Typo.mono(10)).monospacedDigit().foregroundStyle(Palette.dim)
                                        }
                                    }
                                }
                                .padding(.top, Space.xs)
                            } label: {
                                Text("更早对话 \(conv.count - 5) 条" + (conv.count - 5 > 10 ? "（仅显示最近 10 条）" : ""))
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .tint(Palette.accent)
                        }
                    }

                    if !outputs.isEmpty {
                        ATCard {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                ATSectionHeader(title: "最近产出", symbol: "doc.on.doc.fill")
                                ForEach(Array(outputs.prefix(3).enumerated()), id: \.offset) { _, output in
                                    TeamOutputRow(output: output)
                                }
                                if outputs.count > 3 {
                                    DisclosureGroup {
                                        VStack(alignment: .leading, spacing: Space.xs) {
                                            ForEach(Array(outputs.dropFirst(3).prefix(10).enumerated()), id: \.offset) { _, output in
                                                TeamOutputRow(output: output)
                                            }
                                        }
                                        .padding(.top, Space.xs)
                                    } label: {
                                        Text("更早产出 \(sortedOutputs.count - 3) 个" + (sortedOutputs.count - 3 > 10 ? "（仅显示最近 10 个）" : ""))
                                            .font(Typo.auxText)
                                            .foregroundStyle(Palette.dim)
                                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    }
                                    .tint(Palette.accent)
                                }
                            }
                        }
                    }

                    if !events.isEmpty {
                        ATCard {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                ATSectionHeader(title: "最近事件", symbol: "clock.arrow.circlepath")
                                if recent.isEmpty {
                                    if events.contains(where: { event in event.ts == nil }) {
                                        Text("部分事件时间未知，无法判断 24 小时内是否有事件")
                                            .font(Typo.auxText)
                                            .foregroundStyle(Palette.dim)
                                            .fixedSize(horizontal: false, vertical: true)
                                    } else {
                                        ATEmptyState(
                                            symbol: "clock",
                                            message: "24 小时内没有事件",
                                            actionTitle: nil,
                                            action: nil
                                        )
                                    }
                                } else {
                                    ForEach(Array(recent.prefix(3).enumerated()), id: \.offset) { item in
                                        TeamEventRow(event: item.element)
                                    }
                                }
                                if !older.isEmpty {
                                    DisclosureGroup {
                                        VStack(alignment: .leading, spacing: Space.xs) {
                                            ForEach(Array(older.prefix(10).enumerated()), id: \.offset) { item in
                                                TeamEventRow(event: item.element)
                                            }
                                        }
                                        .padding(.top, Space.xs)
                                    } label: {
                                        Text("其余事件 \(older.count) 条" + (older.count > 10 ? "（仅显示最近 10 条）" : ""))
                                            .font(Typo.auxText)
                                            .foregroundStyle(Palette.dim)
                                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    }
                                    .tint(Palette.accent)
                                }
                            }
                        }
                    }
                }
                .padding(Space.md)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(employee.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("关闭成员详情")
                }
            }
        }
        .onAppear {
            let owner = employee.name ?? ""
            if messageDraftOwner != owner {
                messageDraftOwner = owner
                messageText = ""
            }
        }
        .task {
            await store.loadTeamMessages()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { break }
                await store.loadTeamMessages()
            }
        }
        .alert("发送给 \(employee.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "成员")？", isPresented: $showSendConfirm) {
            Button("取消", role: .cancel) {}
            Button("Face ID 确认") { Task { await send() } }
        }
    }

    private var detailIdeaText: String {
        if let idea = employee.idea, !idea.isPlaceholder {
            if idea.isFresh {
                return TeamTextClean.oneLine(idea.display, limit: 90)
            }
            return "想法已过期"
        }
        return "暂无想法"
    }

    private var detailIdeaIsPlaceholder: Bool {
        !(employee.idea?.isFresh ?? false) || (employee.idea?.isPlaceholder ?? true)
    }

    private var sortedOutputs: [EmployeeOutput] {
        employee.outputs.sorted { a, b in
            switch (a.mtimeTs, b.mtimeTs) {
            case let (x?, y?): return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return false
            }
        }
    }

    private var sortedEvents: [CompanyEvent] {
        employee.events.sorted { a, b in
            switch (a.ts, b.ts) {
            case let (x?, y?): return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return false
            }
        }
    }

    private var recentEvents: [CompanyEvent] {
        let cutoff = Int64(Date().timeIntervalSince1970) - 24 * 60 * 60
        return sortedEvents.filter { event in
            guard let ts = event.ts else { return false }
            return ts >= cutoff
        }
    }

    private var olderEvents: [CompanyEvent] {
        Array(sortedEvents.dropFirst(min(3, recentEvents.count)))
    }

    private var conversation: [TeamMessage] {
        guard let name = employee.name, !name.isEmpty else { return [] }
        let all = store.teamMessages.value?.messages ?? []
        return all.filter { msg in
            (msg.from == name && msg.to == "Liliana") ||
            (msg.from == "Liliana" && msg.to == name)
        }.sorted { a, b in
            switch (a.ts, b.ts) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return false
            }
        }
    }

    private func send() async {
        guard let name = employee.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !sending else { return }
        let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        messageError = nil
        defer { sending = false }
        do {
            _ = try await store.sendTeamMessage(to: name, text: text)
            if messageText.trimmingCharacters(in: .whitespacesAndNewlines) == text { messageText = "" }
            await store.loadTeamMessages()
        } catch {
            messageError = AppStore.apiError(error).message
        }
    }

    private var currentTaskText: String {
        let realTask = employee.task?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if employee.isResting { return "当前无任务" }
        if employee.isWorking && !StatusPalette.teamLabel(for: status).contains("待命") {
            guard !realTask.isEmpty, realTask != "unknown" else { return "任务同步中" }
            return realTask
        }
        return "任务未知"
    }
}

struct TeamOutputRow: View {
    let output: EmployeeOutput

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "doc.text")
                .font(.caption2)
                .foregroundStyle(Palette.blue)
                .accessibilityHidden(true)
            // 账本交付产出的 name 是人话标题，原样显示；文件产出才做文件名人话化
            Text(output.kind == "delivery"
                 ? TeamTextClean.oneLine(output.name.flatMap { $0.isEmpty ? nil : $0 } ?? "交付", limit: 36)
                 : TeamTextClean.outputTitle(output.name))
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Space.xs)
            if let kind = output.kindLabel, !kind.isEmpty {
                TagChip(text: kind, color: Palette.blue)
            }
            Text(Fmt.ago(output.mtimeTs))
                .font(Typo.mono(11))
                .foregroundStyle(Palette.dim)
        }
        .monospacedDigit()
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

struct TeamEventRow: View {
    let event: CompanyEvent

    var body: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Text(TeamTextClean.eventTitle(event.title))
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .truncationMode(.tail)
            Spacer(minLength: Space.xs)
            Text(Fmt.ago(event.ts))
                .font(Typo.mono(11))
                .foregroundStyle(Palette.dim)
        }
        .monospacedDigit()
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 人话化（技术噪音不上屏）

enum TeamTextClean {
    static func oneLine(_ raw: String, limit: Int = 60) -> String {
        var text = raw
        // 去掉脱敏标记、路径、长数字串与账本式更正句
        text = text.replacingOccurrences(of: "<redacted-token>", with: "")
        text = text.replacingOccurrences(of: "redacted-token", with: "")
        if let range = text.range(of: "的 ts 误写") {
            text = String(text[..<range.lowerBound])
        }
        text = text.replacingOccurrences(
            of: #"(?<![A-Za-z0-9_:/])(~|/)[A-Za-z0-9_./-]+"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(
            of: #"[0-9]{9,}"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "`", with: "")
        text = text.components(separatedBy: .newlines).first ?? text
        text = text.replacingOccurrences(
            of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "—" }
        if text.count > limit {
            return String(text.prefix(limit)) + "…"
        }
        return text
    }

    static func outputTitle(_ name: String?) -> String {
        guard var base = name, !base.isEmpty else { return "未命名产出" }
        for ext in [".md", ".log", ".txt", ".json", ".swift", ".py"] {
            if base.lowercased().hasSuffix(ext) { base = String(base.dropLast(ext.count)) }
        }
        let words: [String: String] = [
            "monitor": "AllTime", "nekomoni": "AllTime", "acceptance": "验收报告",
            "accept": "验收记录", "plan": "计划", "tasks": "任务清单",
            "task": "任务", "prompt": "任务书", "report": "报告",
            "audit": "审计", "review": "审查", "smoke": "冒烟", "test": "测试",
            "ios": "iOS", "v11": "v1.1", "v22": "v2.2", "v3": "v3.0",
            "selene": "", "rhea": "", "nova": "", "atlas": "", "vega": "", "lyra": ""
        ]
        let parts = base.split(whereSeparator: { $0 == "-" || $0 == "_" }).map { part -> String in
            let key = part.lowercased()
            if let mapped = words[key] { return mapped }
            return String(part)
        }.filter { !$0.isEmpty }
        let title = parts.joined(separator: " ")
        return oneLine(title.isEmpty ? "产出" : title, limit: 36)
    }

    static func eventTitle(_ title: String?) -> String {
        let raw = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return oneLine(raw.isEmpty ? "事件" : raw, limit: 42)
    }

    static func messageStatus(_ status: String?) -> String {
        guard let status = status?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty else { return "状态未提供" }
        switch status.lowercased() {
        case "queued", "pending": return "已排队"
        case "running", "working": return "执行中"
        case "replied", "completed", "done": return "已回复"
        case "failed", "error": return "未完成"
        default: return "未知状态"
        }
    }

    static func messageText(_ text: String?, status: String? = nil, multiline: Bool = false) -> String {
        let normalizedStatus = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let explicitlyFailed = normalizedStatus == "failed" || normalizedStatus == "error"
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return explicitlyFailed ? "这次没跑完，可重新发送。" : "—"
        }
        let exitCodeEvidence = text.range(
            of: #"(?mi)^\s*(退出码|exit code)\s*[:：=]\s*[1-9][0-9]*\s*$"#,
            options: .regularExpression) != nil
        if explicitlyFailed, text.contains("TimeoutExpired") {
            return "这次没跑完（超时），可重新发送。"
        }
        if explicitlyFailed, exitCodeEvidence {
            return "这次没跑完，可重新发送。"
        }
        // 最高优先级派活模板只留任务本身
        var cleaned = text
        if cleaned.hasPrefix("【最高优先级】") {
            cleaned = cleaned.replacingOccurrences(
                of: #"模型：[^。]+。"#, with: "", options: .regularExpression)
            cleaned = cleaned.replacingOccurrences(
                of: #"你的子任务：[^。]+。"#, with: "", options: .regularExpression)
        }
        if multiline {
            let lines = cleaned.components(separatedBy: .newlines)
                .map { oneLine($0, limit: 120) }
                .filter { $0 != "—" }
            return lines.isEmpty ? "—" : lines.joined(separator: "\n")
        }
        let rawLines = cleaned.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let first = rawLines.first else { return "—" }
        let line = oneLine(first, limit: 120)
        if rawLines.count > 1, line != "—", !line.hasSuffix("…") {
            return line + "…"
        }
        return line
    }
}
