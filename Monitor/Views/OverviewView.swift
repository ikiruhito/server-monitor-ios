import Charts
import SwiftUI

// MARK: - 总览

struct OverviewView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScreenScaffold(title: "总览") {
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
                OverviewSkeleton()
            } else {
                StatusHeroCard()
                DeepTutorCard()
                VitalsCard()
                ChartCard()
                ServicesCard()
                ServerRestartCard()
                FooterStamp()
            }
        }
        .task {
            await store.refreshAll()
            await store.startAutoRefresh()
        }
    }
}

// MARK: 整体状态

struct StatusHeroCard: View {
    @EnvironmentObject private var store: AppStore

    private var status: String { store.overallStatus }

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
        GlassPanel(tint: tint, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(tint.opacity(0.12))
                            .frame(width: 46, height: 46)
                        Circle()
                            .strokeBorder(tint.opacity(0.35), lineWidth: 1)
                            .frame(width: 46, height: 46)
                        Circle()
                            .fill(tint)
                            .frame(width: 14, height: 14)
                            .shadow(color: tint, radius: 8)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(headline)
                            .font(Typo.ui(19, .semibold))
                            .foregroundStyle(Palette.text)
                        Text(status.uppercased())
                            .font(Typo.mono(10.5, .medium))
                            .tracking(1.6)
                            .foregroundStyle(tint)
                    }
                    Spacer()
                    if let age = store.summary.value?.selfInfo?.sampleAgeS {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("样本")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                            Text("\(age)s")
                                .font(Typo.mono(13, .medium))
                                .foregroundStyle(age > 90 ? Palette.red : Palette.text)
                        }
                    }
                }

                if case .failed(let err) = store.summary {
                    Divider().overlay(Palette.stroke)
                    ErrorStateView(error: err) {
                        Task { await store.refreshAll(force: true) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(store.overallReasons.prefix(4).enumerated()), id: \.offset) { item in
                            HStack(alignment: .top, spacing: 7) {
                                Rectangle()
                                    .fill(tint.opacity(0.8))
                                    .frame(width: 2, height: 12)
                                    .padding(.top, 3)
                                Text(item.element)
                                    .font(Typo.ui(12.5))
                                    .foregroundStyle(Palette.text.opacity(0.92))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.leading, 1)
                }

                if let q = store.summary.value?.quietHours, q.inQuiet == true || q.inMaintenance == true {
                    HStack(spacing: 6) {
                        Image(systemName: q.inMaintenance == true ? "wrench.and.screwdriver.fill" : "moon.zzz.fill")
                            .font(.system(size: 10))
                        Text(q.inMaintenance == true ? "维护窗口内：推送抑制，仍落库" : "夜间静默中：要命类告警照推")
                            .font(Typo.mono(10.5))
                    }
                    .foregroundStyle(Palette.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Palette.purple.opacity(0.10), in: Capsule())
                }
            }
        }
    }
}

// MARK: DeepTutor

struct DeepTutorCard: View {
    @EnvironmentObject private var store: AppStore

    private var dt: DeepTutorStatus? { store.summary.value?.deeptutor }

