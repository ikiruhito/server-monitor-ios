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
                OverviewSkeleton()
            } else {
                PendingOverviewCard()
                    .appearAnimation(delay: 0.0)
                StatusHeroCard()
                    .appearAnimation(delay: 0.04)
                PriorityEntryButton { showPriority = true }
                    .buttonStyle(OverviewPressButtonStyle())
                    .appearAnimation(delay: 0.08)
                if let active = store.priority.value?.activeTask {
                    if store.priority.error != nil {
                        Text("优先级数据刷新失败，以下为上次数据")
                            .font(Typo.mono(9.5, .medium))
                            .foregroundStyle(Palette.amber)
                    }
                    PriorityStatusCard(task: active) { priorityToOpen = active }
                        .appearAnimation(delay: 0.12)
                }
                DeepTutorCard()
                    .appearAnimation(delay: 0.16)
                VitalsCard()
                    .appearAnimation(delay: 0.20)
                HistoryTrendEntryCard()
                    .appearAnimation(delay: 0.24)
                ServicesSummaryCard()
                    .appearAnimation(delay: 0.28)
                ServerControlCard()
                    .appearAnimation(delay: 0.30)
            }
        }
        .task {
            await store.refreshAll()
            await store.startAutoRefresh()
        }
        .sheet(isPresented: $showPriority) {
            HighestPrioritySheet()
                .environmentObject(store)
        }
        .sheet(item: $priorityToOpen) { task in
            NavigationStack { PriorityProgressView(task: task) }
                .environmentObject(store)
        }
    }
}

// MARK: 二级入口

private struct OverviewPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

struct HistoryTrendEntryCard: View {
    var body: some View {
        NavigationLink {
            HistoryDetailView()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Palette.cyan)
                    .shadow(color: Palette.cyan.opacity(0.35), radius: 8, x: 0, y: 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text("24h 趋势")
                        .font(Typo.ui(16, .bold))
                        .foregroundStyle(Palette.text)
                    Text("CPU / 内存 / 磁盘 / Swap · 缺口断开")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.dim.opacity(0.8))
            }
            .luxuryCard()
        }
        .buttonStyle(OverviewPressButtonStyle())
    }
}

struct ServicesSummaryCard: View {
    @EnvironmentObject private var store: AppStore

    private var items: [ServiceItem] { store.services.value?.items ?? store.summary.value?.services ?? [] }
    private var usesSummaryFallback: Bool {
        store.services.value?.items == nil && !(store.summary.value?.services ?? []).isEmpty
    }
    private var down: [ServiceItem] { items.filter { !$0.isOK } }

    var body: some View {
        NavigationLink {
            ServicesView()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(items.isEmpty ? Palette.dim : (down.isEmpty ? Palette.green : Palette.red))
                    Text("服务")
                        .font(Typo.ui(16, .bold))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Text(summaryText)
                        .font(Typo.mono(10.5, .semibold))
                        .foregroundStyle(items.isEmpty ? Palette.dim : (down.isEmpty ? Palette.green : Palette.red))
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: summaryText)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.dim.opacity(0.8))
                }
                if (store.services.error != nil || (usesSummaryFallback && store.summary.error != nil)), !items.isEmpty {
                    Text(usesSummaryFallback ? (store.summary.error != nil ? "摘要数据刷新失败，以下为上次数据" : "服务明细刷新失败，以下为摘要数据") : "服务数据刷新失败，以下为上次数据")
                        .font(Typo.mono(9.5, .medium))
                        .foregroundStyle(Palette.amber)
                } else if usesSummaryFallback {
                    Text("服务明细暂不可用，以下为摘要数据")
                        .font(Typo.mono(9.5, .medium))
                        .foregroundStyle(Palette.dim)
                }
                if !down.isEmpty {
                    Text("异常：\(down.prefix(3).map { $0.label ?? $0.unit ?? "服务" }.joined(separator: "、"))")
                        .font(Typo.mono(9.5, .medium))
                        .foregroundStyle(Palette.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !items.isEmpty {
                    Text("注册表动态驱动；点开看每项状态与启停")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                }
            }
            .luxuryCard()
            .shadow(color: down.isEmpty ? Color.clear : Palette.red.opacity(0.16), radius: 14, x: 0, y: 6)
        }
        .buttonStyle(OverviewPressButtonStyle())
    }

    private var summaryText: String {
        if items.isEmpty {
            if store.services.error != nil { return "读取失败" }
            if store.services.isLoading { return "读取中" }
            return store.services.hasLoadedOnce ? "无服务" : "未知"
        }
        let ok = items.filter { $0.isOK }.count
        return "\(ok)/\(items.count) 正常"
    }
}

