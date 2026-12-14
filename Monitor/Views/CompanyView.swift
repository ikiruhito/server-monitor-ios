import SwiftUI

// MARK: - 公司栏：Selene / Luna 只读汇总

struct CompanyView: View {
    @EnvironmentObject private var store: AppStore

    private var company: CompanyResponse? { store.company.value }

    private var employees: [Employee] {
        // 固定顺序：Selene（产品经理）在前，Luna（工程师）在后，其余按后端顺序补上。
        let order = ["Selene", "Luna"]
        let known = order.compactMap { name in
            company?.employees.first { $0.name == name }
        }
        let rest = (company?.employees ?? []).filter { !order.contains($0.name ?? "") }
        return known + rest
    }

    private var cleanupEvents: [CompanyEvent] {
        (company?.events ?? []).filter { $0.isCleanup }.sorted { ($0.ts ?? 0) > ($1.ts ?? 0) }
    }

    var body: some View {
        ScreenScaffold(title: "公司") {
            await store.loadCompany()
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                FreshnessBanner(company: company, error: store.company.error)
                CompanySummaryCard(summary: company?.summary, available: company?.available)

                if let err = store.company.error, employees.isEmpty {
                    GlassPanel { ErrorStateView(error: err) { Task { await store.loadCompany() } } }
                }

                if employees.isEmpty && store.company.isLoading {
                    GlassPanel { LoadingRow(text: "读取员工活动…") }
                }

                ForEach(employees) { employee in
                    EmployeeCard(employee: employee)
                }

                ForEach(cleanupEvents) { ev in
                    CleanupEventCard(event: ev)
                }

                if !(company?.unknown.isEmpty ?? true) {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader(title: "数据缺口", symbol: "questionmark.circle")
                            ForEach(company?.unknown ?? [], id: \.self) { u in
                                Text("· \(u)")
                                    .font(Typo.mono(10.5))
                                    .foregroundStyle(Palette.amber.opacity(0.9))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text("读不到的项标 unknown，不推测。")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }

                PrivacyNote()
            }
        }
    }
}

// MARK: 新鲜度（T05/A06）

struct FreshnessBanner: View {
    let company: CompanyResponse?
    let error: APIError?