    var body: some View {
        GlassPanel(tint: Palette.cyan) {
            VStack(alignment: .leading, spacing: 11) {
                SectionHeader(
                    title: "DEEPTUTOR",
                    trailing: StatusPalette.label(for: dt?.overall),
                    trailingColor: StatusPalette.color(for: dt?.overall),
                    symbol: "graduationcap.fill"
                )
                HStack(spacing: 10) {
                    ProbeTile(title: "前端", probe: dt?.frontend)
                    ProbeTile(title: "后端", probe: dt?.backend)
                }
            }
        }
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
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                StatusDot(status: statusRaw, size: 7)
                Text(title)
                    .font(Typo.mono(10.5))
                    .foregroundStyle(Palette.dim)
                Spacer(minLength: 2)
                if let code = probe?.statusCode, !code.isUnknown {
                    Text("HTTP \(code.display)")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if let ms = probe?.latencyMs, !ms.isUnknown {
                    Text(ms.display)
                        .font(Typo.mono(17, .semibold))
                        .foregroundStyle(StatusPalette.color(for: statusRaw))
                    Text("ms")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                } else {
                    Text("—")
                        .font(Typo.mono(17, .semibold))
                        .foregroundStyle(Palette.dim)
                }
            }
            if let err = probe?.error, !err.isEmpty {
                Text(err)
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.red.opacity(0.9))
                    .lineLimit(1)
            } else {
                Text(StatusPalette.label(for: statusRaw))
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim)
            }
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
        GlassPanel {
            VStack(alignment: .leading, spacing: 13) {
                SectionHeader(
                    title: "体征",
                    trailing: Fmt.ago(v?.ts),
                    symbol: "waveform.path.ecg"
                )

                HStack(spacing: 12) {
                    BigStat(
                        title: "CPU",
                        value: v?.cpuPct.display ?? "—",
                        unit: "%",
                        caption: loadText,
                        color: cpuColor,
                        fraction: (v?.cpuPct.double ?? 0) / 100,
                        meterColor: cpuColor
                    )
                    BigStat(
                        title: "内存",
                        value: v?.memPct.display ?? "—",
                        unit: "%",
                        caption: memCaption,
                        color: memColor,
                        fraction: (v?.memPct.double ?? 0) / 100,
                        meterColor: memColor
                    )
                    BigStat(
                        title: "磁盘",
                        value: diskDisplayValue,
                        unit: "%",
                        caption: diskCaption,
                        color: diskColor,
                        fraction: (v?.diskPct.double ?? 0) / 100,
                        meterColor: diskColor
                    )
                }

                Divider().overlay(Palette.stroke.opacity(0.7))

                HStack(spacing: 12) {
                    BigStat(
                        title: "SWAP",
                        value: v?.swapPct.display ?? "—",
                        unit: "%",
                        caption: Fmt.mb(v?.swapUsedMb ?? Flex.none),
                        color: swapColor,
                        fraction: (v?.swapPct.double ?? 0) / 100,
                        meterColor: swapColor
                    )
                    BigStat(
                        title: "网络 ↓",
                        value: Fmt.rate(v?.netRxBps ?? Flex.none),
                        caption: "累计 " + Fmt.mb(v?.netRxTotalMb ?? Flex.none),
                        color: Palette.cyan
                    )
                    BigStat(
                        title: "网络 ↑",
                        value: Fmt.rate(v?.netTxBps ?? Flex.none),
                        caption: "累计 " + Fmt.mb(v?.netTxTotalMb ?? Flex.none),
                        color: Palette.blue
                    )
                }

                HStack(spacing: 10) {
                    MiniFact(label: "负载", value: loadText, color: Palette.text)
                    MiniFact(label: "进程", value: v?.procs.display ?? "—", color: Palette.text)
                    MiniFact(label: "运行", value: Fmt.uptime(v?.uptimeS ?? Flex.none), color: Palette.text)
                }
            }
        }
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
        if let raw = v?.diskPct.double { return String(Int(raw.rounded(.up))) }
        return "—"
    }

    private var diskCaption: String {
        guard let used = v?.diskUsedGb, let total = v?.diskTotalGb else { return "—" }
        return "\(Fmt.gb(used)) / \(Fmt.gb(total))"
    }

    private var cpuColor: Color {
        let p = v?.cpuPct.double ?? 0
        return p > 85 ? Palette.red : (p > 60 ? Palette.amber : Palette.green)
    }

    private var memColor: Color {
        let avail = v?.memAvailablePct.double ?? 100
        return avail < 10 ? Palette.red : (avail < 20 ? Palette.amber : Palette.green)
    }

    private var diskColor: Color {
        let p = v?.diskPct.double ?? 0
        return p > 90 ? Palette.red : (p > 80 ? Palette.amber : Palette.green)
    }

    private var swapColor: Color {
        let p = v?.swapPct.double ?? 0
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
                .font(Typo.mono(11.5, .medium))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 公司数据新鲜度（T11）

struct CompanyFreshnessCard: View {
    @EnvironmentObject private var store: AppStore

    private var c: SummaryCompany? { store.summary.value?.company }

    private var stale: Bool { c?.stale == true }

    private var tint: Color { stale ? Palette.amber : Palette.green }

    var body: some View {
        GlassPanel(tint: tint) {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeader(
                    title: "公司数据",
                    trailing: stale ? "已过期" : "新鲜",
                    trailingColor: tint,
                    symbol: "building.2.crop.circle"
                )
                HStack(spacing: 0) {
                    StatCell(title: "截至", value: Fmt.clock(c?.generatedTs), accent: Palette.text)
                    StatCell(title: "数据年龄", value: ageText, accent: tint)
                    StatCell(title: "活跃会话", value: c?.activeSessions.display ?? "—", accent: Palette.cyan)
                    StatCell(title: "缺口", value: c?.unknownCount.display ?? "—", accent: Palette.amber)
                }
                Text(stale
                     ? (c?.staleReason ?? "公司页数据已过期，员工状态可能不是最新的")
                     : "公司页与总览同一份快照；超过 120 秒未更新会在这里提示。")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(stale ? Palette.amber.opacity(0.9) : Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var ageText: String {
        guard let a = c?.dataAgeS.int else { return "—" }
        return a < 60 ? "\(a)s" : "\(a / 60) 分钟"
    }
}

// MARK: 曲线

struct ChartCard: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 11) {
                SectionHeader(
                    title: "24h 曲线",
                    trailing: store.history.value.map { "\($0.points.count) 点" },
                    symbol: "chart.xyaxis.line"
                )

                Picker("指标", selection: $store.historyMetric) {
                    ForEach(HistoryMetric.allCases) { m in
                        Text(m.title).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 6) {
                    ForEach(HistoryRange.allCases) { r in
                        Button {
                            store.historyRange = r
                        } label: {
                            Text(r.title)
                                .font(Typo.mono(10.5, .medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    store.historyRange == r
                                        ? Palette.cyan.opacity(0.16)
                                        : Color.clear,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        store.historyRange == r
                                            ? Palette.cyan.opacity(0.5)
                                            : Palette.stroke,
                                        lineWidth: 0.8
                                    )
                                )
                                .foregroundStyle(
                                    store.historyRange == r ? Palette.cyan : Palette.dim
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    if store.history.isLoading {
                        ProgressView().controlSize(.small).tint(Palette.dim)
                    }
                }

                chartBody
                    .frame(height: 168)
            }
        }
    }

    @ViewBuilder
    private var chartBody: some View {
        if let err = store.history.error {
            ErrorStateView(error: err, compact: true) {
                Task { await store.loadHistory() }
            }
            .frame(height: 168, alignment: .top)
        } else if let series = store.history.value, !series.points.isEmpty {
            HistoryChart(series: series, metric: store.historyMetric)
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

    private var yDomain: ClosedRange<Double> {
        if isNet {
            let peak = series.points.compactMap { max($0.rx ?? 0, $0.tx ?? 0) }.max() ?? 0
            return 0...(max(1024, peak * 1.15))
        }
        return 0...100
    }

    var body: some View {
        Chart {
            if isNet {
                ForEach(series.points) { p in
                    if let rx = p.rx {
                        LineMark(
                            x: .value("时间", p.date),
                            y: .value("接收", rx),
                            series: .value("方向", "rx")
                        )
                        .foregroundStyle(Palette.cyan)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                    }
                }
                ForEach(series.points) { p in
                    if let tx = p.tx {
                        LineMark(
                            x: .value("时间", p.date),
                            y: .value("发送", tx),
                            series: .value("方向", "tx")
                        )
                        .foregroundStyle(Palette.purple)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                    }
                }
            } else {
                ForEach(series.points) { p in
                    if let value = p.value {
                        AreaMark(
                            x: .value("时间", p.date),
                            y: .value(metric.title, value)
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
                            y: .value(metric.title, value)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(lineColor)
                        .lineStyle(StrokeStyle(lineWidth: 1.7, lineCap: .round))
                    }
                }
            }

            if !isNet {
                RuleMark(y: .value("阈值", 90))
                    .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 4]))
                    .foregroundStyle(Palette.red.opacity(0.45))
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.5))
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(isNet ? Fmt.rate(v) : "\(Int(v))")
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
            plot.background(Palette.bgRaised.opacity(0.35))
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

    private func axisLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = series.range == "7d" ? "MM-dd" : "HH:mm"
        return f.string(from: d)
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

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: "服务",
                    trailing: items.isEmpty ? nil : "\(items.count - badCount)/\(items.count) active",
                    trailingColor: badCount > 0 ? Palette.amber : Palette.green,
                    symbol: "square.stack.3d.up.fill"
                )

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
                    VStack(spacing: 0) {
                        ForEach(visible) { item in
                            ServiceRowView(item: item)
                            if item.id != visible.last?.id {
                                Divider().overlay(Palette.stroke.opacity(0.55))
                            }
                        }
                    }

                    if items.count > visible.count || showAll {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { showAll.toggle() }
                        } label: {
                            Text(showAll ? "收起" : "展开全部 \(items.count) 项")
                                .font(Typo.mono(10.5, .medium))
                                .foregroundStyle(Palette.blue)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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
                Text(item.unit ?? "")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.85))
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(StatusPalette.label(for: item.activeState))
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
                .font(Typo.mono(9.5))
                .foregroundStyle(Palette.dim)
            }
        }
        .padding(.vertical, 6)
        .contextMenu {
            Button { act("start") } label: { Label("启动", systemImage: "play.fill") }
            Button { act("stop") } label: { Label("停止", systemImage: "stop.fill") }
            Button { act("restart") } label: { Label("重启", systemImage: "arrow.clockwise") }
        }
        .alert(actionTitle, isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("确认", role: .destructive) { Task { await run() } }
        } message: { Text(result.isEmpty ? "对 \(item.label ?? item.unit ?? "") 执行 \(pending)，将记入审计日志。" : result) }
    }
    @EnvironmentObject private var store: AppStore
    @State private var confirm = false
    @State private var pending = ""
    @State private var result = ""
    private var actionTitle: String { pending.isEmpty ? "服务操作" : "\(pending) 服务" }
    private func act(_ a: String) { pending = a; result = ""; confirm = true }
    private func run() async {
        do { result = try await store.client.postAction(config: store.config, path: "/api/v1/services/action", body: ["unit": item.unit ?? "", "action": pending]); await store.loadServices() }
        catch { result = (error as? APIError)?.message ?? error.localizedDescription }
        confirm = true; pending = ""
    }
}