// MARK: 整体状态

struct StatusHeroCard: View {
    @EnvironmentObject private var store: AppStore

    private var status: String { store.summary.error != nil ? "unknown" : store.overallStatus }

    private var headline: String {
        switch status {
        case "green": return "全部正常"
        case "yellow": return "需要关注"
        case "red": return "存在故障"
        default: return "状态未知"
        }
    }

    private var tint: Color { StatusPalette.color(for: status) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.14))
                        .frame(width: 50, height: 50)
                    Circle()
                        .strokeBorder(tint.opacity(0.40), lineWidth: 1)
                        .frame(width: 50, height: 50)
                    Circle()
                        .fill(tint)
                        .frame(width: 15, height: 15)
                        .shadow(color: tint.opacity(0.8), radius: 10)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline)
                        .font(Typo.ui(22, .bold))
                        .foregroundStyle(Palette.text)
                    Text("后端结论")
                        .font(Typo.mono(10, .medium))
                        .foregroundStyle(Palette.dim)
                }
                Spacer()
            }

            if case .failed(let err, _) = store.summary {
                Divider().overlay(Palette.stroke)
                ErrorStateView(error: err) {
                    Task { await store.refreshAll(force: true) }
                }
            } else {
                if store.summary.error == nil, let first = store.overallReasons.first, !first.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle()
                            .fill(tint.opacity(0.85))
                            .frame(width: 2, height: 14)
                            .padding(.top, 3)
                        Text(first)
                            .font(Typo.ui(13))
                            .foregroundStyle(Palette.text.opacity(0.94))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 1)
                }
            }

            if store.summary.error == nil, let q = store.summary.value?.quietHours, q.inQuiet == true || q.inMaintenance == true {
                HStack(spacing: 6) {
                    Image(systemName: q.inMaintenance == true ? "wrench.and.screwdriver.fill" : "moon.zzz.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(q.inMaintenance == true ? "维护窗口内：推送抑制，仍落库" : "夜间静默中：要命类告警照推")
                        .font(Typo.mono(10.5, .medium))
                }
                .foregroundStyle(Palette.purple)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Palette.purple.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.purple.opacity(0.25), lineWidth: 0.7))
            }
        }
        .luxuryCard()
        .shadow(color: tint.opacity(0.18), radius: 18, x: 0, y: 8)
    }
}

// MARK: DeepTutor

struct DeepTutorCard: View {
    @EnvironmentObject private var store: AppStore

    private var dt: DeepTutorStatus? { store.summary.value?.deeptutor }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "DEEPTUTOR 健康",
                trailing: StatusPalette.label(for: dt?.overall),
                trailingColor: StatusPalette.color(for: dt?.overall),
                symbol: "graduationcap.fill"
            )
            if store.summary.error != nil, dt != nil {
                Text("DeepTutor 数据刷新失败，以下为上次数据")
                    .font(Typo.mono(9.5, .medium))
                    .foregroundStyle(Palette.amber)
            }
            HStack(spacing: 12) {
                ProbeTile(title: "前端", probe: dt?.frontend)
                ProbeTile(title: "后端", probe: dt?.backend)
            }
        }
        .luxuryCard()
        .shadow(color: Palette.cyan.opacity(0.14), radius: 16, x: 0, y: 7)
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
        HStack(spacing: 6) {
            StatusDot(status: statusRaw, size: 7)
            Text(title)
                .font(Typo.ui(12.5, .medium))
                .foregroundStyle(Palette.text)
            Spacer(minLength: 2)
            Text(StatusPalette.label(for: statusRaw))
                .font(Typo.mono(10.5, .medium))
                .foregroundStyle(StatusPalette.color(for: statusRaw))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.bgRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.stroke.opacity(0.8), lineWidth: 0.8)
        )
    }
}

