import SwiftUI

// MARK: - 日志 / 告警时间线

struct LogsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var filter: LogSource = .all

    private var allItems: [LogItem] { store.logs.value?.items ?? [] }

    private var items: [LogItem] {
        switch filter {
        case .all: return allItems
        case .alerts: return allItems.filter { $0.isAlert }
        case .company: return allItems.filter { $0.isCompany }
        case .cleanup: return allItems.filter { $0.isCleanup }
        case .system: return allItems.filter { !$0.isAlert && !$0.isCompany }
        }
    }

    private var activeAlerts: [AlertStateRow] {
        (store.summary.value?.alerts?.active ?? []).filter { ($0.state ?? "") == "triggered" }
    }

    /// 同刻 alert+event 已被后端合成一条，这里把合并条数标出来，避免「怎么少了两条」的疑问。
    private var dedupeNote: String {
        guard let d = store.logs.value?.deduped.int, d > 0 else { return "" }
        return " · 已合并 \(d) 条同刻通知"
    }

    var body: some View {
        ScreenScaffold(title: "日志") {
            await store.loadLogs()
            await store.refreshAll()
            store.markLogsRead()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                if !activeAlerts.isEmpty {
                    ActiveAlertsCard(alerts: activeAlerts)
                }

                HStack(spacing: 6) {
                    Picker("筛选", selection: $filter) {
                        ForEach(LogSource.allCases) { f in
                            Text(f.title).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                GlassPanel(padding: 12) {
                    if let err = store.logs.error, allItems.isEmpty {
                        ErrorStateView(error: err) {
                            Task { await store.loadLogs() }
                        }
                    } else if allItems.isEmpty {
                        if store.logs.isLoading || !store.logs.hasLoadedOnce {
                            LoadingRow(text: "读取时间线…")
                        } else {
                            EmptyStateView(
                                symbol: "text.line.last.and.arrowtriangle.forward",
                                title: "没有日志",
                                detail: "后端还没有告警或事件。异常发生时这里会出现成对的触发/恢复记录。",
                                actionTitle: "刷新",
                                action: { Task { await store.loadLogs() } }
                            )
                        }
                    } else if items.isEmpty {
                        EmptyStateView(symbol: "line.3.horizontal.decrease", title: "该筛选下没有记录")
                    } else {
                        TimelineList(items: items)
                    }
                }

                if let gen = store.logs.value?.generatedTs {
                    HStack {
                        Text("共 \(allItems.count) 条 · 更新于 \(Fmt.clock(gen))" + dedupeNote)
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim.opacity(0.8))
                        Spacer()
                        if store.unreadLogCount == 0 {
                            Text("已读")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.green.opacity(0.8))
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
        .onAppear { store.markLogsRead() }
        .onChange(of: store.logs.value?.count) { _, _ in
            store.markLogsRead()
        }
    }
}

// MARK: 活动中的告警

struct ActiveAlertsCard: View {
    let alerts: [AlertStateRow]

    var body: some View {
        GlassPanel(tint: Palette.red) {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeader(
                    title: "活动中的告警",
                    trailing: "\(alerts.count) 条未恢复",
                    trailingColor: Palette.red,
                    symbol: "exclamationmark.octagon.fill"
                )
                ForEach(alerts) { a in
                    HStack(alignment: .top, spacing: 8) {
                        StatusDot(status: a.severity ?? "critical", size: 7, pulse: true)
                            .padding(.top, 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title ?? a.message ?? a.alertKey ?? "告警")
                                .font(Typo.ui(12.5, .medium))
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("开始于 \(Fmt.dayTime(a.firstTs)) · \(StatusPalette.label(for: a.severity))")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                        }
                        Spacer(minLength: 4)
                    }
                }
            }
        }
    }
}

// MARK: 时间线

struct TimelineList: View {
    let items: [LogItem]

    /// 相邻的「触发 → 恢复」合并成一条，便于成对阅读。
    private var paired: [LogPair] {
        var result: [LogPair] = []
        var i = 0
        let sorted = items.sorted { ($0.ts ?? 0) > ($1.ts ?? 0) }
        while i < sorted.count {
            let current = sorted[i]
            if current.isTriggered, i + 1 < sorted.count {
                let next = sorted[i + 1]
                if next.isRecovered, (next.kind ?? "") == (current.kind ?? "") {
                    result.append(LogPair(trigger: current, recovery: next))
                    i += 2
                    continue
                }
            }
            result.append(LogPair(trigger: current, recovery: nil))
            i += 1
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(paired.enumerated()), id: \.element.id) { entry in
                TimelineEntry(pair: entry.element, isLast: entry.offset == paired.count - 1)
            }
        }
    }
}

struct LogPair: Identifiable {
    let trigger: LogItem
    let recovery: LogItem?
    var id: String { trigger.id }
}

struct TimelineEntry: View {
    let pair: LogPair
    let isLast: Bool

    private var accent: Color {
        if pair.recovery != nil { return Palette.green }
        if pair.trigger.isCleanup { return Palette.amber }
        if pair.trigger.isAlert { return StatusPalette.color(for: pair.trigger.severity) }
        if pair.trigger.isCompany { return Palette.purple }
        return Palette.blue
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            // 轴
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(Palette.bgRaised)
                        .frame(width: 20, height: 20)
                    Circle()
                        .strokeBorder(accent.opacity(0.4), lineWidth: 1)
                        .frame(width: 20, height: 20)
                    Image(systemName: pair.trigger.symbol)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(accent)
                }
                if !isLast {
                    Rectangle()
                        .fill(Palette.stroke.opacity(0.7))
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 20)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(Fmt.clock(pair.trigger.ts))
                        .font(Typo.mono(10))
                        .foregroundStyle(Palette.dim)
                    StatusPill(raw: pair.trigger.severity, text: severityText, compact: true)
                    if pair.trigger.maintenance.bool == true {
                        TagChip(text: "维护", color: Palette.purple)
                    }
                    if pair.trigger.silenced.bool == true {
                        TagChip(text: "静默", color: Palette.amber)
                    }
                    if pair.trigger.processBypass == true {
                        TagChip(text: "绕过流程", color: Palette.red)
                    }
                    if pair.trigger.backfilled == true {
                        TagChip(text: "补录", color: Palette.amber)
                    }
                    if let actor = pair.trigger.actor, pair.trigger.isCompany {
                        TagChip(text: actor, color: Palette.purple)
                    }
                    if let n = pair.trigger.repeatCount, n > 1 {
                        TagChip(text: "合并 \(n) 条", color: Palette.amber)
                    }
                    Spacer(minLength: 2)
                    if pair.trigger.isAlert {
                        Text(pair.trigger.pushed.bool == true ? "已推送" : "未推送")
                            .font(Typo.mono(9))
                            .foregroundStyle(pair.trigger.pushed.bool == true ? Palette.green : Palette.dim)
                    } else if let src = pair.trigger.sourceLabel {
                        Text(src)
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim.opacity(0.75))
                    }
                }

                Text(pair.trigger.message ?? "—")
                    .font(Typo.ui(12.5))
                    .foregroundStyle(Palette.text.opacity(0.94))
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = pair.trigger.detail, !detail.isEmpty {
                    DisclosureGroup {
                        Text(detail)
                            .font(Typo.mono(10))
                            .foregroundStyle(Palette.dim.opacity(0.95))
                            .fixedSize(horizontal: false, vertical: true)
                    } label: {
                        Text("详情")
                            .font(Typo.ui(10))
                            .foregroundStyle(Palette.dim)
                    }
                }

                if let recovery = pair.recovery {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 8, weight: .bold))
                        Text("\(Fmt.clock(recovery.ts)) 恢复")
                            .font(Typo.mono(9.5))
                        if let msg = recovery.message, msg != pair.trigger.message {
                            Text("· \(msg)")
                                .font(Typo.mono(9.5))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(Palette.green.opacity(0.85))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Palette.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.bottom, 12)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var severityText: String {
        if pair.recovery != nil { return "已恢复" }
        if pair.trigger.isTriggered { return StatusPalette.label(for: pair.trigger.severity) }
        return pair.trigger.kindLabel ?? "事件"
    }
}
