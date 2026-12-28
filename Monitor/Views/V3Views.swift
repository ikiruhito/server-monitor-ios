import SwiftUI

// AllTime 3.0: 任务 / 事件 / 资源(复用 API+服务) / 审批 / 全局搜索
// 信息减法: 首屏一结论; 未知显示 —, 不补 0。

/// 兼容 id 字段为非可选或可选 String，统一生成字典 key。
private func v3Key(_ s: String?) -> String? { s }

/// V3 任务分组预计算结果：数据变化时由 V3Store 重建一次，避免 body 内重复过滤与 O(n²) 交叉查找。
struct V3TaskBuckets {
    var failed: [V3Task] = []
    var otherNeeds: [V3Task] = []
    var running: [V3Task] = []
    var queued: [V3Task] = []
    var done: [V3Task] = []
    var other: [V3Task] = []
    var awaitingAcceptanceCount = 0
    var inputAuthCount = 0
    var archivedInTasksCount = 0
}

struct V3Card<Content: View>: View {
    var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    var body: some View {
        ATCard { content }
    }
}

@MainActor
final class V3Store: ObservableObject {
    @Published var cockpit: V3Cockpit?
    @Published var tasks: [V3Task] = []
    /// 失败口径真值：failure_summary 与历史归档 40 条（来自 /v3/tasks 默认视图）。
    @Published var failureSummary: V3FailureSummary?
    @Published var archivedFailures: [V3Task] = []
    @Published var events: [V3Event] = []
    @Published var approvals: [V3Approval] = []
    @Published var searchResults: [V3SearchItem] = []
    @Published var analysis: String?
    @Published var analysisError: String?
    @Published var searchError: String?
    @Published var searched = false
    @Published var tasksGeneratedTs: Int64?
    @Published var eventsGeneratedTs: Int64?
    @Published private(set) var actionError: String?
    @Published var cockpitError: String?
    @Published var tasksError: String?
    @Published var eventsError: String?
    @Published var approvalsError: String?
    /// 兼容旧调用：读=操作错误优先，否则审批加载错误；写=操作错误。
    var error: String? {
        get { actionError ?? approvalsError }
        set {
            let msg = (newValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if newValue == nil {
                actionError = nil
            } else {
                actionError = msg.isEmpty ? "操作失败，请重试" : msg
            }
        }
    }
    @Published var loading = false
    @Published var loadedOnce = false
    // 派生缓存：仅数据变化后重建一次，body 直接读取，避免重复过滤 / 排序 / 查找。
    private(set) var buckets = V3TaskBuckets()
    private(set) var archivedCount = 0
    private(set) var pendingApprovals: [V3Approval] = []
    private(set) var taskIndex: [String: V3Task] = [:]
    private(set) var eventIndex: [String: V3Event] = [:]
    private var reloadRequested = false
    var searchGeneration = 0
    func load(_ store: AppStore) async {
        if loading { reloadRequested = true; return }
        loading = true
        defer {
            loading = false
            if reloadRequested {
                reloadRequested = false
                Task { await self.load(store) }
            }
        }
        defer { rebuildDerived() }
        actionError = nil
        do {
            cockpit = try await store.client.v3Cockpit(config: store.config)
            cockpitError = nil
        } catch {
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            cockpitError = msg.isEmpty ? "总览读取失败" : msg
        }
        do {
            let tr = try await store.client.v3Tasks(config: store.config)
            let generatedTs = tr.generatedTs
            tasks = tr.items; tasksGeneratedTs = (generatedTs == 0 ? nil : generatedTs)
            failureSummary = tr.failureSummary
            archivedFailures = tr.archivedFailures ?? []
            tasksError = nil
            rebuildDerived()
        } catch {
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            tasksError = msg.isEmpty ? "任务读取失败" : msg
        }
        do {
            let er = try await store.client.v3Events(config: store.config)
            let generatedTs = er.generatedTs
            events = er.items; eventsGeneratedTs = (generatedTs == 0 ? nil : generatedTs)
            eventsError = nil
        } catch {
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            eventsError = msg.isEmpty ? "事件读取失败" : msg
        }
        do {
            approvals = try await store.client.v3Approvals(config: store.config).items
            approvalsError = nil
        } catch {
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            approvalsError = msg.isEmpty ? "审批读取失败" : msg
        }
        loadedOnce = true
    }
    /// 数据变化后重建派生缓存（任务分组 / 归档计数 / 待审批 / 查找索引）。
    private func rebuildDerived() {
        let active = tasks.filter { $0.archived != true }
        let otherNeedStates: Set<String> = ["awaiting_acceptance", "input-required", "auth-required"]
        let queuedStates: Set<String> = ["pending", "queued", "assigned", "waiting_dependency"]
        let doneStates: Set<String> = ["completed", "cancelled", "canceled"]
        var b = V3TaskBuckets()
        for t in active {
            if t.state == "failed" { b.failed.append(t) }
            else if otherNeedStates.contains(t.state) { b.otherNeeds.append(t) }
            else if t.state == "running" { b.running.append(t) }
            else if queuedStates.contains(t.state) { b.queued.append(t) }
            else if doneStates.contains(t.state) { b.done.append(t) }
            else { b.other.append(t) }
        }
        b.done.sort {
            let a = $0.updatedTs ?? 0; let l = $1.updatedTs ?? 0
            if a != l { return a > l }
            return $0.title < $1.title
        }
        b.awaitingAcceptanceCount = b.otherNeeds.filter { $0.state == "awaiting_acceptance" }.count
        b.inputAuthCount = b.otherNeeds.filter { $0.state != "awaiting_acceptance" }.count
        b.archivedInTasksCount = tasks.filter { $0.archived == true }.count
        buckets = b
        let categoryArchivedCount = failureSummary?.categories?.reduce(0) { (sum: Int, item: (key: String, value: Int)) -> Int in
            sum + (item.key == "needs_attention" ? 0 : item.value)
        } ?? 0
        let localArchivedCount = max(max(archivedFailures.count, b.archivedInTasksCount), categoryArchivedCount)
        if let n = failureSummary?.historicalArchivedCount, n >= localArchivedCount {
            archivedCount = n
        } else if localArchivedCount > 0 {
            archivedCount = localArchivedCount
        } else {
            archivedCount = 0
        }
        pendingApprovals = approvals.filter { $0.state == "pending" }
        var tIdx: [String: V3Task] = [:]
        for t in archivedFailures {
            if let id = v3Key(t.taskId) { tIdx[id] = t }
        }
        for t in tasks {
            if let id = v3Key(t.taskId) { tIdx[id] = t }
        }
        taskIndex = tIdx
        var eIdx: [String: V3Event] = [:]
        for e in events {
            if let id = v3Key(e.eventId) { eIdx[id] = e }
        }
        eventIndex = eIdx
    }
    func search(_ store: AppStore, _ q: String) async {
        let query = q.trimmingCharacters(in: .whitespacesAndNewlines)
        searchGeneration &+= 1
        let generation = searchGeneration
        guard !query.isEmpty else { searchResults = []; searched = false; searchError = nil; return }
        searched = false
        searchError = nil
        do {
            let items = try await store.client.v3Search(config: store.config, q: query).items
            guard generation == searchGeneration else { return }
            searchResults = items
            searchError = nil
        } catch {
            guard generation == searchGeneration else { return }
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            searchError = msg.isEmpty ? "搜索失败" : msg
        }
        searched = true
    }
}

struct TasksView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var v3 = V3Store()
    @SceneStorage("perf3.v3.tasks.newTitle") private var newTitle = ""
    @SceneStorage("perf3.v3.tasks.assignee") private var assignee = "Seraphine Veyr"
    @State private var focusedTask: V3Task?
    @State private var isCreating = false
    @State private var transitioningTaskIds: Set<String> = []
    @SceneStorage("perf3.v3.tasks.showCreate") private var showCreate = false
    @SceneStorage("perf3.v3.tasks.showAllDone") private var showAllDone = false
    @SceneStorage("perf3.v3.tasks.showArchived") private var showArchived = false
    /// 归档条目（archived=true）绝不进入需处理/排队/执行/完成任何一组。
    /// 分组由 V3Store 在数据变化时预计算（buckets），body 内不再重复过滤 / 排序 / O(n²) 交叉查找。
    private var failed: [V3Task] { v3.buckets.failed }
    /// 其他需处理仅限待验收/等输入/等鉴权；失败单独一组。
    private var otherNeeds: [V3Task] { v3.buckets.otherNeeds }
    private var running: [V3Task] { v3.buckets.running }
    private var queued: [V3Task] { v3.buckets.queued }
    private var done: [V3Task] { v3.buckets.done }
    /// 未知/A2A 状态不许消失，独立成组展示，不并入排队。
    private var other: [V3Task] { v3.buckets.other }
    /// 历史归档失败：优先后端 archived_failures(40)，其次 failure_summary 计数。
    /// 不把 items 里 archived=true 的行重复计入（后端默认视图已排除，仅作兜底）。
    private var archivedCount: Int { v3.archivedCount }
    private var rawFailedTotal: Int? { v3.failureSummary?.historicalRawFailedTotal }
    private var needsAttentionHistorical: Int? { v3.failureSummary?.needsAttentionCount }
    /// 归档分类计数：重试成功 / 后续交付取代 / 状态误报 / 早期尝试取代（顺序固定）。
    private struct ArchiveCategoryRow: Identifiable {
        let key: String; let label: String; let count: Int
        var id: String { key }
    }
    private var archiveCategoryRows: [ArchiveCategoryRow] {
        let order = ["retried_succeeded", "superseded_by_delivery", "false_positive", "early_attempt_superseded"]
        var counts: [String: Int] = [:]
        if let cats = v3.failureSummary?.categories {
            for (k, v) in cats where k != "needs_attention" { counts[k] = v }
        }
        let orderedTotal = order.reduce(0) { $0 + (counts[$1] ?? 0) }
        if orderedTotal == 0, !v3.archivedFailures.isEmpty {
            counts = [:]
            for t in v3.archivedFailures {
                let k = t.classificationKey
                if !k.isEmpty { counts[k, default: 0] += 1 }
            }
        }
        let rows: [ArchiveCategoryRow] = order.compactMap { (key: String) -> ArchiveCategoryRow? in
            guard let count = counts[key] else { return nil }
            return ArchiveCategoryRow(key: key, label: V3Task.label(forClassification: key), count: count)
        }
        return rows.contains(where: { $0.count > 0 }) ? rows : []
    }
    /// 历史口径一行：必须写清 42 = 归档 40 + 真需处理 2，绝不写「失败 42 / 需处理 42」。
    private var failureSummaryZero: Bool {
        guard let s = v3.failureSummary else { return false }
        guard let raw = s.historicalRawFailedTotal else { return false }
        guard let archived = s.historicalArchivedCount else { return false }
        guard let needs = s.needsAttentionCount else { return false }
        let rawZero = raw == 0
        let archivedZero = archived == 0
        let needsZero = needs == 0
        guard rawZero, archivedZero, needsZero else { return false }
        guard let cats = s.categories else { return false }
        if cats.values.contains(where: { $0 != 0 }) { return false }
        return true
    }
    private var failureSummaryLine: String {
        if v3.tasks.isEmpty && v3.archivedFailures.isEmpty && v3.failureSummary == nil && v3.tasksGeneratedTs == nil && (!v3.loadedOnce || v3.tasksError != nil) {
            return "失败待处理 — · 历史归档 —"
        }
        let tasksUnknown = v3.tasks.isEmpty && ((v3.tasksError != nil && v3.tasksGeneratedTs == nil) || !v3.loadedOnce)
        let hasArchiveCategories = v3.failureSummary?.categories?.contains(where: { (item: (key: String, value: Int)) -> Bool in
            item.key != "needs_attention" && item.value > 0
        }) ?? false
        let archivedKnown = !v3.archivedFailures.isEmpty || v3.buckets.archivedInTasksCount > 0 || v3.failureSummary?.historicalArchivedCount != nil || hasArchiveCategories
        let archivedText = archivedKnown ? "\(archivedCount)" : "—"
        let failedText = tasksUnknown ? "—" : "\(failed.count)"
        var parts = ["失败待处理 \(failedText)", "历史归档 \(archivedText)"]
        if archivedKnown, !tasksUnknown, let raw = rawFailedTotal, raw == archivedCount + failed.count {
            parts.append("历史失败 \(raw) = 归档 \(archivedCount) + 真需处理 \(failed.count)")
        } else if archivedKnown, !tasksUnknown, let raw = rawFailedTotal, let na = needsAttentionHistorical, raw == archivedCount + na {
            parts.append("历史失败 \(raw) = 归档 \(archivedCount) + 历史需处理 \(na)")
        }
        let line = parts.joined(separator: " · ")
        return failureLineStale ? "上次 " + line : line
    }
    /// 任务列表旧数据：刷新失败且仍有上次任务或上次空列表时间戳时成立，用于标注“上次”。
    private var tasksStale: Bool { v3.tasksError != nil && (!v3.tasks.isEmpty || v3.tasksGeneratedTs != nil) }
    /// 历史归档/失败口径旧数据：刷新失败且仍有上次归档或失败口径时成立；全零口径也是上次数据，需标“上次”。
    private var archivedStale: Bool {
        guard v3.tasksError != nil else { return false }
        if !v3.archivedFailures.isEmpty || v3.buckets.archivedInTasksCount > 0 { return true }
        return v3.failureSummary != nil
    }
    /// 失败口径行是否展示旧数据。
    private var failureLineStale: Bool { tasksStale || archivedStale }
    /// 执行中计数：存在显式未知/A2A 状态时显示 —，不把未知并入或掩盖运行数。
    private var runningCountText: String {
        if !other.isEmpty { return "—" }
        return String(running.count)
    }
    /// 顶部结论：失败优先；旧数据标“上次”；存在显式未知时不写成“正在做什么”。
    private var topConclusionText: String {
        if !failed.isEmpty {
            return tasksStale ? "上次需处理 \(failed.count) 个失败" : "需处理 \(failed.count) 个失败"
        }
        if v3.tasksError != nil && v3.tasks.isEmpty && v3.tasksGeneratedTs == nil { return archivedStale ? "上次任务状态 —" : "任务状态 —" }
        if !other.isEmpty {
            return tasksStale ? "上次任务状态 —" : "任务状态 —"
        }
        if tasksStale {
            return running.isEmpty ? "上次没有正在执行的任务" : "上次正在做什么"
        }
        if (v3.loadedOnce && v3.tasksError == nil) || !v3.tasks.isEmpty {
            return running.isEmpty ? "当前没有正在执行的任务" : "正在做什么"
        }
        return "任务状态 —"
    }
    /// 顶部计数行：旧数据加“上次”；加载未知时全为 —，不补 0。
    private var tasksSummaryLine: String {
        let known = (v3.loadedOnce && v3.tasksError == nil) || !v3.tasks.isEmpty || (v3.tasksError != nil && v3.tasksGeneratedTs != nil)
        guard known else {
            return "执行中 — · 排队/等待 — · 待验收 — · 等输入/鉴权 — · 已完成/已取消 —"
        }
        let line = "执行中 \(runningCountText) · 排队/等待 \(queued.count) · 待验收 \(v3.buckets.awaitingAcceptanceCount) · 等输入/鉴权 \(v3.buckets.inputAuthCount) · 已完成/已取消 \(done.count)"
        return tasksStale ? "上次 " + line : line
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: Space.md) {
                    if v3.loading && !v3.loadedOnce {
                        ATLoadingRow(text: "读取任务…")
                    } else if let e = v3.tasksError {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: tasksErrorMessage(e), actionTitle: "重试", action: { Task { await v3.load(store) } })
                    }
                    if let ae = v3.actionError {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: ae, actionTitle: "重试", action: { Task { await v3.load(store) } })
                    }
                    V3Card {
                        VStack(alignment: .leading, spacing: Space.md) {
                            // 顶部结论只按真需处理失败（不含归档）：无失败→正在做什么；有失败→需处理 N 个失败。
                            Text(topConclusionText)
                                .font(Typo.moduleTitle)
                                .monospacedDigit()
                                .foregroundStyle(failed.isEmpty ? Palette.text : Palette.danger)
                            Text(tasksSummaryLine)
                                .font(Typo.auxText)
                                .monospacedDigit()
                                .foregroundStyle(Palette.dim)
                            Text(failureSummaryLine)
                                .font(Typo.auxText)
                                .monospacedDigit()
                                .foregroundStyle(failed.isEmpty ? Palette.dim : Palette.danger)
                                .fixedSize(horizontal: false, vertical: true)
                            UpdatedStamp(ts: v3.tasksGeneratedTs)
                            DisclosureGroup("新任务", isExpanded: $showCreate) {
                                VStack(alignment: .leading, spacing: Space.sm) {
                                    LuxuryTextField("新任务", text: $newTitle, icon: "plus.circle")
                                    Picker("", selection: $assignee) {
                                        ForEach(TeamAgentCards.all.map(\.displayName), id: \.self) { Text($0).tag($0) }
                                    }.labelsHidden()
                                    .accessibilityLabel("指派成员")
                                    Button("创建") {
                                        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                        let targetAssignee = assignee
                                        guard !isCreating, !title.isEmpty else { return }
                                        isCreating = true
                                        Task {
                                            defer { isCreating = false }
                                            do {
                                                _ = try await store.client.v3CreateTask(config: store.config, title: title, assignee: targetAssignee)
                                                if newTitle.trimmingCharacters(in: .whitespacesAndNewlines) == title { newTitle = "" }
                                                await v3.load(store)
                                            } catch {
                                                v3.error = (error as? APIError)?.message ?? "创建任务失败"
                                            }
                                        }
                                    }
                                    .buttonStyle(LuxuryButtonStyle())
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                                    .disabled(isCreating || newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }.font(.subheadline)
                        }
                    }
                    taskSection("执行中", running, Palette.ok)
                    if running.isEmpty && other.isEmpty && failed.isEmpty && v3.loadedOnce && !v3.tasks.isEmpty && v3.tasksError == nil {
                        V3Card {
                            ATEmptyState(symbol: "checkmark.circle", message: "当前没有正在执行的任务")
                        }
                    }
                    // 真失败清单直接展示（不折叠隐藏）；只含后端默认回的真需处理失败。
                    if !failed.isEmpty {
                        HStack {
                            Text((tasksStale ? "上次 " : "") + "失败待处理 \(failed.count)").font(Typo.bodyText).monospacedDigit().foregroundStyle(Palette.danger)
                            Spacer()
                            Image(systemName: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(Palette.danger)
                                .accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                        ForEach(failed) { taskRow($0) }
                    }
                    taskSection("待验收 / 等输入 / 等鉴权", otherNeeds, Palette.warn)
                    taskSection("排队 / 等待", queued, Palette.accent)
                    taskSection("未识别状态", other, Palette.dim)
                    archivedSection
                    if !done.isEmpty {
                        HStack {
                            Text((tasksStale ? "上次 " : "") + "已完成/已取消 \(done.count)").font(Typo.bodyText).monospacedDigit().foregroundStyle(Palette.dim)
                            Spacer()
                            if done.count > 5 {
                                Button { showAllDone.toggle() } label: {
                                    Text(showAllDone ? "收起" : "全部").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                }
                                .font(.caption.bold()).foregroundStyle(Palette.accent)
                                .buttonStyle(.bordered)
                            }
                        }
                        ForEach(showAllDone ? done : Array(done.prefix(5))) { t in taskRow(t) }
                    }
                    if v3.tasks.isEmpty && archivedCount == 0 && failureSummaryZero && v3.loadedOnce && v3.tasksError == nil {
                        ATEmptyState(symbol: "checklist", message: "还没有任务，新建一个就会出现在这里", actionTitle: "新任务", action: { showCreate = true })
                    }
                }.padding(.horizontal).padding(.top).padding(.bottom, 104)
            }
            .background(Palette.bg)
            .navigationTitle("任务")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await v3.load(store) }
            .task { await v3.load(store); openFocused() }
            .onChange(of: store.focusTaskId) { _, _ in openFocused() }
            .onChange(of: v3.tasksGeneratedTs) { _, _ in if v3.loadedOnce { openFocused() } }
            .sheet(item: $focusedTask) { t in
                NavigationStack {
                    TaskDetailView(task: t, allTasks: v3.tasks) { transition(t, $0) }
                }
            }
        }
    }

    @ViewBuilder func taskSection(_ title: String, _ tasks: [V3Task], _ color: Color) -> some View {
        if !tasks.isEmpty {
            HStack {
                Text((tasksStale ? "上次 " : "") + "\(title) \(tasks.count)").font(Typo.bodyText).monospacedDigit().foregroundStyle(color)
                Spacer()
            }
            ForEach(tasks) { t in taskRow(t) }
        }
    }

    /// 历史失败归档区：默认折叠，不计入需处理；展开后显示分类计数 + 每条标题/分类标签/归档依据。
    @ViewBuilder var archivedSection: some View {
        if archivedCount > 0 || !v3.archivedFailures.isEmpty {
            V3Card {
                DisclosureGroup(isExpanded: $showArchived) {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        // 分类计数（重试成功/后续交付取代/状态误报/早期尝试取代）
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(archiveCategoryRows) { row in
                                HStack(spacing: Space.xs) {
                                    Text(row.label)
                                        .font(Typo.ui(12, .medium))
                                        .foregroundStyle(Palette.dim)
                                    Spacer(minLength: Space.xs)
                                    Text("\(row.count)")
                                        .font(Typo.mono(12, .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(Palette.text)
                                }
                            }
                        }
                        if v3.archivedFailures.isEmpty {
                            Text("归档明细未上报")
                                .font(.caption2).foregroundStyle(Palette.dim)
                        } else {
                            ForEach(v3.archivedFailures) { t in archivedRow(t) }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "archivebox")
                            .font(.caption).foregroundStyle(Palette.dim)
                        Text((archivedStale ? "上次 " : "") + "历史失败归档 \(archivedCount)（不计入需处理）")
                            .font(.subheadline.bold()).monospacedDigit().foregroundStyle(Palette.dim)
                        Spacer()
                    }
                }
                .tint(Palette.accent)
                .accessibilityLabel((archivedStale ? "上次 " : "") + "历史失败归档 \(archivedCount) 条，不计入需处理，\(showArchived ? "展开" : "折叠")")
            }
        }
    }

    /// 归档条目：标题 + 分类标签 + 归档依据（只读展示，不提供重试按钮）。
    @ViewBuilder func archivedRow(_ t: V3Task) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                Text(t.title)
                    .font(Typo.ui(12, .semibold))
                    .foregroundStyle(Palette.text.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(t.classificationLabel)
                    .font(Typo.mono(11, .semibold))
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, Space.xs).padding(.vertical, 2)
                    .background(Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.xs))
            }
            if !t.archiveReasonText.isEmpty {
                Text("依据：\(t.archiveReasonText)")
                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let sup = t.supersededBy, !sup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("取代：\(sup)")
                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let ev = t.evidence, !ev.isEmpty {
                Text("证据：\(ev.joined(separator: "；"))")
                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }

    /// 任务副信息：未分配/未知 Run 次数明确标注，不补 0。
    private func taskMetaText(_ t: V3Task) -> String {
        let rawAssignee = t.assignee ?? ""
        let trimmedAssignee = rawAssignee.trimmingCharacters(in: .whitespacesAndNewlines)
        let assigneeName: String
        if trimmedAssignee.isEmpty {
            assigneeName = "未分配"
        } else {
            assigneeName = TeamAgentCards.card(for: rawAssignee)?.displayName ?? rawAssignee
        }
        let runText = t.runs.map { (runs: [V3Task.Run]) -> String in "\(runs.count)" } ?? "—"
        return "\(assigneeName) · 优先级 \(t.priorityLabel) · Run \(runText) 次"
    }

    /// 任务读取失败提示：明确区分无旧数据、保留任务、保留归档、保留失败口径。
    private func tasksErrorMessage(_ e: String) -> String {
        if v3.tasks.isEmpty && v3.archivedFailures.isEmpty && v3.failureSummary == nil && v3.tasksGeneratedTs == nil {
            return "任务读取失败：\(e)"
        }
        if !v3.tasks.isEmpty || (v3.tasksGeneratedTs != nil && v3.archivedFailures.isEmpty && v3.failureSummary == nil) {
            return "刷新失败，保留上次任务"
        }
        if !v3.archivedFailures.isEmpty { return "刷新失败，保留上次归档数据" }
        return "刷新失败，保留上次失败口径"
    }

    @ViewBuilder func taskRow(_ t: V3Task) -> some View {
                    V3Card {
                        VStack(alignment: .leading, spacing: 6) {
                            NavigationLink {
                                TaskDetailView(task: v3.tasks.last(where: { $0.taskId == t.taskId }) ?? t, allTasks: v3.tasks) { transition(t, $0) }
                            } label: {
                                HStack(alignment: .top) { Text(t.title).font(Typo.ui(15, .semibold))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .foregroundStyle(Palette.text)
                                        .multilineTextAlignment(.leading); Spacer()
                                    ATStatusDot(color: t.state == "failed" ? Palette.danger : t.state == "completed" ? Palette.ok : Palette.accent, text: t.stateLabel)
                                    Image(systemName: "chevron.right").font(.caption2)
                                        .foregroundStyle(Palette.dim) }
                            }.buttonStyle(.plain)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .accessibilityLabel("\(t.title)，\(t.stateLabel)")
                            .accessibilityHint("查看任务详情")
                            Text(taskMetaText(t))
                                .font(Typo.ui(12)).monospacedDigit().foregroundStyle(Palette.dim)
                            if t.state == "running" {
                                let runningRuns: [V3Task.Run]? = t.runs?.filter { (run: V3Task.Run) in run.state == "running" }
                                let startedTs: Int64? = runningRuns?.compactMap { (run: V3Task.Run) -> Int64? in run.startedTs }.filter { (ts: Int64) in ts > 0 }.min()
                                let startedLabel: String = startedTs.map { Fmt.ago($0) } ?? "未知"
                                let elapsedLabel: String = startedTs.map { ts in
                                    let mins = max(0, Int64(Date().timeIntervalSince1970) - ts) / 60
                                    return mins >= 60 ? "\(mins / 60) 小时 \(mins % 60) 分钟" : "\(mins) 分钟"
                                } ?? "未知"
                                Text("开始 \(startedLabel) · 已进行 \(elapsedLabel)")
                                    .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.ok)
                                if let goal = t.goal {
                                    let step = goal.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !step.isEmpty {
                                        Text("当前步骤 \(step)").font(.caption2)
                                            .foregroundStyle(Palette.dim)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            if let deps = t.dependsOn, !deps.isEmpty {
                                Text("依赖 \(deps.count) 项").font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.warn)
                            }
                            if let arts = t.artifacts, !arts.isEmpty {
                                Text("产物 \(arts.count) 个: " + arts.map(\.display).joined(separator: ", "))
                                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                            HStack(spacing: 10) {
                                if t.state == "assigned" || t.state == "queued" {
                                    let busy = v3Key(t.taskId).map { id in transitioningTaskIds.contains(id) } ?? false
                                    Button { transition(t, "running") } label: {
                                        Text(busy ? "处理中…" : "开始").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                    }.disabled(busy)
                                }
                                if t.state == "awaiting_acceptance" {
                                    let busy = v3Key(t.taskId).map { id in transitioningTaskIds.contains(id) } ?? false
                                    Button { transition(t, "completed") } label: {
                                        Text(busy ? "处理中…" : "通过").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                    }.foregroundStyle(Palette.ok).disabled(busy)
                                    Button { transition(t, "running") } label: {
                                        Text(busy ? "处理中…" : "打回").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                    }.foregroundStyle(Palette.danger).disabled(busy)
                                }
                                if t.state == "failed" {
                                    let busy = v3Key(t.taskId).map { id in transitioningTaskIds.contains(id) } ?? false
                                    Button { transition(t, "queued") } label: {
                                        Text(busy ? "处理中…" : "重试").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                    }.disabled(busy)
                                }
                            }.font(Typo.ui(12, .semibold))
                            .buttonStyle(.bordered)
                        }
                    }

    }
    func openFocused() {
        guard let id = store.focusTaskId else { return }
        if let t = v3.tasks.first(where: { $0.taskId == id }) ?? v3.archivedFailures.first(where: { $0.taskId == id }) {
            focusedTask = t
            store.focusTaskId = nil
        }
    }
    func transition(_ t: V3Task, _ s: String) {
        guard let taskId = v3Key(t.taskId), !transitioningTaskIds.contains(taskId) else { return }
        transitioningTaskIds.insert(taskId)
        Task {
            defer { transitioningTaskIds.remove(taskId) }
            do {
                _ = try await store.client.v3Transition(config: store.config, taskId: taskId, toState: s)
                await v3.load(store)
                if let current = focusedTask,
                   let updated = v3.tasks.first(where: { $0.taskId == current.taskId }) {
                    focusedTask = updated
                }
            } catch {
                v3.error = (error as? APIError)?.message ?? "任务状态更新失败"
            }
        }
    }
}

struct EventsView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var v3 = V3Store()
    @SceneStorage("perf3.v3.events.query") private var query = ""
    @SceneStorage("perf3.v3.events.filter") private var filter = "all"
    @State private var transitioningTaskIds: Set<String> = []
    var filtered: [V3Event] {
        v3.events.filter { filter == "all" || ($0.severity == filter) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: Space.md) {
                    let visibleEvents = filtered
                    V3Card {
                        VStack(alignment: .leading, spacing: Space.md) {
                            Text(v3.eventsError != nil ? ((!v3.events.isEmpty || v3.eventsGeneratedTs != nil) ? "上次发生了什么" : "事件状态 —") : ((v3.loadedOnce || !v3.events.isEmpty) ? "刚才发生了什么" : "事件状态 —"))
                                .font(Typo.moduleTitle)
                                .foregroundStyle(Palette.text)
                            UpdatedStamp(ts: v3.eventsGeneratedTs)
                            HStack(spacing: 10) {
                                LuxuryTextField("全局搜索: 任务/事件/成员/服务", text: $query, icon: "magnifyingglass")
                                Button("搜") { Task { await v3.search(store, query) } }
                                    .buttonStyle(LuxuryButtonStyle())
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                    .accessibilityLabel("搜索任务、事件、成员或服务")
                            }
                            if let se = v3.searchError {
                                ATEmptyState(symbol: "exclamationmark.triangle", message: "搜索失败：\(se)", actionTitle: "重试", action: { Task { await v3.search(store, query) } })
                            } else if v3.searched && v3.searchResults.isEmpty {
                                ATEmptyState(symbol: "magnifyingglass", message: "没找到相关内容，换个关键词试试")
                            }
                            if v3.searched && v3.searchError == nil {
                                ForEach(Array(v3.searchResults.enumerated()), id: \.offset) { _, item in
                                    searchRow(item)
                                }
                            }
                            Button(analyzing ? "分析中…" : "AI 运维分析（只读）") {
                                guard !analyzing else { return }
                                let q = query
                                analyzing = true
                                Task {
                                    defer { analyzing = false }
                                    do {
                                        let answer = try await store.client.v3Analysis(config: store.config, q: q).answer
                                        guard q == query else { return }
                                        let trimmed = (answer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                        v3.analysis = trimmed.isEmpty ? nil : trimmed
                                        v3.analysisError = v3.analysis == nil ? "AI 还没有结论" : nil
                                    } catch {
                                        guard q == query else { return }
                                        v3.analysis = nil
                                        v3.analysisError = "AI 分析暂时用不了，不影响事件查看"
                                    }
                                }
                            }
                            .disabled(analyzing)
                            .buttonStyle(LuxuryButtonStyle())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            if let a = v3.analysis, !analyzing { Text(a).font(Typo.bodyText).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true) }
                            if analyzing && v3.analysis != nil {
                                Text("正在重新分析，上次结论暂不显示").font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                            if let ae = v3.analysisError, !analyzing {
                                ATEmptyState(symbol: "exclamationmark.triangle", message: ae)
                            }
                        }
                    }
                    Picker("", selection: $filter) {
                        Text("全部").tag("all"); Text("严重").tag("critical"); Text("错误").tag("error"); Text("警告").tag("warning")
                    }.pickerStyle(.segmented)
                    .accessibilityLabel("事件级别筛选")
                    if let ae = v3.approvalsError {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: v3.approvals.isEmpty ? "审批读取失败：\(ae)" : "审批刷新失败，保留上次审批", actionTitle: "重试", action: { Task { await v3.load(store) } })
                    }
                    if !v3.pendingApprovals.isEmpty {
                        V3Card {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                Text((v3.approvalsError != nil ? "上次 " : "") + "等待审批").font(Typo.moduleTitle).foregroundStyle(Palette.warn)
                                ForEach(v3.pendingApprovals) { a in
                                    HStack(spacing: Space.md) { VStack(alignment: .leading, spacing: Space.xxs) { Text(a.title ?? "—").font(Typo.bodyText).foregroundStyle(Palette.text); Text("风险 \(a.risk ?? "—")").font(Typo.auxText).foregroundStyle(Palette.dim) }
                                        Spacer()
                                        Button("批准") { decide(a, true) }
                                            .foregroundStyle(v3.error != nil ? Palette.dim : Palette.ok)
                                            .disabled(deciding || v3.error != nil)
                                            .buttonStyle(.bordered)
                                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                            .accessibilityLabel("批准 \(a.title ?? "该审批")")
                                            .accessibilityHint(v3.error != nil ? "审批数据可能已过期，请刷新后再操作" : "")
                                        Button("拒绝") { decide(a, false) }
                                            .foregroundStyle(v3.error != nil ? Palette.dim : Palette.danger)
                                            .disabled(deciding || v3.error != nil)
                                            .buttonStyle(.bordered)
                                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                            .accessibilityLabel("拒绝 \(a.title ?? "该审批")")
                                            .accessibilityHint(v3.error != nil ? "审批数据可能已过期，请刷新后再操作" : "") }
                                }
                            }
                        }
                    }
                    if v3.loading && !v3.loadedOnce {
                        ATLoadingRow(text: "读取事件…")
                    } else if let e = v3.eventsError {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: ((!v3.events.isEmpty || v3.eventsGeneratedTs != nil) ? "刷新失败，保留上次事件" : "事件读取失败：\(e)"), actionTitle: "重试", action: { Task { await v3.load(store) } })
                    } else if visibleEvents.isEmpty && v3.loadedOnce {
                        ATEmptyState(symbol: "tray", message: v3.events.isEmpty ? "还没有收到事件" : "这个筛选下没有事件")
                    }
                    if let ae = v3.actionError {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: ae, actionTitle: "重试", action: { Task { await v3.load(store) } })
                    }
                    ForEach(visibleEvents) { e in
                        NavigationLink {
                            EventDetailView(event: e, tasks: v3.tasks)
                        } label: {
                            V3Card {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        ATStatusDot(color: sevColor(e.severity), text: e.severity == "critical" ? "严重" : e.severity == "error" ? "错误" : e.severity == "warning" ? "警告" : e.severity == "info" ? "信息" : "未知")
                                        Text(eventTitle(e)).font(Typo.bodyText)
                                            .foregroundStyle(Palette.text)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        if let n = e.count, n > 1 {
                                            Text("×\(n) 次").font(.caption.bold()).monospacedDigit().foregroundStyle(Palette.warn)
                                        }
                                        Image(systemName: "chevron.right").font(.caption2)
                                            .foregroundStyle(Palette.dim)
                                            .accessibilityHidden(true)
                                    }
                                    Text(eventMetaText(e))
                                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal).padding(.top).padding(.bottom, 104)
            }
            .background(Palette.bg)
            .navigationTitle("事件")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await v3.load(store) }
            .task { await v3.load(store) }
            .onChange(of: query) { _, _ in
                v3.searchGeneration &+= 1
                v3.searchResults = []
                v3.searched = false
                v3.searchError = nil
                v3.analysis = nil
                v3.analysisError = nil
            }
        }
    }
    /// 事件标题：标题/正文缺失或为空显示 —，不伪造内容。
    private func eventTitle(_ e: V3Event) -> String {
        let titleOpt: String? = e.title
        if let title = titleOpt, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }
        let messageOpt: String? = e.message
        if let message = messageOpt, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return message }
        return "—"
    }

    /// 事件副信息：来源缺失显示 —，成员为空省略，时间缺失交给 Fmt.ago 显示未知。
    private func eventMetaText(_ e: V3Event) -> String {
        let rawSource = e.sourceLabel ?? ""
        let source = rawSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : rawSource
        let agentPart: String = e.agentId.flatMap { (raw: String) -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            return " · " + (TeamAgentCards.card(for: raw)?.displayName ?? raw)
        } ?? ""
        let lastTs: Int64? = e.lastTs.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil }
        let fallbackTs: Int64? = (e.ts == 0 ? nil : e.ts)
        return "\(source)\(agentPart) · \(Fmt.ago(lastTs ?? fallbackTs))"
    }

    @ViewBuilder
    func searchRow(_ r: V3SearchItem) -> some View {
        let rawTitle = r.title ?? ""
        let titleText = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : rawTitle
        let label = HStack {
            Text(r.kindLabel).font(Typo.ui(12, .semibold)).foregroundStyle(Palette.accent)
                .frame(width: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(titleText).font(Typo.bodyText).foregroundStyle(Palette.text).lineLimit(2)
                if let sub = r.subtitle, !sub.isEmpty {
                    Text(sub).font(Typo.auxText).foregroundStyle(Palette.dim).lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Palette.dim)
        }
        if r.kind == "task", let taskKey = v3Key(r.id), let t = v3.taskIndex[taskKey] {
            NavigationLink { TaskDetailView(task: v3.taskIndex[taskKey] ?? t, allTasks: v3.tasks) { state in
                guard let taskId = v3Key(t.taskId), !transitioningTaskIds.contains(taskId) else { return }
                transitioningTaskIds.insert(taskId)
                Task {
                    defer { transitioningTaskIds.remove(taskId) }
                    do {
                        _ = try await store.client.v3Transition(config: store.config, taskId: taskId, toState: state)
                        await v3.load(store)
                    } catch {
                        v3.error = (error as? APIError)?.message ?? "任务状态更新失败"
                    }
                }
            } } label: { label.frame(minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else if r.kind == "event", let eventKey = v3Key(r.id), let e = v3.eventIndex[eventKey] {
            NavigationLink { EventDetailView(event: e, tasks: v3.tasks) } label: { label.frame(minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            Button {
                switch r.kind {
                case "task": store.focusTaskId = r.id; store.selectedTab = SuperAppTab.infrastructure.rawValue
                case "agent":
                    let rawName = (r.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if rawName.isEmpty {
                        store.focusAgentName = r.id
                    } else {
                        store.focusAgentName = rawName
                    }
                    store.selectedTab = SuperAppTab.serverAI.rawValue
                case "service": store.selectedTab = SuperAppTab.infrastructure.rawValue
                case "event": store.selectedTab = SuperAppTab.infrastructure.rawValue
                default: store.selectedTab = SuperAppTab.settings.rawValue
                }
            } label: { label.frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
        }
    }
    func sevColor(_ s: String?) -> Color {
        switch s { case "critical", "error": return Palette.danger; case "warning": return Palette.warn; case "info": return Palette.accent; default: return Palette.dim }
    }
    @State private var deciding = false
    @State private var analyzing = false
    func decide(_ a: V3Approval, _ ok: Bool) {
        guard !deciding else { return }
        deciding = true
        Task {
            defer { deciding = false }
            do {
                _ = try await store.client.v3Decide(config: store.config, approvalId: a.approvalId, approve: ok)
                await v3.load(store)
            } catch {
                v3.error = (error as? APIError)?.message ?? "审批操作失败"
            }
        }
    }
}

// MARK: - 额度卡（资源页与 API 页共用同一组件 + 同一 v3/resources 数据）
// 卡面只留调用 / Token / 缓存 / 剩余 / 响应 ms；口径、来源、昨日、模型全折叠进详情。

enum QuotaFmt {
    static func num(_ v: Double?) -> String {
        guard let v else { return "未知" }
        if v >= 999_950 { return String(format: "%.2fM", v / 1_000_000) }
        if v >= 1_000 { return String(format: "%.1fK", v / 1_000) }
        if v == v.rounded() { return String(format: "%.0f", v) }
        return String(format: "%.2f", v)
    }
    static func plain(_ v: Double) -> String {
        v == v.rounded() ? String(format: "%.0f", v) : String(format: "%.2f", v)
    }
    /// cache value 契约定死 0–1 小数；>1 是后端违约，不猜。
    static func cachePct(_ v: Double?) -> String {
        guard let v else { return "未知" }
        if v < 0 || v > 1 { return "数据异常" }
        return String(format: "%.2f%%", v * 100)
    }
    static func qualityLabel(_ q: String?) -> String {
        let raw = (q ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ["exact": "精确", "local": "本地", "estimate": "估算", "estimated": "估算",
                "unknown": "未知", "stale": "过期", "expired": "过期"][raw] ?? (raw.isEmpty ? "未知" : raw)
    }
}

struct QuotaMetric: View {
    let title: String; let value: String; var sub: String = ""
    var unknown = false
    var subAmber = false
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(Typo.auxText).foregroundStyle(Palette.dim)
                .lineLimit(1).minimumScaleFactor(0.85)
            Text(value).font(.footnote.monospacedDigit().weight(.semibold)).lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(unknown ? Palette.warn : Palette.text)
            if !sub.isEmpty {
                Text(sub).font(Typo.auxText)
                    .foregroundStyle(subAmber ? Palette.warn : Palette.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 额度卡（3.0.15：卡面 = 名称 + 5 项指标一行 + 一句说明 + 默认收起的“详情”）

private func latencyText(_ ms: Int?) -> String {
    guard let ms else { return "未知" }
    return "\(ms) ms"
}

struct ProviderQuotaCard: View {
    let p: V3Provider
    @State private var showDetail = false

    private var qualities: [V3Quality?] {
        [p.callsToday, p.tokensToday, p.cacheHitRate, p.remaining]
    }
    private var allUnknown: Bool {
        qualities.allSatisfy { (q: V3Quality?) -> Bool in
            guard let q else { return true }
            return q.isUnknownValue
        }
    }
    private var caliberText: String {
        if qualities.contains(where: { $0 == nil }) && !allUnknown { return "部分未知" }
        let worst = qualities.compactMap { (q: V3Quality?) -> V3Quality? in q }.max { (a: V3Quality, b: V3Quality) in a.severity < b.severity }
        guard let worst else { return "未知" }
        if worst.severity >= 4 && !allUnknown { return "部分未知" }
        return worst.label
    }
    private var callsUnknown: Bool { (p.callsToday?.isUnknownValue ?? true) || p.callsToday?.value.double == nil }
    private var tokensUnknown: Bool { (p.tokensToday?.isUnknownValue ?? true) || p.tokensToday?.value.double == nil }
    private var cacheUnknown: Bool { (p.cacheHitRate?.isUnknownValue ?? true) || p.cacheHitRate?.value.double == nil }
    private var remainUnknown: Bool { (p.remaining?.isUnknownValue ?? true) || p.remaining?.value.double == nil }
    private var latencyUnknown: Bool { p.lastLatencyMs == nil }
    /// 3.0.13/3.0.14 口径：响应时间戳缺失或超过 1 小时即视为已过期。
    private var latencyStale: Bool {
        guard let ts = p.lastLatencyTs else { return true }
        return Int64(Date().timeIntervalSince1970) - ts > 3600
    }
    private var latencySub: String {
        if latencyUnknown { return "未记录" }
        return latencyStale ? "已过期" : ""
    }

    private var callsValue: String {
        if callsUnknown { return "未知" }
        return p.callsToday?.value.double.map { "\(QuotaFmt.plain($0)) 次" } ?? "未知"
    }
    private var tokensValue: String { tokensUnknown ? "未知" : QuotaFmt.num(p.tokensToday?.value.double) }
    private var cacheValue: String { cacheUnknown ? "未知" : QuotaFmt.cachePct(p.cacheHitRate?.value.double) }
    private var latencyValue: String { latencyText(p.lastLatencyMs.map { Int($0) }) }
    private var remainValue: String {
        guard !remainUnknown, let v = p.remaining?.value.double else { return "未知" }
        if p.perModel == true, let limit = p.perModelLimit ?? p.remainingDetail?.perModelLimit {
            return "≤\(QuotaFmt.plain(v))/\(QuotaFmt.plain(limit))"
        }
        if let unit = [p.remainingUnit, p.remainingDetail?.unit].compactMap({ (value: String?) -> String? in value }).first(where: { (value: String) in !value.isEmpty }) {
            return "\(QuotaFmt.plain(v)) \(unit)"
        }
        return QuotaFmt.plain(v)
    }
    private var anyUnknown: Bool {
        callsUnknown || tokensUnknown || cacheUnknown || remainUnknown || latencyUnknown
    }
    /// 一句说明：有未知就只列未知项及后端原因（不编造），全已知给一句口径/来源。
    private var summaryLine: String {
        if anyUnknown {
            var parts: [String] = []
            if callsUnknown {
                let raw = (p.callsToday?.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                parts.append("调用(\(raw.isEmpty ? "后端未提供" : raw))")
            }
            if tokensUnknown {
                let raw = (p.tokensToday?.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                parts.append("Token(\(raw.isEmpty ? "后端未提供" : raw))")
            }
            if cacheUnknown {
                let raw = (p.cacheHitRate?.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                parts.append("缓存(\(raw.isEmpty ? "无缓存来源" : raw))")
            }
            if remainUnknown {
                let raw = [p.remaining?.reason, p.remainNote].compactMap({ (value: String?) -> String? in value }).first(where: { (value: String) in !value.isEmpty }) ?? ""
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                parts.append("剩余(\(trimmed.isEmpty ? "后端未提供" : trimmed))")
            }
            if latencyUnknown { parts.append("上次响应(未记录)") }
            else if latencyStale { parts.append("上次响应(已过期)") }
            if qualities.contains(where: { (q: V3Quality?) -> Bool in
                guard let q else { return false }
                return !q.isUnknownValue && q.label.contains("过期")
            }) { parts.append("口径(过期)") }
            if !remainUnknown, let snap = p.remainingDetail?.snapshotUpdatedTs, snap > 0 {
                parts.append("剩余为官方快照(非实时)")
            }
            return "未知：" + parts.joined(separator: "；")
        }
        let sourceText = p.source ?? ""
        let src = sourceText.isEmpty ? "v3/resources" : sourceText
        var line = "口径 \(caliberText) · 来源 \(src)"
        let hasStaleQuality = qualities.contains(where: { (q: V3Quality?) -> Bool in
            guard let q else { return false }
            return !q.isUnknownValue && q.label.contains("过期")
        })
        if hasStaleQuality && !caliberText.contains("过期") { line += " · 口径(过期)" }
        if latencyStale { line += " · 上次响应(已过期)" }
        if let snap = p.remainingDetail?.snapshotUpdatedTs, snap > 0 { line += " · 剩余为官方快照(非实时)" }
        return line
    }
    /// 指标口径：逐项列出 5 项指标各自的来源口径，未知标未知，响应区分实测值/未记录。
    private var caliberDetail: String {
        let calls = callsUnknown ? "未知" : (p.callsToday?.label ?? "未知")
        let tokens = tokensUnknown ? "未知" : (p.tokensToday?.label ?? "未知")
        let cache = cacheUnknown ? "未知" : (p.cacheHitRate?.label ?? "未知")
        let remain = remainUnknown ? "未知" : (p.remaining?.label ?? "未知")
        let latency = latencyUnknown ? "未记录" : "实测值/无口径"
        return "调用 \(calls) · Token \(tokens) · 缓存 \(cache) · 剩余 \(remain) · 上次响应 \(latency)"
    }

    // MARK: 详情内容
    private var callsSub: String {
        var s: [String] = []
        if let ok = p.callsSuccessToday { s.append("成功 \(QuotaFmt.plain(ok))") } else { s.append("成功 未知") }
        if let f = p.failedToday { if f > 0 { s.append("失败 \(QuotaFmt.plain(f))") } } else { s.append("失败 未知") }
        return s.isEmpty ? "后端未提供" : s.joined(separator: " · ")
    }
    private var tokenSub: String {
        let inUnknown = p.tokensInToday?.value == nil
        let outUnknown = p.tokensOutToday?.value == nil
        if inUnknown && outUnknown { return "入/出 后端未提供" }
        var parts: [String] = []
        if !inUnknown, let i = p.tokensInToday?.value { parts.append("入 \(QuotaFmt.num(Double(i)))") } else { parts.append("入 未知") }
        if !outUnknown, let o = p.tokensOutToday?.value { parts.append("出 \(QuotaFmt.num(Double(o)))") } else { parts.append("出 未知") }
        return parts.joined(separator: " / ")
    }
    private var cacheDetail: String {
        var s: [String] = []
        if let r = p.cacheReadTokens, let d = p.cachePromptTokens, d > 0 {
            s.append("读 \(QuotaFmt.num(r)) / 提示 \(QuotaFmt.num(d))")
        } else if let r = p.cacheReadTokens {
            s.append("读 \(QuotaFmt.num(r))")
        }
        if let c = p.cacheCalls { s.append("缓存调用 \(QuotaFmt.num(c))") }
        if let cal = p.cacheCaliber, !cal.isEmpty { s.append("口径 \(cal)") }
        if let n = p.cacheNote, !n.isEmpty { s.append("提示 \(n)") }
        return s.isEmpty ? "后端未提供缓存明细" : s.joined(separator: " · ")
    }
    private var remainSub: String {
        if p.perModel == true { return "次/模型 · 上限" }
        if !remainUnknown, let est = p.remainingDetail?.remainCreditsEstNow {
            return "估算现 \(QuotaFmt.plain(est)) 积分"
        }
        if let unit = [p.remainingUnit, p.remainingDetail?.unit].compactMap({ (value: String?) -> String? in value }).first(where: { (value: String) in !value.isEmpty }) { return unit }
        return "—"
    }
    private var remainDetailLines: [String] {
        var out: [String] = []
        let d = p.remainingDetail
        if let unit = [d?.unit, p.remainingUnit].compactMap({ (value: String?) -> String? in value }).first(where: { (value: String) in !value.isEmpty }) { out.append("单位 \(unit)") }
        if let n = [d?.note, p.remainNote].compactMap({ (value: String?) -> String? in value }).first(where: { (value: String) in !value.isEmpty }) { out.append("说明 \(n)") }
        if remainUnknown { return out }
        if let used = d?.usedCredits, let size = d?.sizeCredits {
            out.append("已用 \(QuotaFmt.plain(used)) / 总量 \(QuotaFmt.plain(size))")
        }
        if let today = d?.creditUsedToday ?? p.creditUsedToday { out.append("今日耗 \(QuotaFmt.plain(today)) 积分") }
        if let since = d?.creditUsedSinceSnapshot { out.append("快照后耗 \(QuotaFmt.plain(since))") }
        if let est = d?.remainCreditsEstNow { out.append("估算现 \(QuotaFmt.plain(est)) 积分") }
        if let upper = d?.remainIsUpperBound { out.append("上限值 \(upper ? "是" : "否")") }
        if let snap = d?.snapshotUpdatedTs, snap > 0 { out.append("快照更新 \(Fmt.dayTime(snap)) · \(Fmt.ago(snap))") }
        if let oldest = d?.snapshotOldestTs, oldest > 0 { out.append("快照最旧 \(Fmt.dayTime(oldest))") }
        if let accs = d?.accounts, !accs.isEmpty {
            if let cnt = d?.accountsCount { out.append("账户 \(max(cnt, accs.count)) 个") }
            for a in accs {
                var s = "账户 \(a.account ?? "—")"
                if let t = a.tier, !t.isEmpty { s += " · \(t)" }
                if let r = a.remainCredits { s += " · 剩 \(QuotaFmt.plain(r))" }
                if let sz = a.sizeCredits { s += "/\(QuotaFmt.plain(sz))" }
                if let pct = a.remainPercent, !pct.isEmpty { s += " · \(pct)" }
                if let ts = a.updatedTs, ts > 0 { s += " · \(Fmt.dayTime(ts))" }
                out.append(s)
            }
        }
        if let pm = d?.perModelRemainReq, !pm.isEmpty {
            out.append("每模型剩余：" + pm.sorted { $0.key < $1.key }
                .map { "\($0.key) \(QuotaFmt.plain($0.value))" }.joined(separator: " · "))
        }
        if let rows = p.modelRows, !rows.isEmpty {
            for r in rows {
                var s = "\(r.model ?? "?")"
                if let c = r.calls { s += " 调用 \(QuotaFmt.plain(c))" }
                if let f = r.failed, f > 0 { s += " 失败 \(QuotaFmt.plain(f))" }
                if let t = r.tokens { s += " Token \(QuotaFmt.num(t))" }
                if let l = r.limitReq { s += " 上限 \(QuotaFmt.plain(l))" }
                if let rm = r.remainReq { s += " 剩 \(QuotaFmt.plain(rm))" }
                if r.estimate == true { s += "（估算）" }
                out.append(s)
            }
        }
        return out
    }
    private var yesterdayLine: String? {
        if let y = p.yesterday {
            var s: [String] = []
            if let d = y.date { s.append("日期 \(d)") }
            if let rate = y.cacheHitRate { s.append("昨日缓存 \(QuotaFmt.cachePct(rate))") }
            if let r = y.cacheReadTokens, let d = y.cachePromptTokens, d > 0 {
                s.append("读/提示 \(QuotaFmt.num(r)) / \(QuotaFmt.num(d))")
            }
            if let c = y.calls { s.append("昨日调用 \(QuotaFmt.num(c)) 次") }
            if let t = y.tokens { s.append("昨日 Token \(QuotaFmt.num(t))") }
            if let cu = y.creditUsed { s.append("耗 \(QuotaFmt.plain(cu)) 积分") }
            return s.isEmpty ? nil : s.joined(separator: " · ")
        }
        return nil
    }
    private var lastActiveLine: String? {
        var s: [String] = []
        if let la = p.lastActive {
            if let d = la.date { s.append("上次活动 \(d)") }
            if let c = la.calls { s.append("\(QuotaFmt.plain(c)) 次") }
            if let t = la.tokens { s.append("/ \(QuotaFmt.num(t)) tok") }
        }
        if let ts = p.lastActivityTs, ts > 0 {
            s.append("上次活动 \(Fmt.dayTime(ts)) · \(Fmt.ago(ts))")
        }
        if !callsUnknown, let calls = p.callsToday?.value.double, calls == 0 { s.append("今日 0 为真实值") }
        return s.isEmpty ? nil : s.joined(separator: " · ")
    }
    private var modelsLine: String? {
        guard let ms = p.models else { return "未知" }
        return ms.isEmpty ? nil : ms.joined(separator: " · ")
    }
    private var latencyDetail: String {
        var s = ["上次响应 \(latencyValue)"]
        if !latencyUnknown && latencyStale { s.append("已过期") }
        if let m = p.lastLatencyModel, !m.isEmpty { s.append("模型 \(m)") }
        if let src = p.lastLatencySource, !src.isEmpty { s.append("来源 \(src)") }
        if let ts = p.lastLatencyTs, ts > 0 { s.append("时间 \(Fmt.dayTime(ts)) · \(Fmt.ago(ts))") }
        return s.joined(separator: " · ")
    }

    private var displayName: String {
        let name = p.name ?? ""
        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name }
        let providerId = p.providerId ?? ""
        return providerId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : providerId
    }

    var body: some View {
        V3Card {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(displayName).font(Typo.moduleTitle).foregroundStyle(Palette.text).lineLimit(1)
                // 卡面 5 项一行：调用 / Token / 缓存 / 剩余 / 上次响应 ms。口径、来源、昨日、模型、note 全进详情。
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(spacing: Space.xs) {
                        QuotaMetric(title: "调用", value: callsValue, unknown: callsUnknown)
                        QuotaMetric(title: "Token", value: tokensValue, unknown: tokensUnknown)
                        QuotaMetric(title: "缓存", value: cacheValue, unknown: cacheUnknown)
                    }
                    HStack(spacing: Space.xs) {
                        QuotaMetric(title: "剩余", value: remainValue, unknown: remainUnknown)
                        QuotaMetric(title: "上次响应", value: latencyValue, sub: latencySub,
                            unknown: latencyUnknown, subAmber: latencyUnknown || latencyStale)
                    }
                }
                QuotaIndicator(label: "剩余", spec: QuotaBarSpec.provider(p))
                    .accessibilityIdentifier("quota-bar-provider-\(p.providerId ?? p.name ?? "unknown")")
                Text(summaryLine)
                    .font(Typo.auxText).monospacedDigit()
                    .foregroundStyle((anyUnknown || latencyStale) ? Palette.warn : Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                DisclosureGroup(isExpanded: $showDetail) {
                    VStack(alignment: .leading, spacing: 3) {
                        detailRow("口径", caliberDetail + " · " + (p.collectedTs == 0 ? "采集时间未知" : "采集 " + Fmt.clock(p.collectedTs) + " · " + Fmt.ago(p.collectedTs)))

                        detailRow("今日调用", callsUnknown ? "未知" : "\(callsValue) · \(callsSub)")
                        detailRow("Token", tokensUnknown ? "未知" : tokenSub)
                        detailRow("缓存", cacheUnknown ? "未知" : cacheDetail)
                        detailRow("剩余", remainUnknown ? "未知" : "\(remainValue) · \(remainSub)")
                        ForEach(Array(remainDetailLines.enumerated()), id: \.offset) { _, line in
                            detailRow("剩余明细", line)
                        }
                        if let y = yesterdayLine { detailRow("昨日", y) }
                        if let la = lastActiveLine { detailRow("上次活动", la) }
                        if let m = modelsLine { detailRow("models", m) }

                        detailRow("响应", latencyDetail)
                        if let n = p.note, !n.isEmpty { detailRow("备注", n) }
                    }
                    .padding(.top, 3)
                } label: {
                    Text("详情")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .accessibilityLabel("\(displayName) 详情")
            }
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Text(title).font(Typo.auxText).fontWeight(.semibold).foregroundStyle(Palette.dim)
            Text(value).font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ChannelQuotaCard: View {
    let c: V3Channel
    @State private var showDetail = false

    private var unverified: Bool {
        guard c.enabled == true else { return false }
        let v = (c.verification ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return v != "tested"
    }
    private var statusText: String {
        guard let enabled = c.enabled else { return "状态未知" }
        if !enabled { return "停用" }
        let verification = (c.verification ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if verification.isEmpty || verification == "unknown" { return "启用 · 验证状态未知" }
        return unverified ? "启用 · 未验证可用" : "启用 · 已测试"
    }
    private var statusColor: Color {
        if c.enabled == true {
            return unverified ? Palette.warn : Palette.ok
        }
        return Palette.dim
    }
    private var callsUnknown: Bool { c.callsToday == nil }
    private var tokensUnknown: Bool { c.tokensToday == nil }
    private var balanceUnknown: Bool {
        guard c.balance != nil else { return true }
        let q = (c.balanceQuality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q.isEmpty || q == "unknown"
    }
    private var balanceStale: Bool {
        guard c.balance != nil else { return false }
        let q = (c.balanceQuality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q == "stale" || q == "expired"
    }
    private var qualityStale: Bool {
        let q = (c.quality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q == "stale" || q == "expired"
    }
    private var latencyUnknown: Bool { c.lastLatencyMs == nil }
    /// 3.0.12/3.0.14 口径：响应时间戳缺失或超过 1 小时即视为已过期（规则同 Provider）。
    private var channelLatencyStale: Bool {
        guard let ts = c.lastLatencyTs else { return true }
        return Int64(Date().timeIntervalSince1970) - ts > 3600
    }
    private var latencySub: String {
        if latencyUnknown { return "未记录" }
        return channelLatencyStale ? "已过期" : ""
    }

    private var callsValue: String {
        c.callsToday.map { "\(QuotaFmt.plain($0)) 次" } ?? "未知"
    }
    private var tokensValue: String { tokensUnknown ? "未知" : (c.tokensToday.map { (v: Double) -> String in QuotaFmt.num(v) } ?? "未知") }
    private var remainValue: String { balanceUnknown ? "未知" : (c.balance.map(QuotaFmt.plain) ?? "未知") }
    private var latencyValue: String { latencyText(c.lastLatencyMs.map { Int($0) }) }
    /// 从未测试或未验证通过：lastLatencySource 里的渠道测试口径不代表有 response_time 记录。
    private var neverTested: Bool {
        guard let raw = c.verification else { return false }
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !v.isEmpty else { return false }
        if v == "unknown" { return false }
        return v != "tested"
    }
    private var latencyReason: String {
        if neverTested { return "未测试或未通过，无 response_time 记录" }
        if let src = c.lastLatencySource, !src.isEmpty { return src }
        return "后端未提供该项数据"
    }
    /// 非结构性未知或过期：缓存无字段属结构性未知，不触发 amber。
    private var anyUnknown: Bool {
        let q = (c.quality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return callsUnknown || tokensUnknown || balanceUnknown || latencyUnknown || balanceStale || qualityStale || channelLatencyStale || q.isEmpty || q == "unknown"
    }
    private var balanceShortReason: String {
        if balanceStale { return "已过期" }
        if c.balance == nil { return "后端未提供" }
        if c.balanceUpdatedTs == nil { return "未刷新" }
        return "质量未知"
    }
    private var latencyShortReason: String {
        if neverTested { return "未测试/未通过" }
        return "后端未提供"
    }
    /// 一句短说明：结构性缓存未知写“渠道无缓存字段”，其余给短因；完整原因在详情。
    private var summaryLine: String {
        var parts: [String] = ["渠道无缓存字段"]
        let q = (c.quality ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if qualityStale { parts.append("口径(过期)") }
        else if q.isEmpty || q == "unknown" { parts.append("口径(未知)") }
        if callsUnknown { parts.append("调用(后端未提供)") }
        if tokensUnknown { parts.append("Token(后端未提供)") }
        if balanceUnknown || balanceStale { parts.append("剩余(\(balanceShortReason))") }
        if latencyUnknown { parts.append("上次响应(\(latencyShortReason))") }
        else if channelLatencyStale { parts.append("上次响应(已过期)") }
        let sourceText = c.source ?? ""
        let src = sourceText.isEmpty ? "v3/resources" : sourceText
        return parts.joined(separator: "；") + " · 来源 \(src)"
    }

    private var modelsLine: String? {
        guard let ms = c.models else { return "未知" }
        return ms.isEmpty ? nil : ms.joined(separator: " · ")
    }
    private var latencyDetail: String {
        var s = ["上次响应 \(latencyValue)"]
        if !latencyUnknown && channelLatencyStale { s.append("已过期") }
        if c.lastLatencyMs == nil {
            s.append(latencyReason)
            if let ts = c.lastLatencyTs, ts > 0 { s.append("时间 \(Fmt.dayTime(ts)) · \(Fmt.ago(ts))") }
            return s.joined(separator: " · ")
        }
        if let m = c.lastLatencyModel, !m.isEmpty { s.append("模型 \(m)") }
        if let src = c.lastLatencySource, !src.isEmpty { s.append("来源 \(src)") }
        if let ts = c.lastLatencyTs, ts > 0 { s.append("时间 \(Fmt.dayTime(ts)) · \(Fmt.ago(ts))") }
        return s.joined(separator: " · ")
    }
    /// 指标口径：调用/Token=本地统计，缓存无字段恒未知，剩余无字段恒未知，响应为测试值或未记录。
    private var caliberDetail: String {
        let calls = callsUnknown ? "未知" : "本地"
        let tokens = tokensUnknown ? "未知" : "本地"
        let balance = balanceUnknown ? "未知" : QuotaFmt.qualityLabel(c.balanceQuality)
        let latency = latencyUnknown ? (neverTested ? "未记录(未测试/未通过)" : "未记录") : "测试值"
        return "调用 \(calls) · Token \(tokens) · 缓存 未知(渠道无缓存字段) · 剩余 \(balance) · 上次响应 \(latency)"
    }
    private var balanceDetail: [String] {
        var out: [String] = []
        if !balanceUnknown, let b = c.balance {
            let stale = balanceStale ? " · 已过期" : ""
            if let ts = c.balanceUpdatedTs, ts > 0 {
                out.append("剩余 \(QuotaFmt.plain(b)) · 更新 \(Fmt.clock(ts)) · \(Fmt.ago(ts))\(stale)")
            } else {
                out.append("剩余 \(QuotaFmt.plain(b)) · 更新时间未知\(stale)")
            }
        } else {
            out.append("剩余未知：\(c.balanceNote.flatMap { (note: String) -> String? in note.isEmpty ? nil : note } ?? (c.balance != nil ? "质量未知" : "渠道未提供可用余额快照"))")
        }
        if let u = c.usedQuota { out.append("used_quota \(QuotaFmt.plain(u))") }
        if let n = c.usedQuotaNote, !n.isEmpty { out.append("used_quota 说明 \(n)") }
        return out
    }
    private var lastTestText: String {
        if let ts = c.lastTestTs, ts > 0 {
            return "\(Fmt.dayTime(ts)) · \(Fmt.ago(ts))"
        }
        let verification = (c.verification ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if verification == "tested" { return "时间未知" }
        if neverTested { return "未测试或未通过" }
        return "验证状态未知"
    }

    private var displayName: String {
        let name = c.name ?? ""
        return name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : name
    }

    var body: some View {
        V3Card {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: 6) {
                    Text(displayName).font(Typo.moduleTitle).foregroundStyle(Palette.text).lineLimit(1)
                    Spacer()
                    ATStatusDot(color: statusColor, text: statusText)
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(spacing: Space.xs) {
                        QuotaMetric(title: "调用", value: callsValue, unknown: callsUnknown)
                        QuotaMetric(title: "Token", value: tokensValue, unknown: tokensUnknown)
                        QuotaMetric(title: "缓存", value: "未知", unknown: true)
                    }
                    HStack(spacing: Space.xs) {
                        QuotaMetric(title: "剩余", value: remainValue, unknown: balanceUnknown || balanceStale)
                        QuotaMetric(title: "上次响应", value: latencyValue, sub: latencySub,
                            unknown: latencyUnknown, subAmber: latencyUnknown || channelLatencyStale)
                    }
                }
                QuotaIndicator(label: "剩余", spec: QuotaBarSpec.channel(c))
                    .accessibilityIdentifier("quota-bar-channel-\(c.channelId.map { String($0) } ?? "unknown")")
                Text(summaryLine)
                    .font(Typo.auxText).monospacedDigit()
                    .foregroundStyle(anyUnknown ? Palette.warn : Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                DisclosureGroup("详情", isExpanded: $showDetail) {
                    VStack(alignment: .leading, spacing: 3) {
                        detailRow("口径", "\(QuotaFmt.qualityLabel(c.quality)) · \(caliberDetail)")

                        detailRow("状态", statusText + (neverTested ? " · 从未测试成功" : ""))
                        detailRow("采集时间", c.collectedTs == 0 ? "未知" : Fmt.clock(c.collectedTs) + " · " + Fmt.ago(c.collectedTs))
                        detailRow("今日调用", "\(callsValue)" + (c.quotaUnitsToday.map { " · \(QuotaFmt.plain($0)) 单位" } ?? ""))
                        detailRow("今日 Token", tokensValue)
                        detailRow("累计调用", c.callsTotal.map { "\(QuotaFmt.plain($0)) 次" } ?? "未知")
                        detailRow("累计 Token", c.tokensTotal.map { (v: Double) -> String in QuotaFmt.num(v) } ?? "未知")
                        detailRow("累计单位", c.quotaUnitsTotal.map { QuotaFmt.plain($0) } ?? "未知")
                        ForEach(Array(balanceDetail.enumerated()), id: \.offset) { _, line in
                            detailRow("剩余", line)
                        }
                        if let mu = c.modelUsage, !mu.isEmpty {
                            ForEach(mu) { m in
                                detailRow("模型用量", "\(m.model ?? "?") · 调用 \(m.callsTotal.map(QuotaFmt.plain) ?? "未知") · Token \(m.tokensTotal.map { (v: Double) -> String in QuotaFmt.num(v) } ?? "未知")")
                            }
                        } else if c.modelUsage == nil {
                            detailRow("模型用量", "未知")
                        }
                        detailRow("最近测试", lastTestText)
                        if let lc = c.lastCallTs, lc > 0 { detailRow("最近调用", "\(Fmt.dayTime(lc)) · \(Fmt.ago(lc))") }
                        if let m = modelsLine { detailRow("models", m) }

                        if let n = c.note, !n.isEmpty { detailRow("note", n) }
                        detailRow("响应", latencyDetail)
                    }
                    .padding(.top, 3)
                }
                .font(.caption2)
                .foregroundStyle(Palette.dim)
                .accessibilityLabel("\(c.name ?? "—") 详情")
                .padding(.vertical, 4)
                .frame(minHeight: 44)
            }
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Text(title).font(Typo.auxText).fontWeight(.semibold).foregroundStyle(Palette.dim)
            Text(value).font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 卡面「剩余」下方指示条：可见进度条 + 百分比 + 颜色分档（>=50% 绿、20–50% 黄、<20% 红）。
/// 无总上限/未知画斜纹并注明短因，不编造分母；真实 0 显示 0% 红色，不与未知混同。
/// 长口径说明仍收在卡内默认收起的「详情」与页面级「口径与来源」。
struct QuotaIndicator: View {
    let label: String
    let spec: QuotaBarSpec

    private var tierColor: Color {
        switch spec.tier {
        case .sufficient: return Palette.ok
        case .low: return Palette.warn
        case .critical: return Palette.danger
        case .none: return Palette.dim
        }
    }

    private var valueText: String {
        if let pct = spec.percent, let tier = spec.tier {
            return "\(spec.prefix)\(pct)% · \(tier.label)"
        }
        if let v = spec.knownValue {
            return QuotaFmt.plain(v)
        }
        if spec.isRealZero { return "0" }
        return "未知"
    }

    private var reasonText: String? {
        if spec.isKnownRatio { return nil }
        if spec.isRealZero {
            guard let r = spec.unknownReason, !r.isEmpty else { return "真实 0" }
            return "\(r) · 真实 0"
        }
        return spec.unknownReason
    }

    private var accessibilityText: String {
        if let pct = spec.percent, let tier = spec.tier {
            return "\(label)剩余 \(spec.prefix)\(pct)%，\(tier.label)"
        }
        if spec.knownValue != nil { return "\(label) \(valueText)" }
        if spec.isRealZero { return "\(label)真实 0，无总上限" }
        return "\(label)未知，\(spec.unknownReason ?? "原因未知")"
    }

    private var valueColor: Color {
        if spec.tier != nil { return tierColor }
        if spec.isRealZero { return Palette.danger }
        return Palette.warn
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(label).font(Typo.auxText).foregroundStyle(Palette.dim)
                    .lineLimit(1)
                QuotaBar(fraction: spec.fraction, color: tierColor)
                    .frame(maxWidth: .infinity)
                Text(valueText)
                    .font(Typo.ui(12, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: true, vertical: false)
            }
            if let reason = reasonText {
                Text(reason)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .minimumScaleFactor(0.8)
                    .padding(.leading, 34)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }
}

/// 指示条本体：已知比例画实心色条，未知/无总上限画斜纹，不画假进度。
private struct QuotaBar: View {
    let fraction: Double?
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Radius.xs)
                    .fill(Palette.stroke.opacity(0.45))
                if let f = fraction {
                    RoundedRectangle(cornerRadius: Radius.xs)
                        .fill(color)
                        .frame(width: max(CGFloat(f) * geo.size.width, f > 0 ? 3 : 0))
                } else {
                    Canvas { context, size in
                        let step: CGFloat = 6
                        var x = -size.height
                        while x < size.width + size.height {
                            var path = Path()
                            path.move(to: CGPoint(x: x, y: size.height))
                            path.addLine(to: CGPoint(x: x + size.height, y: 0))
                            context.stroke(path, with: .color(Palette.dim.opacity(0.55)), lineWidth: 2)
                            x += step
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.xs))
                }
            }
        }
        .frame(height: 8)
        .overlay(RoundedRectangle(cornerRadius: Radius.xs).stroke(Palette.stroke, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

struct QuotaCaliberDisclosure: View {
    let caliber: String?
    @SceneStorage("perf3.v3.quota.caliberExpanded") private var expanded = false

    var body: some View {
        DisclosureGroup("口径与来源", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 4) {
                if let caliber, !caliber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(caliber)
                } else {
                    Text("未上报口径与来源")
                }

            }
            .padding(.top, 3)
        }
        .font(Typo.auxText)
        .foregroundStyle(Palette.dim)
        .frame(minHeight: 44)
        .accessibilityLabel("口径与来源（整页）")
    }
}

struct ResourceView: View {
    @EnvironmentObject var store: AppStore
    /// 静态 formatter：避免每次渲染都新建 DateFormatter。
    private static let nextDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()
    @State private var res: V3Resources?
    @State private var resError: String?
    @State private var loading = true
    @State private var loadGeneration = 0

    private var providers: [V3Provider] { res?.providers ?? [] }
    private var channels: [V3Channel] { res?.channels ?? [] }
    private var services: [ServiceItem] { store.services.value?.items ?? [] }
    private var serviceRunSummary: String {
        guard let items = store.services.value?.items else { return "未知" }
        let hasUnknown = items.contains(where: { (s: ServiceItem) -> Bool in serviceStatusText(s) == "未知" })
        if hasUnknown { return "未知" }
        let running = items.filter { (s: ServiceItem) -> Bool in
            let text = serviceStatusText(s).lowercased()
            return s.isOK && !text.contains("standby") && !text.contains("待命")
        }.count
        return "\(running)/\(items.count) 运行"
    }
    private func timerSortTs(_ t: TimerItem) -> Double {
        t.nextTs.double.flatMap { (ts: Double) -> Double? in ts > 0 ? ts : nil } ?? .greatestFiniteMagnitude
    }
    private var timers: [TimerItem] {
        (store.timers.value?.timers ?? []).sorted { (lhs: TimerItem, rhs: TimerItem) -> Bool in
            let l = timerSortTs(lhs)
            let r = timerSortTs(rhs)
            if l != r { return l < r }
            return String(describing: lhs.id) < String(describing: rhs.id)
        }
    }

    /// 服务状态：缺失或含未知标记时统一显示未知，不把未知写成正常。
    private func serviceStatusText(_ s: ServiceItem) -> String {
        let raw: [String?] = [s.activeState, s.status]
        let statuses: [String] = raw.compactMap { (value: String?) -> String? in
            guard let value = value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if statuses.isEmpty { return "未知" }
        let unknownTokens: Set<String> = ["unknown", "未知", "n/a", "null", "-", "—"]
        if statuses.contains(where: { (value: String) -> Bool in unknownTokens.contains(value.lowercased()) }) { return "未知" }
        if let standby = statuses.first(where: { (value: String) -> Bool in
            let v = value.lowercased()
            return v.contains("standby") || value.contains("待命")
        }) { return standby }
        return statuses.first ?? "未知"
    }

    /// 资源头行：加载/失败/旧数据分别标注，未知计数显示 —。
    private var resourceSummaryText: String {
        guard let current = res else {
            if loading { return "今日 Provider / 渠道读取中…" }
            return resError != nil ? "Provider / 渠道读取失败" : "Provider / 渠道数据未知"
        }
        let providerPrefix = resError != nil ? "上次 " : "今日 "
        let channelPrefix = resError != nil ? "上次 " : ""
        let providerText: String = current.providers.map { (items: [V3Provider]) -> String in String(items.count) } ?? "—"
        let channelText: String = current.channels.map { (items: [V3Channel]) -> String in String(items.count) } ?? "—"
        let serviceText: String
        if store.services.value?.items == nil {
            if store.services.error != nil {
                serviceText = store.services.value != nil ? "上次 —" : "读取失败"
            } else {
                serviceText = "—"
            }
        } else if store.services.error != nil {
            serviceText = "上次 \(serviceRunSummary)"
        } else {
            serviceText = serviceRunSummary
        }
        return "\(providerPrefix)\(providerText) 个 Provider · \(channelPrefix)\(channelText) 个渠道 · 服务 \(serviceText)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: Space.md) {
                    let sortedTimers = timers
                    V3Card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("正在消耗什么").font(Typo.moduleTitle)
                            Text(resourceSummaryText)
                                .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)

                        }
                    }
                    if loading && res == nil {
                        ATLoadingRow(text: "读取资源…")
                    } else if let e = resError {
                        if res == nil {
                            ATEmptyState(symbol: "exclamationmark.triangle", message: "资源读取失败：\(e)", actionTitle: "重试", action: { Task { await load() } })
                        } else {
                            DataStateView(kind: .stale, text: "部分数据刷新失败：\(e)，显示上次数据")
                        }
                    }

                    SectionHeader(title: "AI Provider", trailing: providerTrailing, symbol: "cpu.fill")
                    if let e = resError, !providers.isEmpty {
                        DataStateView(kind: .stale, text: "Provider 刷新失败，显示上次数据：\(e)")
                    }
                    if providers.isEmpty {
                        if loading {
                            ATLoadingRow(text: "正在加载 Provider…")
                        } else if resError != nil {
                            ATEmptyState(symbol: "cpu.fill", message: res == nil ? "Provider 读取失败" : (res?.providers == nil ? "Provider 刷新失败，上次数据未知" : "Provider 刷新失败，上次列表为空"))
                        } else if res?.providers == nil {
                            ATEmptyState(symbol: "cpu.fill", message: "还没拿到 Provider 数据")
                        } else {
                            ATEmptyState(symbol: "cpu.fill", message: "还没有 Provider")
                        }
                    }
                    ForEach(providers) { p in ProviderQuotaCard(p: p) }

                    SectionHeader(title: "New API 渠道", trailing: channelTrailing, symbol: "point.3.connected.trianglepath.dotted")
                    if let e = resError, !channels.isEmpty {
                        DataStateView(kind: .stale, text: "渠道刷新失败，显示上次数据：\(e)")
                    }
                    if channels.isEmpty {
                        if loading {
                            ATLoadingRow(text: "正在加载渠道…")
                        } else if resError != nil {
                            ATEmptyState(symbol: "point.3.connected.trianglepath.dotted", message: res == nil ? "渠道读取失败" : (res?.channels == nil ? "渠道刷新失败，上次数据未知" : "渠道刷新失败，上次列表为空"))
                        } else if res?.channels == nil {
                            ATEmptyState(symbol: "point.3.connected.trianglepath.dotted", message: "还没拿到渠道数据")
                        } else {
                            ATEmptyState(symbol: "point.3.connected.trianglepath.dotted", message: "还没有渠道")
                        }
                    }
                    ForEach(channels) { c in ChannelQuotaCard(c: c) }
                    NavigationLink { APIView() } label: { linkRow("额度 / Key 详情").frame(minHeight: 44) }

                    SectionHeader(title: "服务注册表", trailing: servicesTrailing, symbol: "server.rack")
                    if let e = store.services.error, !services.isEmpty {
                        DataStateView(kind: .stale, text: "服务数据刷新失败，显示上次数据：\(e.localizedDescription)")
                    }
                    if services.isEmpty {
                        if loading {
                            ATLoadingRow(text: "正在加载服务…")
                        } else if let e = store.services.error {
                            ATEmptyState(
                                symbol: "server.rack",
                                message: store.services.value?.items == nil ? servicesErrorMessage(e) : "服务刷新失败，上次列表为空：\(e.localizedDescription)",
                                actionTitle: "重试",
                                action: { Task { await load() } }
                            )
                        } else {
                            ATEmptyState(symbol: "server.rack", message: store.services.value?.items == nil ? "还没拿到服务数据" : "还没有服务数据")
                        }
                    } else {
                        V3Card {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(services.prefix(3)) { s in
                                    let statusText = serviceStatusText(s)
                                    HStack(spacing: 7) {
                                        Text(firstNonEmptyText([s.label, s.unit, s.serviceId]))
                                            .font(.caption).lineLimit(1)
                                        Spacer()
                                        if !s.memoryMb.isUnknown {
                                            Text("\(s.memoryMb.display) MB").font(.caption2.monospacedDigit()).foregroundStyle(Palette.dim)
                                        }
                                        ATStatusDot(color: statusText == "未知" ? Palette.dim : ((statusText.lowercased().contains("standby") || statusText.contains("待命")) ? Palette.dim : (s.isOK ? Palette.ok : Palette.danger)),
                                                    text: statusText)
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                                if services.count > 3 {
                                    Text("还有 \(services.count - 3) 个")
                                        .font(.caption2.monospacedDigit()).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                    NavigationLink { ServicesView() } label: { linkRow("服务启停管理") }

                    SectionHeader(title: "定时任务", trailing: timersTrailing, symbol: "timer")
                    if let e = store.timers.error, !sortedTimers.isEmpty {
                        DataStateView(kind: .stale, text: "定时任务刷新失败，显示上次数据：\(firstNonEmptyText([e.localizedDescription, "请稍后重试"]))")
                    }
                    if sortedTimers.isEmpty {
                        if loading {
                            ATLoadingRow(text: "正在加载定时任务…")
                        } else if let e = store.timers.error {
                            ATEmptyState(
                                symbol: "timer",
                                message: store.timers.value?.timers == nil ? timersErrorMessage(e) : "定时任务刷新失败，上次列表为空：\(firstNonEmptyText([e.localizedDescription, "请稍后重试"]))",
                                actionTitle: "重试",
                                action: { Task { await load() } }
                            )
                        } else {
                            ATEmptyState(symbol: "timer", message: store.timers.value?.timers == nil ? "还没读到定时任务，下拉刷新试试" : "这台机器还没有定时任务")
                        }
                    } else {
                        V3Card {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(sortedTimers.prefix(3)) { t in
                                    HStack(spacing: 7) {
                                        Image(systemName: "timer").font(.caption2).foregroundStyle(Palette.accent)
                                        Text(firstNonEmptyText([t.unit])).font(.caption).lineLimit(1)
                                        Spacer()
                                        Text(nextText(t)).font(.caption2).foregroundStyle(Palette.dim)
                                    }
                                }
                                if sortedTimers.count > 3 {
                                    Text("还有 \(sortedTimers.count - 3) 个").font(.caption2.monospacedDigit()).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                    NavigationLink { TimersView() } label: { linkRow("定时任务详情") }
                }.padding(.horizontal).padding(.top).padding(.bottom, 104)
            }
            .background(Palette.bg)
            .navigationTitle("基础设施")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private var servicesTrailing: String {
        if loading && services.isEmpty { return "加载中…" }
        if store.services.value?.items == nil {
            if store.services.error != nil {
                return store.services.value != nil ? "上次 未知" : "读取失败"
            }
            return "未知"
        }
        return store.services.error != nil ? "上次 \(serviceRunSummary)" : serviceRunSummary
    }
    private var timersTrailing: String {
        if loading && timers.isEmpty { return "加载中…" }
        if store.timers.value?.timers == nil {
            if store.timers.error != nil {
                return store.timers.value != nil ? "上次 未知" : "读取失败"
            }
            return "未知"
        }
        return store.timers.error != nil ? "上次 \(timers.count) 个" : "\(timers.count) 个"
    }
    private var providerTrailing: String {
        if res?.providers == nil {
            if resError != nil {
                return res != nil ? "上次 —" : "读取失败"
            }
            return "—"
        }
        return resError != nil ? "上次 \(providers.count) 个" : "\(providers.count) 个"
    }
    private var channelTrailing: String {
        if res?.channels == nil {
            if resError != nil {
                return res != nil ? "上次 —" : "读取失败"
            }
            return "—"
        }
        return resError != nil ? "上次 \(channels.count) 个" : "\(channels.count) 个"
    }
    private func servicesErrorMessage(_ e: Error) -> String {
        if store.services.value == nil { return "服务数据读取失败：\(firstNonEmptyText([e.localizedDescription, "请稍后重试"]))" }
        if store.services.value?.items == nil { return "服务数据刷新失败，上次数据未知" }
        if store.services.value?.items.isEmpty == true { return "服务数据刷新失败，上次列表为空" }
        return "服务数据刷新失败，显示上次数据"
    }
    private func timersErrorMessage(_ e: Error) -> String {
        if store.timers.value == nil { return "定时任务读取失败：\(firstNonEmptyText([e.localizedDescription, "请稍后重试"]))" }
        if store.timers.value?.timers == nil { return "定时任务刷新失败，上次数据未知" }
        if store.timers.value?.timers.isEmpty == true { return "定时任务刷新失败，上次列表为空" }
        return "定时任务刷新失败，显示上次数据"
    }
    private func firstNonEmptyText(_ candidates: [String?]) -> String {
        let texts: [String] = candidates.compactMap { (s: String?) -> String? in s }
        let trimmed: [String] = texts.map { (s: String) -> String in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return trimmed.first { (s: String) -> Bool in !s.isEmpty } ?? "—"
    }
    private func linkRow(_ title: String) -> some View {
        HStack { Text(title).font(Typo.ui(14, .semibold)); Spacer()
            Image(systemName: "chevron.right").font(.caption) }
            .foregroundStyle(Palette.accent)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
    private func nextText(_ t: TimerItem) -> String {
        guard let ts = t.nextTs.double, ts > 0 else { return "下次 未知" }
        let d = Date(timeIntervalSince1970: ts)
        return "下次 " + Self.nextDateFormatter.string(from: d)
    }
    private func load() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        loading = true
        defer { if generation == loadGeneration { loading = false } }
        async let a: Void = store.loadServices()
        async let b: Void = store.loadTimers()
        async let c: Void = store.loadProviders()
        do {
            let r = try await store.client.v3Resources(config: store.config)
            if generation == loadGeneration {
                res = r
                resError = nil
            }
        } catch {
            if generation == loadGeneration {
                let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                resError = msg.isEmpty ? "基础设施数据加载失败" : msg
            }
        }
        _ = await (a, b, c)
    }
}

struct SettingsLink: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        Button { store.selectedTab = SuperAppTab.settings.rawValue } label: {
            Image(systemName: "slider.horizontal.3")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
            .accessibilityLabel("前往设置")
    }
}

// MARK: - 总览「需处理」置顶分道（3.0.7，一屏结论）
// 分道：等你拍板（审批+待验收）/ 失败待处理 / 未确认告警。置顶于总览首屏，
// 先给结论，再给最多 3 条具体事项，点行跳对应栏。后端下发 needs_you 时
// 优先读它；未下发用 cockpit.pending 计数 + 任务/审批列表本地分道。
// 计数不全时显示未知，不补 0、不编总数。

struct PendingOverviewCard: View {
    @EnvironmentObject var store: AppStore
    @State private var cockpit: V3Cockpit?
    @State private var tasks: [V3Task] = []
    @State private var approvals: [V3Approval] = []
    @State private var loading = true
    @State private var loadError: String?
    @State private var topItems: [LaneItem] = []

    private var needsYou: V3Cockpit.NeedsYou? { cockpit?.needsYou }
    private var approvalsCount: Int? { needsYou?.approvals ?? cockpit?.pending?.approvals }
    private var failedCount: Int? { needsYou?.failedTasks ?? cockpit?.pending?.failedTasks }
    private var awaitingCount: Int? {
        needsYou?.awaitingAcceptance ?? cockpit?.pending?.awaitingAcceptance
    }
    private var unackedCount: Int? { needsYou?.unackedAlerts ?? cockpit?.pending?.unackedAlerts }
    /// 等你拍板 = 审批 + 待验收（两项都已知才给数）。
    private var decisionCount: Int? {
        guard let a = approvalsCount, let b = awaitingCount else { return nil }
        return a + b
    }
    private var total: Int? {
        if let t = needsYou?.total {
            var hasPositiveDetail = !topItems.isEmpty
            if let n = approvalsCount, n > 0 { hasPositiveDetail = true }
            if let n = failedCount, n > 0 { hasPositiveDetail = true }
            if let n = awaitingCount, n > 0 { hasPositiveDetail = true }
            if let n = unackedCount, n > 0 { hasPositiveDetail = true }
            if t == 0 {
                guard let d = decisionCount, let f = failedCount, let u = unackedCount
                else { return nil }
                let sum = d + f + u
                if hasPositiveDetail && sum == 0 { return nil }
                return sum
            }
            return t
        }
        guard let d = decisionCount, let f = failedCount, let u = unackedCount
        else { return nil }
        let sum = d + f + u
        if sum == 0 && !topItems.isEmpty { return nil }
        return sum
    }
    private var emergencyStop: Bool { cockpit?.emergencyStop == true }

    private struct LaneItem: Identifiable {
        let id: String
        let lane: String
        let title: String
        let color: Color
        let taskId: String?
        let tab: Int
    }
    /// 最多 3 条具体事项：审批优先，其次失败，最后待验收。
    /// 数据加载后计算一次写入 topItems，避免 body 内每次渲染重复过滤。
    private func computeTopItems() -> [LaneItem] {
        var items: [LaneItem] = []
        if let backend = needsYou?.items {
            for it in backend.prefix(3) {
                let kind = (it.kind ?? "").lowercased()
                let isFail = kind.contains("fail")
                let isAlert = kind.contains("alert")
                let taskIdText = it.taskId ?? ""
                let rawTaskId = taskIdText.trimmingCharacters(in: .whitespacesAndNewlines)
                let taskId: String? = rawTaskId.isEmpty ? nil : rawTaskId
                let titleText = it.title ?? ""
                let rawTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
                let lane: String = isFail ? "失败" : (isAlert ? "告警" : "拍板")
                let itemColor: Color = isFail ? Palette.danger : Palette.warn
                let tab: Int = (taskId != nil || isAlert || isFail)
                    ? SuperAppTab.serverAI.rawValue
                    : SuperAppTab.settings.rawValue
                items.append(LaneItem(
                    id: it.id,
                    lane: lane,
                    title: rawTitle.isEmpty ? "待处理事项" : rawTitle,
                    color: itemColor,
                    taskId: taskId,
                    tab: tab))
            }
            return items
        }
        for a in approvals.filter({ $0.state == "pending" }) {
            let titleText = a.title ?? ""
            let rawTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(LaneItem(id: "ap-\(a.approvalId)", lane: "审批",
                                  title: rawTitle.isEmpty ? "等待审批" : rawTitle,
                                  color: Palette.warn, taskId: nil, tab: SuperAppTab.settings.rawValue))
        }
        for (index, t) in tasks.filter({ (t: V3Task) -> Bool in
            let archived = t.archived == true
            return !archived && t.state == "failed"
        }).enumerated() {
            let rawTaskId = t.taskId.trimmingCharacters(in: .whitespacesAndNewlines)
            let taskId: String? = rawTaskId.isEmpty ? nil : rawTaskId
            let itemId = taskId ?? "unknown-\(index)"
            items.append(LaneItem(id: "ft-\(itemId)", lane: "失败",
                                  title: t.title, color: Palette.danger,
                                  taskId: taskId, tab: SuperAppTab.serverAI.rawValue))
        }
        for (index, t) in tasks.filter({ (t: V3Task) -> Bool in
            let archived = t.archived == true
            return !archived && t.state == "awaiting_acceptance"
        }).enumerated() {
            let rawTaskId = t.taskId.trimmingCharacters(in: .whitespacesAndNewlines)
            let taskId: String? = rawTaskId.isEmpty ? nil : rawTaskId
            let itemId = taskId ?? "unknown-\(index)"
            items.append(LaneItem(id: "at-\(itemId)", lane: "待验收",
                                  title: t.title, color: Palette.warn,
                                  taskId: taskId, tab: SuperAppTab.serverAI.rawValue))
        }
        return Array(items.prefix(3))
    }

    var body: some View {
        V3Card {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    SectionHeader(title: "需处理", symbol: "tray.full.fill")
                    UpdatedStamp(ts: cockpit.flatMap { (c: V3Cockpit) -> Int64? in c.generatedTs == 0 ? nil : c.generatedTs })
                }
                if emergencyStop {
                    HStack(spacing: 6) {
                        Image(systemName: "octagon.fill").font(.caption2)
                        Text("紧急停止已开启，任务派发暂停")
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(Palette.danger)
                }
                if loading && topItems.isEmpty {
                    ATLoadingRow(text: "读取需处理事项…")
                } else if let loadError, cockpit == nil, topItems.isEmpty {
                    ATEmptyState(symbol: "exclamationmark.triangle", message: "需处理事项读取失败：\(loadError)", actionTitle: "重试", action: { Task { await load() } })
                } else {
                    Text(conclusion)
                        .font(Typo.moduleTitle)
                        .foregroundStyle(conclusionColor)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        laneChip("等你拍板", decisionCount,
                                 detail: decisionDetail, color: Palette.warn, tab: decisionTab)
                        laneChip("失败待处理", failedCount,
                                 detail: nil, color: Palette.danger, tab: SuperAppTab.serverAI.rawValue)
                        laneChip("未确认告警", unackedCount,
                                 detail: nil, color: Palette.warn, tab: SuperAppTab.serverAI.rawValue)
                    }
                    ForEach(topItems) { item in
                        Button {
                            if let taskId = item.taskId { store.focusTaskId = taskId }
                            store.selectedTab = item.tab
                        } label: {
                            HStack(spacing: 7) {
                                Text(item.lane)
                                    .font(Typo.mono(11, .semibold))
                                    .foregroundStyle(item.color)
                                    .padding(.horizontal, Space.xs).padding(.vertical, 2)
                                    .background(item.color.opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: Radius.xs))
                                Text(item.title)
                                    .font(Typo.ui(12))
                                    .foregroundStyle(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Palette.dim)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if let loadError {
                        if cockpit == nil {
                            DataStateView(kind: .unknown, text: "部分数据读取失败：\(loadError)")
                        } else {
                            DataStateView(kind: .stale, text: "刷新失败，显示上次数据")
                        }
                    }
                }
            }
        }
        .task { await load() }
    }

    private var decisionDetail: String? {
        guard let a = approvalsCount, let b = awaitingCount, a + b > 0 else { return nil }
        return "审批 \(a) · 待验收 \(b)"
    }
    private var decisionTab: Int {
        if let n = approvalsCount, n > 0 { return SuperAppTab.settings.rawValue }
        if let n = awaitingCount, n > 0 { return SuperAppTab.serverAI.rawValue }
        return SuperAppTab.settings.rawValue
    }
    private var conclusionColor: Color {
        guard let total else { return Palette.dim }
        if total == 0 {
            if loadError != nil { return Palette.dim }
            return emergencyStop ? Palette.warn : Palette.ok
        }
        return Palette.warn
    }
    private var conclusion: String {
        if loadError != nil && (total == nil || total == 0) {
            return "需处理数量未知（部分数据读取失败）"
        }
        guard let total else {
            return "需处理数量未知（后端未下发完整计数）"
        }
        if total == 0 { return "无事需你处理" }
        var parts: [String] = []
        if let d = decisionCount, d > 0 { parts.append("等你拍板 \(d) 项") }
        if let f = failedCount, f > 0 { parts.append("失败 \(f) 项") }
        if let u = unackedCount, u > 0 { parts.append("未确认告警 \(u) 项") }
        return "需你处理 \(total) 项" + (parts.isEmpty ? "" : "：" + parts.joined(separator: " · "))
    }

    private func laneChip(_ label: String, _ value: Int?, detail: String?,
                          color: Color, tab: Int) -> some View {
        Button { store.selectedTab = tab } label: {
            VStack(spacing: 2) {
                Text(value.map { "\($0) 项" } ?? "未知")
                    .font(Typo.mono(12, .semibold))
                    .foregroundStyle(laneCountColor(value, color: color))
                Text(label).font(Typo.auxText).foregroundStyle(Palette.dim)
                if let detail {
                    Text(detail).font(.caption2).monospacedDigit().foregroundStyle(Palette.dim)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, Space.xs)
            .background(Palette.bgRaised.opacity(0.7), in: RoundedRectangle(cornerRadius: Radius.md))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(laneAccessibilityLabel(label, value, detail: detail))
    }

    private func laneAccessibilityLabel(_ label: String, _ value: Int?, detail: String?) -> String {
        let countText: String = value.map { (n: Int) -> String in "\(n) 项" } ?? "数量未知"
        let detailText: String = detail.map { (s: String) -> String in "，\(s)" } ?? ""
        return "\(label)，\(countText)\(detailText)"
    }

    private func laneCountColor(_ value: Int?, color: Color) -> Color {
        guard let value else { return Palette.dim }
        return value > 0 ? color : Palette.text
    }

    private func load() async {
        loading = true; defer { loading = false }
        var firstError: String?
        do {
            cockpit = try await store.client.v3Cockpit(config: store.config)
        } catch {
            firstError = cockpit == nil ? "总览接口无响应" : "刷新失败"
        }
        do {
            tasks = try await store.client.v3Tasks(config: store.config).items
        } catch {
            if firstError == nil {
                let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                firstError = msg.isEmpty ? "任务读取失败" : msg
            }
        }
        do {
            approvals = try await store.client.v3Approvals(config: store.config).items
        } catch {
            if firstError == nil {
                let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                firstError = msg.isEmpty ? "审批读取失败" : msg
            }
        }
        loadError = firstError
        topItems = computeTopItems()
    }
}

// MARK: - 任务详情（依赖 / Run / 产物 / 验收）

struct TaskDetailView: View {
    let initialTask: V3Task
    let allTasks: [V3Task]
    var onTransition: ((String) -> Void)? = nil

    private let taskIndex: [String: V3Task]

    init(task: V3Task, allTasks: [V3Task], onTransition: ((String) -> Void)? = nil) {
        self.initialTask = task
        self.allTasks = allTasks
        self.onTransition = onTransition
        var idx: [String: V3Task] = [:]
        for t in allTasks {
            if let id = v3Key(t.taskId), idx[id] == nil { idx[id] = t }
        }
        self.taskIndex = idx
    }

    private var task: V3Task {
        guard let taskId = v3Key(initialTask.taskId) else { return initialTask }
        return taskIndex[taskId] ?? initialTask
    }
    private var deps: [V3Task] {
        let index = taskIndex
        var seen = Set<String>()
        return (task.dependsOn ?? []).compactMap { (id: String) -> V3Task? in
            guard let key = v3Key(id), seen.insert(key).inserted else { return nil }
            return index[key]
        }
    }
    private var unresolvedDepIds: [String] {
        let index = taskIndex
        return Set(task.dependsOn ?? []).filter { (id: String) -> Bool in
            guard let key = v3Key(id) else { return true }
            return index[key] == nil
        }.sorted()
    }
    private var unresolvedDepCount: Int { unresolvedDepIds.count }
    private var unresolvedDepSummary: String {
        let ids = unresolvedDepIds.map { (id: String) -> String in
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "未知" : trimmed
        }
        return "其中 \(unresolvedDepCount) 项未在当前任务列表中找到：\(ids.joined(separator: "、"))"
    }

    private var dependencyTitle: String {
        guard let dependsOn = task.dependsOn else { return "依赖 未知" }
        let uniqueCount: Int = Set(dependsOn).count
        return "依赖 \(uniqueCount) 项"
    }

    private func isUnknownState(_ state: String) -> Bool {
        let v = state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let unknownStates: [String] = ["unknown", "未知", "n/a", "null", "-", "—"]
        return v.isEmpty || unknownStates.contains(v)
    }
    private func stateColor(_ state: String, fallback: Color) -> Color {
        let v = state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if v == "failed" { return Palette.danger }
        if v == "completed" { return Palette.ok }
        if isUnknownState(state) { return Palette.dim }
        return fallback
    }
    private var acceptanceText: String {
        if let acceptance = task.acceptance,
           !acceptance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return acceptance
        }
        let state = task.state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if state == "awaiting_acceptance" { return "等待验收确认" }
        if state == "completed" { return "已验收通过" }
        if isUnknownState(task.state) { return "验收状态未知" }
        return "尚未进入验收"
    }
    private var createdUpdatedText: String {
        let created: String = Fmt.dayTime(task.createdTs == 0 ? nil : task.createdTs)
        let updated: String = Fmt.dayTime(task.updatedTs == 0 ? nil : task.updatedTs)
        let ago: String = Fmt.ago(task.updatedTs == 0 ? nil : task.updatedTs)
        return "创建 \(created) · 更新 \(updated)（\(ago)）"
    }
    private var runsCountText: String {
        guard let runs = task.runs else { return "未知" }
        return "\(runs.count) 次"
    }
    private var artifactsCountText: String {
        guard let artifacts = task.artifacts else { return "未知" }
        return "\(artifacts.count) 个"
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.md) {
                V3Card {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack(alignment: .top) {
                            Text(task.title).font(Typo.moduleTitle)
                            Spacer()
                            Text(task.stateLabel).font(Typo.ui(12, .semibold))
                                .foregroundStyle(stateColor(task.state, fallback: Palette.accent))
                        }
                        if let goal = task.goal, !goal.isEmpty {
                            Text(goal).font(.subheadline).foregroundStyle(Palette.dim)
                        }
                        HStack(spacing: 8) {
                            if let a = task.assignee, !a.isEmpty {
                                TeamAvatarView(name: a, size: 24, resting: false)
                                Text(TeamAgentCards.card(for: a)?.displayName ?? a).font(.caption.bold())
                            } else {
                                Text("未分配").font(.caption).foregroundStyle(Palette.dim)
                            }
                            Text("优先级 \(task.priorityLabel)").font(.caption).foregroundStyle(Palette.dim)
                        }
                        Text(createdUpdatedText)
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                        if let stop = task.stopCondition, !stop.isEmpty {
                            Text("停止条件：\(stop)").font(.caption).foregroundStyle(Palette.warn)
                        }
                        actionRow
                    }
                }

                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(dependencyTitle).font(Typo.moduleTitle).monospacedDigit()
                        if let depIds = task.dependsOn, depIds.isEmpty {
                            ATEmptyState(symbol: "checklist", message: "无依赖")
                        } else if task.dependsOn == nil {
                            ATEmptyState(symbol: "questionmark.circle", message: "还没拿到依赖信息")
                        }
                        if unresolvedDepCount > 0 {
                            Text(unresolvedDepSummary).font(.caption).foregroundStyle(Palette.warn)
                        }
                        ForEach(deps) { dep in
                            NavigationLink {
                                TaskDetailView(task: dep, allTasks: allTasks)
                            } label: {
                                HStack {
                                    Text(dep.title).font(.caption)
                                        .foregroundStyle(Palette.text).lineLimit(1)
                                    Spacer()
                                    Text(dep.stateLabel).font(.caption2.bold())
                                        .foregroundStyle(stateColor(dep.state, fallback: Palette.warn))
                                    Image(systemName: "chevron.right").font(.caption2)
                                        .foregroundStyle(Palette.dim)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        if unresolvedDepCount > 0 {
                            DataStateView(kind: .unknown,
                                          text: "还有 \(unresolvedDepCount) 项依赖不在当前任务列表，状态未知")
                        }
                    }
                }

                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("执行记录 Run " + (task.runs == nil ? "未知" : runsCountText)).font(Typo.moduleTitle).monospacedDigit()
                        if let runs = task.runs, runs.isEmpty {
                            ATEmptyState(symbol: "clock", message: "尚未执行")
                        } else if task.runs == nil {
                            ATEmptyState(symbol: "questionmark.circle", message: "还没拿到执行记录")
                        }
                        ForEach(task.runs ?? []) { run in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(run.stateLabel).font(.caption.bold())
                                        .foregroundStyle(stateColor(run.state ?? "", fallback: Palette.accent))
                                    if let rawAgent = run.agentId {
                                        let a = rawAgent.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !a.isEmpty {
                                            Text(TeamAgentCards.card(for: a)?.displayName ?? a).font(.caption2).foregroundStyle(Palette.dim)
                                        }
                                    }
                                    Spacer()
                                    if let ended = run.endedTs, ended > 0 {
                                        Text(runDuration(run)).font(.caption2).foregroundStyle(Palette.dim)
                                    } else if run.state == "completed" || run.state == "failed" || isUnknownState(run.state ?? "") {
                                        Text("时长未知").font(.caption2).foregroundStyle(Palette.dim)
                                    } else if run.state == "running" {
                                        TimelineView(.periodic(from: .now, by: 60)) { _ in
                                            Text(runDuration(run)).font(.caption2).foregroundStyle(Palette.dim)
                                        }
                                    } else {
                                        Text("时长未知").font(.caption2).foregroundStyle(Palette.dim)
                                    }
                                }
                                Text(runTimeText(run))
                                    .font(.caption2).foregroundStyle(Palette.dim)
                                if let sum = run.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !sum.isEmpty {
                                    Text(sum).font(Typo.auxText).lineLimit(3)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("产物 " + (task.artifacts == nil ? "未知" : artifactsCountText)).font(Typo.ui(15, .semibold)).monospacedDigit()
                        if let arts = task.artifacts, arts.isEmpty {
                            ATEmptyState(symbol: "doc", message: "还没有产物")
                        } else if task.artifacts == nil {
                            ATEmptyState(symbol: "questionmark.circle", message: "还没拿到产物")
                        }
                        if let arts = task.artifacts {
                            ForEach(Array(arts.enumerated()), id: \.offset) { _, art in
                                HStack {
                                    Image(systemName: "doc").font(.caption2).foregroundStyle(Palette.accent)
                                    Text(art.display).font(.caption).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    if let ts = art.ts, ts > 0 {
                                        Text(Fmt.dayTime(ts)).font(.caption2).foregroundStyle(Palette.dim)
                                    }
                                }
                            }
                        }
                        Divider().overlay(Palette.stroke)
                        Text("验收").font(.subheadline.bold())
                        Text(acceptanceText)
                            .font(.caption).foregroundStyle(Palette.dim)
                    }
                }
            }
            .padding(.horizontal).padding(.top).padding(.bottom, 104)
        }
        .background(Palette.bg)
        .navigationTitle("任务详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var actionRow: some View {
        if let onTransition = onTransition {
            HStack(spacing: 12) {
                if task.state == "assigned" || task.state == "queued" {
                    Button("开始") { onTransition("running") }
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                if task.state == "awaiting_acceptance" {
                    Button("通过") { onTransition("completed") }.foregroundStyle(Palette.ok)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    Button("打回") { onTransition("running") }.foregroundStyle(Palette.danger)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                if task.state == "failed" {
                    Button("重试") { onTransition("queued") }
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
            }
            .font(Typo.ui(13, .semibold))
            .buttonStyle(.bordered)
        }
    }

    private func runTimeText(_ run: V3Task.Run) -> String {
        let start = Fmt.dayTime(run.startedTs.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil })
        let ended = run.endedTs.flatMap { (ts: Int64) -> String? in ts > 0 ? Fmt.dayTime(ts) : nil }
        let end: String
        let state = (run.state ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let ended {
            end = ended
        } else if state == "completed" || state == "failed" {
            end = "结束时间未知"
        } else if state == "running" {
            end = "进行中"
        } else {
            end = "状态未知"
        }
        return "\(start) → \(end)"
    }

    private func runDuration(_ run: V3Task.Run) -> String {
        guard let s = run.startedTs, s > 0 else { return "时长未知" }
        let state = (run.state ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let terminal = state == "completed" || state == "failed"
        let active = state == "running"
        let ended: Int64? = run.endedTs.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil }
        let end: Int64?
        if let ended {
            end = ended
        } else if terminal {
            end = nil
        } else {
            end = active ? Int64(Date().timeIntervalSince1970) : nil
        }
        guard let end = end else { return "时长未知" }
        guard s > 0, end >= s else { return "时长未知" }
        let mins = Int(end - s) / 60
        return mins >= 60 ? "\(mins / 60) 小时 \(mins % 60) 分钟" : "\(mins) 分钟"
    }

    private func runTimeRangeText(_ run: V3Task.Run) -> String {
        let start = Fmt.dayTime(run.startedTs.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil })
        let ended = run.endedTs.flatMap { (ts: Int64) -> String? in ts > 0 ? Fmt.dayTime(ts) : nil }
        let state = (run.state ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let endText: String
        if let ended = ended {
            endText = ended
        } else if state == "completed" || state == "failed" {
            endText = "结束时间未知"
        } else if state == "running" {
            endText = "进行中"
        } else {
            endText = "状态未知"
        }
        return "\(start) → \(endText)"
    }
}

// MARK: - 事件详情（关联任务 / 成员 / 服务可跳转）

struct EventDetailView: View {
    @EnvironmentObject var store: AppStore
    let event: V3Event
    let tasks: [V3Task]

    private var relatedTask: V3Task? {
        guard let id = event.taskId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { return nil }
        return tasks.first(where: { $0.taskId == id })
    }
    private var severityLabel: String {
        let raw = event.severity?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lower = raw.lowercased()
        let unknownTokens: Set<String> = ["unknown", "未知", "n/a", "null", "-", "—"]
        if lower.isEmpty || unknownTokens.contains(lower) { return "未知" }
        return ["critical": "严重", "error": "错误", "warning": "警告", "info": "信息"][lower] ?? raw
    }
    private var eventTime: Int64? {
        let last = event.lastTs.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil }
        if let last { return last }
        return event.ts.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil }
    }
    private var eventHeadline: String {
        let candidates: [String?] = [event.title, event.message]
        let texts: [String] = candidates.compactMap { (s: String?) -> String? in s }
        return texts.first { (s: String) -> Bool in !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? "系统事件"
    }
    private var severityColor: Color {
        if severityLabel == "警告" { return Palette.warn }
        if severityLabel == "错误" || severityLabel == "严重" { return Palette.danger }
        if severityLabel == "信息" { return Palette.accent }
        return Palette.dim
    }
    private var sourceText: String {
        let candidates: [String?] = [event.serviceId, event.sourceLabel, event.source]
        let texts: [String] = candidates.compactMap { (s: String?) -> String? in
            s?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let unknownTokens: Set<String> = ["unknown", "未知", "n/a", "null", "-", "—"]
        if let first = texts.first(where: { (s: String) -> Bool in
            !s.isEmpty && !unknownTokens.contains(s.lowercased())
        }) {
            return first
        }
        return "未知"
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                V3Card {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(eventHeadline).font(Typo.moduleTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Text(severityLabel).font(.caption.bold())
                                .foregroundStyle(severityColor)
                            if let n = event.count, n > 1 {
                                Text("重复 \(n) 次").font(.caption).foregroundStyle(Palette.warn)
                            }
                            Spacer()
                            Text("\(Fmt.dayTime(eventTime)) · \(Fmt.ago(eventTime))")
                                .font(Typo.ui(12)).monospacedDigit().foregroundStyle(Palette.dim)
                        }
                        if let first = event.firstTs, let last = event.lastTs, first > 0, last > 0, first != last {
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
                        } else if !(event.taskId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            relatedRow(icon: "checklist", label: "任务",
                                       value: "关联任务不在当前列表，详情未知", showChevron: false)
                        }
                        if let a = event.agentId?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
                            Button {
                                store.focusAgentName = a
                                store.selectedTab = SuperAppTab.serverAI.rawValue
                            } label: {
                                HStack(spacing: 8) {
                                    TeamAvatarView(name: a, size: 26, resting: false)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("成员").font(.caption2).foregroundStyle(Palette.dim)
                                        Text(TeamAgentCards.card(for: a)?.displayName ?? a).font(.caption.bold())
                                            .foregroundStyle(Palette.text)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption2)
                                        .foregroundStyle(Palette.dim)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        Button { store.selectedTab = SuperAppTab.serverAI.rawValue } label: {
                            relatedRow(icon: "server.rack", label: "服务 / 来源", value: sourceText)
                        }.buttonStyle(.plain)
                        if relatedTask == nil
                            && (event.taskId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            && (event.agentId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("无关联任务或成员").font(.caption).foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .padding(.horizontal).padding(.top).padding(.bottom, 104)
        }
        .background(Palette.bg)
        .navigationTitle("事件详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func relatedRow(icon: String, label: String, value: String, showChevron: Bool = true) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.caption).foregroundStyle(Palette.accent)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption2).foregroundStyle(Palette.dim)
                Text(value).font(.caption.bold()).foregroundStyle(Palette.text).lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer()
            if showChevron {
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Palette.dim)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

// MARK: - 3.0.5 备份恢复（列表 / 一键恢复 / 二次确认 / 结果）
// 信息减法：一行结论 + 每份备份一行；文件名只作小字核对。
// 恢复前自动备份当前状态，恢复错了能再恢复回来——确认框里说清。

struct BackupRestoreView: View {
    @EnvironmentObject var store: AppStore
    @State private var backups: [V3Backup] = []
    @State private var generatedTs: Int64?
    @State private var loading = false
    @State private var loadedOnce = false
    @State private var error: String?
    @State private var pendingRestore: V3Backup?
    @State private var restoring = false
    @State private var creating = false
    @State private var result: (ok: Bool?, text: String)?

    var body: some View {
        ScreenScaffold(title: "备份恢复") { await load() } content: {
            V3Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text(conclusion).font(Typo.bodyText).fontWeight(.semibold).foregroundStyle(Palette.text)
                    Text("备份不含 Token 和密钥，恢复前会自动备份当前状态。")
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                    UpdatedStamp(ts: generatedTs.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil })
                }
            }
            if let result {
                banner(ok: result.ok, text: result.text)
            }
            if restoring {
                ATLoadingRow(text: "正在恢复，请稍候…")
            }
            if let error {
                if backups.isEmpty {
                    if !loading {
                        if loadedOnce {
                            DataStateView(kind: .stale, text: "\(error)，上次列表为空")
                        } else if !restoring && !creating {
                            ATEmptyState(symbol: "exclamationmark.triangle", message: error, actionTitle: "重试", action: { Task { await load() } })
                        }
                    }
                } else {
                    DataStateView(kind: .stale, text: "\(error)，显示上次数据")
                }
            }
            Button {
                Task { await create() }
            } label: {
                HStack(spacing: 6) {
                    if creating { ProgressView().controlSize(.small) }
                    Image(systemName: "plus.circle.fill")
                    Text(creating ? "正在备份…" : "现在备份一份")
                }
                .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
            }
            .buttonStyle(.bordered)
            .disabled(creating || restoring)
            .frame(minHeight: 44)
            .contentShape(Rectangle())

            if loading && backups.isEmpty {
                ATLoadingRow(text: "正在读取备份…")
            } else if backups.isEmpty && loadedOnce && error == nil {
                ATEmptyState(symbol: "archivebox", message: "还没有备份。", actionTitle: "现在备份一份", action: { Task { await create() } })
            }
            ForEach(backups) { backup in
                V3Card {
                    HStack(spacing: 10) {
                        let mtime: Int64? = backup.mtime.flatMap { (t: Int64) -> Int64? in t > 0 ? t : nil }
                        let sizeText: String = backup.size.flatMap { (s: Int64) -> String? in s > 0 ? Fmt.bytes(s) : nil } ?? "大小未知"
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(Fmt.dayTime(mtime)) · \(Fmt.ago(mtime))")
                                .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                            let nameText = (backup.filename ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            Text("\(sizeText) · \(nameText.isEmpty ? "文件名未知" : nameText)")
                                .font(Typo.mono(11)).foregroundStyle(Palette.dim)
                                .lineLimit(1).truncationMode(.middle)
                            if !backup.canRestore {
                                Text("这份读不完整，不能恢复")
                                    .font(Typo.ui(11)).foregroundStyle(Palette.warn)
                            }
                        }
                        Spacer()
                        Button("恢复") { pendingRestore = backup }
                            .font(Typo.ui(12, .semibold))
                            .foregroundStyle(backup.canRestore ? Palette.warn : Palette.dim)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .disabled(!backup.canRestore || restoring || creating)
                            .accessibilityLabel("恢复备份 \(Fmt.dayTime(mtime))")
                    }
                }
            }
        }
        .task { await load() }
        .confirmationDialog("恢复到这份备份？",
                            isPresented: Binding(get: { pendingRestore != nil },
                                                 set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button("确认恢复", role: .destructive) {
                if let backup = pendingRestore { Task { await restore(backup) } }
                pendingRestore = nil
            }
            Button("取消", role: .cancel) { pendingRestore = nil }
        } message: {
            if let backup = pendingRestore {
                let mtime: Int64? = backup.mtime.flatMap { (t: Int64) -> Int64? in t > 0 ? t : nil }
                Text("将恢复到 \(Fmt.dayTime(mtime))（\(Fmt.ago(mtime))）的状态，覆盖当前数据。恢复前会自动备份当前状态。")
            }
        }
    }

    private var conclusion: String {
        if backups.isEmpty {
            if loading { return "备份" }
            if error != nil {
                return loadedOnce ? "刷新失败，上次列表为空" : "备份列表读取失败"
            }
            return loadedOnce ? "暂无备份" : "备份"
        }
        if error != nil { return "刷新失败，显示上次数据" }
        let latestRaw: Int64? = backups.first?.mtime
        let latest: Int64? = latestRaw.flatMap { (t: Int64) -> Int64? in t > 0 ? t : nil }
        return "共 \(backups.count) 份 · 最新 \(Fmt.ago(latest))"
    }

    private func banner(ok: Bool?, text: String) -> some View {
        V3Card {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: ok == true ? "checkmark.circle.fill" : (ok == false ? "exclamationmark.triangle.fill" : "questionmark.circle"))
                    .foregroundStyle(ok == true ? Palette.ok : (ok == false ? Palette.danger : Palette.dim))
                Text(text).font(Typo.ui(12)).foregroundStyle(Palette.text)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true; defer { loading = false }
        do {
            let r = try await store.client.v3Backups(config: store.config)
            backups = r.items; generatedTs = r.generatedTs; error = nil
            loadedOnce = true
        } catch {
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.error = "备份列表读取失败：\(msg.isEmpty ? "请稍后重试" : msg)"
        }
    }

    private func create() async {
        guard !creating, !restoring else { return }
        result = nil
        creating = true; defer { creating = false }
        do {
            let r = try await store.client.v3BackupCreate(config: store.config)
            let errMsg = (r.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if r.ok == true {
                result = (true, "已备份一份新的。")
            } else if r.ok == false {
                result = (false, "备份失败：\(errMsg.isEmpty ? "服务器没说明原因" : errMsg)")
            } else {
                result = (nil, "备份结果未知：\(errMsg.isEmpty ? "服务器未返回结果" : errMsg)，请查看列表确认。")
            }
        } catch {
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            result = (nil, "备份结果未知：\(msg.isEmpty ? "请稍后重试" : msg)，请查看列表确认。")
        }
        await load()
    }

    private func restore(_ backup: V3Backup) async {
        guard !restoring, !creating else { return }
        restoring = true; defer { restoring = false }
        result = nil
        do {
            let r = try await store.client.v3BackupRestore(config: store.config, backup: backup)
            let errMsg = (r.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if r.ok == true {
                let mtime: Int64? = backup.mtime.flatMap { (t: Int64) -> Int64? in t > 0 ? t : nil }
                var text = "已恢复到 \(Fmt.dayTime(mtime)) 的状态。"
                if let pre = r.preRestoreBackup?.filename {
                    let preName = pre.trimmingCharacters(in: .whitespacesAndNewlines)
                    if preName.isEmpty {
                        text += "恢复前的自动备份信息未返回，请查看备份列表确认。"
                    } else {
                        text += "恢复前的状态已自动备份（\(preName)），需要时可再恢复回来。"
                    }
                } else {
                    text += "恢复前的自动备份信息未返回，请查看备份列表确认。"
                }
                result = (true, text)
            } else if r.ok == false {
                result = (false, "恢复失败：\(errMsg.isEmpty ? "服务器没说明原因" : errMsg)。当前数据没有被改动。")
            } else {
                result = (nil, "恢复结果未知：\(errMsg.isEmpty ? "服务器未返回结果" : errMsg)。请刷新列表确认当前状态。")
            }
        } catch {
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            result = (nil, "恢复结果未知：\(msg.isEmpty ? "请稍后重试" : msg)。请刷新列表确认当前状态。")
        }
        await load()
    }
}

// MARK: - 3.0.5 AI 问答（只读 / 证据引用 / 失败回退）
// 只读分析，绝不执行操作；模型不可用时后端回退证据汇总，这里说清。

struct AIAskView: View {
    @EnvironmentObject var store: AppStore
    @SceneStorage("perf3.v3.ai.question") private var question = ""
    @State private var asking = false
    @State private var answer: V3Analysis?
    @State private var error: String?
    @SceneStorage("perf3.v3.ai.showAllEvidence") private var showAllEvidence = false

    private let examples = ["最近有什么异常？", "为什么今天消耗增加了？", "团队现在谁在忙？"]

    var body: some View {
        ScreenScaffold(title: "AI 问答", onRefresh: nil) {
            V3Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("只看不做")
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)
                    HStack(spacing: 10) {
                        LuxuryTextField("问点什么…", text: $question, icon: "questionmark.circle")
                            .submitLabel(.send)
                            .onSubmit { Task { await ask() } }
                        Button {
                            Task { await ask() }
                        } label: {
                            if asking { ProgressView().controlSize(.small) }
                            else { Text("问").font(Typo.ui(13, .semibold)) }
                        }
                        .buttonStyle(LuxuryButtonStyle())
                        .foregroundStyle(canAsk ? Palette.accent : Palette.dim)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .disabled(!canAsk)
                        .accessibilityLabel(asking ? "正在提问" : "提问")
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(examples, id: \.self) { ex in
                                Button(ex) { question = ex; Task { await ask() } }
                                    .font(Typo.ui(11)).foregroundStyle(Palette.dim)
                                    .padding(.horizontal, 9)
                                    .frame(minHeight: 44)
                                    .background(Palette.bgRaised, in: Capsule())
                                    .disabled(asking)
                                    .accessibilityLabel("示例问题：\(ex)")
                            }
                        }
                    }
                }
            }

            if asking {
                V3Card {
                    ATLoadingRow(text: "正在看证据并回答…")
                }
            }
            if let error {
                ATEmptyState(symbol: "exclamationmark.triangle", message: error, actionTitle: "重试", action: { Task { await ask() } })
            }
            if let answer { answerCard(answer) }
        }
    }

    private var canAsk: Bool {
        !asking && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private func answerCard(_ a: V3Analysis) -> some View {
        V3Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: a.isFallback ? "doc.text.magnifyingglass" : "sparkles")
                        .foregroundStyle(a.isFallback ? Palette.warn : Palette.accent)
                    Text(a.modeLabel).font(Typo.ui(12, .semibold))
                        .foregroundStyle(a.isFallback ? Palette.warn : Palette.accent)
                    Spacer()
                    UpdatedStamp(ts: a.generatedTs.flatMap { (ts: Int64) -> Int64? in return ts > 0 ? ts : nil })
                }
                if let fb = a.fallbackLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !fb.isEmpty {
                    Text(fb).font(Typo.ui(11)).foregroundStyle(Palette.warn)
                }
                let answerText = (a.answer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                Text(answerText.isEmpty ? "没有结论" : answerText).font(Typo.bodyText).foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                let cited = a.citedEvidence
                let citedIds = Set(cited.map(\.id))
                if a.evidence == nil {
                    Text(cited.isEmpty ? "证据未上报" : "完整证据未上报").font(Typo.ui(11)).foregroundStyle(Palette.dim)
                }
                if !cited.isEmpty {
                    Divider().overlay(Palette.stroke)
                    Text("依据").font(Typo.ui(11, .semibold)).foregroundStyle(Palette.dim)
                    ForEach(cited) { ev in evidenceRow(ev) }
                }
                if let all = a.evidence, all.count > cited.count {
                    Button(showAllEvidence ? "收起全部证据" : "看全部证据（\(all.count) 条）") {
                        showAllEvidence.toggle()
                    }
                    .font(Typo.ui(11, .semibold)).foregroundStyle(Palette.accent)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    if showAllEvidence {
                        ForEach(all.filter { ev in !citedIds.contains(ev.id) }) { ev in
                            evidenceRow(ev)
                        }
                    }
                }
            }
        }
    }

    private func evidenceRow(_ ev: V3Evidence) -> some View {
        let refText = (ev.ref ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let titleText = (ev.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(alignment: .top, spacing: 6) {
            Text("[\(refText.isEmpty ? "—" : refText)]").font(Typo.mono(11, .semibold)).foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(titleText.isEmpty ? "事件" : titleText).font(Typo.ui(11)).foregroundStyle(Palette.text)
                    .lineLimit(2)
                Text(evidenceMetaText(ev))
                    .font(Typo.mono(11)).foregroundStyle(Palette.dim)
            }
        }
    }

    private func evidenceMetaText(_ ev: V3Evidence) -> String {
        let timeText: String = Fmt.ago(ev.ts.flatMap { (ts: Int64) -> Int64? in ts > 0 ? ts : nil })
        guard let count = ev.count, count > 1 else { return timeText }
        return "\(timeText) · 发生 \(count) 次"
    }

    private func ask() async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !asking else { return }
        asking = true; defer { asking = false }
        error = nil; answer = nil; showAllEvidence = false
        do {
            let r = try await store.client.v3Ask(config: store.config, q: q)
            if let text = r.answer, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                answer = r
                showAllEvidence = false
            } else {
                answer = nil
                error = "AI 暂无结论，换个问法或稍后再试。"
            }
        } catch {
            answer = nil
            let msg = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.error = "问答失败：\(msg.isEmpty ? "请稍后重试" : msg)。"
        }
    }
}