// MARK: 体征

struct VitalsCard: View {
    @EnvironmentObject private var store: AppStore

    private var v: Vitals? { store.summary.value?.vitals }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "体征", symbol: "waveform.path.ecg")
                UpdatedStamp(ts: store.summary.value?.generatedTs)
            }
            if store.summary.error != nil, v != nil {
                Text("体征数据刷新失败，以下为上次数据")
                    .font(Typo.mono(9.5, .medium))
                    .foregroundStyle(Palette.amber)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 14, alignment: .top),
                    GridItem(.flexible(), spacing: 14, alignment: .top)
                ],
                spacing: 14
            ) {
                BigStat(
                    title: "CPU",
                    value: v?.cpuPct.display ?? "—",
                    unit: "%",
                    color: cpuColor,
                    fraction: fraction(v?.cpuPct),
                    meterColor: cpuColor
                )
                .contentTransition(.numericText())
                .animation(.spring(response: 0.45, dampingFraction: 0.82), value: v?.cpuPct.display ?? "—")
                BigStat(
                    title: "内存",
                    value: v?.memPct.display ?? "—",
                    unit: "%",
                    caption: memCaption,
                    color: memColor,
                    fraction: fraction(v?.memPct),
                    meterColor: memColor
                )
                .contentTransition(.numericText())
                .animation(.spring(response: 0.45, dampingFraction: 0.82), value: v?.memPct.display ?? "—")
                BigStat(
                    title: "磁盘",
                    value: diskDisplayValue,
                    unit: "%",
                    caption: diskCaption,
                    color: diskColor,
                    fraction: fraction(v?.diskPct),
                    meterColor: diskColor
                )
                .contentTransition(.numericText())
                .animation(.spring(response: 0.45, dampingFraction: 0.82), value: diskDisplayValue)
                BigStat(
                    title: "Swap",
                    value: v?.swapPct.display ?? "—",
                    unit: "%",
                    color: swapColor,
                    fraction: fraction(v?.swapPct),
                    meterColor: swapColor
                )
                .contentTransition(.numericText())
                .animation(.spring(response: 0.45, dampingFraction: 0.82), value: v?.swapPct.display ?? "—")
            }
        }
        .luxuryCard()
    }

    private func fraction(_ flex: Flex?) -> Double? {
        guard let value = flex?.double, value.isFinite else { return nil }
        return min(max(value / 100, 0), 1)
    }

    private var loadText: String {
        guard let l1 = v?.load1, !l1.isUnknown else { return "—" }
        let l5 = v?.load5.display ?? "—"
        let l15 = v?.load15.display ?? "—"
        return "\(l1.display) / \(l5) / \(l15)"
    }

    private var memCaption: String {
        guard let used = v?.memUsedMb, let total = v?.memTotalMb else { return "—" }
        return "\(Fmt.mb(used)) / \(Fmt.mb(total))"
    }

    /// 主数字取整数百分比，与 GNU df 的 Use% 一致（A02/V11-01）；API 的精确值只在 caption 里体现。
    private var diskDisplayValue: String {
        if let rounded = v?.diskPctDisplay.int { return String(rounded) }
        // 后端没给 display 时按 df 的口径向上取整兜底，避免两处口径不一致
        if let raw = v?.diskPct.double {
            guard raw.isFinite else { return "—" }
            let rounded = raw.rounded(.up)
            guard let value = Int(exactly: rounded) else { return "—" }
            return String(value)
        }
        return "—"
    }

    private var diskCaption: String {
        guard let used = v?.diskUsedGb, let total = v?.diskTotalGb else { return "—" }
        return "\(Fmt.gb(used)) / \(Fmt.gb(total))"
    }

    private var cpuColor: Color {
        guard let p = v?.cpuPct.double, p.isFinite else { return Palette.dim }
        return p > 85 ? Palette.red : (p > 60 ? Palette.amber : Palette.green)
    }

    private var memColor: Color {
        guard let avail = v?.memAvailablePct.double, avail.isFinite else { return Palette.dim }
        return avail < 10 ? Palette.red : (avail < 20 ? Palette.amber : Palette.green)
    }

    private var diskColor: Color {
        guard let p = v?.diskPct.double, p.isFinite else { return Palette.dim }
        return p > 90 ? Palette.red : (p > 80 ? Palette.amber : Palette.green)
    }

    private var swapColor: Color {
        guard let p = v?.swapPct.double, p.isFinite else { return Palette.dim }
        return p > 80 ? Palette.amber : Palette.cyan
    }
}

