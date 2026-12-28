import SwiftUI

// MARK: - 最高优先级入口

struct PriorityEntryButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Image(systemName: "bolt.fill")
                    .font(.subheadline.weight(.bold))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("最高优先级")
                        .font(Typo.bodyText)

                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(Palette.bg)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct PriorityStatusCard: View {
    @EnvironmentObject private var store: AppStore
    let task: PriorityTask
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(spacing: Space.xs) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(task.isRunning ? Palette.warn : Palette.dim)
                            .accessibilityHidden(true)
                        Text(task.title?.isEmpty == false ? (task.title ?? "") : "最高优先级任务")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                        Spacer()
                        ATStatusDot(color: task.isRunning ? Palette.warn : Palette.dim, text: statusText)
                    }

                    if !task.allocation.isEmpty {
                        Text(task.allocation.map { "\($0.member ?? "?")/\($0.model ?? "模型未知")" }.joined(separator: " · "))
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .lineLimit(2)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("最高优先级任务，\(task.title?.isEmpty == false ? (task.title ?? "") : "未命名")，\(statusText)")
        .accessibilityHint("打开最高优先级任务详情")
    }

    private var statusText: String {
        if store.priority.error != nil && store.priority.value == nil { return "加载失败" }
        let raw = (task.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let base: String
        switch raw.lowercased() {
        case "running", "in_progress": base = "进行中"
        case "queued": base = "排队中"
        case "completed": base = "已完成"
        case "cancelled", "canceled": base = "已取消"
        case "failed", "error": base = "失败"
        case "unknown", "未知": base = "未知"
        default:
            base = raw.isEmpty ? "未知" : raw
        }
        return (store.priority.error != nil && store.priority.value != nil) ? "\(base)（旧数据）" : base
    }
}

// MARK: - 双用法 Sheet

