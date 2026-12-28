import SwiftUI

// MARK: - AllTime 六模块根导航（Phase3 基础框架）
//
// 底部固定六模块：总览, 计划, 学习, 健康, 基础设施, 设置（设置最右）。
// 总览是首页：日期问候 + 今日摘要 + 计划/学习/健康/基础设施四个入口。
// 基础设施把服务器与AI、云盘收进同一页，顶部胶囊二选一，只渲染选中的那个；
// 旧 TeamModuleView/CloudModuleView 代码保留不删，原有功能不丢。
// 每个模块只拥有一个 NavigationStack；模块内二级页用顶部胶囊切换，
// 三级详情在同一栈内 push。首屏数据来自 /api/v1/superapp/overview。

struct SuperAppRootView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var overview = SuperAppStore.shared
    @State private var didInitialLoad = false
    @State private var loadedConfigRevision = -1

    var body: some View {
        ZStack(alignment: .bottom) {
            Palette.bg
                .ignoresSafeArea()
            selectedModule

            SuperAppTabBar(selection: $store.selectedTab, hasUpdate: store.hasAppUpdate)
        }
        .task(id: "\(store.isConfigured)-\(store.configRevision)") {
            guard store.isConfigured else {
                didInitialLoad = false
                return
            }
            let force = !didInitialLoad || loadedConfigRevision != store.configRevision
            await overview.refresh(force: force)
            if Task.isCancelled { return }
            didInitialLoad = true
            loadedConfigRevision = store.configRevision
        }
    }

    @ViewBuilder
    private var selectedModule: some View {
        switch store.selectedTab {
        case SuperAppTab.dashboard.rawValue:
            DashboardModuleView()
                .environment(\.superAppTabActive, true)
        case SuperAppTab.plan.rawValue:
            PlanOverviewModuleView()
                .environment(\.superAppTabActive, true)
        case SuperAppTab.learning.rawValue:
            LearningHomeView()
                .environment(\.superAppTabActive, true)
        case SuperAppTab.health.rawValue:
            HealthModuleView()
                .environment(\.superAppTabActive, true)
        case SuperAppTab.infrastructure.rawValue:
            InfrastructureModuleView()
                .environment(\.superAppTabActive, true)
        case SuperAppTab.settings.rawValue:
            SettingsModuleView()
                .environment(\.superAppTabActive, true)
        default:
            DashboardModuleView()
                .environment(\.superAppTabActive, true)
        }
    }
}

private struct SuperAppTabActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var superAppTabActive: Bool {
        get { self[SuperAppTabActiveKey.self] }
        set { self[SuperAppTabActiveKey.self] = newValue }
    }
}

// MARK: - 自定义底部六 tab 栏

private struct SuperAppTabBar: View {
    @Binding var selection: Int
    let hasUpdate: Bool

    @Environment(\.colorScheme) private var colorScheme

    static let height: CGFloat = 68
    static let bottomMargin: CGFloat = 18
    static let contentInset: CGFloat = height + bottomMargin + Space.md