struct MiniFact: View {
    let label: String
    let value: String
    var color: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(Typo.mono(9.5))
                .foregroundStyle(Palette.dim)
            Text(value)
                .font(Typo.mono(11.5, .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 曲线

struct ChartCard: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "曲线",
                trailing: store.history.value.map { "\($0.points.count) 点" },
                symbol: "chart.xyaxis.line"
            )

            Picker("指标", selection: $store.historyMetric) {
                ForEach(HistoryMetric.allCases) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 7) {
                ForEach(HistoryRange.allCases) { r in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                            store.historyRange = r
                        }
                        Task { await store.loadHistory() }
                    } label: {
                        Text(r.title)
                            .font(Typo.mono(10.5, .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                store.historyRange == r
                                    ? Palette.cyan.opacity(0.18)
                                    : Color.clear,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    store.historyRange == r
                                        ? Palette.cyan.opacity(0.55)
                                        : Palette.stroke.opacity(0.9),
                                    lineWidth: 0.8
                                )
                            )
                            .foregroundStyle(
                                store.historyRange == r ? Palette.cyan : Palette.dim
                            )
                    }
                    .buttonStyle(OverviewPressButtonStyle())
                }
                Spacer()
                if store.history.isLoading {
                    ProgressView().controlSize(.small).tint(Palette.dim)
                }
            }

            chartBody
                .frame(height: 168)
        }
        .luxuryCard()
    }

    @ViewBuilder
    private var chartBody: some View {
        if let series = store.history.value,
           series.points.contains(where: { store.historyMetric == .net ? ($0.rx != nil || $0.tx != nil) : $0.value != nil }) {
            VStack(spacing: 6) {
                if store.history.error != nil {
                    Text("曲线刷新失败，以下为上次数据")
                        .font(Typo.mono(10))
                        .foregroundStyle(Palette.amber)
                }
                HistoryChart(series: series, metric: store.historyMetric)
            }
        } else if let err = store.history.error {
            ErrorStateView(error: err, compact: true) {
                Task { await store.loadHistory() }
            }
            .frame(height: 168, alignment: .top)
        } else if store.history.isLoading || !store.history.hasLoadedOnce {
            LoadingRow(text: "读取曲线…")
                .frame(height: 168, alignment: .center)
        } else {
            EmptyStateView(symbol: "chart.line.downtrend.xyaxis", title: "暂无曲线数据", detail: "后端刚启动或该时间范围内没有采样。")
                .frame(height: 168)
        }
    }
}

struct HistoryChart: View {
    let series: HistorySeries
    let metric: HistoryMetric

    private var isNet: Bool { metric == .net }

    private struct ChartData {
        let rxSegments: [Segment]
        let txSegments: [Segment]
        let valueSegments: [Segment]
        let domain: ClosedRange<Double>
    }

    private func makeChartData() -> ChartData {
        let rxSegments: [Segment]
        let txSegments: [Segment]
        let valueSegments: [Segment]
        if isNet {
            rxSegments = segments { $0.rx != nil }
            txSegments = segments { $0.tx != nil }
            valueSegments = []
        } else {
            rxSegments = []
            txSegments = []
            valueSegments = segments { $0.value != nil }
        }
        let domain: ClosedRange<Double>
        if isNet {
            let peak = series.points.compactMap { max($0.rx ?? 0, $0.tx ?? 0) }.max() ?? 0
            domain = 0...(max(1024, peak * 1.15))
        } else {
            let values = series.points.compactMap { $0.value }
            let low = min(0, values.min() ?? 0)
            let high = max(100, (values.max() ?? 100) * 1.15)
            domain = low...high
        }
        return ChartData(rxSegments: rxSegments, txSegments: txSegments, valueSegments: valueSegments, domain: domain)
    }

