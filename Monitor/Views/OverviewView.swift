import Charts
import SwiftUI

// MARK: - 总览

struct OverviewView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showPriority = false
    @State private var priorityToOpen: PriorityTask?

    var body: some View {
        ScreenScaffold(title: "总览") {
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                PendingOverviewCard()
                StatusHeroCard()
                PriorityEntryButton { showPriority = true }
                    .buttonStyle(OverviewPressButtonStyle())
                if let active = store.priority.value?.activeTask {
                    PriorityStatusCard(task: active) { priorityToOpen = active }
                    if store.priority.error != nil {
                        Label("刷新失败，数据截至上次更新", systemImage: "exclamationmark.triangle.fill")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if store.priority.error != nil {
                    Label(store.priority.value == nil ? "优先级数据读取失败，可下拉重试" : "刷新失败，数据截至上次更新", systemImage: "exclamationmark.triangle.fill")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                DeepTutorCard()
                VitalsCard()
                HistoryTrendEntryCard()
                ServicesSummaryCard()
                ServerControlCard()
            }
        }
        .task {
            await store.startAutoRefresh()
        }
        .sheet(isPresented: $showPriority) {
            ScrollView {
                HighestPrioritySheet()
                    .environmentObject(store)
            }
        }
        .sheet(item: $priorityToOpen) { task in
            NavigationStack { PriorityProgressView(task: task) }
                .environmentObject(store)
        }
    }
}

// MARK: 二级入口

private struct LightGlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(Space.lg)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                colorScheme == .dark ? Color.white.opacity(0.08) : Palette.glassHighlight,
                                Palette.stroke.opacity(0.6)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
    }
}

private extension View {
    func lightGlassCard() -> some View {
        modifier(LightGlassCardModifier())
    }
}

private struct OverviewPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
    }
}

struct HistoryTrendEntryCard: View {
    @EnvironmentObject private var store: AppStore

    private var pointCountText: String {
        if let history = store.history.value {
            if history.range != store.historyRange.rawValue {
                if store.history.error != nil { return "读取失败" }
                return store.history.isLoading ? "读取中" : "待更新"
            }
            let count: Int
            if store.historyMetric == .net {
                count = history.points.filter { point in
                    let hasRx = point.rx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
                    let hasTx = point.tx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
                    return hasRx || hasTx
                }.count
            } else {
                count = history.points.filter { point in
                    point.value.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
                }.count
            }
            if count > 0 {
                return store.history.error != nil ? "\(count) 个有效采样点，刷新失败（上次数据）" : "\(count) 个有效采样点"
            }
            if store.history.error != nil {
                return "暂无有效采样，刷新失败（上次数据）"
            }
            if store.history.isLoading { return "读取中" }
            return history.points.isEmpty ? "暂无有效采样" : "暂未获取"
        }
        if store.history.error != nil { return "读取失败" }
        return store.history.isLoading || !store.history.hasLoadedOnce ? "读取中" : "—"
    }

    var body: some View {
        NavigationLink {
            HistoryDetailView()
        } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: "chart.xyaxis.line")
                    .font(Typo.ui(19, .semibold))
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("\(store.historyRange.title) 趋势")
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)
                    Text(pointCountText)
                        .font(Typo.auxText)
                        .foregroundStyle(store.history.error != nil ? Palette.warn : Palette.dim)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Palette.dim.opacity(0.8))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .lightGlassCard()
        }
        .buttonStyle(OverviewPressButtonStyle())
        .accessibilityHint("查看\(store.historyRange.title)趋势详情")
    }
}

struct ServicesSummaryCard: View {
    @EnvironmentObject private var store: AppStore