    var body: some View {
        HStack(spacing: 0) {
            item(.dashboard, badge: false)
            item(.plan, badge: false)
            item(.learning, badge: false)
            item(.health, badge: false)
            item(.infrastructure, badge: false)
            item(.settings, badge: hasUpdate)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(Capsule(style: .continuous).fill(.regularMaterial))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Palette.stroke.opacity(0.8) : Color.white.opacity(0.78),
                    lineWidth: 0.5
                )
        )
        .padding(.horizontal, 18)
        .padding(.bottom, Self.bottomMargin)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func item(_ tab: SuperAppTab, badge: Bool) -> some View {
        let selected = selection == tab.rawValue
        return Button {
            selection = tab.rawValue
        } label: {
            VStack(spacing: Space.xxs) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: tab.symbol)
                        .font(.system(.body, design: .rounded).weight(selected ? .semibold : .medium))
                        .symbolRenderingMode(.hierarchical)
                    if badge {
                        Text("新")
                            .font(Typo.ui(9, .bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Palette.danger))
                            .offset(x: 9, y: -6)
                    }
                }
                Text(tab.shortTitle)
                    .font(.caption.weight(selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? Palette.accent : (colorScheme == .dark ? Palette.text.opacity(0.82) : Palette.text.opacity(0.68)))
            .padding(.horizontal, 0)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(Palette.accent.opacity(colorScheme == .dark ? 0.24 : 0.14))
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(TabPressStyle())
        .accessibilityLabel(tab.shortTitle)
        .accessibilityValue(badge ? "有更新" : (selected ? "已选中" : "未选中"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct TabPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
    }
}

// MARK: - 总览

struct DashboardModuleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @State private var isRetrying = false

    private var lifeos: SuperAppLifeOSSection? { overview.overview?.lifeos }
    private var anki: SuperAppAnkiReview? { lifeos?.anki }
    private var news: SuperAppNews? { lifeos?.news }
    private var points: SuperAppPoints? { lifeos?.points }
    private var rings: SuperAppLifeOSSection.Rings? { lifeos?.rings }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: Date())
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "早上好"
        case 11..<14: return "中午好"
        case 14..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "夜深了"
        }
    }

    private var hasWeekTrend: Bool {
        guard let week = anki?.week, week.count >= 3 else { return false }
        return week.contains { day in day.reviews.map { reviews in reviews > 0 } ?? false }
    }

    private var hasPointsData: Bool {
        points != nil
    }

    private var lifeosStale: Bool {
        if !store.isConfigured { return true }
        if overview.error != nil { return true }
        if lifeos?.error != nil { return true }
        if (overview.overview?.staleSections ?? []).contains("lifeos") { return true }
        guard let updatedAt = overview.overview?.sectionLastSuccessAt["lifeos"] else {
            guard let loadedAt = overview.lastLoadedAt else { return lifeos != nil }
            return Date().timeIntervalSince(loadedAt) > 600
        }
        guard updatedAt.timeIntervalSince1970 > 0 else { return lifeos != nil }
        return Date().timeIntervalSince(updatedAt) > 600
    }

    private var ankiFailed: Bool {
        guard let anki = anki else { return false }
        return anki.ok != true || anki.error != nil
    }

    private var ankiOld: Bool {
        anki?.stale == true || ankiFailed || lifeosStale
    }

    private var dataIsStale: Bool {
        ankiOld || lifeosStale ||
            news?.ok == false || news?.error != nil ||
            points?.ok == false || points?.error != nil
    }

    private var updateText: String {
        guard let loadedAt = overview.overview?.sectionLastSuccessAt["lifeos"],
              loadedAt.timeIntervalSince1970 > 0 else { return "暂未更新" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        let time = formatter.string(from: loadedAt)
        return dataIsStale ? "上次更新于 \(time)" : "更新于 \(time)"
    }

    private var unavailableNote: String {
        if !store.isConfigured { return "暂未获取" }
        if overview.overview == nil && overview.error == nil { return "加载中" }
        return "暂未获取"
    }

    private var isAllCaughtUpTail: Bool {
        guard !dataIsStale else { return false }
        let isDegraded = overview.meta?.degraded == true
        guard !isDegraded else { return false }
        guard let anki = anki else { return false }
        let ankiStale = anki.stale == true
        let ankiOk = anki.ok == true
        let ankiNoError = anki.error == nil
        let ankiHasDue = (anki.dueReview ?? -1) >= 0
        let ankiReady = ankiOk && ankiNoError && !ankiStale && ankiHasDue
        guard ankiReady else { return false }
        guard let week = anki.week else { return false }
        guard !week.contains(where: { $0.reviews == nil || ($0.reviews ?? 0) < 0 }) else { return false }
        let newsOk = news?.ok == true
        let newsNoError = news?.error == nil
        let newsHasItems = news?.items != nil
        let newsHasCount = (news?.todayCount ?? -1) >= 0
        let newsReady = newsOk && newsNoError && newsHasItems && newsHasCount
        guard newsReady else { return false }
        guard news?.items?.isEmpty == false || news?.todayCount == 0 else { return false }
        guard let points = points else { return true }
        let pointsOk = points.ok == true
        let pointsNoError = points.error == nil
        let pointsReady = pointsOk && pointsNoError
        return pointsReady
    }

    private var newsSummaryValue: String {
        let known = news?.ok == true || news?.ok == false || news?.error != nil
        return known ? intText(news?.todayCount) : "—"
    }

    private var newsSummaryNote: String {
        if news?.error != nil || news?.ok == false {
            return intText(news?.todayCount) == "—" ? "暂未获取" : "上次结果"
        }
        guard let count = news?.todayCount, count >= 0 else { return unavailableNote }
        if news?.ok != true { return "暂未获取" }
        if lifeosStale { return "上次结果" }
        return count == 0 ? "今日暂无新资讯" : "今日数量"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: Space.groupGap) {
                        Text(dateText)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)

                        if !store.isConfigured || overview.overview == nil {
                            OverviewStatusBanner()
                        } else if overview.error != nil || dataIsStale || overview.meta?.degraded == true {
                            HStack(spacing: Space.sm) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundStyle(Palette.warn)
                                Text("部分数据暂未更新，已保留上次结果")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.text)
                                Spacer(minLength: Space.xs)
                                Button {
                                    guard !isRetrying else { return }
                                    isRetrying = true
                                    Task {
                                        await overview.refresh(force: true)
                                        isRetrying = false
                                    }
                                } label: {
                                    Text(isRetrying ? "重试中" : "重试")
                                }
                                .font(Typo.ui(13, .semibold))
                                .foregroundStyle(isRetrying ? Palette.dim : Palette.accent)
                                .disabled(isRetrying)
                            }
                            .padding(.horizontal, Space.sm)
                            .frame(minHeight: 44)
                        }
                        summaryCard
                        entryList
                        newsCard
                        weekTrendCard
                        pointsCard
                        if !hasWeekTrend && !hasPointsData,
                           overview.overview != nil,
                           overview.error == nil,
                           !(overview.overview?.staleSections ?? []).contains("lifeos"),
                           isAllCaughtUpTail {
                            Text("今天的事项都在这里了")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                    .padding(.horizontal, Space.pageMargin)
                    .padding(.top, Space.xs)
                    .padding(.bottom, SuperAppTabBar.contentInset)
                }
            }
            .navigationTitle(greeting)
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                ATSectionHeader(title: "今日摘要", symbol: "square.grid.2x2")
                Spacer(minLength: Space.xs)
                if overview.lastLoadedAt != nil && dataIsStale {
                    Circle()
                        .fill(Palette.warn)
                        .frame(width: 6, height: 6)
                }
                Text(updateText)
                    .font(Typo.auxText)
                    .foregroundStyle(dataIsStale ? Palette.warn : Palette.dim)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.md), GridItem(.flexible(), spacing: Space.md)], spacing: Space.md) {
                summaryMetric(
                    title: "待复习",
                    value: intText(anki?.dueReview),
                    unit: "张",
                    note: intText(anki?.dueReview) == "—" ? unavailableNote : (ankiOld ? "上次结果" : "当前到期"),
                    tab: .learning
                )
                summaryMetric(
                    title: "今日资讯",
                    value: newsSummaryValue,
                    unit: "条",
                    note: newsSummaryNote,
                    tab: nil
                )
                summaryMetric(
                    title: "今日学习",
                    value: decimalText(anki?.todayMinutes ?? rings?.studyMinutes),
                    unit: "分钟",
                    note: decimalText(anki?.todayMinutes ?? rings?.studyMinutes) == "—" ? unavailableNote : ((anki?.todayMinutes != nil ? ankiOld : lifeosStale) ? "上次结果" : "今日已记录"),
                    tab: .learning
                )
                summaryMetric(
                    title: "步数",
                    value: intText(rings?.steps),
                    unit: "步",
                    note: intText(rings?.steps) == "—" ? unavailableNote : (lifeosStale ? "上次结果" : "今日累计"),
                    tab: .health
                )
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(DashboardGlassModifier())
    }

    private func summaryMetric(title: String, value: String, unit: String, note: String, tab: SuperAppTab?) -> some View {
        Group {
            if let tab {
                Button {
                    store.selectedTab = tab.rawValue
                } label: {
                    metricCell(title: title, value: value, unit: unit, note: note)
                }
                .buttonStyle(.plain)
            } else {
                metricCell(title: title, value: value, unit: unit, note: note)
            }
        }
    }

    private func metricCell(title: String, value: String, unit: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(value)
                    .font(Typo.coreNumber)
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                Text(unit)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
            Text(note)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func metric(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(value)
                    .font(Typo.coreNumber)
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                Text(unit)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
            Text(title)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }

    private var entryList: some View {
        VStack(spacing: 0) {
            entryRow(
                title: "计划",
                symbol: "checklist",
                summary: "今日计划暂未接入",
                summaryColor: Palette.dim,
                tab: .plan
            )
            Divider().padding(.leading, 52)
            entryRow(
                title: "学习",
                symbol: "book.closed",
                summary: learningSummary,
                summaryColor: learningSummary == "学习数据暂未获取" ? Palette.dim : Palette.text,
                tab: .learning
            )
            Divider().padding(.leading, 52)
            entryRow(
                title: "健康",
                symbol: "heart.text.square",
                summary: healthSummary,
                summaryColor: healthSummary == "健康数据暂未同步" ? Palette.dim : Palette.text,
                tab: .health
            )
            Divider().padding(.leading, 52)
            entryRow(
                title: "基础设施",
                symbol: "externaldrive.connected.to.line.below",
                summary: infrastructureSummary,
                summaryColor: infrastructureAbnormal ? Palette.warn : Palette.dim,
                tab: .infrastructure
            )
        }
        .padding(.horizontal, Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(DashboardGlassModifier())
    }

    private var learningSummary: String {
        var parts: [String] = []
        if let due = anki?.dueReview { parts.append("待复习 \(intText(due)) 张") }
        if let minutes = anki?.todayMinutes ?? rings?.studyMinutes {
            if minutes.isFinite, minutes >= 0 {
                parts.append("今日学习 \(Int(minutes.rounded())) 分钟")
            } else {
                parts.append("今日学习 — 分钟")
            }
        }
        guard !parts.isEmpty else { return "学习数据暂未获取" }
        let dueStale = anki?.dueReview != nil && ankiOld
        let minutesStale = (anki?.todayMinutes ?? rings?.studyMinutes) != nil && ((anki?.todayMinutes != nil) ? ankiOld : lifeosStale)
        let summary = parts.joined(separator: " · ")
        return (dueStale || minutesStale) ? summary + " · 上次结果" : summary
    }

    private var healthSummary: String {
        var parts: [String] = []
        if let steps = rings?.steps { parts.append("步数 \(intText(steps))") }
        if let kcal = rings?.activeKcal {
            if kcal.isFinite, kcal >= 0 {
                parts.append("活动 \(Int(kcal.rounded())) kcal")
            } else {
                parts.append("活动 — kcal")
            }
        }
        guard !parts.isEmpty else { return "健康数据暂未同步" }
        let summary = parts.joined(separator: " · ")
        return lifeosStale ? summary + " · 上次结果" : summary
    }

    private var infrastructureSummary: String {
        var parts: [String] = []
        if overview.overview?.team?.error == nil,
           let monitor = overview.overview?.team?.monitor,
           let ok = monitor.coreOk, ok >= 0,
           let total = monitor.coreTotal, total > 0, ok <= total {
            parts.append(ok == total ? "核心正常" : "核心异常 \(total - ok) 项")
            if let services = monitor.services {
                if let sOk = services.okCount, let sTotal = services.total,
                   sOk >= 0, sTotal > 0, sOk <= sTotal {
                    if sOk < sTotal {
                        parts.append("服务异常 \(sTotal - sOk) 项")
                    }
                } else {
                    parts.append("服务状态暂未获取")
                }
            } else {
                parts.append("服务状态暂未获取")
            }
        } else if overview.overview?.team?.error == nil,
                  let services = overview.overview?.team?.monitor?.services,
                  let ok = services.okCount, ok >= 0,
                  let total = services.total, total > 0, ok <= total {
            parts.append("核心状态暂未获取")
            parts.append(ok == total ? "服务正常" : "服务异常 \(total - ok) 项")
        } else {
            parts.append("健康检查暂未获取")
        }
        let teamOk = overview.overview?.team?.ok
        let teamError = overview.overview?.team?.error != nil
        if teamError {
            parts.append("团队暂未获取")
        } else if let ok = teamOk {
            parts.append(ok ? "团队正常" : "团队暂未获取")
        } else if overview.overview?.team != nil {
            parts.append("团队暂未获取")
        }
        let cloudOk = overview.overview?.cloud?.ok
        if let ok = cloudOk {
            parts.append(ok ? "云盘正常" : "云盘暂未获取")
        } else if overview.overview?.cloud != nil {
            parts.append("云盘暂未获取")
        }
        let teamStale = overview.overview?.staleSections.contains("team") == true
        let cloudStale = overview.overview?.staleSections.contains("cloud") == true
        let teamShown = !teamError && (teamOk != nil || overview.overview?.team?.monitor != nil)
        if overview.overview != nil && (!store.isConfigured || overview.error != nil || (teamShown && teamStale) || (cloudOk != nil && cloudStale)) {
            parts.append(overview.error != nil ? "上次结果" : "数据可能不是最新")
        }
        return parts.joined(separator: " · ")
    }

    private var infrastructureAbnormal: Bool {
        if overview.overview != nil && !store.isConfigured { return true }
        if overview.overview?.team?.error != nil { return true }
        if let monitor = overview.overview?.team?.monitor,
           let ok = monitor.coreOk, ok >= 0,
           let total = monitor.coreTotal, total > 0, ok < total {
            return true
        }
        if let services = overview.overview?.team?.monitor?.services,
           let ok = services.okCount, ok >= 0,
           let total = services.total, total > 0, ok < total {
            return true
        }
        if let ok = overview.overview?.team?.ok, !ok { return true }
        if let ok = overview.overview?.cloud?.ok, !ok { return true }
        return false
    }

    private func entryRow(title: String, symbol: String, summary: String, summaryColor: Color, tab: SuperAppTab) -> some View {
        Button {
            store.selectedTab = tab.rawValue
        } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: symbol)
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Palette.accent.opacity(0.12))
                    )
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title)
                        .font(Typo.bodyText.weight(.semibold))
                        .foregroundStyle(Palette.text)
                    Text(summary)
                        .font(Typo.auxText)
                        .foregroundStyle(summaryColor)
                        .lineLimit(2)
                }
                Spacer(minLength: Space.xs)
                Image(systemName: "chevron.right")
                    .font(Typo.ui(12, .semibold))
                    .foregroundStyle(Palette.dim)
            }
            .padding(.vertical, Space.sm)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("进入\(title)，\(summary)")
    }

    private var newsCard: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ATSectionHeader(title: "今日资讯", symbol: "newspaper")
            if (news?.ok != true || news?.error != nil || lifeosStale), !(news?.items ?? []).isEmpty {
                Text("内容可能不是最新")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
            if let items = news?.items, !items.isEmpty {
                ForEach(Array(items.prefix(3))) { item in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(item.title ?? "—")
                            .font(Typo.bodyText.weight(.medium))
                            .foregroundStyle(Palette.text)
                            .lineLimit(2)
                        if let at = item.at {
                            Text(shortTime(at))
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            } else {
                Text(newsEmptyText)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.dim)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(DashboardGlassModifier())
    }

    private var newsEmptyText: String {
        if news?.todayCount == 0, lifeosStale || overview.error != nil {
            return "上次结果：今日暂无新资讯"
        }
        if news?.error != nil || news?.ok == false || overview.error != nil { return "资讯暂未加载，请稍后重试" }
        if news?.ok != true { return "资讯列表暂未加载" }
        if news?.items == nil { return "资讯列表暂未加载" }
        if lifeosStale {
            if news?.todayCount == 0 { return "上次结果：今日暂无新资讯" }
            return "资讯列表暂未加载"
        }
        if news?.todayCount == 0 { return "今日暂无新资讯" }
        return "资讯列表暂未加载"
    }

    private var weekTrendCard: some View {
        Group {
            if hasWeekTrend, let week = anki?.week {
                VStack(alignment: .leading, spacing: Space.md) {
                    ATSectionHeader(title: "学习周趋势", symbol: "chart.bar")
                    if ankiOld {
                        Text("内容可能不是最新")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    if week.contains(where: { day in day.reviews == nil || (day.reviews ?? 0) < 0 }) {
                        Text("部分学习记录暂未获取")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    let maxReviews = max(week.compactMap { (day) -> Int? in day.reviews }.max() ?? 0, 1)
                    HStack(alignment: .bottom, spacing: Space.sm) {
                        ForEach(week) { day in
                            VStack(spacing: Space.xs) {
                                Text(intText(day.reviews))
                                    .font(Typo.auxText)
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.dim)
                                RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                                    .fill(Palette.accent.opacity(day.reviews.map { (reviews: Int) -> Double in reviews > 0 ? 0.82 : (reviews == 0 ? 0.2 : 0.0) } ?? 0.0))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: barHeight(day.reviews, maxReviews: maxReviews))
                                Text(weekdayText(day.date))
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 112, alignment: .bottom)
                }
                .padding(Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(DashboardGlassModifier())
            } else if let week = anki?.week, !week.isEmpty {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if ankiOld {
                        Text("内容可能不是最新")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    Text((week.contains(where: { day in day.reviews == nil || (day.reviews ?? 0) < 0 }) || ankiFailed) ? "学习记录暂未获取" : (week.count < 3 ? "记录满 3 天后生成趋势" : "近期暂无学习记录"))
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
            } else if anki?.week?.isEmpty == true {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if ankiOld {
                        Text("内容可能不是最新")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    Text(ankiFailed ? "学习记录暂未获取" : "近期暂无学习记录")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
            } else if anki != nil {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if ankiOld {
                        Text("内容可能不是最新")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    Text("学习记录暂未获取")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
            }
        }
    }

    private var pointsCard: some View {
        Group {
            if hasPointsData {
                VStack(alignment: .leading, spacing: Space.md) {
                    ATSectionHeader(title: "AI 积分", symbol: "sparkles")
                    HStack(spacing: Space.lg) {
                        metric(title: "今日已用", value: decimalText(points?.todayUsed), unit: "分")
                        metric(title: "当前余额", value: decimalText(points?.balance), unit: "分")
                    }
                    if points?.error != nil || points?.ok != true || lifeosStale || (decimalText(points?.todayUsed) == "—" && decimalText(points?.balance) == "—") {
                        Text((decimalText(points?.todayUsed) != "—" || decimalText(points?.balance) != "—") ? "内容可能不是最新" : "暂未获取")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    if let updated = points?.updatedAt {
                        Text((points?.error != nil || points?.ok != true || lifeosStale) ? "上次更新于 \(shortTime(updated))" : "更新于 \(shortTime(updated))")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                }
                .padding(Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(DashboardGlassModifier())
            }
        }
    }

    private func intText(_ value: Int?) -> String {
        guard let value, value >= 0 else { return "—" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private func decimalText(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private func barHeight(_ value: Int?, maxReviews: Int) -> CGFloat {
        guard let value, value > 0 else { return 4 }
        return max(8, CGFloat(value) / CGFloat(maxReviews) * 64)
    }

    private func weekdayText(_ raw: String?) -> String {
        guard let raw else { return "—" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("1970-01-01") else { return "—" }
        let parts = trimmed.split(separator: "-")
        return parts.last.flatMap { Int($0) }.map { "\($0)日" } ?? "—"
    }

    private func shortTime(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("1970-01-01") else { return "时间未知" }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: trimmed), date.timeIntervalSince1970 > 0 {
            let output = DateFormatter()
            output.locale = Locale(identifier: "zh_CN")
            let calendar = Calendar.current
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
            output.dateFormat = sameYear ? "MM-dd HH:mm" : "yyyy-MM-dd HH:mm"
            return output.string(from: date)
        }
        return "时间未知"
    }

    private struct DashboardGlassModifier: ViewModifier {
        @Environment(\.colorScheme) private var colorScheme

        func body(content: Content) -> some View {
            content
                .background(
                    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                        .fill(.ultraThinMaterial)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(colorScheme == .dark ? 0.08 : 0.78), Palette.stroke.opacity(0.55)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
        }
    }
}

// MARK: - 基础设施（服务器与AI + 云盘）

struct InfrastructureModuleView: View {
    @SceneStorage("phase3.infrastructure.sub") private var sub = "server"

    var body: some View {
        VStack(spacing: 0) {
            ModuleCapsuleBar(
                items: [(id: "server", title: "服务器与AI"), (id: "cloud", title: "云盘")],
                selection: $sub
            )
            if sub == "cloud" {
                CloudDriveModuleView()
            } else {
                ServerAIModuleView()
            }
        }
        .background(Palette.bg.ignoresSafeArea())
    }
}

// MARK: - 模块内二级胶囊

struct ModuleCapsuleBar: View {
    let items: [(id: String, title: String)]
    @Binding var selection: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.sm) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    let selected = selection == item.id
                    Button {
                        selection = item.id
                    } label: {
                        Text(item.title)
                            .font(selected ? Typo.bodyText.weight(.semibold) : Typo.bodyText.weight(.medium))
                            .foregroundStyle(selected ? Palette.accent : Palette.dim)
                            .padding(.horizontal, Space.md)
                            .padding(.vertical, Space.xs)
                            .frame(minHeight: 44)
                            .minimumScaleFactor(0.9)
                            .contentShape(Rectangle())
                            .background {
                                if selected {
                                    Capsule().fill(Palette.accent.opacity(0.18))
                                } else {
                                    Capsule().fill(Palette.panel)
                                }
                            }
                            .overlay(Capsule().strokeBorder(Palette.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityValue(selected ? "已选中" : "未选中")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, Space.pageMargin)
            .padding(.vertical, Space.xs)
        }
    }
}

/// 统一概览状态条：加载 / 错误 / 降级提示。
struct OverviewStatusBanner: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared

    var body: some View {
        if !store.isConfigured {
            ATCard { NotConfiguredView() }
        } else if let err = overview.error {
            ATCard {
                ErrorStateView(error: err.apiError) {
                    Task { await overview.refresh(force: true) }
                }
            }
        } else if overview.overview == nil {
            ATCard { ATLoadingRow(text: "读取统一概览…") }
        } else if overview.meta?.degraded == true {
            V22WriteError(text: {
                let warnings = (overview.meta?.warnings ?? [])
                    .map { $0.displayText }
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                return warnings.isEmpty ? "部分数据暂时不可用" : "部分数据暂时不可用：\(warnings.joined(separator: "；"))"
            }())
        } else if let loadedAt = overview.lastLoadedAt, loadedAt.timeIntervalSince1970 > 0 {
            Label {
                if (overview.overview?.staleSections ?? []).isEmpty && Date().timeIntervalSince(loadedAt) <= 600 {
                    Text("更新于 \(loadedAt, style: .time)")
                        .monospacedDigit()
                } else {
                    Text("上次更新于 \(loadedAt, style: .time)")
                        .monospacedDigit()
                }
            } icon: {
                Image(systemName: "clock")
            }
            .font(Typo.auxText)
            .foregroundStyle(Palette.dim)
        }
    }
}

// MARK: - 0 计划总览（暂挂原 LifeOS 内容，步骤2重做）

struct LifeOSModuleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @StateObject private var life = LifeOSStore()
    @SceneStorage("perf3.lifeos.sub") private var sub = "home"

    private var section: SuperAppLifeOSSection? { overview.overview?.lifeos }

    private var lifeosStaleForDisplay: Bool {
        if !store.isConfigured { return true }
        if section?.error != nil { return true }
        if (overview.overview?.staleSections ?? []).contains("lifeos") { return true }
        if let updatedAt = overview.overview?.sectionLastSuccessAt["lifeos"] {
            return Date().timeIntervalSince(updatedAt) > 600
        }
        if let loadedAt = overview.lastLoadedAt {
            return Date().timeIntervalSince(loadedAt) > 600
        }
        return section != nil
    }

    private var lifeosFreshWithinWindow: Bool {
        if let updatedAt = overview.overview?.sectionLastSuccessAt["lifeos"] {
            return Date().timeIntervalSince(updatedAt) <= 600
        }
        if let loadedAt = overview.lastLoadedAt {
            return Date().timeIntervalSince(loadedAt) <= 600
        }
        return false
    }

    private var lifeosNewsFresh: Bool {
        guard let news = section?.news else { return false }
        if !store.isConfigured { return false }
        if news.ok != true || news.error != nil { return false }
        if section?.error != nil || overview.error != nil { return false }
        if (overview.overview?.staleSections ?? []).contains("lifeos") { return false }
        return lifeosFreshWithinWindow
    }

    private var lifeosTodoUnavailable: Bool {
        if !store.isConfigured { return true }
        if overview.overview == nil { return true }
        if overview.error != nil { return true }
        if section == nil { return true }
        if section?.error != nil { return true }
        if (overview.overview?.staleSections ?? []).contains("lifeos") { return true }
        if let updatedAt = overview.overview?.sectionLastSuccessAt["lifeos"] {
            return Date().timeIntervalSince(updatedAt) > 600
        }
        if let loadedAt = overview.lastLoadedAt {
            return Date().timeIntervalSince(loadedAt) > 600
        }
        return true
    }

    /// 把统一 overview 的 lifeos 段映射为旧 LifeOSSummary 形状，注入设备端 Store（单一数据源）。
    private func injectedSummary() -> LifeOSSummary? {
        guard let sec = section else { return nil }
        var s = LifeOSSummary()
        if let a = sec.anki {
            var part = LifeOSSummary.AnkiPart()
            part.ok = a.ok
            part.error = a.error?.displayText
            part.source = a.source
            part.stale = a.stale
            part.ageS = a.ageSeconds
            part.cardsTotal = a.cardsTotal
            part.dueReview = a.dueReview
            part.newCards = a.newCards
            part.learning = a.learning
            part.todayReviews = a.todayReviews
            part.todayMinutes = a.todayMinutes
            part.totalHours = a.totalHours
            part.streakDays = a.streakDays
            part.week = a.week?.map { w in
                var d = LifeOSSummary.WeekDay(date: w.date ?? "—", reviews: w.reviews, minutes: w.minutes)
                return d
            }
            s.anki = part
        }
        if let n = sec.news {
            var part = LifeOSSummary.NewsPart()
            part.ok = n.ok
            part.error = n.error?.displayText
            part.todayPushes = n.items?.map { item in
                LifeOSSummary.NewsPart.Push(title: item.title ?? "—", score: item.score, at: item.at)
            }
            s.news = part
        }
        if let p = sec.points {
            var part = LifeOSSummary.PointsPart()
            part.ok = p.ok
            part.error = p.error?.displayText
            part.todayUsed = p.todayUsed
            part.teamBudget = p.teamBudget
            part.babyBudget = p.babyBudget
            part.babyUsed = p.babyUsed
            part.balance = p.balance
            part.note = p.note
            s.points = part
        }
        if let d = sec.deeptutor {
            var part = LifeOSSummary.DeepTutorPart()
            part.ok = d.ok
            part.status = d.status
            part.error = d.error?.displayText
            s.deeptutor = part
        }
        return s
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ModuleCapsuleBar(items: [("home", "首页圆环"), ("health", "健康"), ("life", "生活"), ("todo", "待办")], selection: $sub)
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.groupGap) {
                        OverviewStatusBanner()
                        if overview.error != nil, overview.overview != nil {
                            Text("刷新失败，显示的是上次数据")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                        } else if overview.overview != nil, lifeosStaleForDisplay {
                            Text("内容可能不是最新")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                        }
                        switch sub {
                        case "health": lifeHealthPage
                        case "life": lifeLifePage
                        case "todo": lifeTodoPage
                        default: lifeHomePage
                        }
                    }
                    .padding(.horizontal, Space.pageMargin)
                    .padding(.bottom, 104)
                }
                .scrollIndicators(.hidden)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("计划总览")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await overview.refresh()
                if Task.isCancelled { return }
                life.inject(summary: injectedSummary())
                await life.refreshHealth()
            }
            .onChange(of: overview.lastLoadedAt) { _, _ in
                life.inject(summary: injectedSummary())
            }
        }
    }

    private var lifeHomePage: some View {
        Group {
            let rings = section?.rings
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "今日圆环", symbol: "circle.dashed")
                    MetricRow(label: "学习时长（Anki）",
                              value: rings?.studyMinutes.map { (minutes: Double) -> String in
                                  minutes.isFinite && minutes >= 0 ? String(format: "%.0f 分钟", minutes) : "—"
                              } ?? "暂未获取")
                    MetricRow(label: "步数（HealthKit · 设备端）",
                              value: life.steps.map { "\($0) 步" } ?? "暂未获取")
                    MetricRow(label: "活动消耗（HealthKit · 设备端）",
                              value: life.activeKcal.map { "\($0) kcal" } ?? "暂未获取")
                    if let note = life.healthNote {
                        Text(note).font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                    if let err = section?.error {
                        V22WriteError(text: err.displayText)
                    }
                }
            }
            ATCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ATSectionHeader(title: "今日待办", symbol: "checklist")
                    let todoUnavailable = life.localTodosError != nil
                    if life.todos.isEmpty {
                        Text(life.localTodosError ?? (lifeosTodoUnavailable ? "待办暂未获取" : "0 项未完成 / 共 0 项"))
                            .font(Typo.ui(12.5)).foregroundStyle((todoUnavailable || lifeosTodoUnavailable) ? Palette.dim : Palette.text)
                    } else {
                        Text("\(life.todos.filter { !$0.done }.count) 项未完成 / 共 \(life.todos.count) 项\(todoUnavailable ? " · 上次结果" : "")")
                            .font(Typo.ui(12.5)).foregroundStyle(todoUnavailable ? Palette.dim : Palette.text)
                    }
                    Button("去待办") { sub = "todo" }.font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    private var lifeHealthPage: some View {
        Group {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "HealthKit（仅设备端读取）", symbol: "heart.fill")
                    MetricRow(label: "步数", value: life.steps.map { "\($0)" } ?? "暂未获取")
                    MetricRow(label: "活动消耗", value: life.activeKcal.map { "\($0) kcal" } ?? "暂未获取")
                    MetricRow(label: "睡眠", value: life.sleepMinutes.map { "\($0 / 60)h \($0 % 60)min" } ?? "暂未获取")
                    if let note = life.healthNote {
                        Text(note).font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                    Text(section?.health?.note ?? "健康数据仅设备端读取，不上传服务器。")
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                }
            }
            LifeOSHealthView(store: life)
        }
    }

    private var lifeLifePage: some View {
        Group {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "今日新闻", symbol: "newspaper")
                    if lifeosNewsFresh, let news = section?.news {
                        if let items = news.items {
                            if items.isEmpty {
                                if news.todayCount == 0 {
                                    ATEmptyState(symbol: "newspaper", message: "今天还没有新闻")
                                } else {
                                    ATEmptyState(symbol: "newspaper", message: "新闻数据暂未获取")
                                }
                            } else {
                                ForEach(items.prefix(5)) { item in
                                    Text("· \(item.title ?? "—")").font(Typo.bodyText).foregroundStyle(Palette.text)
                                }
                            }
                        } else {
                            ATEmptyState(symbol: "newspaper", message: "新闻数据暂未获取")
                        }
                    } else if overview.error == nil,
                              (!store.isConfigured || overview.overview != nil),
                              section?.news?.items == nil,
                              section?.news?.ok != false,
                              section?.news?.error == nil,
                              section?.error == nil {
                        ATEmptyState(symbol: "newspaper", message: "新闻数据暂未获取")
                    } else if let items = section?.news?.items, !items.isEmpty {
                        Text("内容可能不是最新")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        ForEach(items.prefix(5)) { item in
                            Text("· \(item.title ?? "—")").font(Typo.bodyText).foregroundStyle(Palette.text)
                        }
                    } else if section?.news?.items?.isEmpty == true,
                              section?.news?.todayCount == 0,
                              section?.news?.ok == true,
                              section?.news?.error == nil {
                        ATEmptyState(symbol: "newspaper", message: "上次结果：今天还没有新闻")
                    } else if overview.error == nil,
                              section?.news?.items?.isEmpty == true,
                              (section?.news?.ok == true || section?.news?.ok == nil),
                              section?.news?.error == nil,
                              section?.error == nil {
                        ATEmptyState(symbol: "newspaper", message: "新闻数据暂未获取")
                    } else if let err = section?.news?.error {
                        V22WriteError(text: err.displayText)
                    } else if let err = section?.error {
                        V22WriteError(text: err.displayText)
                    } else if let err = overview.error {
                        V22WriteError(text: err.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "读取失败" : err.message)
                    } else if section?.news?.ok == false {
                        ATEmptyState(symbol: "newspaper", message: "新闻数据暂时不可用")
                    } else if overview.overview != nil {
                        ATEmptyState(symbol: "newspaper", message: "新闻数据暂未获取")
                    } else {
                        ATLoadingRow(text: "新闻数据加载中…")
                    }
                }
            }
            LifeOSLifeView(store: life)
        }
    }

    private var lifeTodoPage: some View {
        LifeOSHomeView(store: life)
    }
}

// MARK: - 旧模型/团队（代码保留，步骤4并入服务器和AI资源）

struct TeamModuleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @SceneStorage("perf3.team.sub") private var sub = "dispatch"

    private var team: SuperAppTeamSection? { overview.overview?.team }

    private var teamStaleForDisplay: Bool {
        guard let data = overview.overview, team != nil else { return false }
        if data.staleSections.contains("team") { return true }
        if team?.error != nil { return true }
        if let updatedAt = data.sectionLastSuccessAt["team"] {
            return Date().timeIntervalSince(updatedAt) > 600
        }
        if let loadedAt = overview.lastLoadedAt {
            return Date().timeIntervalSince(loadedAt) > 600
        }
        return team != nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ModuleCapsuleBar(items: [("dispatch", "调度"), ("monitor", "监控总览"), ("members", "团队状态"), ("quota", "模型与积分"), ("resources", "资源事件")], selection: $sub)
                if sub == "members" {
                    CompanyView()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.groupGap) {
                            OverviewStatusBanner()
                            if (overview.error != nil || team?.error != nil || team?.ok == false), team != nil {
                                Text("刷新失败，显示的是上次数据")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.warn)
                            } else if overview.overview != nil, teamStaleForDisplay {
                                Text("内容可能不是最新")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            }
                            switch sub {
                            case "monitor": teamMonitorPage
                            case "quota": teamQuotaPage
                            case "resources": teamResourcesPage
                            default: DispatchVizView()
                            }
                        }
                        .padding(.horizontal, Space.pageMargin)
                        .padding(.bottom, Space.xxl)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("模型/团队")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let name = store.focusAgentName, !name.isEmpty { sub = "members" }
            }
            .onChange(of: store.focusAgentName) { newValue in
                if let name = newValue, !name.isEmpty { sub = "members" }
            }
        }
    }

    private var teamMonitorPage: some View {
        Group {
            if let m = team?.monitor {
                ATCard {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "服务器状态", trailing: StatusPalette.label(for: m.status),
                                      trailingColor: StatusPalette.color(for: m.status), symbol: "server.rack")
                        let coreText: String = {
                            guard let ok = m.coreOk, ok >= 0 else { return "未知" }
                            guard let total = m.coreTotal, total > 0 else { return "\(ok) 正常（总数未知）" }
                            return "\(ok)/\(total) 正常"
                        }()
                        MetricRow(label: "核心服务", value: coreText)
                        MetricRow(label: "DeepTutor", value: (m.deeptutor?.error != nil || m.deeptutor?.ok == false) ? "暂不可用" : (m.deeptutor?.overall ?? (m.deeptutor?.ok == true ? "ok" : "未知")))
                        MetricRow(label: "CPU", value: m.vitals.map { Fmt.pct($0.cpuPct) } ?? "—")
                        MetricRow(label: "内存", value: m.vitals.map { Fmt.pct($0.memPct) } ?? "—")
                        MetricRow(label: "磁盘", value: m.vitals.map { Fmt.pct($0.diskPct) } ?? "—")
                        let serviceText: String = {
                            guard let services = m.services else { return "未知" }
                            guard let ok = services.okCount, ok >= 0 else { return "未知" }
                            guard let total = services.total, total > 0 else { return "\(ok) 正常（总数未知）" }
                            return "\(ok)/\(total) 正常"
                        }()
                        MetricRow(label: "服务", value: serviceText)
                        ForEach(m.reasons ?? [], id: \.self) { r in
                            Text("· \(r)").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                }
                if overview.error != nil || team?.error != nil || team?.ok == false {
                    Text("刷新失败，显示的是上次数据")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                } else if teamStaleForDisplay {
                    Text("内容可能不是最新")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
            } else if overview.error != nil || team?.error != nil || team?.ok == false {
                ATCard { ATEmptyState(symbol: "exclamationmark.triangle", message: overview.error != nil ? "监控总览没加载出来" : "监控总览读取失败") }
            } else if overview.overview != nil {
                ATCard { ATEmptyState(symbol: "server.rack", message: "监控数据暂未获取") }
            } else {
                ATCard { ATLoadingRow(text: "读取监控总览…") }
            }
            if let err = team?.error { V22WriteError(text: err.displayText) }
        }
    }

    private var teamMembersPage: some View {
        Group {
            if let err = team?.error {
                V22WriteError(text: err.displayText)
            }
            if (overview.error != nil || team?.error != nil || team?.ok == false), (team?.company != nil || team?.tasks != nil) {
                Text("刷新失败，显示的是上次数据")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.warn)
            } else if (team?.company != nil || team?.tasks != nil), teamStaleForDisplay {
                Text("内容可能不是最新")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
            if team?.company == nil && team?.tasks == nil {
                if overview.overview == nil && overview.error == nil && team?.error == nil && (team?.ok ?? true) == true {
                    ATCard { ATLoadingRow(text: "读取团队状态…") }
                } else if overview.error != nil || team?.error != nil || team?.ok == false {
                    ATCard { ATEmptyState(symbol: "person.3.fill", message: "团队状态读取失败") }
                } else {
                    ATCard { ATEmptyState(symbol: "person.3.fill", message: "团队状态暂未获取") }
                }
            }
            if let c = team?.company {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "团队状态", trailing: c.online.flatMap { (online: Int) -> String? in
                            guard online >= 0 else { return nil }
                            return c.total.flatMap { (total: Int) -> String? in
                                guard total >= 0 else { return nil }
                                return "\(online)/\(total) 在线"
                            } ?? "\(online) 在线（总数未知）"
                        } ?? "在线数未知", symbol: "person.3.fill")
                        if c.members == nil {
                            Text("成员列表暂未获取")
                                .font(Typo.ui(12))
                                .foregroundStyle(Palette.dim)
                        }
                        ForEach(c.members ?? []) { m in
                            HStack(spacing: 8) {
                                Circle().fill(StatusPalette.color(for: m.state)).frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(m.name ?? "—").font(Typo.ui(12.5, .semibold)).foregroundStyle(Palette.text)
                                    Text(StatusPalette.teamLabel(for: m.state).contains("待命") ? (m.role ?? "—") : (m.currentTask ?? m.ideaText ?? m.role ?? "—"))
                                        .font(Typo.auxText).foregroundStyle(Palette.dim).lineLimit(1)
                                }
                                Spacer()
                                Text(StatusPalette.teamLabel(for: m.state)).font(Typo.auxText)
                                    .foregroundStyle(StatusPalette.color(for: m.state))
                            }
                        }
                    }
                }
            }
            if let t = team?.tasks {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "任务中心", trailing: t.count.flatMap { (count: Int) -> String? in count >= 0 ? "共 \(count)" : nil } ?? "总数未知", symbol: "checklist")
                        if t.byState == nil {
                            Text("任务状态分布暂未获取")
                                .font(Typo.ui(12))
                                .foregroundStyle(Palette.dim)
                        }
                        ForEach((t.byState ?? [:]).keys.sorted(), id: \.self) { k in
                            MetricRow(label: ["pending":"待处理","queued":"排队中","assigned":"已分配","running":"执行中","waiting_dependency":"等待依赖","awaiting_acceptance":"待验收","completed":"已完成","failed":"失败","cancelled":"已取消"][k] ?? k, value: t.byState?[k].flatMap { (count: Int) -> String? in count >= 0 ? "\(count)" : nil } ?? "未知")
                        }
                    }
                }
            }
        }
    }

    private var teamQuotaPage: some View {
        Group {
            let settingsUpdatedAt = overview.overview?.sectionLastSuccessAt["settings"]
            let settingsStale: Bool = (overview.overview?.staleSections ?? []).contains("settings") || (settingsUpdatedAt.map { $0.timeIntervalSince1970 <= 0 || Date().timeIntervalSince($0) > 600 } ?? (overview.lastLoadedAt.map { Date().timeIntervalSince($0) > 600 } ?? true))
            if let err = team?.error {
                V22WriteError(text: err.displayText)
            }
            if (overview.error != nil || team?.error != nil || team?.ok == false), (team?.resources != nil || overview.overview?.settings?.budget != nil) {
                Text("刷新失败，显示的是上次数据")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.warn)
            } else if (team?.resources != nil && teamStaleForDisplay) || (overview.overview?.settings?.budget != nil && settingsStale) {
                Text("内容可能不是最新")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
            if let r = team?.resources {
                ATCard {
                    VStack(alignment: .leading, spacing: 8) {
                        ATSectionHeader(title: "模型与积分", symbol: "cpu.fill")
                        MetricRow(label: "AI Provider", value: r.providers.map { p in
                            let total = p.total.flatMap { (count: Int) -> String? in count >= 0 ? String(count) : nil } ?? "未知"
                            let unknown = p.unknownCount.flatMap { (count: Int) -> String? in count >= 0 ? String(count) : nil } ?? "未知"
                            return "\(total) 个（未知 \(unknown)）"
                        } ?? "未知")
                        MetricRow(label: "New API 渠道", value: r.newApiChannels.map { p in
                            let total = p.total.flatMap { (count: Int) -> String? in count >= 0 ? String(count) : nil } ?? "未知"
                            let enabled = p.enabledCount.flatMap { (count: Int) -> String? in count >= 0 ? String(count) : nil } ?? "未知"
                            return "\(total) 个（启用 \(enabled)）"
                        } ?? "未知")
                        MetricRow(label: "wb2api 余额", value: r.wb2api.map { wb in wb.balance.map { String(format: "%.2f 积分", $0) } ?? "—" } ?? "未知")
                        if let wb = r.wb2api {
                            let src = wb.source ?? ""
                            let rawUpdated = wb.updatedAt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            let numericUpdated = Double(rawUpdated)
                            let updated = (rawUpdated.isEmpty || (numericUpdated ?? 1) <= 0 || rawUpdated.hasPrefix("1970-01-01")) ? "" : rawUpdated
                            let hasSource = !src.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            let partCandidates: [String?] = [
                                hasSource ? "来源：\(src)" : nil,
                                !updated.isEmpty ? "更新：\(updated)" : nil
                            ]
                            let parts: [String] = partCandidates.compactMap { (part: String?) -> String? in part }
                            if !parts.isEmpty {
                                Text(parts.joined(separator: " · "))
                                    .font(Typo.ui(11)).foregroundStyle(Palette.dim)
                            }
                        }
                    }
                }
            }
            if team?.resources == nil {
                if overview.overview == nil && overview.error == nil && team?.error == nil && (team?.ok ?? true) == true {
                    ATCard { ATLoadingRow(text: "读取模型与积分…") }
                } else {
                    ATCard { ATEmptyState(symbol: "cpu.fill", message: (overview.error != nil || team?.error != nil || team?.ok == false) ? "模型与积分读取失败" : "模型与积分暂未获取") }
                }
            }
            if let p = overview.overview?.settings?.budget {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "今日积分", symbol: "creditcard")
                        MetricRow(label: "今日已用", value: p.todayUsed.map { used in p.teamBudget.map { String(format: "%.2f / %d", used, $0) } ?? String(format: "%.2f 分（预算未知）", used) } ?? "暂未获取")
                        MetricRow(label: "宝宝额度", value: p.babyUsed.map { used in p.babyBudget.map { String(format: "%.2f / %d", used, $0) } ?? String(format: "%.2f 分（预算未知）", used) } ?? (p.babyBudget.map { "未单独记账 / \($0)" } ?? "未单独记账"))
                    }
                }
            }
        }
    }

    private var teamResourcesPage: some View {
        Group {
            if (overview.error != nil || team?.error != nil || team?.ok == false), team?.events != nil {
                Text("刷新失败，显示的是上次数据")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.warn)
            } else if team?.events != nil, teamStaleForDisplay {
                Text("内容可能不是最新")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
            if let e = team?.events {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "事件", trailing: e.count.flatMap { (count: Int) -> String? in count >= 0 ? "\(count) 条" : nil } ?? "条数未知", symbol: "list.bullet.rectangle")
                        if let items = e.items {
                            if items.isEmpty {
                                Text(e.count == 0 ? "暂无事件" : "事件暂未获取")
                                    .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                            } else {
                                ForEach(items.prefix(5)) { item in
                                    Text("· \(item.title ?? "—")").font(Typo.ui(12)).foregroundStyle(Palette.text).lineLimit(2)
                                }
                            }
                        } else {
                            Text("事件暂未获取")
                                .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                        }
                    }
                }
            } else if overview.overview == nil && overview.error == nil && team?.error == nil && (team?.ok ?? true) == true {
                ATCard { ATLoadingRow(text: "读取事件…") }
            } else {
                ATCard { ATEmptyState(symbol: "list.bullet.rectangle", message: (overview.error != nil || team?.error != nil || team?.ok == false) ? "事件读取失败" : "事件暂未获取") }
            }
            if let err = team?.error {
                V22WriteError(text: err.displayText)
            }
        }
    }
}