struct HighestPrioritySheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @SceneStorage("perf3.priority.mode") private var modeRaw: String = Mode.newTask.rawValue
    @SceneStorage("perf3.priority.title") private var title = ""
    @SceneStorage("perf3.priority.text") private var text = ""
    @SceneStorage("perf3.priority.selectedTaskID") private var selectedTaskID: String = ""
    @State private var showConfirm = false
    @State private var working = false
    @State private var errorText: String?
    @State private var created: PriorityTask?
    @State private var creationUnconfirmed = false

    private var mode: Mode { Mode(rawValue: modeRaw) ?? .newTask }
    private var modeBinding: Binding<Mode> {
        Binding(get: { mode }, set: { modeRaw = $0.rawValue })
    }

    enum Mode: String, CaseIterable, Identifiable {
        case newTask = "新任务"
        case existing = "进行中任务"
        var id: String { rawValue }
    }

    private var runningOptions: [RunningTaskOption] {
        guard store.company.error == nil else { return [] }
        var latestStatus: [String: String] = [:]
        var firstContent: [String: (title: String, summary: String)] = [:]
        for event in (store.company.value?.events ?? []) {
            guard let id = event.taskId, !id.isEmpty else { continue }
            let normalizedStatus = (event.status ?? "").lowercased()
            if !normalizedStatus.isEmpty { latestStatus[id] = normalizedStatus }
            var content = firstContent[id] ?? (title: "", summary: "")
            if content.title.isEmpty { content.title = event.title ?? "" }
            if content.summary.isEmpty { content.summary = event.summary ?? "" }
            firstContent[id] = content
        }
        return latestStatus.compactMap { entry -> RunningTaskOption? in
            guard ["in_progress", "working", "running", "started"].contains(entry.value),
                  let content = firstContent[entry.key] else { return nil }
            return RunningTaskOption(id: entry.key, title: content.title, text: content.summary)
        }.sorted { $0.id < $1.id }
    }

    private var hasUnknownTaskStatus: Bool {
        guard store.company.error == nil else { return true }
        var seen = Set<String>()
        var latest: [String: String] = [:]
        for event in (store.company.value?.events ?? []) {
            guard let id = event.taskId, !id.isEmpty else { continue }
            seen.insert(id)
            let status = (event.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !status.isEmpty { latest[id] = status.lowercased() }
        }
        return seen.contains { id in
            guard let status = latest[id] else { return true }
            return status == "unknown" || status == "未知"
        }
    }

    var body: some View {
        let options = runningOptions
        let canSubmitNow = !creationUnconfirmed && (mode == .newTask
            ? !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            : (!selectedTaskID.isEmpty && options.contains { task in task.id == selectedTaskID }))
        NavigationStack {
            Group {
                if let created {
                    PriorityProgressView(task: created) { dismiss() }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.lg) {
                            Picker("用法", selection: modeBinding) {
                                ForEach(Mode.allCases) { m in Text(m.rawValue).tag(m) }
                            }
                            .pickerStyle(.segmented)
                            .frame(minHeight: 44)

                            if mode == .newTask {
                                ATCard {
                                    VStack(alignment: .leading, spacing: Space.sm) {
                                        ATSectionHeader(title: "直接发任务", symbol: "square.and.pencil")
                                        LuxuryTextField("标题（可选）", text: $title)
                                        LuxuryTextEditor("输入任务内容…", text: $text, minHeight: 110)
                                    }
                                }
                            } else {
                                ATCard {
                                    VStack(alignment: .leading, spacing: Space.sm) {
                                        ATSectionHeader(title: (store.company.error == nil && store.company.value?.isStale == false && store.company.value?.events != nil && !hasUnknownTaskStatus) ? "提升已有任务（\(options.count) 个进行中）" : "提升已有任务", symbol: "arrow.up.forward.circle")
                                        if let company = store.company.value, company.isStale == true, store.company.error == nil {
                                            TeamStaleBanner(company: company)
                                        }
                                        if let error = store.company.error {
                                            let raw = String(describing: error).trimmingCharacters(in: .whitespacesAndNewlines)
                                            V22WriteError(text: "进行中任务加载失败：\(raw.isEmpty ? "未知错误" : raw)")
                                        } else if options.isEmpty && store.company.value == nil {
                                            ATLoadingRow(text: "进行中任务加载中…")
                                        } else if options.isEmpty && store.company.value?.isStale == false && store.company.value?.events == nil {
                                            Text("进行中任务列表未下发，暂时无法确认是否有进行中的任务。")
                                                .font(Typo.auxText)
                                                .foregroundStyle(Palette.dim)
                                                .fixedSize(horizontal: false, vertical: true)
                                        } else if options.isEmpty && store.company.value?.isStale == false && hasUnknownTaskStatus {
                                            Text("部分任务状态未知，暂时无法确认是否有进行中的任务。")
                                                .font(Typo.auxText)
                                                .foregroundStyle(Palette.dim)
                                                .fixedSize(horizontal: false, vertical: true)
                                        } else if options.isEmpty && store.company.value?.isStale == false {
                                            ATEmptyState(symbol: "tray", message: "现在没有进行中的任务，先发个新任务吧。")
                                        } else if options.isEmpty && store.company.value?.isStale == true {
                                            Text("团队数据已过期，暂时无法确认是否有进行中的任务。")
                                                .font(Typo.auxText)
                                                .foregroundStyle(Palette.dim)
                                                .fixedSize(horizontal: false, vertical: true)
                                        } else if options.isEmpty {
                                            Text("团队数据状态未知，暂时无法确认是否有进行中的任务。")
                                                .font(Typo.auxText)
                                                .foregroundStyle(Palette.dim)
                                                .fixedSize(horizontal: false, vertical: true)
                                        } else {
                                            if store.company.value?.isStale == nil {
                                                Text("团队数据新鲜度未知，列表可能不是最新。")
                                                    .font(Typo.auxText)
                                                    .foregroundStyle(Palette.dim)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            if hasUnknownTaskStatus {
                                                Text("部分任务状态未知，列表可能不完整。")
                                                    .font(Typo.auxText)
                                                    .foregroundStyle(Palette.dim)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            ForEach(options) { task in
                                                Button {
                                                    selectedTaskID = task.id
                                                } label: {
                                                    HStack(spacing: Space.xs) {
                                                        Image(systemName: selectedTaskID == task.id ? "checkmark.circle.fill" : "circle")
                                                            .foregroundStyle(selectedTaskID == task.id ? Palette.accent : Palette.dim)
                                                        VStack(alignment: .leading, spacing: 2) {
                                                            Text(task.title.isEmpty ? (task.text.isEmpty ? "未命名任务" : task.text) : task.title)
                                                                .font(Typo.bodyText)
                                                                .foregroundStyle(Palette.text)
                                                                .lineLimit(2)
                                                            Text(task.id)
                                                                .font(Typo.mono(11))
                                                                .foregroundStyle(Palette.dim)
                                                        }
                                                        Spacer()
                                                    }
                                                    .padding(.vertical, Space.xs)
                                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("\(task.title.isEmpty ? (task.text.isEmpty ? "未命名任务" : task.text) : task.title)，编号 \(task.id)")
                                                .accessibilityAddTraits(selectedTaskID == task.id ? .isSelected : [])
                                                .accessibilityHint("点按选择此任务")
                                            }
                                        }
                                    }
                                }
                            }

                            ATCard {
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text("提交会暂停非必要任务、调动全员与可用额度；DeepTutor 保底不中断。完成后自动恢复并显示消耗报告。")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            if let errorText { V22WriteError(text: errorText) }

                            if creationUnconfirmed {
                                Button {
                                    Task {
                                        await store.loadPriority()
                                        await store.loadCompany()
                                        errorText = "已尝试刷新任务与公司状态，请核对是否已出现同一任务；未核对清楚前不要重复提交。"
                                    }
                                } label: {
                                    Label("刷新对账", systemImage: "arrow.clockwise")
                                        .font(Typo.ui(15, .semibold))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.bordered)
                                .disabled(working)
                            }

                            Button {
                                showConfirm = true
                            } label: {
                                HStack(spacing: Space.xs) {
                                    if working { ProgressView().controlSize(.small).tint(Palette.bg) }
                                    else { Image(systemName: "bolt.fill") }
                                    Text(working ? "启动中…" : "确认并启动最高优先级")
                                        .font(Typo.ui(15, .semibold))
                                }
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                                .contentShape(Rectangle())
                                .foregroundStyle(Palette.bg)
                            }
                            .buttonStyle(.plain)
                            .disabled(working || !canSubmitNow)
                            .accessibilityHint(working ? "任务正在启动" : "点按后继续确认启动最高优先级")
                            .opacity(canSubmitNow ? 1 : 0.5)
                        }
                        .padding(Space.lg)
                    }
                    .background(Palette.bg.ignoresSafeArea())
                }
            }
            .navigationTitle(created == nil ? "最高优先级" : "任务进度")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundStyle(Palette.accent).disabled(working)
                }
            }
        }
        
        .interactiveDismissDisabled(working)
        .task { await store.loadCompany() }
        .onDisappear {
            modeRaw = Mode.newTask.rawValue
            title = ""
            text = ""
            selectedTaskID = ""
            creationUnconfirmed = false
            errorText = nil
        }
        .alert("启动全系统最高优先级？", isPresented: $showConfirm) {
            Button("取消", role: .cancel) {}
            Button("继续") { Task { await submit() } }
        } message: {
            Text(confirmMessage)
        }
    }

    private var canSubmit: Bool {
        if mode == .newTask {
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !selectedTaskID.isEmpty else { return false }
        return runningOptions.contains { $0.id == selectedTaskID }
    }

    private var confirmMessage: String {
        let base = "将暂停非必要任务、调动六人与全部可用模型额度，并要求 Face ID 确认。"
        guard mode == .existing, !selectedTaskID.isEmpty,
              let option = runningOptions.first(where: { $0.id == selectedTaskID }) else { return base }
        let name = option.title.isEmpty ? (option.text.isEmpty ? "未命名任务" : option.text) : option.title
        return base + "\n目标：\(name)（\(selectedTaskID)）"
    }

    private func submit() async {
        guard !working, canSubmit else { return }
        working = true
        errorText = nil
        defer { working = false }
        do {
            let selected = mode == .existing ? runningOptions.first(where: { $0.id == selectedTaskID }) : nil
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let task = try await store.createPriority(
                title: mode == .existing ? (selected.map { $0.title.isEmpty ? String($0.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) : $0.title } ?? "") : (trimmedTitle.isEmpty ? String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) : trimmedTitle),
                text: mode == .newTask ? text : (selected.map { $0.text.isEmpty ? $0.title : $0.text } ?? ""),
                existingTaskId: mode == .existing ? selectedTaskID : nil
            )
            if let task {
                created = task
                await store.loadPriority()
            } else {
                creationUnconfirmed = true
                errorText = "创建结果未确认，请先刷新对账，不要重复提交"
            }
        } catch {
            creationUnconfirmed = true
            let raw = AppStore.apiError(error).message.trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = "创建结果未能确认：\(raw.isEmpty ? "未知错误" : raw)。请先刷新对账，不要重复提交"
        }
    }
}