    private var age: Int? { company?.ageSeconds }
    private var stale: Bool { company?.isStale ?? false }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: stale ? "exclamationmark.triangle.fill" : "clock.arrow.circlepath")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(stale ? Palette.amber : Palette.green)

            VStack(alignment: .leading, spacing: 3) {
                if let err = error, company == nil {
                    Text(err.message)
                        .font(Typo.ui(12.5, .semibold))
                        .foregroundStyle(Palette.text)
                    Text(err.hint)
                        .font(Typo.ui(11))
                        .foregroundStyle(Palette.dim)
                } else {
                    HStack(spacing: 6) {
                        Text(dataLine)
                            .font(Typo.mono(11.5, .medium))
                            .foregroundStyle(Palette.text)
                        if stale {
                            Text("数据已过期")
                                .font(Typo.mono(9.5, .semibold))
                                .foregroundStyle(Palette.amber)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Palette.amber.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(subLine)
                        .font(Typo.mono(9.5))
                        .foregroundStyle(stale ? Palette.amber.opacity(0.9) : Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (stale ? Palette.amber : Palette.green).opacity(0.07),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder((stale ? Palette.amber : Palette.green).opacity(0.22), lineWidth: 0.8)
        )
    }

    private var dataLine: String {
        guard let gen = company?.generatedTs else { return "尚未取到公司数据" }
        return "数据截至 \(Fmt.clock(gen)) · 30s 刷新"
    }

    private var subLine: String {
        var parts: [String] = []
        if let age { parts.append("数据年龄 \(age)s") }
        if let reason = company?.staleReason, !reason.isEmpty {
            parts.append(reason)
        } else if let src = company?.sources {
            let list = src.readableList
            parts.append("来源：" + (list.isEmpty ? "unknown" : list.joined(separator: "+")))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: 汇总（口径明确，不与员工卡混用）

struct CompanySummaryCard: View {
    let summary: CompanySummary?
    let available: Bool?

    var body: some View {
        GlassPanel(tint: Palette.purple) {
            VStack(alignment: .leading, spacing: 11) {
                SectionHeader(
                    title: "全公司口径",
                    trailing: available == true ? "ccam 在线" : "ccam 不可读",
                    trailingColor: available == true ? Palette.green : Palette.amber,
                    symbol: "building.2.fill"
                )
                HStack(spacing: 0) {
                    StatCell(title: "总会话", value: summary?.totalSessions.display ?? "—", accent: Palette.purple)
                    StatCell(title: "活跃", value: summary?.activeSessions.display ?? "—", accent: Palette.green)
                    StatCell(title: "今日事件", value: summary?.eventsToday.display ?? "—", accent: Palette.cyan)
                }
                if let byStatus = summary?.agentsByStatus, !byStatus.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(byStatus.sorted { $0.key < $1.key }, id: \.key) { pair in
                            TagChip(text: "\(pair.key) \(pair.value.display)", color: StatusPalette.color(for: pair.key))
                        }
                    }
                }
                Text(summary?.scope ?? "数字来自 ccam 全局统计，含非 Selene/Luna 的会话；员工卡只看两人。")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: 员工卡

struct EmployeeCard: View {
    let employee: Employee

    private var accent: Color {
        switch employee.name {
        case "Selene": return Palette.purple
        case "Luna": return Palette.cyan
        default: return Palette.blue
        }
    }

    private var statusRaw: String {
        employee.status ?? "unknown"
    }

    private var lastActivityTs: Int64? {
        employee.lastActivityTs.int.map(Int64.init)
    }

    var body: some View {
        GlassPanel(tint: accent, padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(accent.opacity(0.14))
                            .frame(width: 38, height: 38)
                        Circle()
                            .strokeBorder(accent.opacity(0.35), lineWidth: 1)
                            .frame(width: 38, height: 38)
                        Text(String((employee.name ?? "?").prefix(1)))
                            .font(Typo.mono(16, .semibold))
                            .foregroundStyle(accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(employee.name ?? "—")
                            .font(Typo.ui(15, .semibold))
                            .foregroundStyle(Palette.text)
                        Text(employee.role ?? "—")
                            .font(Typo.mono(10))
                            .foregroundStyle(Palette.dim)
                    }
                    Spacer()
                    HStack(spacing: 5) {
                        StatusDot(status: statusRaw, size: 7, pulse: statusRaw == "working")
                        Text(StatusPalette.label(for: statusRaw))
                            .font(Typo.mono(10.5, .medium))
                            .foregroundStyle(StatusPalette.color(for: statusRaw))
                    }
                }

                // 状态判定口径（V11-02）：让人能看出「刚结束 / 已完成 / 空闲」的依据，
                // 而不是猜。后端没给就不占位。
                if let reason = employee.statusReason, !reason.isEmpty {
                    Text(reason)
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim.opacity(0.8))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 0) {
                    StatCell(title: "活跃会话", value: employee.activeSessions.display, accent: accent)
                    StatCell(title: "会话总数", value: employee.sessionsSeen.display, accent: Palette.text)
                    StatCell(title: "最近活动", value: Fmt.ago(lastActivityTs), accent: Palette.text)
                }
                HStack(spacing: 5) {
                    Text(lastActivityLine)
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim.opacity(0.85))
                    Spacer(minLength: 2)
                    if let src = employee.lastActivitySource, !src.isEmpty {
                        TagChip(text: sourceLabel(src), color: Palette.dim)
                    }
                }

                IdeaBlock(idea: employee.idea, accent: accent)

                if let task = employee.task, !task.isEmpty, task != "unknown" {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text("当前任务")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                            if let src = employee.taskSource, src.hasPrefix("event:") {
                                TagChip(text: "事件账本", color: Palette.blue)
                            }
                        }
                        Text(task)
                            .font(Typo.mono(10.5))
                            .foregroundStyle(Palette.text.opacity(0.9))
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.bgRaised.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                if !employee.outputs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Text("产出")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                            Spacer(minLength: 2)
                            Text("显示 \(employee.outputs.count)/\(employee.outputsTotal.display)")
                                .font(Typo.mono(9))
                                .foregroundStyle(Palette.dim.opacity(0.8))
                        }
                        ForEach(employee.outputs) { out in
                            OutputRow(output: out, accent: accent)
                        }
                    }
                }
            }
        }
    }

    private var lastActivityLine: String {
        guard let ts = lastActivityTs else { return "最近活动时间未知" }
        return "\(Fmt.clock(ts)) · \(Fmt.dayTime(ts))"
    }

    private func sourceLabel(_ raw: String) -> String {
        if raw.hasPrefix("ccam") { return "ccam" }
        if raw == "file_mtime" { return "文件" }
        if raw.hasPrefix("company_event") { return "事件" }
        return raw
    }
}

// MARK: 一句话想法（追加需求 B）

struct IdeaBlock: View {
    let idea: EmployeeIdea?
    let accent: Color