// MARK: - 1 学习

struct LearningModuleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @SceneStorage("perf3.learning.sub") private var sub = "anki"

    private var learning: SuperAppLearningSection? { overview.overview?.learning }

    private var ankiTrailing: String {
        let review = learning?.anki?.review
        if review?.ok == true && review?.error == nil { return "服务正常" }
        if overview.overview == nil && overview.error == nil { return "加载中" }
        if review == nil {
            if overview.error != nil { return "读取失败" }
            if learning == nil { return "状态未知" }
            return learning?.anki == nil ? "未配置" : "状态未知"
        }
        if review?.ok == false || review?.error != nil { return "服务异常" }
        return "状态未知"
    }

    private var deeptutorStatusText: String {
        if learning?.deeptutor?.error != nil { return "连接异常" }
        if learning?.deeptutor?.ok == false { return "服务暂不可用" }
        if learning?.deeptutor?.ok == true { return "服务正常" }
        if learning?.deeptutor == nil, overview.error != nil { return "读取失败" }
        return "状态未知"
    }

    private var deeptutorStatusColor: Color {
        if learning?.deeptutor?.error != nil || learning?.deeptutor?.ok == false || overview.error != nil {
            return Palette.warn
        }
        return Palette.dim
    }

    private var learningStaleForDisplay: Bool {
        if (overview.overview?.staleSections ?? []).contains("learning") { return true }
        if let updatedAt = overview.overview?.sectionLastSuccessAt["learning"] {
            return updatedAt.timeIntervalSince1970 <= 0 || Date().timeIntervalSince(updatedAt) > 600
        }
        if let loadedAt = overview.lastLoadedAt {
            return Date().timeIntervalSince(loadedAt) > 600
        }
        return learning != nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ModuleCapsuleBar(items: [("anki", "Anki 复习"), ("deeptutor", "DeepTutor"), ("language", "语言频道")], selection: $sub)
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.groupGap) {
                        OverviewStatusBanner()
                        switch sub {
                        case "deeptutor": deeptutorPage
                        case "language": languagePage
                        default: ankiPage
                        }
                    }
                    .padding(.horizontal, Space.pageMargin)
                    .padding(.bottom, 168)
                }
                .scrollIndicators(.hidden)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("学习")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
    }

    private var ankiPage: some View {
        Group {
            let review = learning?.anki?.review
            ATCard {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Anki 复习", trailing: ankiTrailing, symbol: "book.fill")
                    if let r = review, r.ok == true, r.error == nil {
                        MetricRow(label: "今日学习（自动记录）", value: r.todayMinutes.map { $0.isFinite && $0 >= 0 ? String(format: "%.0f 分钟", $0) : "—" } ?? "—")
                        MetricRow(label: "待复习", value: r.dueReview.map { $0 >= 0 ? "\($0) 张" : "—" } ?? "—")
                        MetricRow(label: "学习中", value: r.learning.map { $0 >= 0 ? "\($0) 张" : "—" } ?? "—")
                        MetricRow(label: "新卡", value: r.newCards.map { $0 >= 0 ? "\($0) 张" : "—" } ?? "—")
                        MetricRow(label: "总卡片", value: r.cardsTotal.map { $0 >= 0 ? "\($0) 张" : "—" } ?? "—")
                        if overview.error != nil {
                            Text("刷新失败，显示的是上次数据").font(Typo.auxText).foregroundStyle(Palette.warn)
                        } else if r.stale == true || learningStaleForDisplay {
                            Text("内容可能不是最新").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                        Text("今日学习时长为自动统计；「张」与「次」口径不同，不与学习计划互相换算。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        if let week = r.week, !week.isEmpty {
                            HStack(alignment: .bottom, spacing: 8) {
                                ForEach(week) { d in
                                    let rawDate = (d.date ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                    let dateLabel = rawDate.isEmpty || rawDate.hasPrefix("1970-01-01") ? "—" : String(rawDate.suffix(5))
                                    VStack(spacing: 3) {
                                        Text(d.minutes.map { $0.isFinite && $0 >= 0 ? String(format: "%.0f", $0) : "—" } ?? "—")
                                            .font(Typo.mono(10)).monospacedDigit().foregroundStyle(Palette.dim)
                                        RoundedRectangle(cornerRadius: Radius.xs)
                                            .fill(Palette.accent.opacity(0.75))
                                            .frame(width: 18, height: CGFloat(d.minutes.flatMap { (value: Double) -> Double? in value.isFinite && value >= 0 ? max(4, min(70, value * 2)) : nil } ?? 4))
                                        Text(dateLabel)
                                            .font(Typo.mono(10)).monospacedDigit().foregroundStyle(Palette.dim)
                                    }
                                }
                            }
                        }
                    } else if overview.overview == nil && overview.error == nil {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            ForEach(0..<5, id: \.self) { index in
                                RoundedRectangle(cornerRadius: Radius.xs)
                                    .fill(Palette.fieldBackground)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: index == 0 ? 18 : 14)
                            }
                        }
                        .padding(.vertical, Space.xs)
                        .accessibilityLabel("Anki 数据加载中")
                    } else {
                        ATEmptyState(symbol: "book.fill", message: review?.error?.displayText ?? (review == nil ? (overview.error != nil ? "Anki 数据读取失败" : (learning == nil ? "Anki 状态未知" : (learning?.anki == nil ? "Anki 尚未配置" : "Anki 状态未知"))) : (review?.ok == false ? "Anki 服务暂不可用" : "Anki 状态未知")))
                        if overview.error != nil, review != nil {
                            Text("刷新失败，上述状态来自上次数据").font(Typo.auxText).foregroundStyle(Palette.warn)
                        } else if overview.error == nil, review != nil, (review?.stale == true || learningStaleForDisplay) {
                            Text("内容可能不是最新").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                    if let urlString = learning?.links?.anki, let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                        Link("打开 Anki 入口", destination: url)
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                        if overview.error != nil, review == nil {
                            Text("刷新失败，显示的是上次数据")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                        }
                    } else if overview.overview == nil && overview.error == nil {
                        Text("入口加载中…").font(Typo.auxText).foregroundStyle(Palette.dim)
                    } else if overview.error != nil {
                        Text("入口读取失败").font(Typo.auxText).foregroundStyle(Palette.warn)
                    } else {
                        Text("入口未配置").font(Typo.auxText).foregroundStyle(Palette.warn)
                    }
                }
            }
            let stats = learning?.anki?.stats
            if stats?.ok != true || stats?.error != nil {
                ATCard {
                    VStack(alignment: .leading, spacing: 4) {
                        ATSectionHeader(title: "Anki 统计", symbol: "chart.bar")
                        if overview.overview == nil && overview.error == nil && stats?.error == nil {
                            ATLoadingRow(text: "统计加载中…")
                        } else {
                            ATEmptyState(symbol: "chart.bar", message: stats?.error?.displayText ?? (stats?.ok == false ? "统计服务暂不可用" : (stats == nil ? (overview.error != nil ? "统计读取失败" : "统计暂未上报") : "统计状态未知")))
                        }
                        if overview.error != nil, stats != nil {
                            Text("刷新失败，显示的是上次数据").font(Typo.auxText).foregroundStyle(Palette.warn)
                        } else if overview.error == nil, stats != nil, learningStaleForDisplay {
                            Text("内容可能不是最新").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
        }
    }

    private var deeptutorPage: some View {
        ATCard {
            VStack(alignment: .leading, spacing: 8) {
                ATSectionHeader(title: "DeepTutor", symbol: "graduationcap.fill")
                if overview.overview == nil && overview.error == nil {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(0..<4, id: \.self) { index in
                            RoundedRectangle(cornerRadius: Radius.xs)
                                .fill(Palette.fieldBackground)
                                .frame(maxWidth: index == 0 ? 160 : .infinity)
                                .frame(height: 14)
                        }
                    }
                    .padding(.vertical, Space.xs)
                    .accessibilityLabel("DeepTutor 加载中")
                } else if learning?.deeptutor?.ok == true, learning?.deeptutor?.error == nil {
                    ATStatusDot(color: Palette.ok, text: "服务可用")
                    Text("到期题卡与错题是 DeepTutor 的不同统计口径，分别计数、不作换算。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                } else {
                    ATStatusDot(color: deeptutorStatusColor, text: deeptutorStatusText)
                }
                if let err = learning?.deeptutor?.error {
                    V22WriteError(text: err.displayText)
                }
                if overview.error != nil, learning?.deeptutor != nil {
                    Text("刷新失败，显示的是上次状态").font(Typo.auxText).foregroundStyle(Palette.warn)
                } else if overview.error == nil, learning?.deeptutor != nil, learningStaleForDisplay {
                    Text("内容可能不是最新").font(Typo.auxText).foregroundStyle(Palette.dim)
                }
                NavigationLink { DeepTutorNativeView() } label: {
                    Text("打开 DeepTutor")
                        .font(Typo.ui(15, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Palette.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                }
                .accessibilityHint("打开课程与题卡")
            }
        }
    }

    private var languagePage: some View {
        ATCard {
            VStack(alignment: .leading, spacing: 8) {
                ATSectionHeader(title: "语言频道", symbol: "waveform")
                if learning?.languageChannel?.available == true, learning?.languageChannel?.error == nil {
                    ATStatusDot(color: Palette.ok, text: "语言频道可用")
                } else if overview.overview == nil && overview.error == nil {
                    ATLoadingRow(text: "语言频道加载中…")
                } else if learning?.languageChannel?.error != nil {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(Palette.warn)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("语言频道暂不可用").font(Typo.ui(16, .semibold)).foregroundStyle(Palette.text)
                            Text("当前入口无法连接").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                } else if learning?.languageChannel != nil {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "waveform").foregroundStyle(Palette.dim)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(learning?.languageChannel?.available == false ? "语言频道暂不可用" : "语言频道状态未知").font(Typo.ui(16, .semibold)).foregroundStyle(Palette.text)
                            Text(learning?.languageChannel?.available == false ? "当前未开启或暂时无法使用" : "暂未上报可用状态").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                } else if overview.error != nil {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(Palette.warn)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("语言频道状态读取失败").font(Typo.ui(16, .semibold)).foregroundStyle(Palette.text)
                            Text("暂时无法获取状态，请稍后重试").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                } else if learning == nil {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "waveform").foregroundStyle(Palette.dim)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("语言频道状态未知").font(Typo.ui(16, .semibold)).foregroundStyle(Palette.text)
                            Text("暂未上报可用状态").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                } else {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "waveform").foregroundStyle(Palette.dim)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("尚未配置语言频道").font(Typo.ui(16, .semibold)).foregroundStyle(Palette.text)
                            Text("配置后可在这里查看学习内容").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                }
                if learning?.languageChannel?.available == true, learning?.languageChannel?.error == nil, let urlString = learning?.links?.languageChannel, let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                    Link("打开语言频道", destination: url)
                        .font(Typo.ui(15, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                if overview.error != nil, learning?.languageChannel != nil {
                    Text("刷新失败，显示的是上次状态").font(Typo.auxText).foregroundStyle(Palette.warn)
                } else if overview.error == nil, learning?.languageChannel != nil, learningStaleForDisplay {
                    Text("内容可能不是最新").font(Typo.auxText).foregroundStyle(Palette.warn)
                }
            }
        }
    }
}

// MARK: - 旧云盘（代码保留，去留未定）

struct CloudModuleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @SceneStorage("perf3.cloud.source") private var source = "server"

    private var sources: [SuperAppCloudSource] { overview.overview?.cloud?.sources ?? [] }
    private var current: SuperAppCloudSource? { sources.first { $0.id == source } ?? sources.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    OverviewStatusBanner()
                    let cloudUpdatedAt = overview.overview?.sectionLastSuccessAt["cloud"]
                    let cloudStale: Bool = (overview.overview?.staleSections ?? []).contains("cloud") || (cloudUpdatedAt.map { $0.timeIntervalSince1970 <= 0 || Date().timeIntervalSince($0) > 600 } ?? (overview.lastLoadedAt.map { Date().timeIntervalSince($0) > 600 } ?? (overview.overview?.cloud != nil)))
                    if (overview.error != nil || overview.overview?.cloud?.ok == false), !sources.isEmpty {
                        Text("刷新失败，显示的是上次数据")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    } else if overview.error == nil,
                              (overview.overview?.cloud?.ok == true || overview.overview?.cloud?.ok == nil),
                              cloudStale {
                        Text("内容可能不是最新")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    // 云盘源为空时由下方分支区分读取失败/暂无源/未获取
                    if !sources.isEmpty {
                        Picker("源", selection: $source) {
                            ForEach(sources) { s in
                                Text(s.label ?? s.id).tag(s.id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onAppear {
                            let ids = sources.map(\.id)
                            if !ids.isEmpty, !ids.contains(source), let first = ids.first { source = first }
                        }
                        .onChange(of: sources.map(\.id)) { _, ids in
                            if !ids.isEmpty, !ids.contains(source), let first = ids.first { source = first }
                        }
                    }
                    if let s = current {
                        ATCard {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionHeader(title: s.label ?? s.id,
                                              trailing: (s.isReachable == true && s.error == nil) ? "在线" : ((s.reachable == false || s.error != nil) ? "不可达" : "状态未知"),
                                              trailingColor: (s.isReachable == true && s.error == nil) ? Palette.ok : ((s.reachable == false || s.error != nil) ? Palette.danger : Palette.dim),
                                              symbol: "externaldrive")
                                if s.isReachable == true && s.error == nil {
                                    MetricRow(label: "配额", value: s.quota?.quotaBytes.map { Fmt.bytes($0) } ?? "—")
                                    MetricRow(label: "已用", value: s.quota?.usedBytes.map { Fmt.bytes($0) } ?? "—")
                                } else if s.reachable == false || s.error != nil {
                                    V22WriteError(text: s.error.map { err in "暂时无法连接该云盘源：\(err.displayText)" } ?? "暂时无法连接该云盘源")
                                } else {
                                    MetricRow(label: "配额", value: "—")
                                    MetricRow(label: "已用", value: "—")
                                    Text("在线状态未上报，配额暂不可确认")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                }
                                if overview.error != nil || overview.overview?.cloud?.ok == false {
                                    Text("刷新失败，显示的是上次云盘状态")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.warn)
                                } else if cloudStale {
                                    Text("内容可能不是最新")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.warn)
                                }
                            }
                        }
                    } else if overview.overview == nil && overview.error == nil {
                        ATCard { ATLoadingRow(text: "读取云盘源…") }
                    } else {
                        ATCard { ATEmptyState(symbol: "externaldrive", message: (overview.error != nil || overview.overview?.cloud?.ok == false) ? "云盘源读取失败" : ((overview.overview?.cloud?.ok == true && (overview.overview?.cloud?.sources)?.isEmpty == true) ? "暂无可用云盘源" : "云盘数据暂未获取")) }
                    }
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("云盘")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 4 设置

struct SettingsModuleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @SceneStorage("perf3.settings.sub") private var sub = "account"
    @State private var isBudgetReloading = false

    private var settings: SuperAppSettingsSection? { overview.overview?.settings }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ModuleCapsuleBar(items: [("account", "账号"), ("budget", "预算"), ("notify", "通知"), ("appearance", "外观")], selection: $sub)
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.groupGap) {
                        OverviewStatusBanner()
                        switch sub {
                        case "budget": budgetPage
                        case "notify": notifyPage
                        case "appearance": AppearanceSection()
                        default: accountPage
                        }
                    }
                    .padding(.horizontal, Space.pageMargin)
                    .padding(.bottom, 120)
                }
                .scrollIndicators(.hidden)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .task { await store.notifications.refreshPermission() }
        }
    }

    private var accountPage: some View {
        Group {
            ConnectionSection()
            TokenSection()
            AboutSection()
            DataAndAskSection()
        }
    }

    private var budgetPage: some View {
        Group {
            if store.isConfigured, let b = settings?.budget {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.md) {
                        ATSectionHeader(title: "今日积分预算", symbol: "creditcard.fill")
                        let settingsUpdatedAt = overview.overview?.sectionLastSuccessAt["settings"]
                        let settingsStale: Bool = (overview.overview?.staleSections ?? []).contains("settings") || (settingsUpdatedAt.map { $0.timeIntervalSince1970 <= 0 || Date().timeIntervalSince($0) > 600 } ?? (overview.lastLoadedAt.map { Date().timeIntervalSince($0) > 600 } ?? true))
                        if overview.error != nil {
                            Text("刷新失败，显示的是上次预算数据")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                        } else if settingsStale {
                            Text("内容可能不是最新")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                        }
                        if let used = b.todayUsed, let total = b.teamBudget, total > 0 {
                            let ratio = min(1, max(0, used / Double(total)))
                            let remaining = max(0, Double(total) - used)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(String(format: "剩余 %.2f 分", remaining))
                                        .font(Typo.ui(24, .semibold))
                                        .foregroundStyle(ratio >= 1 ? Palette.danger : Palette.text)
                                        .monospacedDigit()
                                    Spacer()
                                    Text(String(format: "已用 %.0f%%", used / Double(total) * 100))
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .monospacedDigit()
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Palette.accent.opacity(0.14))
                                        Capsule()
                                            .fill(ratio >= 1 ? Palette.danger : (ratio >= 0.8 ? Palette.warn : Palette.accent))
                                            .frame(width: geo.size.width * CGFloat(ratio))
                                    }
                                }
                                .frame(height: 8)
                                Text("今日已用 \(String(format: "%.2f", used)) / \(total) 分")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            }
                        } else {
                            MetricRow(label: "今日已用", value: b.todayUsed.map { String(format: "%.2f 分", $0) } ?? "—")
                            MetricRow(label: "团队每日预算", value: b.teamBudget.map { "\($0) 分" } ?? "—")
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("宝宝额度")
                                .font(Typo.ui(14, .semibold))
                                .foregroundStyle(Palette.text)
                            if let babyTotal = b.babyBudget, babyTotal > 0 {
                                MetricRow(label: b.babyUsed == nil ? "使用记录" : "已用", value: b.babyUsed.map { (used: Double) -> String in "\(String(format: "%.2f", used)) / \(babyTotal) 分" } ?? "—")
                                if let babyUsed = b.babyUsed {
                                    let babyRatio = min(1, max(0, babyUsed / Double(babyTotal)))
                                    MetricRow(label: "剩余", value: String(format: "%.2f 分", max(0, Double(babyTotal) - babyUsed)))
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Palette.blue.opacity(0.14))
                                            Capsule().fill(Palette.blue).frame(width: geo.size.width * CGFloat(babyRatio))
                                        }
                                    }
                                    .frame(height: 6)
                                }
                            } else if let babyTotal = b.babyBudget {
                                MetricRow(label: "宝宝每日预算", value: "\(babyTotal) 分")
                                if let used = b.babyUsed {
                                    MetricRow(label: "已用", value: String(format: "%.2f 分", used))
                                }
                            } else if let used = b.babyUsed {
                                MetricRow(label: "已用", value: String(format: "%.2f 分（预算未知）", used))
                                Text("未单独设置宝宝预算，不单独统计进度")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            } else {
                                Text("未单独设置宝宝预算，不单独统计进度")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            }
                        }

                        Divider()

                        MetricRow(label: "积分账户余额", value: b.balance.map { String(format: "%.2f 分", $0) } ?? "—")
                        if let note = b.note, !note.isEmpty {
                            Text(note).font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                }
            } else {
                ATCard {
                    VStack(alignment: .leading, spacing: 8) {
                        ATSectionHeader(title: "预算", symbol: "creditcard.fill")
                        if !store.isConfigured {
                            ATEmptyState(symbol: "creditcard.fill", message: "未配置服务器与 Token，无法读取预算。")
                        } else if overview.overview == nil && overview.error == nil {
                            ATLoadingRow(text: "读取预算…")
                        } else {
                            ATEmptyState(symbol: "creditcard.fill", message: overview.error != nil ? "预算读取失败，请重试。" : "还没拿到预算数据，请重新加载。")
                        }
                        Button {
                            guard !isBudgetReloading else { return }
                            isBudgetReloading = true
                            Task {
                                await overview.refresh(force: true)
                                isBudgetReloading = false
                            }
                        } label: {
                            Label(isBudgetReloading ? "加载中" : "重新加载", systemImage: "arrow.clockwise")
                                .font(Typo.ui(12, .medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Palette.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                                .foregroundStyle(isBudgetReloading ? Palette.dim : Palette.accent)
                        }
                        .buttonStyle(.plain)
                        .disabled(isBudgetReloading)
                    }
                }
            }
        }
    }

    private var notifyPage: some View {
        Group {
            NotificationsSection(notifications: store.notifications)
            QuietHoursSection()
            AlertPolicySection()

        }
    }
}