    private var items: [ServiceItem] {
        if let detail = store.services.value?.items {
            let summaryItems = store.summary.value?.services ?? []
            let useSummary = store.services.error != nil && detail.isEmpty && !summaryItems.isEmpty
            if useSummary { return summaryItems }
            return detail
        }
        return store.summary.value?.services ?? []
    }
    private var usesSummaryFallback: Bool {
        let summaryItems = store.summary.value?.services ?? []
        if summaryItems.isEmpty { return false }
        if store.services.value?.items == nil { return true }
        let detailItems = store.services.value?.items ?? []
        return store.services.error != nil && detailItems.isEmpty
    }
    private var down: [ServiceItem] {
        items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if state == "standby" { return false }
            if state.isEmpty || state == "unknown" { return true }
            if !item.isOK { return true }
            return state == "inactive" || state == "disabled"
        }
    }
    private var hasStandby: Bool {
        items.contains { item in
            (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "standby"
        }
    }
    private var attentionDown: [ServiceItem] {
        down.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if state.isEmpty || state == "unknown" { return false }
            return state != "inactive" && state != "disabled" && state != "standby"
        }
    }
    private var secondaryDownText: String {
        let inactiveCount = down.filter { ($0.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "inactive" }.count
        let disabledCount = down.filter { ($0.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "disabled" }.count
        var parts: [String] = []
        if inactiveCount > 0 { parts.append("\(inactiveCount) 项已停") }
        if disabledCount > 0 { parts.append("\(disabledCount) 项已停用") }
        return parts.joined(separator: "、")
    }
    private var summaryColor: Color {
        if items.isEmpty {
            if store.services.error != nil || (store.services.value?.items == nil && store.summary.error != nil && !store.services.isLoading) {
                return Palette.warn
            }
            return Palette.dim
        }
        if attentionDown.contains(where: { $0.core == true }) { return Palette.danger }
        if !attentionDown.isEmpty { return Palette.warn }
        if store.services.error != nil || (usesSummaryFallback && store.summary.error != nil) { return Palette.warn }
        return down.isEmpty && !hasStandby ? Palette.ok : Palette.dim
    }

    private var serviceWarningVisible: Bool {
        if store.services.error != nil && (store.services.value?.items != nil || !(store.summary.value?.services ?? []).isEmpty) {
            return true
        }
        return store.summary.error != nil && store.services.value?.items == nil && !(store.summary.value?.services ?? []).isEmpty
    }

    private var serviceWarningText: String {
        if usesSummaryFallback {
            return store.summary.error != nil ? "摘要数据刷新失败，以下为上次数据" : "服务明细刷新失败，以下为摘要数据"
        }
        return "服务数据刷新失败，以下为上次数据"
    }

    private var serviceFallbackNoticeText: String {
        store.services.isLoading || !store.services.hasLoadedOnce ? "服务明细读取中，以下为摘要数据" : "服务明细暂不可用，以下为摘要数据"
    }

    var body: some View {
        NavigationLink {
            ServicesView()
        } label: {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    Image(systemName: "server.rack")
                        .font(Typo.ui(16, .semibold))
                        .foregroundStyle(summaryColor)
                    Text("基础设施")
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Text(summaryText)
                        .font(Typo.auxText.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(summaryColor)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Palette.dim.opacity(0.8))
                }
                if serviceWarningVisible {
                    Text(serviceWarningText)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                } else if usesSummaryFallback {
                    Text(serviceFallbackNoticeText)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
                if !attentionDown.isEmpty {
                    Text("需处理：\(attentionDown.prefix(3).map { $0.label ?? "未命名服务" }.joined(separator: "、"))")
                        .font(Typo.auxText)
                        .foregroundStyle(attentionDown.contains(where: { $0.core == true }) ? Palette.danger : Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !secondaryDownText.isEmpty {
                    Text(secondaryDownText)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .lightGlassCard()
        }
        .buttonStyle(OverviewPressButtonStyle())
        .accessibilityHint("查看基础设施详情")
    }

    private var summaryText: String {
        if items.isEmpty {
            if store.services.value?.items != nil {
                if store.services.error != nil { return "0 项服务（上次数据）" }
                if store.services.isLoading { return "读取中" }
                return "0 项服务"
            }
            if store.services.error != nil {
                return "读取失败"
            }
            if store.services.isLoading { return "读取中" }
            if store.services.value?.items == nil {
                if store.summary.error != nil { return "读取失败" }
                if store.summary.isLoading || !store.summary.hasLoadedOnce || !store.services.hasLoadedOnce { return "读取中" }
                return "状态未知"
            }
            return "0 项服务"
        }
        let ok = items.filter { item in
            guard item.isOK else { return false }
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !state.isEmpty && state != "unknown" && state != "inactive" && state != "disabled" && state != "standby"
        }.count
        let standby = items.filter { item in
            (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "standby"
        }.count
        let unknown = items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return state.isEmpty || state == "unknown"
        }.count
        let normalTotal = items.count - standby
        if unknown > 0 {
            if ok == 0 {
                if standby > 0 { return "\(unknown) 项未知，\(standby) 项待命" }
                return "\(unknown) 项未知"
            }
            let base = "\(ok)/\(normalTotal) 正常，\(unknown) 项未知"
            return standby > 0 ? base + "，\(standby) 项待命" : base
        }
        if standby > 0 {
            if normalTotal == 0 { return "\(standby) 项待命" }
            return "\(ok)/\(normalTotal) 正常，\(standby) 项待命"
        }
        return "\(ok)/\(items.count) 正常"
    }
}

// MARK: 整体状态

struct StatusHeroCard: View {
    @EnvironmentObject private var store: AppStore

    private var status: String { store.summary.value == nil ? "unknown" : store.overallStatus }

    private var headline: String {
        if store.summary.value == nil, store.summary.error == nil, store.summary.isLoading || !store.summary.hasLoadedOnce {
            return "读取中"
        }
        if store.summary.value == nil, store.summary.error != nil {
            return "读取失败"
        }
        switch status {
        case "green": return "全部正常"
        case "yellow": return "需要关注"
        case "red": return "存在故障"
        default: return "状态未知"
        }
    }

    private var tint: Color { StatusPalette.color(for: status) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .center, spacing: Space.md) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.14))
                        .frame(width: 50, height: 50)
                        .accessibilityHidden(true)
                    Circle()
                        .strokeBorder(tint.opacity(0.40), lineWidth: 1)
                        .frame(width: 50, height: 50)
                    Circle()
                        .fill(tint)
                        .frame(width: 15, height: 15)
                }
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(headline)
                        .font(Typo.pageTitle)
                        .foregroundStyle(Palette.text)
                }
                Spacer()
            }

            if store.summary.value == nil, store.summary.error != nil {
                ATEmptyState(
                    symbol: "exclamationmark.triangle",
                    message: "整体状态读取失败",
                    actionTitle: "重试",
                    action: { Task { await store.refreshAll(force: true) } }
                )
            } else if store.summary.value == nil, store.summary.isLoading || !store.summary.hasLoadedOnce {
                ATLoadingRow(text: "正在读取整体状态…")
            } else {
                if store.summary.error != nil {
                    Text("刷新失败，数据截至上次更新")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                }
                if let first = store.overallReasons.first, !first.isEmpty {
                    HStack(alignment: .top, spacing: Space.xs) {
                        Rectangle()
                            .fill(tint.opacity(0.85))
                            .frame(width: 2, height: 14)
                            .padding(.top, Space.xxs)
                        Text(first)
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 1)
                }
            }

            if store.summary.error == nil, let q = store.summary.value?.quietHours, q.inQuiet == true || q.inMaintenance == true {
                HStack(spacing: Space.xs) {
                    Image(systemName: q.inMaintenance == true ? "wrench.and.screwdriver.fill" : "moon.zzz.fill")
                        .font(Typo.auxText)
                    Text(q.inMaintenance == true ? "维护窗口内：告警暂不推送，仍会记录" : "夜间静默中：紧急告警仍会推送")
                        .font(Typo.auxText.weight(.medium))
                }
                .foregroundStyle(Palette.accent)
                .padding(.horizontal, Space.xs)
                .padding(.vertical, Space.xxs)
                .background(Palette.accent.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.accent.opacity(0.25), lineWidth: 0.7))
            }
        }
        .lightGlassCard()
    }
}