struct RunningTaskOption: Identifiable {
    let id: String
    let title: String
    let text: String
}

// MARK: - 进度 / 分配 / 取消

struct PriorityProgressView: View {
    @EnvironmentObject private var store: AppStore
    @State private var current: PriorityTask
    @State private var showCancelConfirm = false
    @State private var working = false
    @State private var errorText: String?
    @State private var cancelSubmitted = false
    @State private var statusUnknown = false
    let onDone: () -> Void

    init(task: PriorityTask, onDone: @escaping () -> Void = {}) {
        _current = State(initialValue: task)
        self.onDone = onDone
    }

    var body: some View {
        V22Page(title: "最高优先级", subtitle: current.title ?? current.text) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack {
                        Text(statusText)
                            .font(Typo.moduleTitle)
                            .foregroundStyle(Palette.text)
                        Spacer()
                        TagChip(text: current.taskId?.isEmpty == false ? (current.taskId ?? "无 id") : "无 id", color: Palette.dim)
                    }
                    if let ts = current.createdTs, ts > 0 { Text("创建 \(Fmt.ago(ts))").font(Typo.auxText).foregroundStyle(Palette.dim) }
                    if !current.progress.isUnknown {
                        Text("整体进度 \(current.progress.display)").font(Typo.mono(14, .semibold)).foregroundStyle(Palette.accent)
                    }
                    if let result = current.result, !result.isEmpty {
                        Text(result).font(Typo.bodyText).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let errorText {
                V22WriteError(text: errorText)
            } else if let err = store.priority.error {
                let raw = String(describing: err).trimmingCharacters(in: .whitespacesAndNewlines)
                V22WriteError(text: "进度刷新失败：\(raw.isEmpty ? "未知错误" : raw)。显示上次内容")
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "分配表 · 额度快照 \(quotaSnapshotText)", symbol: "person.2.badge.gearshape")
                    if !current.quotaBefore.isEmpty {
                        Text(current.quotaBefore.keys.sorted().map { key in "\(key) \(current.quotaBefore[key].map { value in value.isUnknown ? "—" : value.display } ?? "—")" }.joined(separator: " · "))
                            .font(Typo.mono(11))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if current.allocation.isEmpty {
                        if store.priority.error != nil && store.priority.value != nil {
                            ATEmptyState(symbol: "person.2", message: "任务分工数据已过期，显示上次内容")
                        } else if statusUnknown || statusText == "状态未知" {
                            ATEmptyState(symbol: "person.2", message: "任务分工状态未知，显示上次内容")
                        } else {
                            ATEmptyState(symbol: "person.2", message: "还没有任务分工")
                        }
                    } else {
                        ForEach(current.allocation) { a in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(a.member ?? "—").font(Typo.auxText).foregroundStyle(Palette.text)
                                    TagChip(text: a.model ?? "模型未知", color: Palette.accent)
                                    TagChip(text: a.provider ?? "平台未知", color: Palette.blue)
                                    Spacer()
                                    Text(progressText(a)).font(Typo.ui(12, .medium)).monospacedDigit().foregroundStyle(Palette.dim)
                                }
                                Text(a.subtask ?? "子任务未下发")
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                Text("为什么：\(a.reason ?? "未下发")")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !a.quota.isEmpty {
                                    Text("额度快照：" + a.quota.keys.sorted().map { key in "\(key) \(a.quota[key].map { value in value.isUnknown ? "—" : value.display } ?? "—")" }.joined(separator: " · "))
                                        .font(Typo.mono(11))
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, Space.xs)
                            .accessibilityElement(children: .combine)
                            if a.id != current.allocation.last?.id { Divider().overlay(Palette.stroke) }
                        }
                    }
                }
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "每人进度", symbol: "chart.bar.fill")
                    ForEach(current.allocation) { a in
                        let state = current.members[a.member ?? ""]
                        VStack(alignment: .leading, spacing: Space.xs) {
                            HStack {
                                Text(a.member ?? "—").font(Typo.bodyText).foregroundStyle(Palette.text)
                                Spacer()
                                Text(progressText(a)).font(Typo.mono(11, .medium)).foregroundStyle(Palette.dim)
                            }
                            if let reply = state?.reply, !reply.isEmpty {
                                Text(reply)
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.text.opacity(0.88))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let doneTs = state?.doneTs, doneTs > 0 {
                                Text("回报 \(Fmt.ago(doneTs))")
                                    .font(Typo.mono(11))
                                    .foregroundStyle(Palette.dim)
                            }
                        }
                        .padding(.vertical, Space.xxs)
                        .accessibilityElement(children: .combine)
                    }
                    if current.allocation.isEmpty {
                        if store.priority.error != nil && store.priority.value != nil {
                            ATEmptyState(symbol: "clock", message: "进度数据已过期，显示上次内容")
                        } else if statusUnknown || statusText == "状态未知" {
                            ATEmptyState(symbol: "clock", message: "进度状态未知，显示上次内容")
                        } else {
                            ATEmptyState(symbol: "clock", message: "还没有人回报进度")
                        }
                    }
                }
            }

            if !current.paused.isEmpty || !current.resumed.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ATSectionHeader(title: "暂停 / 恢复清单", symbol: "pause.circle")
                        ForEach(current.paused) { p in
                            Text("暂停 · \(p.display)").font(Typo.mono(11)).foregroundStyle(Palette.warn)
                        }
                        ForEach(current.resumed) { r in
                            Text("恢复 · \(r.display)").font(Typo.mono(11)).foregroundStyle(Palette.ok)
                        }
                    }
                }
            }

            if current.quotaReportKnown != true || current.quotaReportPresent != false || !current.quotaBefore.isEmpty || !current.quotaReport.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ATSectionHeader(title: "额度消耗报告", symbol: "gauge.with.dots.needle.50percent")
                        if current.quotaReport.isEmpty {
                            ForEach(current.quotaBefore.keys.sorted(), id: \.self) { k in
                                HStack {
                                    Text(k).font(Typo.mono(11)).foregroundStyle(Palette.text)
                                    Spacer()
                                    Text("开始前 \(current.quotaBefore[k].map { value in value.isUnknown ? "—" : value.display } ?? "—")")
                                        .font(Typo.mono(11)).foregroundStyle(Palette.dim)
                                }
                            }
                            Text((store.priority.error != nil && store.priority.value != nil)
                                ? "额度消耗报告数据已过期，显示上次内容。"
                                : current.quotaReportKnown != true
                                    ? "额度消耗报告状态未知，暂不展示消耗差值。"
                                    : (current.quotaReportPresent == true
                                    ? (current.quotaBefore.isEmpty
                                        ? "报告已生成，但明细未下发；开始前快照数据也未下发。"
                                        : "报告已生成，但明细未下发；当前只有开始前快照。")
                                    : (current.quotaReportPresent == false
                                        ? (store.priority.error != nil && store.priority.value != nil
                                            ? "额度消耗报告数据已过期，显示上次内容。"
                                            : (statusText == "状态未知"
                                                ? "额度消耗报告状态未知，暂不展示消耗差值。"
                                                : (current.isRunning || ["queued", "queued_due_to_load"].contains((current.status ?? "").lowercased())
                                                    ? "结束后会补上消耗差值；当前只有开始前快照。"
                                                    : "还没有消耗差值；当前只有开始前快照。")))
                                        : "额度消耗报告状态未知，暂不展示消耗差值。")))
                                .font(Typo.mono(11)).foregroundStyle(Palette.dim)
                        } else if current.quotaReportKnown != true && !(store.priority.error != nil && store.priority.value != nil) {
                            Text("额度消耗报告状态未知，暂不展示消耗差值。")
                                .font(Typo.mono(11)).foregroundStyle(Palette.dim)
                        } else {
                            if store.priority.error != nil && store.priority.value != nil {
                                Text("额度消耗报告数据已过期，显示上次内容。")
                                    .font(Typo.mono(11)).foregroundStyle(Palette.dim)
                            }
                            ForEach(current.quotaReport) { q in
                                HStack {
                                    Text(q.key).font(Typo.mono(11)).foregroundStyle(Palette.text)
                                    Spacer()
                                    Text("\(q.before.isUnknown ? "—" : q.before.display) → \(q.after.isUnknown ? "—" : q.after.display) · Δ\(q.delta.isUnknown ? "—" : q.delta.display)")
                                        .font(Typo.mono(11)).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                }
            }

            if store.priority.error == nil && !statusUnknown && statusText != "状态未知",
               (current.isRunning || ["queued", "queued_due_to_load"].contains((current.status ?? "").lowercased())) {
                Button {
                    showCancelConfirm = true
                } label: {
                    Label(cancelSubmitted ? "取消已提交，等待确认…" : (working ? "取消中…" : "取消最高优先级"), systemImage: "xmark.octagon.fill")
                        .font(Typo.bodyText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .tint(Palette.danger)
                .disabled(working || cancelSubmitted)
                .accessibilityHint("会停止集中加速并恢复被暂停任务")
            } else if store.priority.error == nil && !statusUnknown && statusText != "状态未知" {
                Button("完成") { onDone() }
                    .font(Typo.ui(15, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(LuxuryButtonStyle())
            }
        }
        .task(id: "\(current.id)-\(superAppTabActive)") {
            guard superAppTabActive else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                await store.loadPriority()
                if let err = store.priority.error {
                    statusUnknown = true
                    let raw = String(describing: err).trimmingCharacters(in: .whitespacesAndNewlines)
                    errorText = "进度刷新失败：\(raw.isEmpty ? "未知错误" : raw)。显示上次内容"
                    continue
                }
                guard let updated = store.priority.value?.tasks.first(where: { $0.id == current.id }) else {
                    statusUnknown = true
                    errorText = "未找到该任务，当前状态未知，显示上次内容，请刷新核实。"
                    continue
                }
                if statusUnknown { errorText = nil }
                statusUnknown = false
                current = updated
                let statusRaw = (current.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let statusLower = statusRaw.lowercased()
                if !current.isRunning, !statusRaw.isEmpty,
                   !["queued", "queued_due_to_load"].contains(statusLower),
                   !["unknown", "未知"].contains(statusLower) { break }
            }
        }
        .alert("取消最高优先级？", isPresented: $showCancelConfirm) {
            Button("继续执行", role: .cancel) {}
            Button("取消任务", role: .destructive) { Task { await cancel() } }
        } message: {
            Text("会停止集中加速并恢复被暂停任务；取消动作写入审计。")
        }
    }

    @Environment(\.superAppTabActive) private var superAppTabActive

    private var statusText: String {
        let oldData = store.priority.error != nil && store.priority.value != nil
        if !oldData && (statusUnknown || store.priority.error != nil) { return "状态未知" }
        let raw = (current.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let base: String
        switch raw.lowercased() {
        case "running", "in_progress": base = "集中加速中"
        case "queued", "queued_due_to_load": base = "排队中"
        case "failed", "error": base = "失败"
        case "completed": base = "已完成"
        case "cancelled", "canceled": base = "已取消"
        default:
            if raw.isEmpty || raw.lowercased() == "unknown" || raw == "未知" {
                return oldData ? "状态未知（旧数据）" : "状态未知"
            }
            base = raw
        }
        return oldData ? "\(base)（旧数据）" : base
    }

    private var quotaSnapshotText: String {
        guard let ts = current.quotaSnapshotTs, ts > 0 else {
            return current.quotaBefore.isEmpty ? "未下发" : "时间未下发"
        }
        return Fmt.clock(ts)
    }

    private func progressText(_ a: PriorityAllocation) -> String {
        if let raw = current.members[a.member ?? ""]?.status {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { return memberStatusText(s) }
        }
        if let raw = a.status {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { return memberStatusText(s) }
        }
        if !a.progress.isUnknown { return a.progress.display }
        if statusUnknown || store.priority.error != nil || statusText == "状态未知" { return "未知" }
        return current.isRunning ? "进行中 · 未上报" : "未上报"
    }

    private func memberStatusText(_ raw: String) -> String {
        switch raw.lowercased() {
        case "replied", "completed", "done": return "已回复"
        case "queued": return "已排队"
        case "dispatched": return "已派发"
        case "working", "running": return "进行中"
        case "failed", "error": return "失败"
        case "blocked": return "阻塞"
        case "unknown", "未知": return "未知"
        default: return raw
        }
    }

    private func cancel() async {
        guard !working, !cancelSubmitted else { return }
        working = true; errorText = nil
        defer { working = false }
        do {
            _ = try await store.cancelPriority(current)
            cancelSubmitted = true
            await store.loadPriority()
            if let err = store.priority.error {
                statusUnknown = true
                let raw = String(describing: err).trimmingCharacters(in: .whitespacesAndNewlines)
                errorText = "取消已提交，但状态没刷新出来：\(raw.isEmpty ? "未知错误" : raw)。显示上次内容"
                return
            }
            if let updated = store.priority.value?.tasks.first(where: { task in task.id == current.id }) {
                current = updated
                statusUnknown = false
                errorText = nil
            } else {
                statusUnknown = true
                errorText = "未找到该任务，当前状态未知，显示上次内容，请刷新核实。"
            }
        } catch {
            let raw = AppStore.apiError(error).message.trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = raw.isEmpty ? "取消失败，请稍后重试" : raw
        }
    }
}