// MARK: - 2 健康（占位，内容待她拍板，步骤5）

struct HealthPlaceholderModuleView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.groupGap) {
                    OverviewStatusBanner()
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            ATEmptyState(symbol: "heart.fill", message: "健康模块正在准备中")
                        }
                    }
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, 104)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("健康")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Agent 集群状态（GET /api/v1/superapp/team/cluster）
//
// 她 2026-12-21 硬要求：快速实时看集群有没有响应、有没有错误、在没在干活。
// 合并 LangGraph 节点 + 现有团队三人；过期（stale）醒目标记，不假装在干活。
// 页面打开后每 10 秒轮询，心跳年龄本地逐秒跳动。

struct ClusterAgent: Decodable, Identifiable {
    let name: String
    let source: String?
    let status: String
    let rawStatus: String?
    let stale: Bool?
    let task: String?
    let lastError: String?
    let heartbeatAgeSeconds: Int?
    let stage: String?
    let stageLabel: String?
    let workingSeconds: Int?
    let idleSeconds: Int?
    let progress: Double?
    let hasTask: Bool?
    var id: String { (source ?? "") + "/" + name }
    enum CodingKeys: String, CodingKey {
        case name, source, status, stale, task, stage, progress
        case rawStatus = "raw_status"
        case lastError = "last_error"
        case heartbeatAgeSeconds = "heartbeat_age_seconds"
        case stageLabel = "stage_label"
        case workingSeconds = "working_seconds"
        case idleSeconds = "idle_seconds"
        case hasTask = "has_task"
    }
    var statusLabel: String {
        if stale == true { return "⚠ 已过期/无响应" }
        switch status {
        case "working": return "干活中"
        case "waiting_human": return "等人工"
        case "error": return "出错"
        case "stale": return "⚠ 已过期/无响应"
        case "idle": return "待命 · 没干活"
        default: return "状态未知"
        }
    }
    var statusColor: Color {
        if stale == true { return Palette.danger }
        switch status {
        case "working": return Palette.ok
        case "waiting_human": return Palette.warn
        case "error", "stale": return Palette.danger
        default: return Palette.dim
        }
    }
}

struct ClusterVerdict: Decodable {
    let working: Int?
    let idle: Int?
    let stale: Int?
    let error: Int?
    let waitingHuman: Int?
    let total: Int?
    let headline: String?
    enum CodingKeys: String, CodingKey {
        case working, idle, stale, error, total, headline
        case waitingHuman = "waiting_human"
    }
}

struct ClusterQueueItem: Decodable, Identifiable {
    let id: String
    let to: String?
    let title: String?
    let ageSeconds: Int?
    enum CodingKeys: String, CodingKey {
        case id, to, title
        case ageSeconds = "age_seconds"
    }
}

struct ClusterStage: Decodable, Identifiable {
    let key: String
    let label: String?
    let count: Int?
    let names: [String]?
    var id: String { key }
}

struct ClusterWorkflow: Decodable {
    let stages: [ClusterStage]?
    let queueCount: Int?
    let queueItems: [ClusterQueueItem]?
    enum CodingKeys: String, CodingKey {
        case stages
        case queueCount = "queue_count"
        case queueItems = "queue_items"
    }
}

struct ClusterConcurrency: Decodable {
    let wb2apiEstablished: Int?
    let calls5m: Int?
    let calls1m: Int?
    let lastCallAgeSeconds: Int?
    let ok: Bool?
    enum CodingKeys: String, CodingKey {
        case ok
        case wb2apiEstablished = "wb2api_established"
        case calls5m = "calls_5m"
        case calls1m = "calls_1m"
        case lastCallAgeSeconds = "last_call_age_seconds"
    }
}

struct ClusterStatus: Decodable {
    let ok: Bool?
    let agents: [ClusterAgent]?
    let summary: [String: Int]?
    let verdict: ClusterVerdict?
    let workflow: ClusterWorkflow?
    let concurrency: ClusterConcurrency?
}

@MainActor
final class ClusterStore: ObservableObject {
    @Published private(set) var agents: [ClusterAgent] = []
    @Published private(set) var verdict: ClusterVerdict?
    @Published private(set) var workflow: ClusterWorkflow?
    @Published private(set) var concurrency: ClusterConcurrency?
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var inFlight = false
    @Published var error: String?

    func load() async {
        guard !Task.isCancelled, !inFlight else { return }
        inFlight = true
        defer { inFlight = false }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return
        }
        do {
            let r: (data: ClusterStatus, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.teamCluster)
            if Task.isCancelled { return }
            if r.data.ok != true {
                error = r.data.ok == false ? "集群状态不可用" : "集群状态未知"
                return
            }
            guard let loadedAgents = r.data.agents else {
                error = "成员列表未上报"
                return
            }
            agents = loadedAgents
            verdict = r.data.verdict
            workflow = r.data.workflow
            concurrency = r.data.concurrency
            fetchedAt = Date()
            error = nil
        } catch let e as SuperAppAPIError {
            if Task.isCancelled { return }
            if case .cancelled = e { return }
            error = "读取集群状态失败"
        } catch {
            if Task.isCancelled { return }
            self.error = "读取集群状态失败"
        }
    }

    func poll() async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(nanoseconds: 10_000_000_000)
        }
    }
}