// MARK: DeepTutor

struct DeepTutorCard: View {
    @EnvironmentObject private var store: AppStore

    private var dt: DeepTutorStatus? { store.summary.value?.deeptutor }
    private var isInitialLoading: Bool {
        store.summary.value == nil && store.summary.error == nil && (store.summary.isLoading || !store.summary.hasLoadedOnce)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(
                title: "学习助手",
                trailing: isInitialLoading ? "读取中" : (store.summary.error != nil && dt?.overall == nil && dt?.frontend == nil && dt?.backend == nil ? "读取失败" : StatusPalette.label(for: dt?.overall)),
                trailingColor: isInitialLoading ? Palette.dim : (store.summary.error != nil && dt?.overall == nil && dt?.frontend == nil && dt?.backend == nil ? Palette.warn : StatusPalette.color(for: dt?.overall)),
                symbol: "graduationcap.fill"
            )
            if isInitialLoading {
                ATLoadingRow(text: "正在读取学习助手状态…")
            } else {
                if store.summary.error != nil {
                    Text((dt?.overall != nil || dt?.frontend != nil || dt?.backend != nil) ? "刷新失败，数据截至上次更新" : "学习助手状态读取失败")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if store.summary.error == nil || dt?.overall != nil || dt?.frontend != nil || dt?.backend != nil {
                    HStack(spacing: Space.md) {
                        ProbeTile(title: "前端", probe: dt?.frontend)
                        ProbeTile(title: "后端", probe: dt?.backend)
                    }
                }
            }
        }
        .lightGlassCard()
    }
}

struct ProbeTile: View {
    let title: String
    let probe: ProbeHealth?

    private var statusRaw: String? {
        guard let probe else { return "unknown" }
        if probe.ok == true { return "ok" }
        if probe.ok == false { return "down" }
        return "unknown"
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            StatusDot(status: statusRaw, size: 7)
            Text(title)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
            Spacer(minLength: Space.xxs)
            Text(StatusPalette.label(for: statusRaw))
                .font(Typo.auxText)
                .foregroundStyle(StatusPalette.color(for: statusRaw))
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)，\(StatusPalette.label(for: statusRaw))")
        .background(Palette.bgRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Palette.stroke.opacity(0.8), lineWidth: 0.8)
        )
    }
}

// MARK: 体征

struct VitalsCard: View {
    @EnvironmentObject private var store: AppStore