    private var isPlaceholder: Bool { idea?.isPlaceholder ?? true }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "quote.bubble.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(accent.opacity(0.9))
                Text("一句话想法")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim)
                Spacer(minLength: 2)
                if let model = idea?.model, !model.isEmpty, !isPlaceholder {
                    Text(model)
                        .font(Typo.mono(8.5))
                        .foregroundStyle(Palette.dim.opacity(0.7))
                }
                if let gen = idea?.generatedTs, !isPlaceholder {
                    Text(Fmt.ago(gen))
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim.opacity(0.8))
                }
            }
            Text(idea?.display ?? "暂无想法")
                .font(Typo.ui(12.5))
                .foregroundStyle(isPlaceholder ? Palette.dim : Palette.text.opacity(0.95))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(isPlaceholder ? 0.04 : 0.09),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(accent.opacity(isPlaceholder ? 0.12 : 0.22), lineWidth: 0.7)
        )
    }
}

// MARK: 产出行

struct OutputRow: View {
    let output: EmployeeOutput
    let accent: Color
    @State private var showDetail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showDetail.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 9))
                        .foregroundStyle(accent.opacity(0.8))
                        .frame(width: 11)
                    Text(output.name ?? "—")
                        .font(Typo.mono(10.5))
                        .foregroundStyle(Palette.text.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if let kind = output.kindLabel, !kind.isEmpty {
                        TagChip(text: kind, color: accent.opacity(0.9))
                    }
                    if let taskId = output.taskId, !taskId.isEmpty {
                        Text(taskId)
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim)
                    }
                    Text(Fmt.bytes(output.sizeBytes))
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                    Text(Fmt.ago(output.mtimeTs))
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                        .frame(width: 58, alignment: .trailing)
                }
            }
            .buttonStyle(.plain)

            if let summary = output.summary, !summary.isEmpty {
                Text(summary)
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 17)
            }

            if showDetail {
                VStack(alignment: .leading, spacing: 2) {
                    Text("路径（只读）")
                        .font(Typo.mono(8.5))
                        .foregroundStyle(Palette.dim.opacity(0.7))
                    Text(output.path ?? "unknown")
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.cyan.opacity(0.85))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if let mtime = output.mtimeTs {
                        Text("mtime \(Fmt.dayTime(mtime)) · \(Fmt.bytes(output.sizeBytes))")
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim)
                    }
                    if let eid = output.eventId, !eid.isEmpty {
                        Text("关联事件 \(eid)")
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim)
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.bgRaised.opacity(0.7),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .padding(.leading, 17)
            }
        }
    }

    private var symbol: String {
        switch (output.kind ?? "").lowercased() {
        case "task": return "checklist"
        case "report": return "doc.text.fill"
        case "accept": return "checkmark.seal.fill"
        case "log": return "text.alignleft"
        case "plan": return "map.fill"
        default: return "doc.text"
        }
    }
}

// MARK: 清理事件卡（补录 / 绕过流程）

struct CleanupEventCard: View {
    let event: CompanyEvent
    @State private var expanded = false

    var body: some View {
        GlassPanel(tint: Palette.amber, padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "trash.slash.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.amber)
                    Text(event.title ?? "磁盘清理")
                        .font(Typo.ui(13.5, .semibold))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if event.processBypass == true {
                        TagChip(text: "绕过流程", color: Palette.red)
                    }
                    if event.backfilled == true {
                        TagChip(text: "补录", color: Palette.amber)
                    }
                }

                HStack(spacing: 0) {
                    StatCell(title: "执行人", value: event.actor ?? "—", accent: Palette.text)
                    StatCell(title: "时间", value: Fmt.clock(event.ts), accent: Palette.text)
                    StatCell(title: "状态", value: StatusPalette.label(for: event.status), accent: Palette.green)
                }

                if let summary = event.summary, !summary.isEmpty {
                    Text(summary)
                        .font(Typo.ui(11.5))
                        .foregroundStyle(Palette.text.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !event.outputs.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("清理项")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                        ForEach(event.outputs, id: \.self) { item in
                            Text("· \(item)")
                                .font(Typo.mono(10))
                                .foregroundStyle(Palette.text.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    Text(expanded ? "收起证据" : "查看证据（\(event.evidence.count) 条）")
                        .font(Typo.mono(10, .medium))
                        .foregroundStyle(Palette.blue)
                }
                .buttonStyle(.plain)

                if expanded {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(event.evidence, id: \.self) { ev in
                            HStack(alignment: .top, spacing: 5) {
                                Text("·").font(Typo.mono(9)).foregroundStyle(Palette.dim)
                                Text(ev)
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(Palette.dim.opacity(0.95))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let reviewer = event.reviewer, !reviewer.isEmpty {
                            Text("复核：\(reviewer)")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.amber.opacity(0.9))
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.bgRaised.opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }
}

struct PrivacyNote: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "eye.slash")
                .font(.system(size: 11))
                .foregroundStyle(Palette.dim)
            Text("只展示谁在跑什么、状态与产出。一句话想法由后端把会话日志尾巴脱敏（Key/token/密码）后总结，app 不读取对话原文。")
                .font(Typo.mono(9.5))
                .foregroundStyle(Palette.dim.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}