// MARK: 服务器重启（v2.2）
struct ServerRestartCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var confirm1 = false
    @State private var confirm2 = false
    @State private var result = ""
    var body: some View {
        GlassPanel(tint: Palette.red, padding: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("服务器重启").font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                    Text(result.isEmpty ? "双重确认 · 记入审计 · 重启后自动重连" : result).font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                }
                Spacer()
                Button(role: .destructive) { confirm1 = true } label: { Label("重启", systemImage: "power") }
                    .buttonStyle(.borderedProminent).tint(Palette.red)
            }
        }
        .alert("重启服务器？", isPresented: $confirm1) {
            Button("取消", role: .cancel) {}
            Button("继续", role: .destructive) { confirm2 = true }
        } message: { Text("所有服务将中断数分钟，DeepTutor 学习也会暂停。") }
        .alert("再次确认重启", isPresented: $confirm2) {
            Button("取消", role: .cancel) {}
            Button("立即重启", role: .destructive) { Task { await run() } }
        } message: { Text("此操作记入审计日志。") }
    }
    private func run() async {
        do { result = try await store.client.postAction(config: store.config, path: "/api/v1/server/restart", body: ["confirm": "true"]) }
        catch { result = (error as? APIError)?.message ?? error.localizedDescription }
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
        GlassPanel {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeader(
                    title: "额度",
                    trailing: store.summary.value?.llm?.statsDate,
                    symbol: "gauge.with.dots.needle.33percent"
                )
                if let summaryText {
                    Text(summaryText)
                        .font(Typo.mono(12))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("后端暂未读到 fallback 统计文件，额度显示为未知。不做推测。")
                        .font(Typo.ui(12))
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if store.summary.value?.llm?.stale.bool == true {
                    Text("统计日期 \(store.summary.value?.llm?.statsDate ?? "unknown")（非今日）：今日调用量未知，不显示 0")
                        .font(Typo.mono(10))
                        .foregroundStyle(Palette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if let pushed = store.summary.value?.alerts?.pushed24h, !pushed.isUnknown {
                        TagChip(text: "24h 推送 \(pushed.display)", color: Palette.blue)
                    }
                    if let sil = store.summary.value?.alerts?.silenced24h, !sil.isUnknown {
                        TagChip(text: "静默 \(sil.display)", color: Palette.purple)
                    }
                    if let m = store.summary.value?.alerts?.maintenance24h, !m.isUnknown {
                        TagChip(text: "维护 \(m.display)", color: Palette.amber)
                    }
                }
            }
        }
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
            Text("只读 · TLS 1.2+ · token 存 Keychain")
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
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                LoadingRow(text: "等待配置服务器…")
                Text("配置完成后这里会显示整体状态灯、DeepTutor 卡、体征、服务列表与额度摘要。")
                    .font(Typo.ui(12))
                    .foregroundStyle(Palette.dim)
            }
        }
    }
}