    private var v: Vitals? { store.summary.value?.vitals }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                SectionHeader(title: "体征", symbol: "waveform.path.ecg")
                if store.summary.error != nil {
                    Text(v != nil ? "刷新失败，数据截至上次更新" : "读取失败")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                } else {
                    UpdatedStamp(ts: store.summary.value?.generatedTs)
                }
            }
            if store.summary.error != nil, v == nil {
                Text("体征读取失败，可下拉重试")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.warn)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.summary.error == nil, v == nil {
                Text(store.summary.isLoading || !store.summary.hasLoadedOnce ? "正在读取体征…" : "体征数据暂未接入")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: Space.md, alignment: .top),
                    GridItem(.flexible(), spacing: Space.md, alignment: .top)
                ],
                spacing: Space.md
            ) {
                BigStat(
                    title: "CPU",
                    value: (v?.cpuPct.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.cpuPct.isUnknown == false ? (v?.cpuPct.display ?? "—") : "—",
                    unit: (v?.cpuPct.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.cpuPct.isUnknown == false ? "%" : "",
                    caption: loadText,
                    color: cpuColor,
                    fraction: fraction(v?.cpuPct),
                    meterColor: cpuColor
                )
                BigStat(
                    title: "内存",
                    value: (v?.memPct.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.memPct.isUnknown == false ? (v?.memPct.display ?? "—") : "—",
                    unit: (v?.memPct.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.memPct.isUnknown == false ? "%" : "",
                    caption: memCaption,
                    color: memColor,
                    fraction: fraction(v?.memPct),
                    meterColor: memColor
                )
                BigStat(
                    title: "磁盘",
                    value: diskDisplayValue,
                    unit: diskDisplayValue == "—" ? "" : "%",
                    caption: diskCaption,
                    color: diskColor,
                    fraction: fraction(v?.diskPct),
                    meterColor: diskColor
                )
                BigStat(
                    title: "Swap",
                    value: (v?.swapPct.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.swapPct.isUnknown == false ? (v?.swapPct.display ?? "—") : "—",
                    unit: (v?.swapPct.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.swapPct.isUnknown == false ? "%" : "",
                    color: swapColor,
                    fraction: fraction(v?.swapPct),
                    meterColor: swapColor
                )
            }
        }
        .lightGlassCard()
    }

    private func fraction(_ flex: Flex?) -> Double? {
        guard let flex, let value = flex.double, value.isFinite, value >= 0, !flex.isUnknown else { return nil }
        return min(max(value / 100, 0), 1)
    }

    private var loadText: String {
        guard let l1 = v?.load1, let d1 = l1.double, d1.isFinite, d1 >= 0, !l1.isUnknown else { return "—" }
        let l5 = (v?.load5.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.load5.isUnknown == false ? (v?.load5.display ?? "—") : "—"
        let l15 = (v?.load15.double).map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true && v?.load15.isUnknown == false ? (v?.load15.display ?? "—") : "—"
        return "\(l1.display) / \(l5) / \(l15)"
    }

    private var memCaption: String {
        guard let used = v?.memUsedMb, let total = v?.memTotalMb,
              let usedValue = used.double, let totalValue = total.double,
              usedValue.isFinite, usedValue >= 0, totalValue.isFinite, totalValue >= 0,
              !used.isUnknown, !total.isUnknown else { return "—" }
        return "\(Fmt.mb(used)) / \(Fmt.mb(total))"
    }

    /// 主数字取整数百分比，与 GNU df 的 Use% 一致（A02/V11-01）；API 的精确值只在 caption 里体现。
    private var diskDisplayValue: String {
        if let flex = v?.diskPctDisplay, let rounded = flex.int, rounded >= 0, !flex.isUnknown { return String(rounded) }
        // 后端没给 display 时按 df 的口径向上取整兜底，避免两处口径不一致
        if let flex = v?.diskPct, let raw = flex.double {
            guard raw.isFinite, raw >= 0, !flex.isUnknown else { return "—" }
            let rounded = raw.rounded(.up)
            guard let value = Int(exactly: rounded), value >= 0 else { return "—" }
            return String(value)
        }
        return "—"
    }

    private var diskCaption: String {
        guard let used = v?.diskUsedGb, let total = v?.diskTotalGb,
              let usedValue = used.double, let totalValue = total.double,
              usedValue.isFinite, usedValue >= 0, totalValue.isFinite, totalValue >= 0,
              !used.isUnknown, !total.isUnknown else { return "—" }
        return "\(Fmt.gb(used)) / \(Fmt.gb(total))"
    }

    private var cpuColor: Color {
        guard let flex = v?.cpuPct, let p = flex.double, p.isFinite, p >= 0, !flex.isUnknown else { return Palette.dim }
        return p > 85 ? Palette.danger : (p > 60 ? Palette.warn : Palette.ok)
    }

    private var memColor: Color {
        guard let flex = v?.memAvailablePct, let avail = flex.double, avail.isFinite, avail >= 0, !flex.isUnknown else { return Palette.dim }
        return avail < 10 ? Palette.danger : (avail < 20 ? Palette.warn : Palette.ok)
    }

    private var diskColor: Color {
        guard let flex = v?.diskPct, let p = flex.double, p.isFinite, p >= 0, !flex.isUnknown else { return Palette.dim }
        return p > 90 ? Palette.danger : (p > 80 ? Palette.warn : Palette.ok)
    }

    private var swapColor: Color {
        guard let flex = v?.swapPct, let p = flex.double, p.isFinite, p >= 0, !flex.isUnknown else { return Palette.dim }
        return p > 80 ? Palette.warn : Palette.accent
    }
}

struct MiniFact: View {
    let label: String
    let value: String
    var color: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
            Text(value)
                .font(Typo.mono(12.5, .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 曲线

struct ChartCard: View {
    @EnvironmentObject private var store: AppStore

    private var validPointCount: Int {
        guard let series = store.history.value, series.range == store.historyRange.rawValue else { return 0 }
        return series.points.filter { point in
            if store.historyMetric == .net {
                let hasRx = point.rx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
                let hasTx = point.tx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
                return hasRx || hasTx
            }
            return point.value.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
        }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(
                title: "曲线",
                trailing: validPointCount > 0 ? "\(validPointCount) 点" : nil,
                symbol: "chart.xyaxis.line"
            )

            Picker("指标", selection: $store.historyMetric) {
                ForEach(HistoryMetric.allCases) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: store.historyMetric) { _, _ in
                Task { await store.loadHistory() }
            }

            HStack(spacing: Space.xs) {
                ForEach(HistoryRange.allCases) { r in
                    Button {
                        if store.historyRange != r {
                            store.historyRange = r
                            Task { await store.loadHistory() }
                        }
                    } label: {
                        Text(r.title)
                            .font(Typo.ui(12, .semibold))
                            .monospacedDigit()
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, Space.xs)
                            .background(
                                store.historyRange == r
                                    ? Palette.accent.opacity(0.18)
                                    : Color.clear,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    store.historyRange == r
                                        ? Palette.accent.opacity(0.55)
                                        : Palette.stroke.opacity(0.9),
                                    lineWidth: 0.8
                                )
                            )
                            .foregroundStyle(
                                store.historyRange == r ? Palette.accent : Palette.dim
                            )
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(OverviewPressButtonStyle())
                    .accessibilityLabel("曲线时间范围 \(r.title)")
                    .accessibilityHint(store.historyRange == r ? "当前已选中" : "切换曲线时间范围")
                    .accessibilityAddTraits(store.historyRange == r ? .isSelected : [])
                }
                Spacer()
                if store.history.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Palette.accent)
                        .accessibilityLabel("更新曲线")
                }
            }

            chartBody
                .frame(height: 168)
        }
        .lightGlassCard()
    }

    @ViewBuilder
    private var chartBody: some View {
        if let series = store.history.value,
           series.range == store.historyRange.rawValue,
           series.points.contains(where: { point in
               if store.historyMetric == .net {
                   let hasRx = point.rx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
                   let hasTx = point.tx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
                   return hasRx || hasTx
               }
               return point.value.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
           }) {
            VStack(spacing: Space.xs) {
                if store.history.error != nil {
                    Label("曲线刷新失败，以下为上次数据", systemImage: "exclamationmark.triangle.fill")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                }
                HistoryChart(series: series, metric: store.historyMetric)
            }
        } else if let err = store.history.error {
            ATEmptyState(
                symbol: "exclamationmark.triangle",
                message: store.history.value?.range == store.historyRange.rawValue ? "曲线刷新失败，上次数据暂无有效采样" : "曲线暂时读取失败，请稍后重试",
                actionTitle: "重试",
                action: { Task { await store.loadHistory() } }
            )
            .frame(height: 168, alignment: .center)
        } else if store.history.isLoading || !store.history.hasLoadedOnce {
            ATLoadingRow(text: "读取曲线…")
                .frame(height: 168, alignment: .center)
        } else if let current = store.history.value, current.range != store.historyRange.rawValue {
            ATEmptyState(
                symbol: "chart.xyaxis.line",
                message: "当前时间范围的曲线尚未更新",
                actionTitle: "重新读取",
                action: { Task { await store.loadHistory() } }
            )
            .frame(height: 168, alignment: .center)
        } else if let current = store.history.value, current.range == store.historyRange.rawValue {
            if current.points.isEmpty {
                ATEmptyState(symbol: "chart.line.downtrend.xyaxis", message: "暂无曲线数据，这段时间还没有采到数据，稍后再看。")
                    .frame(height: 168)
            } else {
                ATEmptyState(symbol: "questionmark.circle", message: "曲线数据暂未获取")
                    .frame(height: 168)
            }
        } else {
            ATEmptyState(symbol: "questionmark.circle", message: "曲线数据暂未获取")
                .frame(height: 168)
        }
    }
}

struct HistoryChart: View {
    let series: HistorySeries
    let metric: HistoryMetric
    private let data: ChartData

    init(series: HistorySeries, metric: HistoryMetric) {
        self.series = series
        self.metric = metric
        self.data = Self.makeChartData(series: series, metric: metric)
    }

    private var isNet: Bool { metric == .net }

    private struct ChartData {
        let rxSegments: [Segment]
        let txSegments: [Segment]
        let valueSegments: [Segment]
        let domain: ClosedRange<Double>
    }

    private static func makeChartData(series: HistorySeries, metric: HistoryMetric) -> ChartData {
        let isNet = metric == .net
        let rxSegments: [Segment]
        let txSegments: [Segment]
        let valueSegments: [Segment]
        if isNet {
            rxSegments = Self.segments(series.points) { point in
                point.rx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
            }
            txSegments = Self.segments(series.points) { point in
                point.tx.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
            }
            valueSegments = []
        } else {
            rxSegments = []
            txSegments = []
            valueSegments = Self.segments(series.points) { point in
                point.value.map { (value: Double) -> Bool in value.isFinite && value >= 0 } == true
            }
        }
        let domain: ClosedRange<Double>
        if isNet {
            let peak = series.points.compactMap { point -> Double? in
                let rx = point.rx.flatMap { (value: Double) -> Double? in
                    value.isFinite && value >= 0 ? value : nil
                }
                let tx = point.tx.flatMap { (value: Double) -> Double? in
                    value.isFinite && value >= 0 ? value : nil
                }
                if rx == nil && tx == nil { return nil }
                return max(rx ?? 0, tx ?? 0)
            }.max() ?? 0
            domain = 0...(max(1024, peak * 1.15))
        } else {
            let values = series.points.compactMap { point -> Double? in
                guard let value = point.value, value.isFinite, value >= 0 else { return nil }
                return value
            }
            let low = min(0, values.min() ?? 0)
            let high = max(100, (values.max() ?? 100) * 1.15)
            domain = low...high
        }
        return ChartData(rxSegments: rxSegments, txSegments: txSegments, valueSegments: valueSegments, domain: domain)
    }

    var body: some View {
        Chart {
            if isNet {
                ForEach(data.rxSegments) { seg in
                    ForEach(seg.points) { p in
                        if let rx = p.rx {
                            LineMark(
                                x: .value("时间", p.date),
                                y: .value("接收", rx),
                                series: .value("方向", "rx-\(seg.id)")
                            )
                            .foregroundStyle(Palette.blue)
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 1.6))
                        }
                    }
                }
                ForEach(data.txSegments) { seg in
                    ForEach(seg.points) { p in
                        if let tx = p.tx {
                            LineMark(
                                x: .value("时间", p.date),
                                y: .value("发送", tx),
                                series: .value("方向", "tx-\(seg.id)")
                            )
                            .foregroundStyle(Palette.purple)
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                        }
                    }
                }
            } else {
                ForEach(data.valueSegments) { seg in
                    ForEach(seg.points) { p in
                        if let value = p.value {
                            AreaMark(
                                x: .value("时间", p.date),
                                y: .value(metric.title, value),
                                series: .value("段", seg.id)
                            )
                            .interpolationMethod(.monotone)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [lineColor.opacity(0.34), lineColor.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            LineMark(
                                x: .value("时间", p.date),
                                y: .value(metric.title, value),
                                series: .value("段", seg.id)
                            )
                            .interpolationMethod(.monotone)
                            .foregroundStyle(lineColor)
                            .lineStyle(StrokeStyle(lineWidth: 1.7, lineCap: .round))
                        }
                    }
                }
            }

            if isNet {
                ForEach(data.rxSegments) { seg in
                    if seg.points.count == 1, let p = seg.points.first, let rx = p.rx {
                        PointMark(x: .value("时间", p.date), y: .value("接收", rx))
                            .foregroundStyle(Palette.blue)
                    }
                }
                ForEach(data.txSegments) { seg in
                    if seg.points.count == 1, let p = seg.points.first, let tx = p.tx {
                        PointMark(x: .value("时间", p.date), y: .value("发送", tx))
                            .foregroundStyle(Palette.purple)
                    }
                }
            } else {
                ForEach(data.valueSegments) { seg in
                    if seg.points.count == 1, let p = seg.points.first, let value = p.value {
                        PointMark(x: .value("时间", p.date), y: .value(metric.title, value))
                            .foregroundStyle(lineColor)
                    }
                }
            }

            if !isNet {
                RuleMark(y: .value("阈值", 90))
                    .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 4]))
                    .foregroundStyle(Palette.danger.opacity(0.45))
            }
        }
        .chartYScale(domain: data.domain)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.5))
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(isNet ? Fmt.rate(v) : axisValueText(v))
                            .font(Typo.mono(10.5))
                            .foregroundStyle(Palette.dim)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.35))
                AxisValueLabel {
                    if let d = value.as(Date.self) {
                        Text(axisLabel(d))
                            .font(Typo.mono(10.5))
                            .foregroundStyle(Palette.dim)
                    }
                }
            }
        }
        .chartPlotStyle { plot in
            plot
                .background(Palette.bgRaised.opacity(0.32), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(Palette.stroke.opacity(0.45), lineWidth: 0.6)
                )
        }
    }

    private func axisValueText(_ v: Double) -> String {
        guard v.isFinite else { return "—" }
        let t = v.rounded(.towardZero)
        return Int(exactly: t).map { String($0) } ?? "—"
    }

    private var lineColor: Color {
        switch metric {
        case .cpu: return Palette.accent
        case .mem: return Palette.blue
        case .swap: return Palette.purple
        case .disk: return Palette.warn
        case .net: return Palette.accent
        }
    }

    private struct Segment: Identifiable {
        let id: Int
        let points: [HistoryPoint]
    }

    private var drawableCount: Int {
        if isNet { return series.points.filter { $0.rx != nil || $0.tx != nil }.count }
        return series.points.filter { $0.value != nil }.count
    }

    // 按缺失点切段，避免折线/面积跨过缺口直连
    private static func segments(_ points: [HistoryPoint], _ present: (HistoryPoint) -> Bool) -> [Segment] {
        var out: [Segment] = []
        var cur: [HistoryPoint] = []
        for p in points {
            if present(p) {
                cur.append(p)
            } else if !cur.isEmpty {
                out.append(Segment(id: out.count, points: cur))
                cur = []
            }
        }
        if !cur.isEmpty { out.append(Segment(id: out.count, points: cur)) }
        return out
    }

    private static let dayLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM-dd"
        return f
    }()

    private static let timeLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    private func axisLabel(_ d: Date) -> String {
        (series.range == "7d" ? Self.dayLabelFormatter : Self.timeLabelFormatter).string(from: d)
    }
}