struct ClusterStatusPanel: View {
    @Environment(\.superAppTabActive) private var superAppTabActive
    @StateObject private var cluster = ClusterStore()
    @State private var heartbeatNow = Date()
    @State private var showIdleMembers = false
    @State private var selectedStage: String?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack {
                    SectionHeader(title: "Agent 集群", symbol: "point.3.connected.trianglepath.dotted")
                    Spacer()
                }
                if let err = cluster.error, cluster.agents.isEmpty, cluster.fetchedAt == nil {
                    HStack(spacing: Space.sm) {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                        Spacer(minLength: Space.xs)
                        Button("重试") { Task { await cluster.load() } }
                            .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                    }
                } else if cluster.agents.isEmpty && cluster.fetchedAt == nil {
                    ATLoadingRow(text: "读取集群状态…")
                } else {
                    if cluster.agents.isEmpty && cluster.error == nil && cluster.verdict == nil && cluster.workflow == nil && cluster.concurrency == nil {
                        ATEmptyState(symbol: "person.3", message: "还没有 Agent 数据")
                    }
                    if let err = cluster.error {
                        Label("刷新失败：\(err) · 显示上次数据", systemImage: "exclamationmark.triangle.fill")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: Space.md) {
                        verdictHeader
                        concurrencyRow
                        stagesView
                        queueView
                    }
                }
            }
        }
        .task(id: superAppTabActive) {
            guard superAppTabActive else { return }
            await cluster.poll()
        }
        .task(id: superAppTabActive) {
            guard superAppTabActive else { return }
            while !Task.isCancelled {
                heartbeatNow = Date()
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
        }
    }

    @ViewBuilder
    private var verdictHeader: some View {
        let v = cluster.verdict
        let localWorking = cluster.agents.isEmpty ? -1 : localCount("working")
        let working = max((v?.working).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } ?? localWorking, localWorking)
        let localIdle = cluster.agents.isEmpty ? -1 : localCount("idle")
        let idle = max((v?.idle).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } ?? localIdle, localIdle)
        let localStale = cluster.agents.isEmpty ? -1 : localCount("stale")
        let stale = max((v?.stale).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } ?? localStale, localStale)
        let localError = cluster.agents.isEmpty ? -1 : localCount("error")
        let error = max((v?.error).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } ?? localError, localError)
        let localWaiting = cluster.agents.isEmpty ? -1 : localCount("waiting_human")
        let waiting = max((v?.waitingHuman).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil } ?? localWaiting, localWaiting)
        let c = cluster.concurrency
        let liveConn: Int? = c?.ok == true ? c?.wb2apiEstablished : nil
        let liveCalls: Int? = c?.ok == true ? c?.calls5m : nil
        let agentUnknown = cluster.agents.filter { !["working", "waiting_human", "error", "stale", "idle"].contains(normalizedStage($0)) }.count
        let verdictCountsKnown = (v?.working ?? -1) >= 0 && (v?.idle ?? -1) >= 0 && (v?.stale ?? -1) >= 0 && (v?.error ?? -1) >= 0 && (v?.waitingHuman ?? -1) >= 0
        let knownVerdictCount = [working, idle, stale, error, waiting].filter { $0 >= 0 }.reduce(0, +)
        let verdictTotalKnown = (v?.total ?? -1) >= 0
        let verdictUnknown: Int? = (cluster.agents.isEmpty && verdictCountsKnown) ? (v?.total).flatMap { (total: Int) -> Int? in total >= knownVerdictCount ? total - knownVerdictCount : nil } : nil
        let unknown = agentUnknown + (verdictUnknown ?? 0)
        let verdictIncomplete = cluster.agents.isEmpty && (!verdictCountsKnown || verdictUnknown == nil)
        let countsComplete = unknown == 0 && !verdictIncomplete && (verdictCountsKnown || !cluster.agents.isEmpty) && (cluster.agents.isEmpty ? verdictTotalKnown : true)
        let headline: String = {
            if waiting > 0 { return unknown > 0 ? "\(waiting) 位成员等你处理，\(unknown) 位状态未知" : (verdictIncomplete ? "\(waiting) 位成员等你处理，其余状态未知" : "\(waiting) 位成员等你处理") }
            if error > 0 { return unknown > 0 ? "\(error) 位成员出错，\(unknown) 位状态未知" : (verdictIncomplete ? "\(error) 位成员出错，其余状态未知" : "\(error) 位成员出错") }
            if stale > 0 { return unknown > 0 ? "\(stale) 位成员超时无响应，\(unknown) 位状态未知" : (verdictIncomplete ? "\(stale) 位成员超时无响应，其余状态未知" : "\(stale) 位成员超时无响应") }
            if working == 0, unknown > 0 { return "\(unknown) 位成员状态未知" }
            if working > 0 {
                if unknown > 0 { return "\(working) 位成员正在工作，\(unknown) 位状态未知" }
                if cluster.agents.isEmpty && verdictIncomplete { return "\(working) 位成员正在工作，其余状态未知" }
                return "\(working) 位成员正在工作"
            }
            if cluster.agents.isEmpty && cluster.verdict == nil { return "暂无成员状态数据" }
            if cluster.agents.isEmpty && verdictIncomplete {
                return v?.working == nil ? "成员状态未上报，干活人数待确认" : "状态未知"
            }
            if cluster.agents.isEmpty && idle == 0 && (v?.total ?? -1) == 0 { return "暂无成员状态数据" }
            if let liveCalls = liveCalls, liveCalls > 0 { return "集群待命 · 近 5 分钟有 \(liveCalls) 次调用" }
            if let liveConn = liveConn, liveConn > 0 { return "集群待命 · 当前 \(liveConn) 个并发连接" }
            return "集群待命"
        }()
        VStack(alignment: .leading, spacing: 6) {
            Text(headline)
                .font(Typo.moduleTitle).foregroundStyle(Palette.text)
            if countsComplete {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xxs), count: 5), spacing: Space.xs) {
                    statusChip("干活", working, Palette.ok)
                    statusChip("待命", idle, Palette.dim)
                    statusChip("超时", stale, Palette.warn)
                    statusChip("出错", error, Palette.danger)
                    statusChip("等人工", waiting, Palette.warn)
                }
            }
        }
    }

    private func statusChip(_ label: String, _ count: Int, _ color: Color) -> some View {
        let key: String = label == "干活" ? "working" : label == "待命" ? "idle" : label == "超时" ? "stale" : label == "出错" ? "error" : "waiting_human"
        let selected = selectedStage == key
        return Button {
            selectedStage = selected ? nil : key
        } label: {
            VStack(spacing: Space.xxs) {
                Text("\(count)").font(Typo.ui(16, .semibold)).monospacedDigit()
                Text(label).font(Typo.ui(10, .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(count == 0 ? Palette.dim : Palette.text)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background((count == 0 ? Palette.dim : color).opacity(count == 0 ? 0.04 : 0.10))
            .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).stroke(selected ? color : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(count == 0 && !selected)
        .accessibilityLabel(count == 0 ? (selected ? "\(label) 0，取消筛选" : "\(label) 0，暂无成员") : "\(label) \(count)，\(selected ? "取消筛选" : "筛选成员")")
    }

    private var workingCount: Int {
        let local = cluster.agents.isEmpty ? -1 : localCount("working")
        let reported = (cluster.verdict?.working).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        return max(reported ?? local, local)
    }

    private func idleGroupSummary(_ members: [ClusterAgent], elapsed: Int) -> String {
        let idleValues = members.compactMap { (member: ClusterAgent) -> Int? in
            guard let value = member.idleSeconds, value >= 0 else { return nil }
            return value + elapsed
        }
        let heartbeatValues = members.compactMap { (member: ClusterAgent) -> Int? in
            guard let value = member.heartbeatAgeSeconds, value >= 0 else { return nil }
            return value + elapsed
        }
        let idleCountOK = idleValues.count == members.count
        let heartbeatCountOK = heartbeatValues.count == members.count
        guard idleCountOK, heartbeatCountOK else { return "个体状态见各行" }
        guard let idle = idleValues.first, let heartbeat = heartbeatValues.first else { return "个体状态见各行" }
        let idleUniform = idleValues.allSatisfy { $0 == idle }
        let heartbeatUniform = heartbeatValues.allSatisfy { $0 == heartbeat }
        guard idleUniform, heartbeatUniform else { return "个体状态见各行" }
        return "心跳均 \(ageText(heartbeat))前 · 均已待命 \(ageText(idle))"
    }

    private func idleGroupUniform(_ members: [ClusterAgent]) -> Bool {
        guard !members.isEmpty else { return false }
        let idleValues = members.compactMap { (member: ClusterAgent) -> Int? in
            guard let value = member.idleSeconds, value >= 0 else { return nil }
            return value
        }
        let heartbeatValues = members.compactMap { (member: ClusterAgent) -> Int? in
            guard let value = member.heartbeatAgeSeconds, value >= 0 else { return nil }
            return value
        }
        let idleCountOK = idleValues.count == members.count
        let heartbeatCountOK = heartbeatValues.count == members.count
        guard idleCountOK, heartbeatCountOK else { return false }
        guard let idle = idleValues.first, let heartbeat = heartbeatValues.first else { return false }
        return idleValues.allSatisfy { $0 == idle } && heartbeatValues.allSatisfy { $0 == heartbeat }
    }

    private var concurrencyRow: some View {
        let c = cluster.concurrency
        let failed = c?.ok == false
        let confirmed = c?.ok == true
        let missing = failed ? "读取失败" : "未上报"
        let established = confirmed ? (c?.wb2apiEstablished.flatMap { (value: Int) -> String? in value >= 0 ? "\(value)" : nil } ?? "未上报") : missing
        let elapsed = cluster.fetchedAt.map { max(0, Int(heartbeatNow.timeIntervalSince($0))) }
        let last = confirmed ? (c?.lastCallAgeSeconds.flatMap { (value: Int) -> String? in
            guard value >= 0, let elapsed = elapsed else { return nil }
            return "\(ageText(max(0, value + elapsed)))前"
        } ?? "未上报") : missing
        let note = (confirmed && c?.wb2apiEstablished == 0 && (c?.calls5m ?? -1) > 0) ? " · 按次调用，不占长连接" : ""
        let callsPart: String
        if failed {
            callsPart = "近 5 分钟调用读取失败"
        } else if confirmed, let calls = c?.calls5m, calls >= 0 {
            callsPart = "近 5 分钟调用 \(calls) 次"
        } else {
            callsPart = "近 5 分钟调用未上报"
        }
        let knownStages = ["working", "waiting_human", "error", "stale", "idle"]
        let v = cluster.verdict
        let countsKnown = (v?.working ?? -1) >= 0 && (v?.idle ?? -1) >= 0 && (v?.stale ?? -1) >= 0 && (v?.error ?? -1) >= 0 && (v?.waitingHuman ?? -1) >= 0
        let knownCount = [v?.working, v?.idle, v?.stale, v?.error, v?.waitingHuman].compactMap { (value: Int?) -> Int? in
            guard let value = value, value >= 0 else { return nil }
            return value
        }.reduce(0, +)
        let verdictUnknown: Int? = (cluster.agents.isEmpty && countsKnown) ? (v?.total).flatMap { (total: Int) -> Int? in total >= knownCount ? total - knownCount : nil } : nil
        let incomplete = cluster.agents.isEmpty && (!countsKnown || verdictUnknown == nil)
        let unknownCount = cluster.agents.filter { agent in !knownStages.contains(normalizedStage(agent)) }.count + (cluster.agents.isEmpty ? (verdictUnknown ?? 0) : 0)
        let workingKnown = (v?.working ?? -1) >= 0 || (!cluster.agents.isEmpty && unknownCount == 0)
        let workingPart: String
        if workingCount > 0 {
            workingPart = unknownCount > 0 ? "正在干活 \(workingCount) 人，\(unknownCount) 人状态未知" : (incomplete ? "正在干活 \(workingCount) 人，其余状态未知" : "正在干活 \(workingCount) 人")
        } else if unknownCount > 0 {
            workingPart = workingKnown ? "当前无人干活，其余状态未知" : "\(unknownCount) 人状态未知，干活人数待确认"
        } else {
            workingPart = workingKnown ? (incomplete ? "当前无人干活，其余状态未知" : "当前无人干活") : (incomplete ? "成员状态未上报，干活人数待确认" : "当前无人干活")
        }
        return Text("\(workingPart) · 并发连接 \(established) · \(callsPart) · 最近调用 \(last)\(note)")
            .font(Typo.auxText)
            .monospacedDigit()
            .foregroundStyle(c?.ok == false ? Palette.warn : Palette.dim)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var visibleStages: [ClusterStage] {
        stages.sorted { stageRank($0.key) < stageRank($1.key) }
            .filter { selectedStage == nil || $0.key == selectedStage }
    }

    private func stageRank(_ key: String) -> Int {
        switch key {
        case "waiting_human": return 0
        case "error": return 1
        case "stale": return 2
        case "working": return 3
        case "idle": return 5
        default: return 4
        }
    }

    private var stages: [ClusterStage] {
        let local = localStages()
        let base: [ClusterStage]
        if let s = cluster.workflow?.stages, !s.isEmpty {
            let localCounts = Dictionary(uniqueKeysWithValues: local.compactMap { (stage: ClusterStage) -> (String, Int)? in
                guard let count = stage.count, count >= 0 else { return nil }
                return (stage.key, count)
            })
            base = s.map { (stage: ClusterStage) -> ClusterStage in
                let reported = stage.count.flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
                let fallback = localCounts[stage.key]
                let count: Int? = (reported == nil && fallback == nil) ? nil : max(reported ?? 0, fallback ?? 0)
                return ClusterStage(key: stage.key, label: stage.label, count: count, names: stage.names)
            }
        } else {
            base = local
        }
        let known = Set(base.map { $0.key })
        let extras = local.filter { !known.contains($0.key) && (($0.count ?? 0) > 0 || !($0.names ?? []).isEmpty) }
        return base + extras
    }

    private func localStages() -> [ClusterStage] {
        let keys: [(String, String)] = [
            ("working", "干活中"),
            ("waiting_human", "等人工"),
            ("error", "出错"),
            ("stale", "超时无响应"),
            ("idle", "待命")
        ]
        let known = Set(keys.map { $0.0 })
        let unknown = Set(cluster.agents.map { normalizedStage($0) }).subtracting(known).sorted()
        let v = cluster.verdict
        let base: [ClusterStage] = keys.map { key, label in
            let members = cluster.agents.filter { normalizedStage($0) == key }
            let reported: Int?
            switch key {
            case "working": reported = v?.working
            case "waiting_human": reported = v?.waitingHuman
            case "error": reported = v?.error
            case "stale": reported = v?.stale
            case "idle": reported = v?.idle
            default: reported = nil
            }
            let count: Int?
            if !members.isEmpty {
                count = max(members.count, reported ?? 0)
            } else if let reported, reported >= 0 {
                count = reported
            } else if !cluster.agents.isEmpty {
                count = 0
            } else {
                count = nil
            }
            return ClusterStage(key: key, label: label, count: count, names: members.map(\.name))
        }
        return base + unknown.map { key in
            let members = cluster.agents.filter { normalizedStage($0) == key }
            return ClusterStage(key: key, label: nil, count: members.count, names: members.map(\.name))
        }
    }

    @ViewBuilder
    private var stagesView: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(visibleStages) { stage in
                let members = cluster.agents.filter { normalizedStage($0) == stage.key }
                let reportedCount = (stage.count).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
                let countUnknown = reportedCount == nil && members.isEmpty && (stage.names?.isEmpty ?? true)
                let count = max(reportedCount ?? 0, max(members.count, stage.names?.count ?? 0))
                if count > 0 || !members.isEmpty || countUnknown {
                    VStack(alignment: .leading, spacing: 6) {
                        if countUnknown {
                            HStack(spacing: 6) {
                                Text(stage.label ?? stageDefaultLabel(stage.key))
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.text)
                                Text("状态未知")
                                    .font(Typo.mono(11.5, .medium)).foregroundStyle(Palette.dim)
                            }
                        } else if stage.key == "idle" {
                            let elapsed = cluster.fetchedAt.map { max(0, Int(heartbeatNow.timeIntervalSince($0))) }
                            let idleValues = members.compactMap { (member: ClusterAgent) -> Int? in
                                guard let value = member.idleSeconds, value >= 0, let elapsed = elapsed else { return nil }
                                return value + elapsed
                            }
                            let maxIdle = (elapsed != nil && idleValues.count == members.count) ? idleValues.max() : nil
                            Button {
                                showIdleMembers.toggle()
                            } label: {
                                HStack(spacing: Space.xs) {
                                    Text("待命")
                                        .font(Typo.ui(12, .semibold))
                                        .foregroundStyle(Palette.dim)
                                    Text("\(count) 人")
                                        .font(Typo.mono(11.5, .medium)).monospacedDigit().foregroundStyle(Palette.dim)
                                    Spacer()
                                    Text(maxIdle.map { "最长待命 \(ageText($0))" } ?? (members.isEmpty ? "时长未上报" : "待命时长未上报"))
                                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim).lineLimit(1).minimumScaleFactor(0.85)
                                    Image(systemName: showIdleMembers ? "chevron.up" : "chevron.down")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Palette.dim)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(count) 名待命成员，\(showIdleMembers ? "点击收起" : "点击展开")")
                            if showIdleMembers {
                                let uniformIdle = idleGroupUniform(members)
                                let summaryShown = uniformIdle && elapsed != nil
                                if summaryShown, let elapsed = elapsed {
                                    Text(idleGroupSummary(members, elapsed: elapsed))
                                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                                }
                                ForEach(members) { agent in
                                    agentRow(agent, showIdleMeta: !summaryShown)
                                }
                                if members.isEmpty, let names = stage.names, !names.isEmpty {
                                    Text(names.joined(separator: "、"))
                                        .font(Typo.ui(11.5)).foregroundStyle(Palette.dim)
                                }
                            }
                        } else {
                            HStack(spacing: 6) {
                                Text(stage.label ?? stageDefaultLabel(stage.key))
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.text)
                                Text("\(count)人")
                                    .font(Typo.mono(11.5, .medium)).monospacedDigit().foregroundStyle(Palette.dim)
                            }
                            if stage.key == "stale" {
                                let elapsed = cluster.fetchedAt.map { max(0, Int(heartbeatNow.timeIntervalSince($0))) }
                                let ageValues = members.compactMap { (agent: ClusterAgent) -> Int? in
                                    guard let value = agent.heartbeatAgeSeconds, value >= 0, let elapsed = elapsed else { return nil }
                                    return value + elapsed
                                }
                                let maxAge = (elapsed != nil && ageValues.count == members.count) ? ageValues.max() : nil
                                let agePart = maxAge.map { " · 最久心跳 \(ageText(max(0, $0)))前" } ?? " · 最久心跳未上报"
                                Text("\(count) 人已超时\(agePart)")
                                    .font(Typo.ui(11.5)).foregroundStyle(Palette.danger)
                                ForEach(members) { agent in
                                    agentRow(agent)
                                }
                                if members.isEmpty, let names = stage.names, !names.isEmpty {
                                    Text(names.joined(separator: "、"))
                                        .font(Typo.ui(11.5)).foregroundStyle(Palette.dim)
                                }
                            } else {
                                ForEach(members) { agent in
                                    agentRow(agent)
                                }
                                if members.isEmpty, let names = stage.names, !names.isEmpty {
                                    Text(names.joined(separator: "、"))
                                        .font(Typo.ui(11.5)).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var queueView: some View {
        let items = cluster.workflow?.queueItems ?? []
        let reportedCount = (cluster.workflow?.queueCount).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
        let q = max(reportedCount ?? 0, items.count)
        let countUnknown = reportedCount == nil
        let elapsed = cluster.fetchedAt.map { max(0, Int(heartbeatNow.timeIntervalSince($0))) }
        if q > 0 || countUnknown {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(countUnknown ? "排队数量未上报" : "排队待派 \(q) 单")
                    .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.warn)
                ForEach(Array(items.prefix(3))) { item in
                    HStack(spacing: 8) {
                        Text(item.title ?? "未命名")
                            .font(Typo.ui(11.5)).foregroundStyle(Palette.text).lineLimit(1)
                        Spacer()
                        Text(item.ageSeconds.flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }.flatMap { (value: Int) -> String? in
                            guard let elapsed = elapsed else { return nil }
                            return "等待 \(ageText(max(0, value + elapsed)))"
                        } ?? "等待时长未上报")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                }
                if items.isEmpty && !countUnknown {
                    Text("排队明细暂未上报")
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                }
            }
        }
    }

    @ViewBuilder
    private func agentRow(_ agent: ClusterAgent, showIdleMeta: Bool = true) -> some View {
        let elapsed = cluster.fetchedAt.map { max(0, Int(heartbeatNow.timeIntervalSince($0))) }
        let heartbeatKnown = elapsed != nil && (agent.heartbeatAgeSeconds.map { (value: Int) -> Bool in value >= 0 } ?? false)
        let age = heartbeatKnown ? max(0, (agent.heartbeatAgeSeconds ?? 0) + (elapsed ?? 0)) : 0
        let stage = normalizedStage(agent)
        let stageColor: Color = stage == "stale" || stage == "error" ? Palette.danger : (stage == "working" ? Palette.ok : (stage == "waiting_human" ? Palette.warn : Palette.dim))
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(spacing: Space.sm) {
                Circle().fill(stageColor).frame(width: 9, height: 9)
                Text(agent.name.hasPrefix("集群 · ") ? String(agent.name.dropFirst(5)) : agent.name)
                    .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer()
                if stage != "idle" {
                    Text(displayStatus(agent, stage))
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(stageColor)
                }
            }
            HStack(spacing: 8) {
                if stage != "idle" || showIdleMeta {
                    Text(heartbeatKnown ? "心跳 \(ageText(age))前" : "心跳未上报")
                        .font(Typo.auxText).monospacedDigit()
                        .foregroundStyle(agent.stale == true || stage == "stale" ? Palette.danger : Palette.dim)
                }
                if stage == "working" {
                    Text(taskText(agent))
                        .font(Typo.auxText).foregroundStyle(Palette.dim).lineLimit(1)
                    if let ws = agent.workingSeconds, ws >= 0, let elapsed = elapsed {
                        Text("已干 \(ageText(ws + elapsed))")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                } else if stage == "idle" {
                    if showIdleMeta {
                        if let isec = agent.idleSeconds, isec >= 0, let elapsed = elapsed {
                            Text("已待命 \(ageText(isec + elapsed))")
                                .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                        } else {
                            Text("待命时长未上报")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                } else if let task = agent.task, !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(task).font(Typo.auxText).foregroundStyle(Palette.dim).lineLimit(1)
                }
            }
            if stage == "working" {
                if let p = agent.progress, p.isFinite, p >= 0 {
                    let clamped = min(p, 100)
                    HStack(spacing: 6) {
                        ProgressView(value: clamped, total: 100)
                            .frame(width: 90).tint(Palette.ok)
                        Text("\(Int(clamped.rounded()))%")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                } else {
                    Text(agent.progress == nil ? "进度未上报" : "进度 —")
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                }
            }
            if let err = agent.lastError, !err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("最近上报过错误，详情请在服务端查看")
                    .font(Typo.ui(11.5)).foregroundStyle(Palette.danger)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    private func taskText(_ agent: ClusterAgent) -> String {
        if let task = agent.task, !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return task }
        return "未上报任务"
    }

    private func displayStatus(_ agent: ClusterAgent, _ stage: String) -> String {
        if stage == "stale" { return "⚠ 超时无响应" }
        if stage == "idle" { return "待命 · 没干活" }
        if let label = agent.stageLabel, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return label }
        return stageDefaultLabel(stage)
    }

    private func normalizedStage(_ agent: ClusterAgent) -> String {
        if agent.stale == true { return "stale" }
        if let s = agent.stage?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return normalizedKey(s) }
        return normalizedKey(agent.status)
    }

    private func normalizedKey(_ raw: String) -> String {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "working", "waiting_human", "error", "stale", "idle": return key
        default: return key
        }
    }

    private func stageDefaultLabel(_ key: String) -> String {
        switch key {
        case "working": return "干活中"
        case "waiting_human": return "等人工"
        case "error": return "出错"
        case "stale": return "超时无响应"
        case "idle": return "待命 · 没干活"
        default: return "状态未知"
        }
    }

    private func localCount(_ key: String) -> Int {
        cluster.agents.filter { normalizedStage($0) == key }.count
    }

    private func fallbackHeadline(working: Int, idle: Int, stale: Int, error: Int, waiting: Int) -> String {
        if cluster.agents.isEmpty { return "成员状态未上报，干活人数待确认" }
        let known = ["working", "waiting_human", "error", "stale", "idle"]
        let unknown = cluster.agents.filter { !known.contains(normalizedStage($0)) }.count
        var parts: [String] = []
        parts.append(working > 0 ? "\(working)人干活中" : ((working < 0 || unknown > 0) ? "干活人数待确认" : "现在没人干活"))
        if idle > 0 {
            parts.append("\(idle)人待命(没干活)")
        } else if idle < 0 || unknown > 0 {
            parts.append("待命人数待确认")
        } else {
            parts.append("0人待命(没干活)")
        }
        if stale > 0 { parts.append("\(stale)人过期无响应") }
        if error > 0 { parts.append("\(error)人出错") }
        if waiting > 0 { parts.append("\(waiting)人等人工") }
        if unknown > 0 { parts.append("\(unknown)人未知阶段") }
        return parts.joined(separator: " · ")
    }

    private func ageText(_ seconds: Int) -> String {
        let seconds = max(0, seconds)
        if seconds < 60 { return "\(seconds)秒" }
        if seconds < 3600 { return "\(seconds / 60)分钟" }
        return String(format: "%.1f小时", Double(seconds) / 3600)
    }
}

// MARK: - 0 计划总览（AllTime 步骤2：今日计划+勾选+日记，AI 手动生成）
//
// 首屏即总览，不下滑找入口：日期/进度、今日计划勾选、手动添加、
// AI 生成（手动触发，生成时机她未拍板，不做自动）、日记。
// 数据走统一接口 plan/*，勾选与日记存服务器，重进保持。
// 旧 LifeOSModuleView/LifeOSViews 代码保留，健康/生活子视图后续步骤再迁。

struct PlanItem: Decodable, Identifiable {
    let id: String
    let title: String
    let category: String?
    let done: Bool
    let source: String?
    let createdAt: String?
    let reason: String?
    enum CodingKeys: String, CodingKey {
        case id, title, category, done, source, reason
        case createdAt = "created_at"
    }
    var categoryLabel: String {
        switch category {
        case "study": return "学习"
        case "life": return "生活"
        case "health": return "健康"
        default: return "其他"
        }
    }
}

struct PlanConfig: Decodable {
    let autoEnabled: Bool?
    let autoTime: String?
    enum CodingKeys: String, CodingKey {
        case autoEnabled = "auto_enabled"
        case autoTime = "auto_time"
    }
}

struct PlanToday: Decodable {
    let ok: Bool?
    let day: String?
    let items: [PlanItem]?
    let diary: String?
    let diaryUpdatedAt: String?
    let diaryRevision: Int?
    let doneCount: Int?
    let totalCount: Int?
    let generatedCount: Int?
    let generatedItems: [PlanItem]?
    let contextBasis: [String]?
    let contextNote: String?
    let generatedAt: String?
    let config: PlanConfig?
    enum CodingKeys: String, CodingKey {
        case ok, day, items, diary
        case diaryUpdatedAt = "diary_updated_at"
        case diaryRevision = "diary_revision"
        case doneCount = "done_count"
        case totalCount = "total_count"
        case generatedCount = "generated_count"
        case generatedItems = "generated_items"
        case contextBasis = "context_basis"
        case contextNote = "context_note"
        case generatedAt = "generated_at"
        case config
    }
}

func planBasisLabel(_ code: String) -> String {
    switch code {
    case "anki": return "Anki"
    case "news": return "新闻"
    case "deeptutor": return "DeepTutor"
    case "courses": return "DeepTutor 课程进度"
    case "health_weight": return "体重"
    case "week_completion": return "近7天完成率"
    case "yesterday_checks": return "昨日勾选"
    case "yesterday_diary": return "昨日日记"
    case "goals": return "长中短期目标"
    case "personal_kb": return "个人知识库（向量检索）"
    case "personal_kb_empty": return "个人知识库为空"
    case "personal_kb_degraded": return "个人知识库（降级取条目）"
    case "personal_kb_unavailable": return "个人知识库读取失败"
    default: return "其他参考信息"
    }
}

struct PlanGoal: Decodable, Identifiable {
    let id: String
    let title: String
    let horizon: String?
    let note: String?
    let source: String?
    let confirmed: Bool?
    var horizonKey: String {
        guard let h = horizon, !h.isEmpty else { return "unset" }
        if h == "unset" { return "unset" }
        return ["long", "mid", "short"].contains(h) ? h : "other"
    }
    var horizonLabel: String {
        switch horizonKey {
        case "long": return "远期"
        case "mid": return "中期"
        case "short": return "短期"
        case "unset": return "期限未设置"
        default: return "其他"
        }
    }
}

struct PlanGoals: Decodable {
    let ok: Bool?
    let goals: [PlanGoal]?
}

struct KBEntry: Decodable, Identifiable {
    let id: String
    let title: String
    let content: String?
    let category: String?
    let embeddingStatus: String?
    enum CodingKeys: String, CodingKey {
        case id, title, content, category
        case embeddingStatus = "embedding_status"
    }
    var categoryLabel: String {
        switch category {
        case "profile": return "画像"
        case "preference": return "偏好"
        case "study": return "学习"
        case "life": return "生活"
        case "health": return "健康"
        default: return "其他"
        }
    }
    var embeddingLabel: String {
        guard let status = embeddingStatus else { return "向量状态未知" }
        switch status {
        case "ready": return "已向量化"
        case "pending", "queued", "processing": return "向量待补"
        case "failed", "error": return "向量化失败"
        default: return "向量状态未知"
        }
    }
}

struct PlanKB: Decodable {
    let ok: Bool?
    let entries: [KBEntry]?
    let count: Int?
}

@MainActor
final class PlanStore: ObservableObject {
    @Published private(set) var today: PlanToday?
    @Published private(set) var goals: [PlanGoal] = []
    @Published private(set) var kbEntries: [KBEntry] = []
    @Published private(set) var goalsLoaded = false
    @Published private(set) var kbLoaded = false
    @Published private(set) var goalsError: String?
    @Published private(set) var kbError: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isGenerating = false
    @Published private(set) var isAddingItem = false
    @Published private(set) var isAddingGoal = false
    @Published private(set) var isAddingKB = false
    @Published private(set) var isSavingDiary = false
    @Published private(set) var isUpdatingConfig = false
    @Published private(set) var pendingItemIDs: Set<String> = []
    @Published private(set) var pendingGoalIDs: Set<String> = []
    @Published private(set) var pendingKBIDs: Set<String> = []
    @Published var error: String?
    @Published private(set) var loadError: String?
    @Published var notice: String?
    @Published var lastGeneratedItems: [PlanItem] = []
    @Published var lastGeneratedDay: String?

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f
    }()

    private var dayKey: String {
        Self.dayFormatter.string(from: Date())
    }

    private var tomorrowKey: String {
        let now = Date()
        let next = Self.dayFormatter.calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        return Self.dayFormatter.string(from: next)
    }

    private var loadSeq = 0
    private var toggleChainTask: Task<Bool, Never>?
    private var goalChainTask: Task<Bool, Never>?

    private func api() -> SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }

    func load(force: Bool = false) async {
        notice = nil
        guard force || !isLoading, !Task.isCancelled else { return }
        guard let api = api() else {
            error = "尚未配置服务器"
            loadError = "尚未配置服务器"
            return
        }
        loadSeq += 1
        let seq = loadSeq
        isLoading = true
        defer { if seq == loadSeq { isLoading = false } }
        do {
            let r: (data: PlanToday, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.planToday,
                                  query: [URLQueryItem(name: "day", value: dayKey)])
            if Task.isCancelled || seq != loadSeq { return }
            guard r.data.ok == true else {
                error = r.data.ok == nil ? "计划读取结果未确认，请重试" : "读取计划失败"
                loadError = error
                return
            }
            guard r.data.items != nil else {
                error = "计划条目未上报，请重试"
                loadError = error
                return
            }
            today = r.data
            error = nil
            loadError = nil
        } catch let e as SuperAppAPIError {
            if case .cancelled = e { return }
            if Task.isCancelled || seq != loadSeq { return }
            error = e.message
            loadError = e.message
        } catch {
            if Task.isCancelled || seq != loadSeq { return }
            self.error = "读取计划失败"
            loadError = "读取计划失败"
        }
    }

    @discardableResult
    private func post(_ path: String, _ body: [String: Any], timeout: TimeInterval = 30) async -> Bool {
        notice = nil
        guard let api = api() else { error = "尚未配置服务器"; return false }
        do {
            let r: (data: PlanToday, meta: SuperAppMeta?) =
                try await api.post(path, body: body, timeout: timeout)
            guard r.data.ok == true else {
                await load(force: true)
                error = r.data.ok == nil ? "操作结果未确认，请刷新后核对" : "操作失败"
                return false
            }
            if r.data.items == nil && path != SuperAppEndpoint.planGenerate {
                await load(force: true)
                return !Task.isCancelled && error == nil
            }
            loadSeq += 1
            isLoading = false
            if path == SuperAppEndpoint.planGenerate, r.data.items == nil, let old = today {
                today = PlanToday(
                    ok: r.data.ok,
                    day: r.data.day ?? old.day,
                    items: old.items,
                    diary: r.data.diary ?? old.diary,
                    diaryUpdatedAt: r.data.diaryUpdatedAt ?? old.diaryUpdatedAt,
                    diaryRevision: r.data.diaryRevision ?? old.diaryRevision,
                    doneCount: r.data.doneCount ?? old.doneCount,
                    totalCount: r.data.totalCount ?? old.totalCount,
                    generatedCount: r.data.generatedCount,
                    generatedItems: r.data.generatedItems,
                    contextBasis: r.data.contextBasis,
                    contextNote: r.data.contextNote,
                    generatedAt: r.data.generatedAt,
                    config: r.data.config ?? old.config
                )
            } else {
                today = r.data
            }
            loadError = nil
            error = nil
            return true
        } catch let e as SuperAppAPIError {
            if case .cancelled = e { return false }
            await load(force: true)  // 失败后重新校准，避免本地状态与服务器不一致
            let reloadSucceeded = error == nil && !Task.isCancelled && !isLoading
            if path == SuperAppEndpoint.planDiary, isConflictError(e) {
                diaryConflict = true
                diaryConflictRevision = reloadSucceeded ? today?.diaryRevision : nil
                if reloadSucceeded {
                    error = nil
                } else {
                    let reloadError = error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if reloadError.isEmpty {
                        error = "服务端版本刷新失败，请稍后重试"
                    }
                }
            } else {
                error = e.message
            }
            return false
        } catch {
            if Task.isCancelled { return false }
            await load(force: true)
            self.error = "操作失败"
            return false
        }
    }

    @discardableResult
    func add(title: String, category: String = "other") async -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !isAddingItem else { return false }
        isAddingItem = true
        defer { isAddingItem = false }
        let day = dayKey
        let previous = toggleChainTask
        let work = Task { @MainActor in
            _ = await previous?.value
            return await self.post(SuperAppEndpoint.planItems,
                       ["day": day, "title": t, "category": category])
        }
        toggleChainTask = work
        return await work.value
    }

    func toggle(_ item: PlanItem) async {
        guard !pendingItemIDs.contains(item.id) else { return }
        pendingItemIDs.insert(item.id)
        defer { pendingItemIDs.remove(item.id) }
        let day = today?.day ?? dayKey
        let previous = toggleChainTask
        let work = Task { @MainActor in
            _ = await previous?.value
            return await self.post(SuperAppEndpoint.planItemToggle,
                                ["day": day, "id": item.id, "done": !item.done])
        }
        toggleChainTask = work
        _ = await work.value
    }

    func delete(_ item: PlanItem) async {
        guard !pendingItemIDs.contains(item.id) else { return }
        pendingItemIDs.insert(item.id)
        defer { pendingItemIDs.remove(item.id) }
        let day = today?.day ?? dayKey
        let previous = toggleChainTask
        let work = Task { @MainActor in
            _ = await previous?.value
            return await self.post(SuperAppEndpoint.planItemDelete, ["day": day, "id": item.id])
        }
        toggleChainTask = work
        let ok = await work.value
        if ok {
            lastGeneratedItems.removeAll { $0.id == item.id }
            if lastGeneratedItems.isEmpty { lastGeneratedDay = nil }
        }
    }

    @Published var diaryConflict = false
    @Published var diaryConflictRevision: Int? = nil

    private func isConflictError(_ error: SuperAppAPIError) -> Bool {
        guard case .envelope(_) = error else { return false }
        return error.code?.uppercased() == "CONFLICT"
    }

    @discardableResult
    func saveDiary(_ text: String, expectedRevision: Int? = nil) async -> Bool {
        guard !isSavingDiary else { return false }
        isSavingDiary = true
        defer { isSavingDiary = false }
        let day = today?.day ?? dayKey
        let previous = toggleChainTask
        let work = Task { @MainActor in
            _ = await previous?.value
            var body: [String: Any] = ["day": day, "text": text]
            if let expectedRevision = expectedRevision, expectedRevision >= 0 {
                body["expected_revision"] = expectedRevision
            }
            let ok = await self.post(SuperAppEndpoint.planDiary, body)
            if ok {
                self.diaryConflict = false
                self.diaryConflictRevision = nil
                self.notice = "日记已保存"
            }
            return ok
        }
        toggleChainTask = work
        return await work.value
    }

    func loadGoalsAndKB() async {
        notice = nil
        goalsLoaded = false
        kbLoaded = false
        goalsError = nil
        kbError = nil
        guard let api = api() else {
            goalsError = "尚未配置服务器"
            kbError = "尚未配置服务器"
            goalsLoaded = true
            kbLoaded = true
            return
        }
        do {
            let r: (data: PlanGoals, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.planGoals)
            if r.data.ok == true {
                if let loadedGoals = r.data.goals {
                    goals = loadedGoals
                    goalsError = nil
                } else {
                    goalsError = "目标数据未上报"
                }
            } else {
                goalsError = r.data.ok == nil ? "目标读取结果未确认，请重试" : "读取目标失败"
            }
            goalsLoaded = true
        } catch let e as SuperAppAPIError {
            if case .cancelled = e { return }
            goalsLoaded = true
            goalsError = e.message
        } catch {
            if Task.isCancelled { return }
            goalsLoaded = true
            goalsError = "读取目标失败"
        }
        do {
            let r: (data: PlanKB, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.planKB)
            if r.data.ok != true {
                kbError = r.data.ok == nil ? "知识库读取结果未确认，请重试" : "读取知识库失败"
                kbLoaded = true
            } else if let loadedEntries = r.data.entries {
                kbEntries = loadedEntries
                kbLoaded = true
                kbError = nil
            } else {
                kbError = "知识库数据未上报"
                kbLoaded = true
            }
        } catch let e as SuperAppAPIError {
            if case .cancelled = e { return }
            kbLoaded = true
            kbError = e.message
        } catch {
            if Task.isCancelled { return }
            kbLoaded = true
            kbError = "读取知识库失败"
        }
    }

    @discardableResult
    private func postGoals(_ path: String, _ body: [String: Any]) async -> Bool {
        notice = nil
        guard let api = api() else { error = "尚未配置服务器"; return false }
        let previous = goalChainTask
        let work = Task { @MainActor in
            _ = await previous?.value
            do {
                let r: (data: PlanGoals, meta: SuperAppMeta?) =
                    try await api.post(path, body: body)
                guard r.data.ok == true else {
                    await self.loadGoalsAndKB()
                    self.error = r.data.ok == nil ? "操作结果未确认，请刷新后核对" : "操作失败"
                    return false
                }
                if let goals = r.data.goals {
                    self.goals = goals
                    self.goalsLoaded = true
                    self.goalsError = nil
                } else {
                    await self.loadGoalsAndKB()
                    if self.goalsError != nil || Task.isCancelled {
                        self.error = self.goalsError ?? "操作结果未确认，请刷新后核对"
                        return false
                    }
                }
                self.error = nil
                return true
            } catch let e as SuperAppAPIError {
                if case .cancelled = e { return false }
                await self.loadGoalsAndKB()
                self.error = e.message
                return false
            } catch {
                if Task.isCancelled { return false }
                await self.loadGoalsAndKB()
                self.error = "目标操作失败"
                return false
            }
        }
        goalChainTask = work
        return await work.value
    }

    @discardableResult
    func addGoal(title: String, horizon: String) async -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !isAddingGoal else { return false }
        isAddingGoal = true
        defer { isAddingGoal = false }
        return await postGoals(SuperAppEndpoint.planGoals, ["title": t, "horizon": horizon])
    }

    func confirmGoal(_ goal: PlanGoal) async {
        guard !pendingGoalIDs.contains(goal.id) else { return }
        pendingGoalIDs.insert(goal.id)
        defer { pendingGoalIDs.remove(goal.id) }
        await postGoals(SuperAppEndpoint.planGoalUpdate,
                        ["id": goal.id, "confirmed": true])
    }

    func deleteGoal(_ goal: PlanGoal) async {
        guard !pendingGoalIDs.contains(goal.id) else { return }
        pendingGoalIDs.insert(goal.id)
        defer { pendingGoalIDs.remove(goal.id) }
        await postGoals(SuperAppEndpoint.planGoalDelete, ["id": goal.id])
    }

    @discardableResult
    private func postKB(_ path: String, _ body: [String: Any]) async -> Bool {
        notice = nil
        guard let api = api() else { error = "尚未配置服务器"; return false }
        do {
            let r: (data: PlanKB, meta: SuperAppMeta?) =
                try await api.post(path, body: body, timeout: 60)
            guard r.data.ok == true else {
                await loadGoalsAndKB()
                error = r.data.ok == nil ? "操作结果未确认，请刷新后核对" : "操作失败"
                return false
            }
            if let entries = r.data.entries {
                kbEntries = entries
                kbLoaded = true
                kbError = nil
            } else {
                await loadGoalsAndKB()
                if kbError != nil || Task.isCancelled {
                    error = kbError ?? "操作结果未确认，请刷新后核对"
                    return false
                }
            }
            error = nil
            return true
        } catch let e as SuperAppAPIError {
            if case .cancelled = e { return false }
            await loadGoalsAndKB()
            error = e.message
            return false
        } catch {
            if Task.isCancelled { return false }
            await loadGoalsAndKB()
            self.error = "知识库操作失败"
            return false
        }
    }

    private var kbWriteTail: Task<Bool, Never>?

    @discardableResult
    func addKB(title: String, content: String, category: String) async -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !c.isEmpty, !isAddingKB else { return false }
        isAddingKB = true
        defer { isAddingKB = false }
        let previous = kbWriteTail
        let task = Task { @MainActor [weak self] in
            _ = await previous?.value
            guard let self else { return false }
            return await self.postKB(SuperAppEndpoint.planKB,
                                     ["title": t, "content": c, "category": category])
        }
        kbWriteTail = task
        let ok = await task.value
        if ok { notice = "已加入个人知识库" }
        return ok
    }

    func deleteKB(_ entry: KBEntry) async {
        guard !pendingKBIDs.contains(entry.id) else { return }
        pendingKBIDs.insert(entry.id)
        defer { pendingKBIDs.remove(entry.id) }
        let previous = kbWriteTail
        let task = Task { @MainActor [weak self] in
            _ = await previous?.value
            guard let self else { return false }
            return await self.postKB(SuperAppEndpoint.planKBDelete, ["id": entry.id])
        }
        kbWriteTail = task
        _ = await task.value
    }

    @Published private(set) var generatingTarget: String?

    func generate() async {
        guard !isGenerating else { return }
        isGenerating = true
        generatingTarget = "today"
        defer {
            generatingTarget = nil
            isGenerating = false
        }
        let day = dayKey
        let previousToday = today
        let ok = await post(SuperAppEndpoint.planGenerate, ["day": day], timeout: 120)
        if ok {
            let generatedItems = today?.generatedItems
            let generated = generatedItems ?? []
            let generatedDay = day
            let reportedCount = (today?.generatedCount).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
            if today?.items == nil { today = previousToday }
            await load(force: true)
            if error != nil, today?.items == nil { today = previousToday }
            lastGeneratedItems = generated
            lastGeneratedDay = generated.isEmpty ? nil : generatedDay
            if error == nil {
                if let reportedCount, reportedCount > 0, (generatedItems == nil || !generated.isEmpty) {
                    notice = "AI 生成了 \(reportedCount) 条计划"
                } else if !generated.isEmpty {
                    notice = "AI 生成了 \(generated.count) 条计划"
                } else if let reportedCount, reportedCount > 0 {
                    notice = "生成已完成，但未返回新增明细"
                } else if let reportedCount {
                    notice = "AI 没有生成新条目（可能与已有重复）"
                } else if generatedItems != nil {
                    notice = "AI 没有生成新条目（可能与已有重复）"
                } else {
                    notice = "生成已完成，但未返回新增明细"
                }
            }
        } else if error != nil, today?.items == nil {
            today = previousToday
        }
    }

    func generateTomorrow() async {
        guard !isGenerating else { return }
        isGenerating = true
        generatingTarget = "tomorrow"
        defer {
            generatingTarget = nil
            isGenerating = false
        }
        notice = nil
        guard let api = api() else { error = "尚未配置服务器"; return }
        let previousToday = today
        do {
            let r: (data: PlanToday, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.planGenerate,
                                   body: ["target": "tomorrow"], timeout: 120)
            guard r.data.ok == true else {
                await load(force: true)
                if error != nil, today?.items == nil { today = previousToday }
                error = r.data.ok == nil ? "生成结果未确认，请刷新后核对计划" : "操作失败"
                return
            }
            let generatedItems = r.data.generatedItems
            let generated = generatedItems ?? []
            let reportedCount = (r.data.generatedCount).flatMap { (value: Int) -> Int? in value >= 0 ? value : nil }
            let generatedDay = tomorrowKey
            await load(force: true)
            if error != nil, today?.items == nil { today = previousToday }
            lastGeneratedItems = generated
            lastGeneratedDay = generated.isEmpty ? nil : generatedDay
            if error == nil {
                let dayLabel = generatedDay == dayKey ? "今日" : "明日"
                if let reportedCount, reportedCount > 0, (generatedItems == nil || !generated.isEmpty) {
                    notice = "AI 生成了 \(reportedCount) 条\(dayLabel)计划"
                } else if !generated.isEmpty {
                    notice = "AI 生成了 \(generated.count) 条\(dayLabel)计划"
                } else if let reportedCount, reportedCount > 0 {
                    notice = "生成已完成，但未返回新增明细"
                } else if let reportedCount {
                    notice = "AI 没有生成新条目（可能与已有重复）"
                } else if generatedItems != nil {
                    notice = "AI 没有生成新条目（可能与已有重复）"
                } else {
                    notice = "生成已完成，但未返回新增明细"
                }
            }
        } catch let e as SuperAppAPIError {
            if case .cancelled = e { return }
            await load(force: true)
            if error != nil, today?.items == nil { today = previousToday }
            error = e.message
        } catch {
            if Task.isCancelled { return }
            await load(force: true)
            if error != nil, today?.items == nil { today = previousToday }
            self.error = "AI 生成明日计划失败"
        }
    }

    func dismissGenerated() {
        lastGeneratedItems = []
        lastGeneratedDay = nil
    }

    func removeGenerated(_ item: PlanItem) async {
        guard !pendingItemIDs.contains(item.id) else { return }
        pendingItemIDs.insert(item.id)
        defer { pendingItemIDs.remove(item.id) }
        notice = nil
        guard let api = api() else {
            error = "尚未配置服务器"
            return
        }
        let day = lastGeneratedDay ?? today?.day ?? dayKey
        let previousToday = today
        do {
            let r: (data: PlanToday, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.planItemDelete,
                                   body: ["day": day, "id": item.id], timeout: 30)
            guard r.data.ok == true else {
                await load(force: true)
                if error != nil, today?.items == nil { today = previousToday }
                error = r.data.ok == nil ? "移除结果未确认，请刷新后核对" : "移除失败，请稍后重试"
                return
            }
            lastGeneratedItems.removeAll { $0.id == item.id }
            if let responseDay = r.data.day, let todayDay = today?.day, responseDay == todayDay, r.data.items != nil { today = r.data }
            if lastGeneratedItems.isEmpty { lastGeneratedDay = nil }
            error = nil
            await load(force: true)
        } catch let e as SuperAppAPIError {
            if case .cancelled = e { return }
            await load(force: true)
            if error != nil, today?.items == nil { today = previousToday }
            error = e.message
        } catch {
            if Task.isCancelled { return }
            await load(force: true)
            if error != nil, today?.items == nil { today = previousToday }
            self.error = "移除失败，请稍后重试"
        }
    }

    private var configUpdateTail: Task<Void, Never>?

    func updateConfig(autoEnabled: Bool? = nil, autoTime: String? = nil) async {
        notice = nil
        let previous = configUpdateTail
        let task = Task { @MainActor [weak self] in
            _ = await previous?.value
            guard let self else { return }
            guard let api = self.api() else { self.error = "尚未配置服务器"; return }
            self.isUpdatingConfig = true
            defer { self.isUpdatingConfig = false }
            var body: [String: Any] = [:]
            if let autoEnabled = autoEnabled { body["auto_enabled"] = autoEnabled }
            if let autoTime = autoTime { body["auto_time"] = autoTime }
            let previousToday = self.today
            do {
                struct ConfigAck: Decodable { let ok: Bool? }
                let r: (data: ConfigAck, meta: SuperAppMeta?) =
                    try await api.post(SuperAppEndpoint.planConfig, body: body, timeout: 30)
                guard r.data.ok == true else {
                    await self.load(force: true)
                    if self.error != nil, self.today?.items == nil { self.today = previousToday }
                    self.error = r.data.ok == nil ? "保存结果未确认，请核对开关与时间" : "保存自动生成配置失败"
                    return
                }
                await self.load(force: true)
            } catch let e as SuperAppAPIError {
                if case .cancelled = e { return }
                await self.load(force: true)
                if self.error != nil, self.today?.items == nil { self.today = previousToday }
                self.error = e.message
            } catch {
                if Task.isCancelled { return }
                await self.load(force: true)
                if self.error != nil, self.today?.items == nil { self.today = previousToday }
                self.error = "保存自动生成配置失败"
            }
        }
        configUpdateTail = task
        await task.value
    }
}

struct PlanOverviewModuleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @StateObject private var plan = PlanStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var observedDayKey = ""
    @State private var sceneRefreshTask: Task<Void, Never>?
    @State private var showsPlanManagement = false
    @State private var showsKBComposer = false
    @State private var planSection = 0
    @SceneStorage("perf3.plan.newTitle") private var newTitle = ""
    @SceneStorage("perf3.plan.newCategory") private var newCategory = "other"
    @SceneStorage("perf3.plan.diaryDraft") private var diaryDraft = ""
    @SceneStorage("perf3.plan.diaryDraftDay") private var diaryDraftDay = ""
    @SceneStorage("perf3.plan.diaryRevision") private var diaryRevision = -1
    @State private var diaryLoadedDay = ""
    @SceneStorage("perf3.plan.diaryDrafts") private var diaryDraftsData: Data = Data()
    @SceneStorage("perf3.plan.newGoalTitle") private var newGoalTitle = ""
    @SceneStorage("perf3.plan.newGoalHorizon") private var newGoalHorizon = "mid"
    @SceneStorage("perf3.plan.newKBTitle") private var newKBTitle = ""
    @SceneStorage("perf3.plan.newKBContent") private var newKBContent = ""
    @SceneStorage("perf3.plan.newKBCategory") private var newKBCategory = "other"

    private var items: [PlanItem] {
        return plan.today?.items ?? []
    }
    private var doneCount: Int { items.filter { $0.done }.count }
    private var confirmedGoalSummary: String {
        if let err = plan.goalsError {
            if err.contains("未确认") || err.contains("未上报") {
                return plan.goals.isEmpty ? "确认状态未知" : "确认状态未知（上次数据）"
            }
            return plan.goals.isEmpty ? "确认状态读取失败" : "确认状态读取失败（上次数据）"
        }
        if !plan.goalsLoaded {
            return plan.goals.isEmpty ? "确认状态未知" : "确认状态未知（上次数据）"
        }
        if plan.goals.contains(where: { goal in goal.confirmed == nil }) {
            return "确认状态未知"
        }
        return "已确认 \(plan.goals.filter { goal in goal.confirmed == true }.count)"
    }
    private var planConfig: PlanConfig? {
        guard plan.today?.day == todayKey(), !plan.isLoading else { return nil }
        return plan.today?.config
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f
    }()

    private static let displayDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f
    }()

    private func todayKey() -> String {
        Self.dayFormatter.string(from: Date())
    }

    private var displayDayText: String {
        guard let raw = plan.today?.day else {
            if plan.isLoading { return "读取中" }
            return (plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"
        }
        guard let date = Self.dayFormatter.date(from: raw) else {
            return (plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"
        }
        let currentYear = String(todayKey().prefix(4))
        let text = raw.hasPrefix(currentYear) ? Self.displayDayFormatter.string(from: date) : "\(String(raw.prefix(4)))年" + Self.displayDayFormatter.string(from: date)
        let base = raw == todayKey() ? text : "\(text)（非今日）"
        return plan.loadError != nil ? "\(base)（上次数据）" : base
    }

    private var diaryEntryStatusText: String {
        guard let today = plan.today else {
            if plan.isLoading { return "读取中" }
            return (plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"
        }
        guard let day = today.day else {
            if plan.isLoading { return "读取中" }
            return (plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"
        }
        if day != todayKey() { return plan.loadError != nil ? "非今日（上次数据）" : "非今日" }
        if plan.isSavingDiary {
            return "保存中"
        }
        if plan.diaryConflict {
            return "服务端已有新版本"
        }
        if diaryDraftDay == day, diaryDraft != (today.diary ?? "") {
            return (diarySaveAttempted && plan.error != nil) ? "保存失败" : "有未保存草稿"
        }
        guard let saved = today.diary else {
            if plan.isLoading { return "读取中" }
            return (plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"
        }
        if plan.loadError != nil { return saved.isEmpty ? "上次未写" : "上次已写" }
        return saved.isEmpty ? "写几句" : "已写"
    }

    private func diaryTimeText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("1970-01-01") else { return nil }
        let iso = ISO8601DateFormatter()
        guard let date = iso.date(from: trimmed), date.timeIntervalSince1970 > 0 else { return nil }
        return Self.timeFormatter.string(from: date)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.groupGap) {
                    OverviewStatusBanner()
                    Picker("计划内容", selection: $planSection) {
                        Text("今日").tag(0)
                        Text("目标").tag(1)
                        Text("日记").tag(2)
                        Text("知识库").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .tint(Palette.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())

                    switch planSection {
                    case 1:
                        goalsPanel
                    case 2:
                        diaryPanel
                    case 3:
                        kbPanel
                    default:
                        todayPlanPanel
                        tomorrowSettingsRow
                        Button {
                            planSection = 2
                        } label: {
                            HStack(spacing: Space.sm) {
                                Text("今日日记")
                                    .font(Typo.ui(14, .medium))
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                Text(diaryEntryStatusText)
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                Image(systemName: "chevron.right")
                                    .font(Typo.ui(12))
                                    .foregroundStyle(Palette.dim)
                            }
                            .padding(.horizontal, Space.md)
                            .frame(minHeight: 48)
                            .background(Palette.panel, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        TrendingPanel()
                    }
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.top, Space.xs)
                .padding(.bottom, 168)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .refreshable {
                await overview.refresh(force: true)
                await plan.load(force: true)
                await plan.loadGoalsAndKB()
            }
            .task {
                observedDayKey = todayKey()
                await plan.load()
                await plan.loadGoalsAndKB()
                guard !Task.isCancelled else { return }
                syncDiaryDraft()
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { break }
                    let key = todayKey()
                    if key != observedDayKey {
                        await plan.load()
                        await plan.loadGoalsAndKB()
                        await overview.refresh(force: true)
                        if plan.today?.day == key { observedDayKey = key }
                        syncDiaryDraft()
                    }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                sceneRefreshTask?.cancel()
                sceneRefreshTask = nil
                guard phase == .active else { return }
                sceneRefreshTask = Task { @MainActor in
                    let key = todayKey()
                    await overview.refresh()
                    guard !Task.isCancelled else { return }
                    await plan.load()
                    guard !Task.isCancelled else { return }
                    await plan.loadGoalsAndKB()
                    guard !Task.isCancelled else { return }
                    if plan.today?.day == key { observedDayKey = key }
                    syncDiaryDraft()
                }
            }
            .onChange(of: plan.today?.day) { _, _ in syncDiaryDraft() }
            .onChange(of: plan.today?.diary) { oldSaved, newSaved in
                if newSaved != oldSaved { diarySaveAttempted = false }
                let day = plan.today?.day ?? todayKey()
                let shouldFollowServer = diaryDraftDay == day && diaryDraft == (oldSaved ?? "") && !diaryDraftEditedDuringSave
                diaryDraftEditedDuringSave = false
                guard shouldFollowServer else {
                    persistCurrentDiaryDraft()
                    return
                }
                guard let newSaved else {
                    persistCurrentDiaryDraft()
                    return
                }
                diaryDraft = newSaved
                diaryRevision = plan.today?.diaryRevision ?? -1
            }
            .onChange(of: plan.kbEntries.isEmpty) { _, isEmpty in
                if !isEmpty { showsKBComposer = false }
            }
            .onChange(of: plan.isSavingDiary) { _, saving in
                if saving {
                    diaryDraftEditedDuringSave = false
                } else {
                    persistCurrentDiaryDraft()
                }
            }
            .onChange(of: diaryDraft) { _, _ in
                if plan.isSavingDiary {
                    diaryDraftEditedDuringSave = true
                } else {
                    diarySaveAttempted = false
                }
                persistCurrentDiaryDraft()
            }
            .onDisappear {
                sceneRefreshTask?.cancel()
                sceneRefreshTask = nil
                persistCurrentDiaryDraft()
            }
        }
    }

    @State private var pendingDeleteItem: PlanItem?
    @State private var pendingDeleteGoal: PlanGoal?
    @State private var pendingDeleteKB: KBEntry?
    @State private var pendingGeneratedRemoval: PlanItem?
    @State private var selectedGoal: PlanGoal?
    @State private var selectedKB: KBEntry?

    private func loadDiaryDrafts() -> [String: String] {
        guard !diaryDraftsData.isEmpty else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: diaryDraftsData)) ?? [:]
    }

    @State private var diarySaveAttempted = false
    @State private var diaryDraftEditedDuringSave = false

    private func saveDiaryDrafts(_ drafts: [String: String]) {
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        diaryDraftsData = data
    }

    private func persistCurrentDiaryDraft() {
        guard !diaryDraftDay.isEmpty, diaryDraftDay == (plan.today?.day ?? todayKey()) else { return }
        var drafts = loadDiaryDrafts()
        if !plan.isSavingDiary && diaryDraft == (plan.today?.diary ?? "") {
            drafts.removeValue(forKey: diaryDraftDay)
        } else {
            drafts[diaryDraftDay] = diaryDraft
        }
        saveDiaryDrafts(drafts)
    }

    private func syncDiaryDraft() {
        guard let day = plan.today?.day, day != diaryLoadedDay else { return }
        diarySaveAttempted = false
        plan.diaryConflict = false
        plan.diaryConflictRevision = nil
        var drafts = loadDiaryDrafts()
        if !diaryDraftDay.isEmpty, diaryDraftDay != day {
            drafts[diaryDraftDay] = diaryDraft
        } else if diaryDraftDay.isEmpty && !diaryLoadedDay.isEmpty && !diaryDraft.isEmpty {
            drafts[diaryLoadedDay] = diaryDraft
        }
        saveDiaryDrafts(drafts)
        let isFirstLoad = diaryLoadedDay.isEmpty
        diaryLoadedDay = day
        if diaryDraftDay == day {
            return
        }
        if let draft = drafts[day] {
            diaryDraft = draft
            diaryDraftDay = day
            return
        }
        if isFirstLoad && !diaryDraft.isEmpty && diaryDraftDay.isEmpty {
            diaryDraftDay = day
            return
        }
        diaryDraft = plan.today?.diary ?? ""
        diaryDraftDay = day
        diaryRevision = plan.today?.diaryRevision ?? -1
    }

    private var timelinePanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: 10) {
                ATSectionHeader(title: "今日时间线", symbol: "timeline.selection")
                if plan.today?.items == nil || plan.today?.day == nil {
                    ATEmptyState(symbol: "calendar", message: plan.isLoading ? "读取中" : ((plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"))
                } else if plan.today?.day != todayKey() {
                    ATEmptyState(symbol: "calendar", message: plan.loadError != nil ? "非今日（上次数据）" : "非今日")
                } else if items.isEmpty {
                    if plan.isLoading {
                        ATEmptyState(symbol: "calendar", message: "读取中")
                    } else if plan.loadError != nil {
                        ATEmptyState(symbol: "calendar", message: "读取失败")
                    } else if plan.error != nil {
                        Text("操作未成功，当前内容已保留")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    } else {
                        ATEmptyState(symbol: "calendar", message: "今天还没有安排")
                    }
                } else {
                    if plan.loadError != nil || plan.error != nil {
                        Text(plan.loadError != nil ? "读取失败，仍显示上次内容" : "操作未成功，当前内容已保留")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    }
                    ForEach(items.indices, id: \.self) { idx in
                        let item = items[idx]
                        HStack(spacing: 10) {
                            ATStatusDot(color: item.done ? Palette.ok : Palette.dim, text: item.done ? "已完成" : "未完成")
                            Text(item.title)
                                .font(Typo.bodyText)
                                .lineLimit(1)
                                .strikethrough(item.done, color: Palette.dim)
                                .opacity(item.done ? 0.6 : 1)
                            Spacer()
                            Text(item.categoryLabel)
                                .font(Typo.ui(11.5))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
        }
    }

    private var todayPlanPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text("今日计划")
                        .font(Typo.ui(17, .semibold))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    if !items.isEmpty {
                        HStack(spacing: 3) {
                            Text("\(doneCount) / \(items.count)")
                                .font(Typo.ui(15, .semibold))
                                .foregroundStyle(Palette.text)
                            Text("已完成")
                                .font(Typo.ui(12))
                                .foregroundStyle(Palette.dim)
                        }
                        .monospacedDigit()
                    }
                }
                Text(displayDayText)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)

                if plan.today?.day == todayKey(), !items.isEmpty {
                    ProgressView(value: Double(doneCount), total: Double(items.count))
                        .tint(Palette.accent)
                }

                HStack(spacing: Space.sm) {
                    if let due = overview.overview?.lifeos?.anki?.dueReview {
                        Text("Anki 待复习 \(due)")
                    }
                    if let newsCount = overview.overview?.lifeos?.news?.todayCount {
                        Text("今日新闻 \(newsCount) 条")
                    }
                }
                .font(Typo.ui(12))
                .monospacedDigit()
                .foregroundStyle(Palette.dim)

                let showPlanRetainedNotice = (plan.loadError != nil || plan.error != nil || plan.today?.day != todayKey()) && plan.today?.items != nil && (!items.isEmpty || plan.today?.day == todayKey())
                if showPlanRetainedNotice {
                    HStack(spacing: Space.sm) {
                        Text(items.isEmpty ? (plan.loadError != nil ? "读取失败，当前内容已保留" : "操作未成功，当前内容已保留") : (plan.loadError != nil ? "读取失败，仍显示上次内容" : (plan.error != nil ? "操作未成功，仍显示上次内容" : "仍显示上次内容")))
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                        Spacer()
                        Button("刷新") { Task { await plan.load(force: true) } }
                            .font(Typo.ui(12, .semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .disabled(plan.isLoading)
                    }
                } else if plan.error == nil && plan.loadError == nil, let notice = plan.notice {
                    Text(notice).font(Typo.ui(12)).foregroundStyle(Palette.ok)
                }

                if !plan.lastGeneratedItems.isEmpty {
                    generatedConfirmationCard
                }

                if plan.isLoading && items.isEmpty {
                    ATLoadingRow(text: "读取今日计划…")
                } else if items.isEmpty {
                    if (plan.loadError != nil || plan.error != nil) && (plan.today?.items == nil || plan.today?.day != todayKey()) {
                        HStack(spacing: Space.sm) {
                            Text("暂时无法读取今日计划")
                                .font(Typo.ui(14, .medium))
                                .foregroundStyle(Palette.text)
                            Spacer()
                            Button("重试") { Task { await plan.load(force: true) } }
                                .font(Typo.ui(13, .semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                                .buttonStyle(.plain)
                        }
                        .padding(.vertical, Space.xs)
                    } else if plan.today?.day == nil || plan.today?.items == nil {
                        Text("状态未读取")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .padding(.vertical, Space.xs)
                    } else if plan.today?.day != todayKey() {
                        Text(plan.loadError != nil ? "非今日（上次数据）" : "非今日")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .padding(.vertical, Space.xs)
                    } else if plan.error == nil && plan.loadError == nil {
                        Text("今天还没有计划，可在下方添加或让 AI 建议。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .padding(.vertical, Space.xs)
                    }
                } else {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        VStack(spacing: Space.xs) {
                            if index > 0 {
                                Divider().padding(.leading, 34)
                            }
                            HStack(alignment: .top, spacing: Space.xs) {
                                Button {
                                    guard !plan.pendingItemIDs.contains(item.id) else { return }
                                    Task { await plan.toggle(item) }
                                } label: {
                                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                        .font(.title2)
                                        .foregroundStyle(item.done ? Palette.accent : Palette.dim)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(plan.pendingItemIDs.contains(item.id))
                                .accessibilityLabel(item.done ? "取消完成：\(item.title)" : "标记完成：\(item.title)")
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.title)
                                        .font(Typo.ui(16, .medium))
                                        .lineSpacing(3)
                                        .foregroundStyle(item.done ? Palette.dim : Palette.text)
                                        .strikethrough(item.done, color: Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(item.categoryLabel)
                                        .font(Typo.ui(11, .regular))
                                        .foregroundStyle(item.done ? Palette.dim : Palette.accent)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Palette.accent.opacity(item.done ? 0.05 : 0.10)))
                                }
                                .frame(minHeight: 44, alignment: .topLeading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard !plan.pendingItemIDs.contains(item.id) else { return }
                                    Task { await plan.toggle(item) }
                                }
                                Spacer(minLength: 0)
                                Menu {
                                    Button {
                                        Task { await plan.toggle(item) }
                                    } label: {
                                        Label(item.done ? "标记为未完成" : "标记完成", systemImage: item.done ? "circle" : "checkmark.circle")
                                    }
                                    Button(role: .destructive) { pendingDeleteItem = item } label: {
                                        Label("移除", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(Typo.ui(14, .medium))
                                        .foregroundStyle(Palette.dim)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .disabled(plan.pendingItemIDs.contains(item.id))
                                .accessibilityLabel("更多操作：\(item.title)")
                            }
                        }
                        .padding(.vertical, Space.xxs)
                    }
                }

                Divider()
                HStack(spacing: Space.sm) {
                    Menu {
                        Button("安排今天") { Task { await plan.generate() } }
                        Button("安排明天") { Task { await plan.generateTomorrow() } }
                    } label: {
                        HStack(spacing: 5) {
                            if plan.isGenerating {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(plan.isGenerating ? "正在生成…" : "AI 安排")
                        }
                        .font(Typo.ui(13, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                    }
                    .disabled(plan.isGenerating)
                    Text("会直接写入计划")
                        .font(Typo.ui(11))
                        .foregroundStyle(Palette.dim)
                    Spacer()
                }

                LuxuryTextField("添加计划标题", text: $newTitle)
                    .submitLabel(.done)
                    .onSubmit { submitNew() }
                HStack(spacing: Space.sm) {
                    Picker("分类", selection: $newCategory) {
                        Text("学习").tag("study")
                        Text("生活").tag("life")
                        Text("健康").tag("health")
                        Text("其他").tag("other")
                    }
                    .pickerStyle(.menu)
                    .font(Typo.ui(12.5))
                    .frame(minHeight: 44)
                    Spacer()
                    Button(plan.isAddingItem ? "添加中…" : "＋ 添加计划") { submitNew() }
                        .font(Typo.ui(13, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .buttonStyle(.plain)
                        .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty || plan.isAddingItem)
                }
            }
        }
        .confirmationDialog("移除这条计划？", isPresented: Binding(
            get: { pendingDeleteItem != nil || pendingGeneratedRemoval != nil },
            set: { shown in
                if !shown {
                    pendingDeleteItem = nil
                    pendingGeneratedRemoval = nil
                }
            }),
            titleVisibility: .visible,
            presenting: pendingDeleteItem ?? pendingGeneratedRemoval) { target in
            Button("移除", role: .destructive) {
                let fromGenerated = pendingGeneratedRemoval != nil
                pendingDeleteItem = nil
                pendingGeneratedRemoval = nil
                Task {
                    if fromGenerated {
                        await plan.removeGenerated(target)
                    } else {
                        await plan.delete(target)
                    }
                }
            }
            Button("取消", role: .cancel) {
                pendingDeleteItem = nil
                pendingGeneratedRemoval = nil
            }
        }
    }

    private var generatedTargetDescription: String {
        guard let day = plan.lastGeneratedDay else { return "计划（日期未读取）" }
        if day == todayKey() { return "今日计划" }
        if day == Self.dayFormatter.string(from: Date().addingTimeInterval(86_400)) { return "明日计划" }
        guard let date = Self.dayFormatter.date(from: day) else { return "计划（日期未读取）" }
        return "\(Self.displayDayFormatter.string(from: date))的计划"
    }

    private var generatedConfirmationCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Divider()
            HStack(spacing: Space.sm) {
                Text("这批生成的 \(plan.lastGeneratedItems.count) 条已加入\(generatedTargetDescription)，可逐条移除")
                    .font(Typo.ui(13, .semibold))
                    .foregroundStyle(Palette.text)
                Spacer()
                Button("全部保留") { plan.dismissGenerated() }
                    .font(Typo.ui(12, .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
            }
            ForEach(plan.lastGeneratedItems) { item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top, spacing: Space.xs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(Typo.ui(13, .medium))
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(item.categoryLabel)
                                .font(Typo.ui(11))
                                .foregroundStyle(Palette.dim)
                        }
                        Spacer(minLength: Space.xs)
                        Button("移除") { pendingGeneratedRemoval = item }
                            .font(Typo.ui(12, .semibold))
                            .foregroundStyle(Palette.danger)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(.plain)
                            .disabled(plan.pendingItemIDs.contains(item.id))
                            .accessibilityLabel("移除：\(item.title)")
                    }
                    if let reason = item.reason, !reason.isEmpty {
                        Text(reason)
                            .font(Typo.ui(11))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var tomorrowSettingsRow: some View {
        let enabled = planConfig?.autoEnabled == true
        let timeText = planConfig?.autoTime.flatMap { value in Self.timeFormatter.date(from: value) }.map { value in Self.timeFormatter.string(from: value) }
        let statusText: String
        if planConfig?.autoEnabled == true {
            if let timeText {
                statusText = "每天 \(timeText) 自动生成"
            } else {
                statusText = "每天自动生成，时间未读取"
            }
        } else if planConfig?.autoEnabled == false {
            statusText = "不会自动生成"
        } else {
            statusText = plan.isLoading ? "读取中" : ((plan.loadError != nil || plan.error != nil) ? "读取失败" : "设置暂未读取")
        }
        return HStack(spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("明日计划")
                    .font(Typo.ui(14, .medium))
                    .foregroundStyle(Palette.text)
                Text(statusText)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                if (plan.loadError != nil || plan.error != nil), planConfig != nil {
                    Text(plan.loadError != nil ? "读取失败，仍显示上次设置" : "操作未成功，仍显示上次设置")
                        .font(Typo.ui(11))
                        .foregroundStyle(Palette.warn)
                }
            }
            Spacer()
            if enabled, let autoDate = planConfig?.autoTime.flatMap({ value in Self.timeFormatter.date(from: value) }) {
                DatePicker("生成时间", selection: Binding(
                    get: { autoDate },
                    set: { date in
                        Task { await plan.updateConfig(autoTime: Self.timeFormatter.string(from: date)) }
                    }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.timeZone, TimeZone(identifier: "Asia/Shanghai") ?? .current)
                    .accessibilityLabel("自动生成时间")
                    .disabled(planConfig == nil || plan.isUpdatingConfig)
                    .frame(minHeight: 44)
            }
            Toggle("明日计划", isOn: Binding(
                get: { enabled },
                set: { value in Task { await plan.updateConfig(autoEnabled: value) } }))
                .labelsHidden()
                .tint(Palette.accent)
                .disabled(planConfig?.autoEnabled == nil || plan.isUpdatingConfig)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func submitNew() {
        let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !plan.isAddingItem else { return }
        Task { @MainActor in
            if await plan.add(title: t, category: newCategory), newTitle.trimmingCharacters(in: .whitespacesAndNewlines) == t {
                newTitle = ""
            }
        }
    }

    private func saveDiaryWithExpected(_ text: String, expected: Int?) {
        let submitted = text
        let submittedDay = plan.today?.day ?? todayKey()
        diarySaveAttempted = true
        Task {
            let ok = await plan.saveDiary(submitted, expectedRevision: expected)
            guard (plan.today?.day ?? todayKey()) == submittedDay else { return }
            if ok {
                diarySaveAttempted = false
                diaryRevision = plan.today?.diaryRevision ?? -1
                var drafts = loadDiaryDrafts()
                if drafts[submittedDay] == submitted {
                    drafts.removeValue(forKey: submittedDay)
                    saveDiaryDrafts(drafts)
                }
            }
        }
    }

    private func useServerDiary() {
        guard let server = plan.today?.diary else { return }
        let day = plan.today?.day ?? todayKey()
        diaryDraft = server
        diaryDraftDay = day
        diarySaveAttempted = false
        diaryRevision = plan.today?.diaryRevision ?? -1
        plan.diaryConflict = false
        plan.diaryConflictRevision = nil
        var drafts = loadDiaryDrafts()
        drafts.removeValue(forKey: day)
        saveDiaryDrafts(drafts)
    }

    private var diaryPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(alignment: .firstTextBaseline) {
                    Text(plan.today?.day == todayKey() ? "\(displayDayText) · 今天" : displayDayText)
                        .font(Typo.ui(15, .semibold))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Group {
                        if plan.today == nil || diaryLoadedDay != plan.today?.day {
                            Text(plan.isLoading ? "读取中…" : ((plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"))
                        } else if plan.isSavingDiary {
                            Text("保存中…")
                        } else if plan.diaryConflict {
                            Text("服务端已有新版本")
                        } else if diarySaveAttempted, plan.error != nil, diaryDraft != (plan.today?.diary ?? "") {
                            Text("保存失败，内容已保留")
                        } else if plan.today?.diary != nil, diaryDraft != (plan.today?.diary ?? "") {
                            Text(loadDiaryDrafts()[plan.today?.day ?? todayKey()] != nil ? "草稿 · 未同步" : "未保存")
                        } else if plan.today?.diary == nil {
                            Text(plan.isLoading ? "读取中…" : ((plan.loadError != nil || plan.error != nil) ? "读取失败" : "状态未读取"))
                        } else if plan.loadError != nil {
                            Text((plan.today?.diary ?? "").isEmpty ? "上次未写" : "上次已写")
                        } else if let updated = plan.today?.diaryUpdatedAt, let time = diaryTimeText(updated) {
                            Text("已保存 \(time)")
                        } else if !(plan.today?.diary ?? "").isEmpty {
                            Text("已写")
                        } else {
                            Text("未写")
                        }
                    }
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .monospacedDigit()
                }
                let showDiaryRetainedNotice = (plan.loadError != nil || plan.error != nil) && plan.today?.diary != nil && !plan.isSavingDiary && !plan.diaryConflict && (!diarySaveAttempted || diaryDraft == (plan.today?.diary ?? ""))
                if showDiaryRetainedNotice {
                    Text(plan.loadError != nil ? "读取失败，当前内容已保留" : "操作未成功，当前内容已保留")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                }
                ZStack(alignment: .topLeading) {
                    if diaryDraft.isEmpty && plan.today?.diary != nil && diaryLoadedDay == plan.today?.day {
                        Text("记下今天发生的事、想法或感受…")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.dim)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: Binding(
                        get: { diaryDraft },
                        set: { newValue in
                            let currentDay = plan.today?.day ?? todayKey()
                            if diaryDraftDay != currentDay {
                                var drafts = loadDiaryDrafts()
                                if !diaryDraftDay.isEmpty {
                                    drafts[diaryDraftDay] = diaryDraft
                                    saveDiaryDrafts(drafts)
                                }
                                diaryDraftDay = currentDay
                                diarySaveAttempted = false
                            }
                            var drafts = loadDiaryDrafts()
                            if !plan.isSavingDiary && (newValue.isEmpty || newValue == (plan.today?.diary ?? "")) {
                                drafts.removeValue(forKey: currentDay)
                            } else {
                                drafts[currentDay] = newValue
                            }
                            saveDiaryDrafts(drafts)
                            if newValue != diaryDraft, !plan.isSavingDiary { diarySaveAttempted = false }
                            diaryDraft = newValue
                        }))
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                        .accessibilityLabel("今日日记内容")
                        .frame(minHeight: 112)
                }
                if plan.diaryConflict, !plan.isSavingDiary {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text(plan.diaryConflictRevision.map { "服务端已有新版本（版本 \($0)），本地草稿已保留。" } ?? "服务端已有新版本，本地草稿已保留。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                        if let conflictError = plan.error {
                            Text(conflictError)
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                        }
                        HStack(spacing: Space.sm) {
                            Button("强制覆盖") {
                                saveDiaryWithExpected(diaryDraft, expected: nil)
                            }
                            .font(Typo.ui(13, .semibold))
                            .buttonStyle(LuxuryButtonStyle())
                            .frame(minHeight: 44)
                            Button("以服务端为准") {
                                useServerDiary()
                            }
                            .font(Typo.ui(13, .semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .disabled(plan.today?.diary == nil)
                        }
                    }
                } else if diarySaveAttempted, plan.error != nil, !plan.isSavingDiary, diaryDraft != (plan.today?.diary ?? "") {
                    V22WriteError(text: "保存失败，内容已保留。请稍后重试。")
                }
                HStack(spacing: Space.sm) {
                    if !diaryDraft.isEmpty {
                        Text("\(diaryDraft.count) 字")
                            .font(Typo.auxText)
                            .monospacedDigit()
                            .foregroundStyle(Palette.dim)
                    }
                    Spacer()
                    Button(plan.isSavingDiary ? "保存中…" : (diarySaveAttempted && plan.error != nil && !plan.diaryConflict && diaryDraft != (plan.today?.diary ?? "") ? "重试" : "保存")) {
                        saveDiaryWithExpected(diaryDraft, expected: diaryRevision >= 0 ? diaryRevision : nil)
                    }
                    .font(Typo.ui(13, .semibold))
                    .buttonStyle(LuxuryButtonStyle())
                    .disabled(plan.isSavingDiary || diaryLoadedDay != plan.today?.day || plan.today?.diary == nil || diaryDraft == (plan.today?.diary ?? "") || plan.diaryConflict)
                }
            }
        }
        .onAppear {
            let day = plan.today?.day ?? todayKey()
            let hasLocalDraft = loadDiaryDrafts()[day] != nil && (plan.today == nil || diaryDraft != (plan.today?.diary ?? ""))
            if !hasLocalDraft || diaryRevision < 0 {
                diaryRevision = plan.today?.diaryRevision ?? -1
            }
        }
        .onChange(of: plan.today?.day) { _ in
            diarySaveAttempted = false
            plan.diaryConflict = false
            plan.diaryConflictRevision = nil
            let day = plan.today?.day ?? todayKey()
            let hasLocalDraft = loadDiaryDrafts()[day] != nil && (plan.today == nil || diaryDraft != (plan.today?.diary ?? ""))
            if !hasLocalDraft || diaryRevision < 0 {
                diaryRevision = plan.today?.diaryRevision ?? -1
            }
        }
        .onChange(of: plan.today?.diaryRevision) { rev in
            if plan.diaryConflict {
                plan.diaryConflictRevision = rev
            } else {
                let day = plan.today?.day ?? todayKey()
                let hasLocalDraft = loadDiaryDrafts()[day] != nil && (plan.today == nil || diaryDraft != (plan.today?.diary ?? ""))
                if !hasLocalDraft || diaryRevision < 0 {
                    diaryRevision = rev ?? -1
                }
            }
        }
    }

    private var goalsPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "目标",
                              trailing: plan.goals.isEmpty ? nil : (plan.goalsError != nil ? "\(plan.goals.count) 个目标（上次数据）" : "\(plan.goals.count) 个目标 · \(confirmedGoalSummary)"), 
                              symbol: "target")
                if plan.goalsError != nil && plan.goals.isEmpty {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("暂时无法读取目标")
                            .font(Typo.ui(14, .medium))
                            .foregroundStyle(Palette.text)
                        Text("读取失败不等于没有目标，原有数据不会被清空。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        Button("重试") { Task { await plan.loadGoalsAndKB() } }
                            .font(Typo.ui(13, .semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if plan.goals.isEmpty && plan.goalsLoaded != true {
                    ATLoadingRow(text: "读取目标…")
                } else if plan.goals.isEmpty {
                    if let opError = plan.error {
                        Text(opError)
                            .font(Typo.ui(14, .medium))
                            .foregroundStyle(Palette.warn)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ATEmptyState(symbol: "target", message: "还没有目标，在下面加一个。")
                    }
                } else {
                    if plan.goalsError != nil || plan.goalsLoaded != true {
                        HStack(spacing: Space.sm) {
                            Text("暂未刷新成功，仍显示上次目标")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                            Spacer()
                            Button("重试") { Task { await plan.loadGoalsAndKB() } }
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                                .buttonStyle(.plain)
                        }
                    }
                    if plan.error != nil {
                        Text("操作未成功，当前内容已保留")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    }
                    ForEach(["long", "mid", "short", "unset", "other"], id: \.self) { horizon in
                        let group = plan.goals.filter { $0.horizonKey == horizon }
                        if !group.isEmpty {
                            HStack(spacing: Space.xs) {
                                Text(group[0].horizonLabel)
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Palette.accent.opacity(0.10)))
                                Text("\(group.count) 个")
                                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                            .padding(.top, Space.xs)
                            ForEach(group) { goal in
                                HStack(alignment: .top, spacing: Space.xs) {
                                    Button {
                                        selectedGoal = goal
                                    } label: {
                                        HStack(alignment: .center, spacing: Space.xs) {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(goal.title)
                                                    .font(Typo.ui(15, .medium))
                                                    .foregroundStyle(Palette.text)
                                                    .fixedSize(horizontal: false, vertical: true)
                                                HStack(spacing: Space.sm) {
                                                    Text(goal.confirmed == true ? "已确认" : (goal.confirmed == false ? "待确认" : "确认状态未知"))
                                                        .font(Typo.ui(11, .medium))
                                                        .foregroundStyle(goal.confirmed == true ? Palette.ok : (goal.confirmed == false ? Palette.warn : Palette.dim))
                                                    if let note = goal.note, !note.isEmpty {
                                                        Text(note)
                                                            .font(Typo.auxText)
                                                            .foregroundStyle(Palette.dim)
                                                            .lineLimit(2)
                                                    }
                                                }
                                            }
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right")
                                                .font(Typo.ui(12, .semibold))
                                                .foregroundStyle(Palette.dim)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("查看目标详情：\(goal.title)")
                                    if goal.confirmed != true {
                                        Button("确认") {
                                            Task { await plan.confirmGoal(goal) }
                                        }
                                        .font(Typo.ui(12, .semibold))
                                        .foregroundStyle(Palette.accent)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("确认目标：\(goal.title)")
                                        .disabled(plan.pendingGoalIDs.contains(goal.id))
                                    }
                                    Menu {
                                        Button(role: .destructive) { pendingDeleteGoal = goal } label: {
                                            Label("删除目标", systemImage: "trash")
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(Typo.ui(14, .medium))
                                            .foregroundStyle(Palette.dim)
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .disabled(plan.pendingGoalIDs.contains(goal.id))
                                    .accessibilityLabel("更多操作：\(goal.title)")
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    Picker("期限", selection: $newGoalHorizon) {
                        Text("远期").tag("long")
                        Text("中期").tag("mid")
                        Text("短期").tag("short")
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .font(Typo.ui(12.5))
                    LuxuryTextField("加一个目标", text: $newGoalTitle)
                        .submitLabel(.done)
                        .onSubmit { submitGoal() }
                    Button("添加") { submitGoal() }
                        .buttonStyle(LuxuryButtonStyle())
                        .disabled(newGoalTitle.trimmingCharacters(in: .whitespaces).isEmpty || plan.isAddingGoal)
                }
            }
        }
        .confirmationDialog("删除目标？", isPresented: Binding(
            get: { pendingDeleteGoal != nil },
            set: { shown in if !shown { pendingDeleteGoal = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeleteGoal) { target in
            Button("删除目标「\(target.title)」", role: .destructive) {
                pendingDeleteGoal = nil
                Task { await plan.deleteGoal(target) }
            }
            Button("取消", role: .cancel) { pendingDeleteGoal = nil }
        }
        .sheet(item: $selectedGoal) { goal in
            goalDetailSheet(goal)
        }
    }

    private func goalSourceText(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "user", "manual", "user_input": return "手动添加"
        case "ai", "llm", "model": return "AI 建议"
        case "auto", "generated": return "自动生成"
        default:
            let hasChinese = raw.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            return hasChinese ? raw : "其他来源"
        }
    }

    private func goalDetailSheet(_ goal: PlanGoal) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(goal.title)
                        .font(Typo.ui(20, .semibold))
                        .foregroundStyle(Palette.text)
                    if plan.goalsError != nil || plan.goalsLoaded != true {
                        Text("暂未刷新成功，仍显示上次目标")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    }
                    HStack(spacing: Space.sm) {
                        Text(goal.horizonLabel)
                            .font(Typo.ui(12, .medium))
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Palette.accent.opacity(0.10)))
                        Text(goal.confirmed == true ? "已确认" : (goal.confirmed == false ? "待确认" : "确认状态未知"))
                            .font(Typo.ui(12, .medium))
                            .foregroundStyle(goal.confirmed == true ? Palette.ok : (goal.confirmed == false ? Palette.warn : Palette.dim))
                    }
                    if let note = goal.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("备注").font(Typo.auxText).foregroundStyle(Palette.dim)
                            Text(note).font(Typo.bodyText).foregroundStyle(Palette.text).textSelection(.enabled)
                        }
                    }
                    if let source = goalSourceText(goal.source) {
                        HStack {
                            Text("来源").font(Typo.auxText).foregroundStyle(Palette.dim)
                            Spacer()
                            Text(source).font(Typo.bodyText).foregroundStyle(Palette.text)
                        }
                    } else {
                        HStack {
                            Text("来源").font(Typo.auxText).foregroundStyle(Palette.dim)
                            Spacer()
                            Text("来源未上报").font(Typo.bodyText).foregroundStyle(Palette.dim)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md)
            }
            .background(Palette.bg)
            .navigationTitle("目标详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { selectedGoal = nil }
                        .accessibilityLabel("关闭目标详情")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submitGoal() {
        let t = newGoalTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !plan.isAddingGoal else { return }
        Task { @MainActor in
            if await plan.addGoal(title: t, horizon: newGoalHorizon), newGoalTitle.trimmingCharacters(in: .whitespacesAndNewlines) == t {
                newGoalTitle = ""
            }
        }
    }

    private var kbPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "个人知识库",
                              trailing: plan.kbEntries.isEmpty ? nil : ((plan.kbError != nil || plan.kbLoaded != true) ? "\(plan.kbEntries.count) 条（上次数据）" : "\(plan.kbEntries.count) 条"),
                              symbol: "books.vertical")
                if plan.kbError != nil, plan.kbEntries.isEmpty {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("暂时无法读取知识库")
                            .font(Typo.ui(14, .medium))
                            .foregroundStyle(Palette.text)
                        Text("读取失败不等于知识库为空。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        Button("重试") { Task { await plan.loadGoalsAndKB() } }
                            .font(Typo.ui(13, .semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if plan.kbEntries.isEmpty && plan.kbLoaded != true {
                    ATLoadingRow(text: "读取知识库…")
                } else if plan.kbEntries.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if let opError = plan.error {
                            Text(opError)
                                .font(Typo.ui(15, .medium))
                                .foregroundStyle(Palette.warn)
                        } else if plan.kbError != nil {
                            Text("知识库暂未获取，请稍后重试")
                                .font(Typo.ui(15, .medium))
                                .foregroundStyle(Palette.warn)
                        } else {
                            Text("知识库还是空的")
                                .font(Typo.ui(15, .medium))
                                .foregroundStyle(Palette.text)
                            Text("记录偏好、背景和正在学习的内容，方便之后查找。")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                        }
                        if !showsKBComposer {
                            Button("添加第一条") {
                                withAnimation(.easeInOut(duration: 0.18)) { showsKBComposer = true }
                            }
                            .font(Typo.ui(13, .semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                        } else {
                            Button("收起表单") {
                                withAnimation(.easeInOut(duration: 0.18)) { showsKBComposer = false }
                            }
                            .font(Typo.ui(13, .semibold))
                            .foregroundStyle(Palette.dim)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    if plan.kbError != nil {
                        HStack(spacing: Space.sm) {
                            Text("知识库暂时无法更新，仍显示上次内容")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                            Spacer()
                            Button("重试") { Task { await plan.loadGoalsAndKB() } }
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                                .buttonStyle(.plain)
                        }
                    }
                    if plan.error != nil {
                        Text("操作未成功，当前内容已保留")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    }
                    ForEach(plan.kbEntries) { entry in
                        HStack(alignment: .top, spacing: Space.xs) {
                            Button {
                                selectedKB = entry
                            } label: {
                                HStack(alignment: .center, spacing: Space.xs) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(entry.title)
                                            .font(Typo.ui(15, .medium))
                                            .foregroundStyle(Palette.text)
                                        HStack(spacing: Space.xs) {
                                            Text(entry.categoryLabel)
                                                .font(Typo.ui(11, .medium))
                                                .foregroundStyle(Palette.accent)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(Palette.accent.opacity(0.10)))
                                            Text(entry.embeddingLabel)
                                                .font(Typo.ui(11))
                                                .foregroundStyle(Palette.dim)
                                        }
                                        if let content = entry.content, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            Text(content)
                                                .font(Typo.auxText)
                                                .foregroundStyle(Palette.dim)
                                                .lineLimit(2)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(Typo.ui(12, .semibold))
                                        .foregroundStyle(Palette.dim)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("查看知识库详情：\(entry.title)")
                            Menu {
                                Button(role: .destructive) { pendingDeleteKB = entry } label: {
                                    Label("删除条目", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(Typo.ui(14, .medium))
                                    .foregroundStyle(Palette.dim)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .disabled(plan.pendingKBIDs.contains(entry.id))
                            .accessibilityLabel("更多操作：\(entry.title)")
                        }
                        .padding(.vertical, 4)
                        .confirmationDialog("删除这条知识库条目？", isPresented: Binding(
                            get: { pendingDeleteKB?.id == entry.id },
                            set: { shown in if !shown && pendingDeleteKB?.id == entry.id { pendingDeleteKB = nil } }),
                            titleVisibility: .visible) {
                            Button("删除", role: .destructive) {
                                let target = entry
                                pendingDeleteKB = nil
                                Task { await plan.deleteKB(target) }
                            }
                            Button("取消", role: .cancel) { pendingDeleteKB = nil }
                        }
                    }
                }
                if !plan.kbEntries.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { showsKBComposer.toggle() }
                    } label: {
                        HStack {
                            Label(showsKBComposer ? "收起录入" : "录入一条", systemImage: showsKBComposer ? "chevron.up" : "plus")
                                .font(Typo.ui(13, .semibold))
                            Spacer()
                        }
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if showsKBComposer {
                    LuxuryTextField("标题", text: $newKBTitle)
                    LuxuryTextEditor("内容：关于你的事、偏好、在学什么…", text: $newKBContent, minHeight: 64)
                    HStack(spacing: 8) {
                        Picker("分类", selection: $newKBCategory) {
                            Text("画像").tag("profile")
                            Text("偏好").tag("preference")
                            Text("学习").tag("study")
                            Text("生活").tag("life")
                            Text("健康").tag("health")
                            Text("其他").tag("other")
                        }
                        .pickerStyle(.menu)
                        .font(Typo.ui(12.5))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        Spacer()
                        Button("加入知识库") { submitKB() }
                            .buttonStyle(LuxuryButtonStyle())
                            .disabled(newKBTitle.trimmingCharacters(in: .whitespaces).isEmpty
                                      || newKBContent.trimmingCharacters(in: .whitespaces).isEmpty
                                      || plan.isAddingKB)
                    }
                }
            }
        }
        .sheet(item: $selectedKB) { entry in
            kbDetailSheet(entry)
        }
    }

    private func kbDetailSheet(_ entry: KBEntry) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(entry.title)
                        .font(Typo.ui(20, .semibold))
                        .foregroundStyle(Palette.text)
                    if plan.kbError != nil || plan.kbLoaded != true || !plan.kbEntries.contains(where: { item in item.id == entry.id }) {
                        Text("知识库暂时无法更新，仍显示上次内容")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    }
                    HStack(spacing: Space.sm) {
                        Text(entry.categoryLabel)
                            .font(Typo.ui(12, .medium))
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Palette.accent.opacity(0.10)))
                        Text(entry.embeddingLabel)
                            .font(Typo.ui(12))
                            .foregroundStyle(Palette.dim)
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("内容").font(Typo.auxText).foregroundStyle(Palette.dim)
                        if let content = entry.content {
                            if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("暂无内容").font(Typo.bodyText).foregroundStyle(Palette.dim)
                            } else {
                                Text(content)
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            Text("内容未上报").font(Typo.bodyText).foregroundStyle(Palette.dim)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md)
            }
            .background(Palette.bg)
            .navigationTitle("知识库详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { selectedKB = nil }
                        .accessibilityLabel("关闭知识库详情")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submitKB() {
        let t = newKBTitle
        let c = newKBContent
        Task { @MainActor in
            guard !plan.isAddingKB else { return }
            if await plan.addKB(title: t, content: c, category: newKBCategory) {
                if newKBTitle == t { newKBTitle = "" }
                if newKBContent == c { newKBContent = "" }
            }
        }
    }
}
