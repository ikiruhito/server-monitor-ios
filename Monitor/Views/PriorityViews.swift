import SwiftUI

// MARK: - 最高优先级入口

struct PriorityEntryButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 15, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("最高优先级")
                        .font(Typo.ui(15, .semibold))
                    Text("全员 + 全可用额度集中做一件事")
                        .font(Typo.mono(9))
                        .opacity(0.82)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Palette.bg)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(colors: [Palette.amber, Palette.red], startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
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
            GlassPanel(tint: task.isRunning ? Palette.amber : Palette.dim) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(task.isRunning ? Palette.amber : Palette.dim)
                        Text(task.title?.isEmpty == false ? (task.title ?? "") : "最高优先级任务")
                            .font(Typo.ui(13, .semibold))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                        Spacer()
                        TagChip(text: statusText, color: task.isRunning ? Palette.amber : Palette.dim)
                    }
                    Text(statusText == "排队中" ? "排队中 · 点开看分配表与每人进度" : (task.isRunning ? "集中加速中 · 点开看分配表与每人进度" : (statusText == "已完成" || statusText == "已取消" ? "任务已结束 · 点开看额度消耗与恢复清单" : "当前状态 \(statusText) · 点开看分配表与每人进度")))
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                    if !task.allocation.isEmpty {
                        Text(task.allocation.map { "\($0.member ?? "?")/\($0.model ?? "模型未知")" }.joined(separator: " · "))
                            .font(Typo.mono(8.8))
                            .foregroundStyle(Palette.dim.opacity(0.9))
                            .lineLimit(2)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var statusText: String {
        switch (task.status ?? "").lowercased() {
        case "running", "in_progress": return "进行中"
        case "queued": return "排队中"
        case "completed": return "已完成"
        case "cancelled", "canceled": return "已取消"
        default: return task.status ?? "未知"
        }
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
        var latestStatus: [String: String] = [:]
        var firstContent: [String: (title: String, summary: String)] = [:]
        for event in (store.company.value?.events ?? []) {
            guard let id = event.taskId, !id.isEmpty else { continue }
            let normalizedStatus = (event.status ?? "").lowercased()
            if !normalizedStatus.isEmpty { latestStatus[id] = normalizedStatus }
            if firstContent[id] == nil {
                firstContent[id] = (title: event.title ?? "", summary: event.summary ?? "")
            }
        }
        return latestStatus.compactMap { entry -> RunningTaskOption? in
            guard ["in_progress", "working", "running", "started"].contains(entry.value),
                  let content = firstContent[entry.key] else { return nil }
            return RunningTaskOption(id: entry.key, title: content.title, text: content.summary)
        }.sorted { $0.id < $1.id }
    }

    var body: some View {
        let options = runningOptions
        let canSubmitNow = mode == .newTask
            ? !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            : (!selectedTaskID.isEmpty && options.contains { $0.id == selectedTaskID })
        NavigationStack {
            Group {
                if let created {
                    PriorityProgressView(task: created) { dismiss() }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Picker("用法", selection: modeBinding) {
                                ForEach(Mode.allCases) { m in Text(m.rawValue).tag(m) }
                            }
                            .pickerStyle(.segmented)

                            if mode == .newTask {
                                GlassPanel {
                                    VStack(alignment: .leading, spacing: 8) {
                                        SectionHeader(title: "直接发任务", symbol: "square.and.pencil")
                                        LuxuryTextField("标题（可选）", text: $title)
                                        LuxuryTextEditor("输入任务内容…", text: $text, minHeight: 110)
                                    }
                                }
                            } else {
                                GlassPanel {
                                    VStack(alignment: .leading, spacing: 8) {
                                        SectionHeader(title: "提升已有任务", trailing: "\(options.count) 个进行中", symbol: "arrow.up.forward.circle")
                                        if options.isEmpty && store.company.value == nil {
                                            Text("进行中任务加载中或加载失败；可切回「新任务」直接输入。")
                                                .font(Typo.mono(10))
                                                .foregroundStyle(Palette.dim)
                                        } else if options.isEmpty {
                                            Text("后端没有进行中任务；可切回「新任务」直接输入。")
                                                .font(Typo.mono(10))
                                                .foregroundStyle(Palette.dim)
                                        } else {
                                            ForEach(options) { task in
                                                Button {
                                                    selectedTaskID = task.id
                                                } label: {
                                                    HStack(spacing: 7) {
                                                        Image(systemName: selectedTaskID == task.id ? "checkmark.circle.fill" : "circle")
                                                            .foregroundStyle(selectedTaskID == task.id ? Palette.cyan : Palette.dim)
                                                        VStack(alignment: .leading, spacing: 2) {
                                                            Text(task.title.isEmpty ? (task.text.isEmpty ? "未命名任务" : task.text) : task.title)
                                                                .font(Typo.ui(11.5, .medium))
                                                                .foregroundStyle(Palette.text)
                                                                .lineLimit(2)
                                                            Text(task.id)
                                                                .font(Typo.mono(8.5))
                                                                .foregroundStyle(Palette.dim)
                                                        }
                                                        Spacer()
                                                    }
                                                    .padding(.vertical, 5)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                            }

                            GlassPanel {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("Seraphine Veyr 先读额度，再自动分配模型；app 不让你手选模型。")
                                        .font(Typo.mono(9.5))
                                        .foregroundStyle(Palette.dim)
                                    Text("提交会暂停非必要任务、调动全员与可用额度；DeepTutor 保底不中断。完成后自动恢复并显示消耗报告。")
                                        .font(Typo.mono(9.5))
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            if let errorText { V22WriteError(text: errorText) }

                            Button {
                                showConfirm = true
                            } label: {
                                HStack(spacing: 7) {
                                    if working { ProgressView().controlSize(.small).tint(Palette.bg) }
                                    else { Image(systemName: "bolt.fill") }
                                    Text(working ? "启动中…" : "确认并启动最高优先级")
                                        .font(Typo.ui(13, .semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Palette.amber, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(Palette.bg)
                            }
                            .disabled(working || !canSubmitNow)
                            .opacity(canSubmitNow ? 1 : 0.5)
                        }
                        .padding(16)
                    }
                    .background(Palette.bg.ignoresSafeArea())
                }
            }
            .navigationTitle(created == nil ? "最高优先级" : "任务进度")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundStyle(Palette.cyan).disabled(working)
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
            }
            else { errorText = "后端未返回任务详情" }
        } catch {
            errorText = AppStore.apiError(error).message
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
    let onDone: () -> Void

    init(task: PriorityTask, onDone: @escaping () -> Void = {}) {
        _current = State(initialValue: task)
        self.onDone = onDone
    }

    var body: some View {
        V22Page(title: "最高优先级", subtitle: current.title ?? current.text) {
            GlassPanel(tint: current.isRunning ? Palette.amber : Palette.dim) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(statusText)
                            .font(Typo.ui(14, .semibold))
                            .foregroundStyle(Palette.text)
                        Spacer()
                        TagChip(text: current.taskId ?? "无 id", color: Palette.dim)
                    }
                    if let ts = current.createdTs { Text("创建 \(Fmt.ago(ts))").font(Typo.mono(9)).foregroundStyle(Palette.dim) }
                    if !current.progress.isUnknown {
                        Text("整体进度 \(current.progress.display)").font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                    }
                    if let result = current.result, !result.isEmpty {
                        Text(result).font(Typo.ui(12)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let errorText { V22WriteError(text: errorText) }

            GlassPanel {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "分配表", trailing: "额度快照 \(quotaSnapshotText)", symbol: "person.2.badge.gearshape")
                    if !current.quotaBefore.isEmpty {
                        Text(current.quotaBefore.keys.sorted().map { "\($0) \(current.quotaBefore[$0]?.display ?? "—")" }.joined(separator: " · "))
                            .font(Typo.mono(8.5))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if current.allocation.isEmpty {
                        Text("后端未返回分配表。").font(Typo.mono(10)).foregroundStyle(Palette.dim)
                    } else {
                        ForEach(current.allocation) { a in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(a.member ?? "—").font(Typo.ui(11.5, .semibold)).foregroundStyle(Palette.text)
                                    TagChip(text: a.model ?? "模型未知", color: Palette.cyan)
                                    TagChip(text: a.provider ?? "平台未知", color: Palette.blue)
                                    Spacer()
                                    Text(progressText(a)).font(Typo.mono(9)).foregroundStyle(Palette.dim)
                                }
                                Text(a.subtask ?? "子任务未下发")
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(Palette.text.opacity(0.88))
                                Text("为什么：\(a.reason ?? "未下发")")
                                    .font(Typo.mono(9))
                                    .foregroundStyle(Palette.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !a.quota.isEmpty {
                                    Text("额度快照：" + a.quota.keys.sorted().map { "\($0) \(a.quota[$0]?.display ?? "—")" }.joined(separator: " · "))
                                        .font(Typo.mono(8.8))
                                        .foregroundStyle(Palette.dim.opacity(0.9))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, 4)
                            if a.id != current.allocation.last?.id { Divider().overlay(Palette.stroke) }
                        }
                    }
                }
            }

            GlassPanel {
                VStack(alignment: .leading, spacing: 7) {
                    SectionHeader(title: "每人进度", symbol: "chart.bar.fill")
                    ForEach(current.allocation) { a in
                        let state = current.members[a.member ?? ""]
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(a.member ?? "—").font(Typo.mono(10)).foregroundStyle(Palette.text)
                                Spacer()
                                Text(progressText(a)).font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                            }
                            if let reply = state?.reply, !reply.isEmpty {
                                Text(reply)
                                    .font(Typo.ui(10.5))
                                    .foregroundStyle(Palette.text.opacity(0.88))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let doneTs = state?.doneTs, doneTs > 0 {
                                Text("回报 \(Fmt.ago(doneTs))")
                                    .font(Typo.mono(8.5))
                                    .foregroundStyle(Palette.dim)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    if current.allocation.isEmpty {
                        Text("进度未上报；不伪造百分比。").font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                    }
                }
            }

            if !current.paused.isEmpty || !current.resumed.isEmpty {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeader(title: "暂停 / 恢复清单", symbol: "pause.circle")
                        ForEach(current.paused) { p in
                            Text("暂停 · \(p.display)").font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                        }
                        ForEach(current.resumed) { r in
                            Text("恢复 · \(r.display)").font(Typo.mono(9.5)).foregroundStyle(Palette.green)
                        }
                    }
                }
            }

            if !current.quotaBefore.isEmpty || !current.quotaReport.isEmpty {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeader(title: "额度消耗报告", symbol: "gauge.with.dots.needle.50percent")
                        if current.quotaReport.isEmpty {
                            ForEach(current.quotaBefore.keys.sorted(), id: \.self) { k in
                                HStack {
                                    Text(k).font(Typo.mono(9.5)).foregroundStyle(Palette.text)
                                    Spacer()
                                    Text("开始前 \(current.quotaBefore[k]?.display ?? "—")")
                                        .font(Typo.mono(9)).foregroundStyle(Palette.dim)
                                }
                            }
                            Text(current.isRunning || (current.status ?? "").lowercased() == "queued" ? "完成/取消后后端会补消耗差值；当前只有开始前快照。" : "后端未返回消耗差值；当前只有开始前快照。")
                                .font(Typo.mono(9)).foregroundStyle(Palette.dim)
                        } else {
                            ForEach(current.quotaReport) { q in
                                HStack {
                                    Text(q.key).font(Typo.mono(9.5)).foregroundStyle(Palette.text)
                                    Spacer()
                                    Text("\(q.before.display) → \(q.after.display) · Δ\(q.delta.display)")
                                        .font(Typo.mono(9)).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                }
            }

            if current.isRunning || (current.status ?? "").lowercased() == "queued" {
                Button {
                    showCancelConfirm = true
                } label: {
                    Label(working ? "取消中…" : "取消最高优先级", systemImage: "xmark.octagon.fill")
                        .font(Typo.ui(12.5, .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .tint(Palette.red)
                .disabled(working)
            } else {
                Button("完成") { onDone() }
                    .font(Typo.ui(12.5, .semibold))
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Palette.cyan)
            }
        }
        .task(id: "\(current.id)-\(superAppTabActive)") {
            guard superAppTabActive else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                await store.loadPriority()
                if let updated = store.priority.value?.tasks.first(where: { $0.id == current.id }) {
                    current = updated
                }
                if !current.isRunning && (current.status ?? "").lowercased() != "queued" { break }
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
        switch (current.status ?? "").lowercased() {
        case "running", "in_progress": return "集中加速中"
        case "queued": return "排队中"
        case "completed": return "已完成"
        case "cancelled", "canceled": return "已取消"
        default: return current.status ?? "未知"
        }
    }

    private var quotaSnapshotText: String {
        guard let ts = current.quotaSnapshotTs else { return "未下发" }
        return Fmt.clock(ts)
    }

    private func progressText(_ a: PriorityAllocation) -> String {
        if let s = current.members[a.member ?? ""]?.status, !s.isEmpty { return memberStatusText(s) }
        if let s = a.status, !s.isEmpty { return memberStatusText(s) }
        if !a.progress.isUnknown { return a.progress.display }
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
        default: return raw
        }
    }

    private func cancel() async {
        guard !working else { return }
        working = true; errorText = nil
        defer { working = false }
        do {
            _ = try await store.cancelPriority(current)
            await store.loadPriority()
            if let err = store.priority.error {
                errorText = "取消已提交，但状态回读失败：\(err)"
                return
            }
            if let updated = store.priority.value?.tasks.first(where: { $0.id == current.id }) { current = updated }
        } catch { errorText = AppStore.apiError(error).message }
    }
}