// MARK: 服务列表

struct ServicesCard: View {
    @EnvironmentObject private var store: AppStore
    @SceneStorage("perf3.overview.servicesShowAll") private var showAll = false

    private var items: [ServiceItem] {
        if let detail = store.services.value?.items {
            let summaryItems = store.summary.value?.services ?? []
            let useSummary = store.services.error != nil && detail.isEmpty && !summaryItems.isEmpty
            if useSummary { return summaryItems }
            return detail
        }
        return store.summary.value?.services ?? []
    }

    private var visible: [ServiceItem] {
        // 先展示需处理的异常与核心服务，已停/停用项放最后；展开后同样保持该顺序
        let stopped = items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return state == "inactive" || state == "disabled" || state == "standby"
        }
        let bad = items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !item.isOK && state != "inactive" && state != "disabled" && state != "standby"
        }
        let core = items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return item.isOK && state != "inactive" && state != "disabled" && state != "standby" && item.core == true
        }
        let rest = items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return item.isOK && state != "inactive" && state != "disabled" && state != "standby" && item.core != true
        }
        let ordered = bad + core + rest + stopped
        return showAll ? ordered : Array(ordered.prefix(6))
    }

    private var standbyCount: Int {
        items.filter { item in
            (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "standby"
        }.count
    }

    private var badCount: Int {
        items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if state == "standby" { return false }
            if !item.isOK { return true }
            return state == "inactive" || state == "disabled"
        }.count
    }

    private var normalCount: Int {
        items.filter { item in
            guard item.isOK else { return false }
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !state.isEmpty && state != "unknown" && state != "inactive" && state != "disabled" && state != "standby"
        }.count
    }

    private var unknownCount: Int {
        items.filter { item in
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return state.isEmpty || state == "unknown"
        }.count
    }

    private var attentionBadCount: Int {
        items.filter { item in
            guard !item.isOK else { return false }
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if state.isEmpty || state == "unknown" { return false }
            return state != "inactive" && state != "disabled" && state != "standby"
        }.count
    }

    private var secondaryDownText: String {
        let stopped = items.filter { ($0.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "inactive" }.count
        let disabled = items.filter { ($0.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "disabled" }.count
        var parts: [String] = []
        if stopped > 0 { parts.append("\(stopped) 项已停") }
        if disabled > 0 { parts.append("\(disabled) 项已停用") }
        return parts.joined(separator: "、")
    }

    private var usesSummaryFallback: Bool {
        let summaryItems = store.summary.value?.services ?? []
        if summaryItems.isEmpty { return false }
        if store.services.value?.items == nil { return true }
        let detailItems = store.services.value?.items ?? []
        return store.services.error != nil && detailItems.isEmpty
    }

    private var hasCoreAttentionDown: Bool {
        items.contains { item in
            guard !item.isOK, item.core == true else { return false }
            let state = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !state.isEmpty && state != "unknown" && state != "inactive" && state != "disabled" && state != "standby"
        }
    }

    private var summaryTrailing: String? {
        if items.isEmpty {
            if store.services.value?.items != nil {
                if store.services.error != nil { return "0 项服务（上次数据）" }
                if store.services.isLoading { return "读取中" }
                return nil
            }
            if store.services.error != nil { return "读取失败" }
            if store.services.isLoading { return "读取中" }
            if store.summary.error != nil { return "读取失败" }
            if store.summary.isLoading || !store.summary.hasLoadedOnce || !store.services.hasLoadedOnce { return "读取中" }
            return "状态未知"
        }
        if unknownCount > 0 {
            if normalCount == 0 {
                return standbyCount > 0 ? "\(unknownCount) 项未知，\(standbyCount) 项待命" : "\(unknownCount) 项未知"
            }
            let base = "\(normalCount)/\(items.count - standbyCount) 正常，\(unknownCount) 项未知"
            return standbyCount > 0 ? base + "，\(standbyCount) 项待命" : base
        }
        if standbyCount > 0 {
            if items.count - standbyCount == 0 { return "\(standbyCount) 项待命" }
            return "\(normalCount)/\(items.count - standbyCount) 正常，\(standbyCount) 项待命"
        }
        return "\(normalCount)/\(items.count) 正常"
    }

    private var summaryTrailingColor: Color {
        if items.isEmpty {
            if store.services.error != nil || (store.services.value?.items == nil && store.summary.error != nil && !store.services.isLoading) {
                return Palette.warn
            }
            return Palette.dim
        }
        if attentionBadCount > 0 {
            return hasCoreAttentionDown ? Palette.danger : Palette.warn
        }
        if store.services.error != nil || (usesSummaryFallback && store.summary.error != nil) {
            return Palette.warn
        }
        if badCount > 0 || unknownCount > 0 || standbyCount > 0 {
            return Palette.dim
        }
        return Palette.ok
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(
                title: "服务",
                trailing: summaryTrailing,
                trailingColor: summaryTrailingColor,
                symbol: "square.stack.3d.up.fill"
            )
            if !secondaryDownText.isEmpty {
                Text(secondaryDownText)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if usesSummaryFallback && store.services.error == nil && store.summary.error == nil && !(store.summary.value?.services ?? []).isEmpty {
                Label(store.services.isLoading || !store.services.hasLoadedOnce ? "服务明细读取中，以下为摘要数据" : "服务明细暂不可用，以下为摘要数据",
                      systemImage: "info.circle")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let showServiceLoadFailure = store.services.error != nil
                && items.isEmpty
                && (store.services.value?.items ?? []).isEmpty
                && (store.summary.value?.services ?? []).isEmpty
            if showServiceLoadFailure {
                ATEmptyState(
                    symbol: "exclamationmark.triangle",
                    message: "服务状态暂时读取失败，请稍后重试",
                    actionTitle: "重试",
                    action: { Task { await store.loadServices() } }
                )
            } else if items.isEmpty {

                if store.services.error == nil && (store.services.isLoading || (store.services.value?.items == nil && store.summary.error == nil && (store.summary.isLoading || !store.summary.hasLoadedOnce || !store.services.hasLoadedOnce))) {
                    ATLoadingRow(text: "正在读取服务…")
                } else if store.services.value?.items == nil && store.summary.error != nil && (store.summary.value?.services ?? []).isEmpty {
                    ATEmptyState(
                        symbol: "exclamationmark.triangle",
                        message: "服务状态暂时读取失败，请稍后重试",
                        actionTitle: "重试",
                        action: { Task { await store.refreshAll(force: true) } }
                    )
                } else if store.services.value?.items == nil && (store.summary.value?.services ?? []).isEmpty {
                    ATEmptyState(symbol: "questionmark.circle", message: "服务状态暂未获取")
                } else if (store.services.value?.items == nil && store.services.error != nil)
                            || (store.services.value?.items == nil && !(store.summary.value?.services ?? []).isEmpty && store.summary.error != nil) {
                    ATEmptyState(
                        symbol: "exclamationmark.triangle",
                        message: "服务状态暂时读取失败，请稍后重试",
                        actionTitle: "重试",
                        action: { Task { await store.loadServices() } }
                    )
                } else if store.services.error != nil {
                    ATEmptyState(
                        symbol: "exclamationmark.triangle",
                        message: "服务状态暂时读取失败，请稍后重试",
                        actionTitle: "重试",
                        action: { Task { await store.loadServices() } }
                    )
                } else {
                    ATEmptyState(symbol: "tray", message: "当前没有服务记录")
                }
            } else {
                if store.services.error != nil || (usesSummaryFallback && store.summary.error != nil) {
                    Label(usesSummaryFallback ? (store.summary.error != nil ? "摘要数据刷新失败，以下为上次数据" : "服务明细刷新失败，以下为摘要数据") : "服务列表刷新失败，以下为上次数据", systemImage: "exclamationmark.triangle.fill")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                }
                LazyVStack(spacing: 0) {
                    let rows = visible
                    ForEach(rows) { item in
                        ServiceRowView(item: item)
                        if item.id != rows.last?.id {
                            Divider().overlay(Palette.stroke.opacity(0.55))
                        }
                    }
                }

                if items.count > 6 {
                    Button {
                        showAll.toggle()
                    } label: {
                        Text(showAll ? "收起" : "展开全部 \(items.count) 项")
                            .font(Typo.ui(13, .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, Space.xs)
                            .background(Palette.accent.opacity(0.10), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(OverviewPressButtonStyle())
                }
            }
        }
        .lightGlassCard()
    }
}

struct ServiceRowView: View {
    let item: ServiceItem

    private var status: String {
        let raw = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw == "standby" { return "standby" }
        if raw == "inactive" || raw == "disabled" { return "inactive" }
        if raw.isEmpty || raw == "unknown" { return "unknown" }
        if item.isOK { return "active" }
        if raw == "active" || raw == "ok" { return "down" }
        return raw
    }

    private var isSecondaryStopped: Bool {
        let raw = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return raw == "inactive" || raw == "disabled" || raw == "standby"
    }

    private var statusText: String {
        let raw = (item.activeState ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw == "standby" { return "待命" }
        if raw == "disabled" { return "已停用" }
        if raw == "inactive" { return "已停" }
        return StatusPalette.label(for: status)
    }

    var body: some View {
        HStack(spacing: Space.sm) {
            Circle()
                .fill(isSecondaryStopped ? Palette.dim : StatusPalette.color(for: status))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xs) {
                    Text(item.label ?? "未命名服务")
                        .font(Typo.bodyText.weight(.medium))
                        .foregroundStyle(Palette.text)
                    if item.core == true {
                        Text("核心")
                            .font(Typo.ui(10.5, .semibold))
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.xs))
                    }
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(statusText)
                    .font(Typo.auxText.weight(.medium))
                    .foregroundStyle(isSecondaryStopped ? Palette.dim : StatusPalette.color(for: status))
                HStack(spacing: 6) {
                    if !item.memoryMb.isUnknown,
                       let memoryValue = item.memoryMb.double,
                       memoryValue.isFinite,
                       memoryValue >= 0 {
                        Text(Fmt.mb(item.memoryMb))
                    }
                    if !item.uptimeS.isUnknown,
                       let up = item.uptimeS.double,
                       up.isFinite,
                       up > 0 {
                        Text(Fmt.uptime(item.uptimeS))
                    }
                }
                .font(Typo.mono(11.5, .medium))
                .monospacedDigit()
                .foregroundStyle(Palette.dim)
            }
        }
        .padding(.vertical, Space.xxs)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

// MARK: 额度摘要

struct QuotaSummaryCard: View {
    @EnvironmentObject private var store: AppStore

    private var summaryText: String? {
        let s = store.summary.value?.llm?.summary
        if let s {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed.lowercased() != "unknown" { return trimmed }
        }
        return nil
    }

    private var hasAlertMetrics: Bool {
        guard let alerts = store.summary.value?.alerts else { return false }
        let pushed = alerts.pushed24h
        let silenced = alerts.silenced24h
        let maintenance = alerts.maintenance24h
        let pushedValue = pushed.double ?? -1
        let silencedValue = silenced.double ?? -1
        let maintenanceValue = maintenance.double ?? -1
        return (!pushed.isUnknown && pushedValue.isFinite && pushedValue >= 0)
            || (!silenced.isUnknown && silencedValue.isFinite && silencedValue >= 0)
            || (!maintenance.isUnknown && maintenanceValue.isFinite && maintenanceValue >= 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(
                title: "额度",
                trailing: (store.summary.error != nil && summaryText == nil && !hasAlertMetrics) ? nil : store.summary.value?.llm?.statsDate,
                symbol: "gauge.with.dots.needle.33percent"
            )
            if store.summary.error != nil, (summaryText != nil || hasAlertMetrics) {
                Label("额度数据刷新失败，以下为上次数据", systemImage: "exclamationmark.triangle.fill")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.warn)
            }
            if let summaryText {
                Text(summaryText)
                    .font(Typo.mono(12.5, .medium))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.summary.error != nil {
                if !hasAlertMetrics {
                    ATEmptyState(
                        symbol: "exclamationmark.triangle",
                        message: "额度统计暂时读取失败，请稍后重试",
                        actionTitle: "重试",
                        action: { Task { await store.refreshAll(force: true) } }
                    )
                }
            } else if store.summary.isLoading || !store.summary.hasLoadedOnce {
                ATLoadingRow(text: "正在读取额度统计…")
            } else if store.summary.value?.alerts == nil {
                ATEmptyState(symbol: "gauge.with.dots.needle.33percent", message: "还没拿到额度统计")
            }
            if let llm = store.summary.value?.llm, llm.stale.bool == true, store.summary.error == nil || summaryText != nil || hasAlertMetrics {
                Label("统计日期 \(llm.statsDate ?? "未知")，不是今天；今日调用量未知", systemImage: "clock.badge.exclamationmark")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.warn)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let llm = store.summary.value?.llm, llm.stale.bool == nil, store.summary.error == nil || summaryText != nil || hasAlertMetrics {
                Label("统计日期 \(llm.statsDate ?? "未知")，是否最新未知；今日调用量未知", systemImage: "clock.badge.exclamationmark")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                if let alerts = store.summary.value?.alerts,
                   store.summary.error == nil || summaryText != nil || hasAlertMetrics {
                    if !alerts.pushed24h.isUnknown, let v = alerts.pushed24h.double, v.isFinite, v >= 0 {
                        TagChip(text: "24h 告警推送 \(alerts.pushed24h.display)", color: Palette.accent)
                    } else {
                        TagChip(text: "24h 告警推送 未知", color: Palette.dim)
                    }
                    if !alerts.silenced24h.isUnknown, let v = alerts.silenced24h.double, v.isFinite, v >= 0 {
                        TagChip(text: "24h 告警静默 \(alerts.silenced24h.display)", color: Palette.purple)
                    } else {
                        TagChip(text: "24h 告警静默 未知", color: Palette.dim)
                    }
                    if !alerts.maintenance24h.isUnknown, let v = alerts.maintenance24h.double, v.isFinite, v >= 0 {
                        TagChip(text: "24h 告警维护 \(alerts.maintenance24h.display)", color: Palette.warn)
                    } else {
                        TagChip(text: "24h 告警维护 未知", color: Palette.dim)
                    }
                }
            }
        }
        .lightGlassCard()
    }
}

struct TagChip: View {
    let text: String
    var color: Color = Palette.dim

    var body: some View {
        Text(text)
            .font(Typo.mono(11, .medium))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, Space.xs)
            .padding(.vertical, Space.xxs)
            .background(color.opacity(0.10), in: Capsule())
    }
}

struct FooterStamp: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: Space.xxs) {

            Spacer()
            Text("版本 \(AppVersion.display)").font(Typo.auxText)
            if let v = store.summary.value?.selfInfo?.version {
                Text(store.summary.error != nil ? "· 服务端 \(v)（上次）" : "· 服务端 \(v)").font(Typo.auxText)
            }
        }
        .foregroundStyle(Palette.dim)
        .padding(.horizontal, Space.xxs)
        .padding(.top, Space.xxs)
    }
}

struct OverviewSkeleton: View {
    var body: some View {
        ATLoadingRow(text: "正在读取总览…")
            .lightGlassCard()
    }
}