    var body: some View {
        let data = makeChartData()
        return Chart {
            if isNet {
                ForEach(data.rxSegments) { seg in
                    ForEach(seg.points) { p in
                        if let rx = p.rx {
                            LineMark(
                                x: .value("时间", p.date),
                                y: .value("接收", rx),
                                series: .value("方向", "rx-\(seg.id)")
                            )
                            .foregroundStyle(Palette.cyan)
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
                            .foregroundStyle(Palette.cyan)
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
                    .foregroundStyle(Palette.red.opacity(0.45))
            }
        }
        .chartYScale(domain: data.domain)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.5))
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(isNet ? Fmt.rate(v) : {
                            guard v.isFinite else { return "—" }
                            let t = v.rounded(.towardZero)
                            return Int(exactly: t).map { String($0) } ?? "—"
                        }())
                            .font(Typo.mono(9))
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
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim)
                    }
                }
            }
        }
        .chartPlotStyle { plot in
            plot
                .background(Palette.bgRaised.opacity(0.32), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Palette.stroke.opacity(0.45), lineWidth: 0.6)
                )
        }
    }

    private var lineColor: Color {
        switch metric {
        case .cpu: return Palette.cyan
        case .mem: return Palette.blue
        case .swap: return Palette.purple
        case .disk: return Palette.amber
        case .net: return Palette.cyan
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
    private func segments(_ present: (HistoryPoint) -> Bool) -> [Segment] {
        var out: [Segment] = []
        var cur: [HistoryPoint] = []
        for p in series.points {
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
    @State private var showAll = false

    private var items: [ServiceItem] {
        store.services.value?.items ?? store.summary.value?.services ?? []
    }

    private var visible: [ServiceItem] {
        guard !showAll else { return items }
        // 默认先展示异常项，再展示核心服务，最多 6 条
        let bad = items.filter { !$0.isOK }
        let core = items.filter { $0.isOK && ($0.core == true) }
        let rest = items.filter { $0.isOK && ($0.core != true) }
        return Array((bad + core + rest).prefix(6))
    }

    private var badCount: Int { items.filter { !$0.isOK }.count }

    private var usesSummaryFallback: Bool {
        store.services.value?.items == nil && !(store.summary.value?.services ?? []).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeader(
                title: "服务",
                trailing: items.isEmpty ? nil : "\(items.count - badCount)/\(items.count) active",
                trailingColor: badCount > 0 ? Palette.amber : Palette.green,
                symbol: "square.stack.3d.up.fill"
            )
            if usesSummaryFallback && store.services.error == nil {
                Text(store.summary.error != nil ? "摘要数据刷新失败，以下为上次数据" : "服务明细暂不可用，以下为摘要数据")
                    .font(Typo.mono(10, .medium))
                    .foregroundStyle(store.summary.error != nil ? Palette.amber : Palette.dim)
            }

            if let err = store.services.error, items.isEmpty {
                ErrorStateView(error: err) {
                    Task { await store.loadServices() }
                }
            } else if items.isEmpty {
                if store.services.isLoading || !store.services.hasLoadedOnce {
                    LoadingRow()
                } else {
                    EmptyStateView(symbol: "tray", title: "没有服务数据")
                }
            } else {
                if store.services.error != nil {
                    Text(usesSummaryFallback ? (store.summary.error != nil ? "摘要数据刷新失败，以下为上次数据" : "服务明细刷新失败，以下为摘要数据") : "服务列表刷新失败，以下为上次数据")
                        .font(Typo.mono(10, .medium))
                        .foregroundStyle(Palette.amber)
                }
                VStack(spacing: 0) {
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
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { showAll.toggle() }
                    } label: {
                        Text(showAll ? "收起" : "展开全部 \(items.count) 项")
                            .font(Typo.mono(10.5, .semibold))
                            .foregroundStyle(Palette.blue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Palette.blue.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(OverviewPressButtonStyle())
                }
            }
        }
        .luxuryCard()
    }
}

struct ServiceRowView: View {
    let item: ServiceItem

    private var status: String { item.isOK ? "active" : (item.activeState ?? "failed") }

    var body: some View {
        HStack(spacing: 9) {
            StatusDot(status: status, size: 7)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(item.label ?? item.unit ?? "—")
                        .font(Typo.ui(12.5, .medium))
                        .foregroundStyle(Palette.text)
                    if item.core == true {
                        Text("CORE")
                            .font(Typo.mono(8, .bold))
                            .foregroundStyle(Palette.cyan)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Palette.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                    }
                }
                if item.label != nil, let unit = item.unit, !unit.isEmpty {
                    Text(unit)
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim.opacity(0.85))
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(StatusPalette.label(for: status))
                    .font(Typo.mono(10.5, .medium))
                    .foregroundStyle(StatusPalette.color(for: status))
                HStack(spacing: 6) {
                    if !item.memoryMb.isUnknown {
                        Text(Fmt.mb(item.memoryMb))
                    }
                    if let up = item.uptimeS.double, up > 0 {
                        Text(Fmt.uptime(item.uptimeS))
                    }
                }
                .font(Typo.mono(9.5, .medium))
                .foregroundStyle(Palette.dim)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: item.uptimeS.double ?? 0)
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: 额度摘要

struct QuotaSummaryCard: View {
    @EnvironmentObject private var store: AppStore

    private var summaryText: String? {
        let s = store.summary.value?.llm?.summary
        if let s, !s.isEmpty, s.lowercased() != "unknown" { return s }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "额度",
                trailing: store.summary.value?.llm?.statsDate,
                symbol: "gauge.with.dots.needle.33percent"
            )
            if store.summary.error != nil,
               summaryText != nil || store.summary.value?.llm?.statsDate != nil
               || store.summary.value?.llm?.stale.bool == true
               || store.summary.value?.alerts?.pushed24h.isUnknown == false
               || store.summary.value?.alerts?.silenced24h.isUnknown == false
               || store.summary.value?.alerts?.maintenance24h.isUnknown == false {
                Text("额度数据刷新失败，以下为上次数据")
                    .font(Typo.mono(9.5, .medium))
                    .foregroundStyle(Palette.amber)
            }
            if let summaryText {
                Text(summaryText)
                    .font(Typo.mono(12.5, .medium))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("额度统计暂不可用（摘要未返回或为未知）。不做推测。")
                    .font(Typo.ui(12.5))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if store.summary.value?.llm?.stale.bool == true {
                Text("统计日期 \(store.summary.value?.llm?.statsDate ?? "unknown")（非今日）：今日调用量未知，不显示 0")
                    .font(Typo.mono(10, .medium))
                    .foregroundStyle(Palette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if let pushed = store.summary.value?.alerts?.pushed24h, !pushed.isUnknown {
                    TagChip(text: "24h 告警推送 \(pushed.display)", color: Palette.blue)
                }
                if let sil = store.summary.value?.alerts?.silenced24h, !sil.isUnknown {
                    TagChip(text: "24h 告警静默 \(sil.display)", color: Palette.purple)
                }
                if let m = store.summary.value?.alerts?.maintenance24h, !m.isUnknown {
                    TagChip(text: "24h 告警维护 \(m.display)", color: Palette.amber)
                }
            }
        }
        .luxuryCard()
    }
}

struct TagChip: View {
    let text: String
    var color: Color = Palette.dim

    var body: some View {
        Text(text)
            .font(Typo.mono(9.5, .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.10), in: Capsule())
    }
}

struct FooterStamp: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 9))
            Text("概览只读 · TLS 1.2+ · token 存 Keychain")
                .font(Typo.mono(9.5))
            Spacer()
            Text("app \(AppVersion.display)").font(Typo.mono(9.5))
            if let v = store.summary.value?.selfInfo?.version {
                Text("· 后端 v\(v)").font(Typo.mono(9.5))
            }
        }
        .foregroundStyle(Palette.dim.opacity(0.75))
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }
}

struct OverviewSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LoadingRow(text: "等待配置服务器…")
            Text("配置完成后这里会显示状态结论、DeepTutor 健康与四项体征。")
                .font(Typo.ui(12.5))
                .foregroundStyle(Palette.dim)
        }
        .luxuryCard()
    }
}
