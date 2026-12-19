import SwiftUI
import HealthKit

// MARK: - LifeOS MVP（第一期）
// 数据原则：服务器聚合接口 /api/v1/lifeos/summary 给什么显示什么，
// 拿不到就空状态+原因，绝不编数字（nil 一律显示「暂无」/原因，不用 ?? 0 冒充真实 0）。
// 健康数据走 HealthKit 真读；喝水/饮食/睡眠/待办手动记录存本地 UserDefaults。

// MARK: 模型

struct LifeOSSummary: Decodable {
    var generatedTs: Int?
    var anki: AnkiPart?
    var news: NewsPart?
    var points: PointsPart?
    var deeptutor: DeepTutorPart?
    var monitor: MonitorPart?
    enum CodingKeys: String, CodingKey {
        case generatedTs = "generated_ts", anki, news, points, deeptutor, monitor
    }
    struct AnkiPart: Decodable {
        var ok: Bool?
        var error: String?
        var source: String?
        var generatedTs: Int?
        var ageS: Int?
        var stale: Bool?
        var cardsTotal: Int?
        var dueReview: Int?
        var newCards: Int?
        var learning: Int?
        var todayReviews: Int?
        var todayMinutes: Double?
        var week: [WeekDay]?
        var totalHours: Double?
        var streakDays: Int?
        enum CodingKeys: String, CodingKey {
            case ok, error, week, source, stale
            case generatedTs = "generated_ts", ageS = "age_s"
            case cardsTotal = "cards_total", dueReview = "due_review"
            case newCards = "new_cards", learning
            case todayReviews = "today_reviews", todayMinutes = "today_minutes"
            case totalHours = "total_hours", streakDays = "streak_days"
        }
    }
    struct WeekDay: Decodable, Identifiable {
        var date: String
        var reviews: Int?
        var minutes: Double?
        var id: String { date }
    }
    struct NewsPart: Decodable {
        var ok: Bool?
        var error: String?
        var todayPushes: [Push]?
        enum CodingKeys: String, CodingKey { case ok, error; case todayPushes = "today_pushes" }
        struct Push: Decodable, Identifiable {
            var title: String
            var score: Double?
            var at: String?
            var id: String { title + (at ?? "") }
        }
    }
    struct PointsPart: Decodable {
        var ok: Bool?
        var error: String?
        var todayUsed: Double?
        var teamBudget: Int?
        var babyBudget: Int?
        var babyUsed: Double?
        var balance: Double?
        var babyNote: String?
        var balanceNote: String?
        var balanceError: String?
        var note: String?
        enum CodingKeys: String, CodingKey {
            case ok, error, note, balance
            case todayUsed = "today_used", teamBudget = "team_budget"
            case babyBudget = "baby_budget", babyUsed = "baby_used"
            case babyNote = "baby_note", balanceNote = "balance_note"
            case balanceError = "balance_error"
        }
    }
    struct DeepTutorPart: Decodable {
        var ok: Bool?
        var status: String?
        var error: String?
        var errorType: String?
        enum CodingKeys: String, CodingKey {
            case ok, status, error
            case errorType = "error_type"
        }
    }
    struct MonitorPart: Decodable {
        var ok: Bool?
        var status: String?
        var version: String?
        var coreOk: Int?
        var coreTotal: Int?
        var reasons: [String]?
        var sampleAgeS: Int?
        var stale: Bool?
        enum CodingKeys: String, CodingKey {
            case ok, status, version, reasons, stale
            case coreOk = "core_ok", coreTotal = "core_total"
            case sampleAgeS = "sample_age_s"
        }
    }
}

struct LifeOSTodo: Codable, Identifiable {
    var id = UUID()
    var title: String
    var done: Bool = false
    var day: String
}

// MARK: Store

@MainActor
final class LifeOSStore: ObservableObject {
    @Published var summary: LifeOSSummary?
    @Published var loadError: String?
    @Published var loading = false
    @Published var todos: [LifeOSTodo] = []
    @Published var waterML: Int = 0
    @Published var dietKcal: Int = 0
    /// 生活页睡眠手动记录（分钟），nil = 未手动记录
    @Published var manualSleepMinutes: Int?
    // HealthKit
    @Published var steps: Int?
    @Published var sleepMinutes: Int?
    @Published var activeKcal: Int?
    @Published var healthNote: String?

    private let healthStore = HKHealthStore()
    private var todayKey: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    init() { loadLocal() }

    // ---- 本地记录（待办/喝水/饮食/睡眠，按天存 UserDefaults）----
    private func allStoredTodos() -> [LifeOSTodo] {
        if let data = UserDefaults.standard.data(forKey: "lifeos.todos"),
           let list = try? JSONDecoder().decode([LifeOSTodo].self, from: data) {
            return list
        }
        return []
    }
    private func loadLocal() {
        let d = UserDefaults.standard
        todos = allStoredTodos().filter { $0.day == todayKey }
        waterML = d.integer(forKey: "lifeos.water.\(todayKey)")
        dietKcal = d.integer(forKey: "lifeos.diet.\(todayKey)")
        if d.object(forKey: "lifeos.sleep.\(todayKey)") != nil {
            manualSleepMinutes = d.integer(forKey: "lifeos.sleep.\(todayKey)")
        } else {
            manualSleepMinutes = nil
        }
    }
    private func saveLocal() {
        let d = UserDefaults.standard
        // 保留其它日期的待办，只替换今天的部分，实现按天持久化
        let others = allStoredTodos().filter { $0.day != todayKey }
        if let data = try? JSONEncoder().encode(others + todos) {
            d.set(data, forKey: "lifeos.todos")
        }
        d.set(waterML, forKey: "lifeos.water.\(todayKey)")
        d.set(dietKcal, forKey: "lifeos.diet.\(todayKey)")
        d.set(manualSleepMinutes, forKey: "lifeos.sleep.\(todayKey)")
    }
    func addTodo(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        todos.append(LifeOSTodo(title: t, day: todayKey)); saveLocal()
    }
    func toggleTodo(_ todo: LifeOSTodo) {
        if let i = todos.firstIndex(where: { $0.id == todo.id }) {
            todos[i].done.toggle(); saveLocal()
        }
    }
    func deleteTodo(_ todo: LifeOSTodo) {
        todos.removeAll { $0.id == todo.id }; saveLocal()
    }
    func addWater(_ ml: Int) { waterML = max(0, waterML + ml); saveLocal() }
    func addDiet(_ kcal: Int) { dietKcal = max(0, dietKcal + kcal); saveLocal() }
    /// 手动调整睡眠（分钟）。未手动记录时以 HealthKit 今日睡眠为起点（拿不到则从 0 起）。
    func adjustSleep(_ deltaMinutes: Int) {
        let base = manualSleepMinutes ?? sleepMinutes ?? 0
        manualSleepMinutes = max(0, base + deltaMinutes)
        saveLocal()
    }

    // ---- 服务器聚合接口（复用 NekoMoni 已配置的 baseURL + token）----
    func refresh() async {
        let cfg = AppStore.shared.config
        guard cfg.isReady, let base = cfg.baseURL else {
            loadError = "未配置服务器（先在 NekoMoni 设置里填好地址和 token）"
            return
        }
        loading = true
        defer { loading = false }
        var req = URLRequest(url: base.appendingPathComponent("api/v1/lifeos/summary"))
        req.setValue("Bearer \(cfg.token)", forHTTPHeaderField: "Authorization")
        req.setValue("NekoMoni-iOS/\(AppVersion.marketing)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { loadError = "服务器返回 \(code)"; return }
            summary = try JSONDecoder().decode(LifeOSSummary.self, from: data)
            loadError = nil
        } catch {
            loadError = "拉取失败：\(error.localizedDescription)"
        }
    }

    // ---- HealthKit ----
    func refreshHealth() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            healthNote = "此设备不支持 HealthKit"; return
        }
        let stepType = HKQuantityType(.stepCount)
        let energyType = HKQuantityType(.activeEnergyBurned)
        let sleepType = HKCategoryType(.sleepAnalysis)
        do {
            try await healthStore.requestAuthorization(toShare: [], read: [stepType, energyType, sleepType])
        } catch {
            healthNote = "健康权限申请失败：\(error.localizedDescription)"; return
        }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let stepRes = await sumQuantity(stepType, unit: .count(), from: start)
        let energyRes = await sumQuantity(energyType, unit: .kilocalorie(), from: start)
        let sleepRes = await sleepDuration(from: cal.date(byAdding: .hour, value: -18, to: start) ?? start)
        steps = stepRes.value
        activeKcal = energyRes.value
        sleepMinutes = sleepRes.value
        let errs = [stepRes.error, energyRes.error, sleepRes.error].compactMap { $0 }
        if let first = errs.first {
            healthNote = "HealthKit 查询失败：\(first)"
        } else if steps == nil && sleepMinutes == nil && activeKcal == nil {
            healthNote = "健康 App 里暂无今日数据（或未授权读取）"
        } else {
            healthNote = nil
        }
    }
    private func sumQuantity(_ type: HKQuantityType, unit: HKUnit,
                             from: Date) async -> (value: Int?, error: String?) {
        let pred = HKQuery.predicateForSamples(withStart: from, end: Date())
        return await withCheckedContinuation { cont in
            let q = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: pred,
                                      options: .cumulativeSum) { _, stats, err in
                if let err = err {
                    cont.resume(returning: (nil, err.localizedDescription)); return
                }
                if let sum = stats?.sumQuantity() {
                    cont.resume(returning: (Int(sum.doubleValue(for: unit).rounded()), nil))
                } else { cont.resume(returning: (nil, nil)) }
            }
            healthStore.execute(q)
        }
    }
    private func sleepDuration(from: Date) async -> (value: Int?, error: String?) {
        let type = HKCategoryType(.sleepAnalysis)
        let pred = HKQuery.predicateForSamples(withStart: from, end: Date())
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: type, predicate: pred, limit: 200,
                                  sortDescriptors: [sort]) { _, samples, err in
                if let err = err {
                    cont.resume(returning: (nil, err.localizedDescription)); return
                }
                guard let samples = samples as? [HKCategorySample], !samples.isEmpty else {
                    cont.resume(returning: (nil, nil)); return
                }
                let asleep = samples.filter {
                    $0.value == HKCategoryValueSleepAnalysis.asleepCore.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepREM.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
                }
                guard !asleep.isEmpty else { cont.resume(returning: (nil, nil)); return }
                let secs = asleep.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
                cont.resume(returning: (Int(secs / 60), nil))
            }
            healthStore.execute(q)
        }
    }
}

// MARK: 视觉组件

enum LifeOSStyle {
    static let bg = LinearGradient(colors: [Color(red: 0.16, green: 0.25, blue: 0.55),
                                            Color(red: 0.35, green: 0.30, blue: 0.65),
                                            Color(red: 0.55, green: 0.45, blue: 0.75)],
                                   startPoint: .top, endPoint: .bottom)
    static let card = Color.white.opacity(0.16)
    static let stroke = Color.white.opacity(0.25)
}

struct LifeOSCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(16)
            .background(.ultraThinMaterial.opacity(0.55))
            .background(LifeOSStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(LifeOSStyle.stroke, lineWidth: 1))
    }
}

struct LifeOSRing: View {
    var progress: Double?
    var color: Color
    var icon: String
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.25), lineWidth: 9)
            if let p = progress {
                Circle().trim(from: 0, to: min(max(p, 0), 1))
                    .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 86, height: 86)
    }
}

struct LifeOSEmpty: View {
    var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray").foregroundStyle(.white.opacity(0.7))
            Text(text).font(.footnote).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}

// MARK: 入口（NekoMoni 总览页卡片）

struct LifeOSEntryCard: View {
    @State private var show = false
    var body: some View {
        Button { show = true } label: {
            GlassPanel {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 18)).foregroundStyle(Palette.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LifeOS").font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                        Text("学习 · 健康 · 生活 · 积分").font(Typo.mono(9)).foregroundStyle(Palette.dim)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.dim)
                }
            }
        }
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $show) { LifeOSRootView() }
    }
}

// MARK: 根（五页签）

struct LifeOSRootView: View {
    @StateObject private var store = LifeOSStore()
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            TabView(selection: $tab) {
                LifeOSHomeView(store: store).tabItem { Label("首页", systemImage: "house.fill") }.tag(0)
                LifeOSStudyView(store: store).tabItem { Label("学习", systemImage: "book.fill") }.tag(1)
                LifeOSHealthView(store: store).tabItem { Label("健康", systemImage: "heart.fill") }.tag(2)
                LifeOSLifeView(store: store).tabItem { Label("生活", systemImage: "square.grid.2x2.fill") }.tag(3)
                LifeOSMeView(store: store).tabItem { Label("我的", systemImage: "person.crop.circle.fill") }.tag(4)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 26)).foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 4)
            }
            .padding(.top, 54).padding(.trailing, 16)
        }
        .task {
            await store.refresh()
            await store.refreshHealth()
        }
    }
}

private struct LifeOSScreen<Content: View>: View {
    var title: String
    var icon: String
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            LifeOSStyle.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        Image(systemName: icon).font(.title3.bold())
                        Text(title).font(.title.bold())
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.top, 8)
                    content
                }
                .padding(18)
                .padding(.bottom, 30)
            }
        }
    }
}

// MARK: 首页

struct LifeOSHomeView: View {
    @ObservedObject var store: LifeOSStore
    @State private var newTodo = ""

    private var dateText: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: Date())
    }
    private var studyMinutes: Double? { store.summary?.anki?.todayMinutes }
    var body: some View {
        ZStack {
            // 本机无可用威海原图：按任务书回退蓝紫渐变 + 毛玻璃卡片
            LifeOSStyle.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("LifeOS").font(.largeTitle.bold()).foregroundStyle(.white)
                        Text("Better You, Every Day").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(dateText).font(.headline).foregroundStyle(.white)
                            Text("持续学习，健康生活 💜").font(.subheadline).foregroundStyle(.white.opacity(0.9))
                        }
                    }
                    if let err = store.loadError {
                        LifeOSCard { LifeOSEmpty(text: err) }
                    }
                    LifeOSCard {
                        HStack(alignment: .top) {
                            ringColumn(icon: "book.fill", color: .cyan,
                                       progress: studyMinutes.map { $0 / 120 },
                                       title: "今日学习",
                                       value: studyMinutes.map { String(format: "%.0f 分钟", $0) } ?? "暂无",
                                       sub: "目标 2h")
                            Spacer()
                            ringColumn(icon: "figure.run", color: .teal,
                                       progress: store.steps.map { Double($0) / 6000 },
                                       title: "运动",
                                       value: store.steps.map { "\($0) 步" } ?? "暂无",
                                       sub: "目标 6k")
                            Spacer()
                            ringColumn(icon: "fork.knife", color: .green,
                                       progress: store.dietKcal > 0 ? Double(store.dietKcal) / 1400 : nil,
                                       title: "饮食热量",
                                       value: store.dietKcal > 0 ? "\(store.dietKcal) kcal" : "未记录",
                                       sub: "目标 1400")
                        }
                    }
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("今日待办 · \(store.todos.count)").font(.headline).foregroundStyle(.white)
                            if store.todos.isEmpty {
                                LifeOSEmpty(text: "还没有待办，在下面加一条")
                            }
                            ForEach(store.todos) { todo in
                                HStack {
                                    Button { store.toggleTodo(todo) } label: {
                                        Image(systemName: todo.done ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(todo.done ? .green : .white)
                                    }
                                    Text(todo.title)
                                        .foregroundStyle(.white)
                                        .strikethrough(todo.done, color: .white.opacity(0.6))
                                    Spacer()
                                    Button { store.deleteTodo(todo) } label: {
                                        Image(systemName: "trash").foregroundStyle(.white.opacity(0.6))
                                    }
                                }
                            }
                            HStack {
                                TextField("新待办", text: $newTodo)
                                    .textFieldStyle(.roundedBorder)
                                Button("添加") { store.addTodo(newTodo); newTodo = "" }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                    if let news = store.summary?.news {
                        if news.ok == true, let pushes = news.todayPushes, !pushes.isEmpty {
                            LifeOSCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("今日大事").font(.headline).foregroundStyle(.white)
                                    ForEach(pushes) { p in
                                        Text("• \(p.title)").font(.subheadline).foregroundStyle(.white.opacity(0.92))
                                    }
                                }
                            }
                        } else if news.ok == true {
                            LifeOSCard { LifeOSEmpty(text: "今日暂无新闻推送") }
                        } else {
                            LifeOSCard { LifeOSEmpty(text: news.error ?? "新闻雷达暂不可用") }
                        }
                    }
                }
                .padding(18).padding(.bottom, 30)
            }
            .refreshable { await store.refresh(); await store.refreshHealth() }
        }
    }
    private func ringColumn(icon: String, color: Color, progress: Double?,
                            title: String, value: String, sub: String) -> some View {
        VStack(spacing: 6) {
            LifeOSRing(progress: progress, color: color, icon: icon)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.85))
            Text(value).font(.headline).foregroundStyle(.white)
            Text(sub).font(.caption2).foregroundStyle(.white.opacity(0.7))
        }
        .frame(width: 96)
    }
}

// MARK: 学习

struct LifeOSStudyView: View {
    @ObservedObject var store: LifeOSStore
    var body: some View {
        LifeOSScreen(title: "学习", icon: "chart.bar.fill") {
            if let a = store.summary?.anki, a.ok == true {
                LifeOSCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("今日学习时长").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        Text(a.todayMinutes.map { String(format: "%.0f 分钟", $0) } ?? "暂无")
                            .font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
                        Text(a.todayReviews.map { "今日复习 \($0) 张" } ?? "今日复习：暂无")
                            .font(.footnote).foregroundStyle(.white.opacity(0.85))
                        if let week = a.week, !week.isEmpty {
                            weekChart(week)
                        } else {
                            LifeOSEmpty(text: "暂无一周学习数据")
                        }
                        if let age = a.ageS {
                            Text("Anki 导出 \(age) 秒前更新" + (a.source.map { " · \($0)" } ?? ""))
                                .font(.caption2).foregroundStyle(.white.opacity(0.65))
                        }
                    }
                }
                LifeOSCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Anki 牌组状态").font(.headline).foregroundStyle(.white)
                        row("待复习", a.dueReview.map { "\($0) 张" } ?? "暂无")
                        row("学习中", a.learning.map { "\($0) 张" } ?? "暂无")
                        row("新卡", a.newCards.map { "\($0) 张" } ?? "暂无")
                        row("总卡片", a.cardsTotal.map { "\($0) 张" } ?? "暂无")
                    }
                }
                HStack(spacing: 16) {
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("总学习时长").font(.caption).foregroundStyle(.white.opacity(0.85))
                            Text(a.totalHours.map { String(format: "%.1f h", $0) } ?? "暂无")
                                .font(.title2.bold()).foregroundStyle(.white)
                        }
                    }
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("连续学习").font(.caption).foregroundStyle(.white.opacity(0.85))
                            Text(a.streakDays.map { "\($0) 天" } ?? "暂无")
                                .font(.title2.bold()).foregroundStyle(.white)
                        }
                    }
                }
            } else {
                LifeOSCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("今日学习时长").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        Text("暂无").font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
                        LifeOSEmpty(text: store.summary?.anki?.error ?? store.loadError ?? "学习数据加载中…")
                    }
                }
            }
            deepTutorCard
        }
    }
    private func weekChart(_ week: [LifeOSSummary.WeekDay]) -> some View {
        let maxMin = max(week.compactMap { $0.minutes }.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(week) { d in
                let mins = d.minutes
                VStack(spacing: 4) {
                    Text(mins.map { String(format: "%.0f", $0) } ?? "—")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.75))
                    if let m = mins {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(d.date == week.last?.date ? Color.cyan : Color.white.opacity(0.55))
                            .frame(width: 22, height: max(6, min(90, m / maxMin * 90)))
                    } else {
                        // nil 不画成 0 分钟柱子，用低透明度占位表示「暂无」
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 22, height: 6)
                    }
                    Text(d.date).font(.caption2).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
    private var deepTutorCard: some View {
        LifeOSCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("DeepTutor").font(.headline).foregroundStyle(.white)
                if let dt = store.summary?.deeptutor {
                    if dt.ok == true {
                        row("状态", dt.status ?? "运行中")
                    } else {
                        LifeOSEmpty(text: "DeepTutor 不可用：" + (dt.error ?? dt.status ?? "未知原因"))
                    }
                } else {
                    LifeOSEmpty(text: store.loadError ?? "DeepTutor 状态加载中…")
                }
            }
        }
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.white.opacity(0.9))
            Spacer()
            Text(v).fontWeight(.semibold).foregroundStyle(.white)
        }
    }
}

// MARK: 健康

struct LifeOSHealthView: View {
    @ObservedObject var store: LifeOSStore
    var body: some View {
        LifeOSScreen(title: "健康", icon: "heart.fill") {
            HStack(spacing: 12) {
                metric(icon: "flame.fill", color: .orange, title: "活动消耗",
                       value: store.activeKcal.map { "\($0) kcal" })
                metric(icon: "shoeprints.fill", color: .cyan, title: "步数",
                       value: store.steps.map { "\($0)" })
                metric(icon: "moon.fill", color: .indigo, title: "睡眠",
                       value: store.sleepMinutes.map { "\($0 / 60)h \($0 % 60)min" })
            }
            if let note = store.healthNote {
                LifeOSCard { LifeOSEmpty(text: note) }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("今日饮食").font(.headline).foregroundStyle(.white)
                    Text(store.dietKcal > 0 ? "\(store.dietKcal) kcal" : "未记录")
                        .font(.title.bold()).foregroundStyle(.white)
                    ProgressView(value: min(Double(store.dietKcal) / 1400, 1))
                        .tint(.green)
                    Text("推荐 1,400–1,600 kcal（生活页手动记录）")
                        .font(.caption).foregroundStyle(.white.opacity(0.8))
                }
            }
            LifeOSCard {
                LifeOSEmpty(text: "健康评分/心率/压力趋势：第一期不做，数据来源确认后再上")
            }
        }
    }
    private func metric(icon: String, color: Color, title: String, value: String?) -> some View {
        LifeOSCard {
            VStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(color).font(.title3)
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.85))
                Text(value ?? "暂无").font(.headline).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: 生活

struct LifeOSLifeView: View {
    @ObservedObject var store: LifeOSStore
    private var sleepText: String {
        guard let m = store.manualSleepMinutes ?? store.sleepMinutes else { return "暂无" }
        return "\(m / 60)h \(m % 60)min"
    }
    private var sleepSource: String {
        if store.manualSleepMinutes != nil { return "手动记录" }
        if store.sleepMinutes != nil { return "HealthKit" }
        return "未记录"
    }
    var body: some View {
        LifeOSScreen(title: "生活", icon: "square.grid.2x2.fill") {
            HStack(spacing: 12) {
                LifeOSCard {
                    VStack(spacing: 6) {
                        Image(systemName: "cup.and.saucer.fill").foregroundStyle(.cyan).font(.title3)
                        Text("喝水").font(.caption).foregroundStyle(.white.opacity(0.85))
                        Text("\(store.waterML) ml").font(.headline).foregroundStyle(.white)
                        Text("目标 1,500").font(.caption2).foregroundStyle(.white.opacity(0.7))
                        HStack {
                            Button("+250") { store.addWater(250) }
                            Button("-250") { store.addWater(-250) }
                        }.font(.caption).buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity)
                }
                LifeOSCard {
                    VStack(spacing: 6) {
                        Image(systemName: "carrot.fill").foregroundStyle(.orange).font(.title3)
                        Text("饮食").font(.caption).foregroundStyle(.white.opacity(0.85))
                        Text("\(store.dietKcal) kcal").font(.headline).foregroundStyle(.white)
                        Text("目标 1,400").font(.caption2).foregroundStyle(.white.opacity(0.7))
                        HStack {
                            Button("+100") { store.addDiet(100) }
                            Button("-100") { store.addDiet(-100) }
                        }.font(.caption).buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity)
                }
                LifeOSCard {
                    VStack(spacing: 6) {
                        Image(systemName: "bed.double.fill").foregroundStyle(.indigo).font(.title3)
                        Text("睡眠").font(.caption).foregroundStyle(.white.opacity(0.85))
                        Text(sleepText).font(.headline).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("目标 7.5h · \(sleepSource)")
                            .font(.caption2).foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        HStack {
                            Button("+30") { store.adjustSleep(30) }
                            Button("-30") { store.adjustSleep(-30) }
                        }.font(.caption).buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity)
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("本周学习").font(.headline).foregroundStyle(.white)
                    if let a = store.summary?.anki, a.ok == true, let week = a.week, !week.isEmpty {
                        let minsList = week.compactMap { $0.minutes }
                        let reviewsList = week.compactMap { $0.reviews }
                        if minsList.isEmpty && reviewsList.isEmpty {
                            LifeOSEmpty(text: "本周学习数据字段缺失（暂无）")
                        } else {
                            let mins = minsList.reduce(0, +)
                            let reviews = reviewsList.reduce(0, +)
                            Text(String(format: "学习 %.0f 分钟 · 复习 %d 张", mins, reviews))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                    } else {
                        LifeOSEmpty(text: store.summary?.anki?.error ?? "暂无本周学习数据")
                    }
                }
            }
            LifeOSCard {
                HStack(spacing: 10) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                    Text("睡前一小时远离屏幕，帮助提升睡眠质量～")
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer()
                }
            }
        }
    }
}

// MARK: 我的

private enum LifeOSMeSheet: String, Identifiable {
    case goals, report, reminders, settings
    var id: String { rawValue }
}

struct LifeOSMeView: View {
    @ObservedObject var store: LifeOSStore
    @State private var sheet: LifeOSMeSheet?
    var body: some View {
        LifeOSScreen(title: "我的", icon: "person.crop.circle.fill") {
            LifeOSCard {
                HStack(spacing: 12) {
                    Image(systemName: "cat.fill").font(.title).foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("妈妈").font(.headline).foregroundStyle(.white)
                        Text("持续成长的学习者 ✨").font(.caption).foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                }
            }
            pointsCard
            LifeOSCard {
                VStack(alignment: .leading, spacing: 14) {
                    menuButton(.goals, icon: "target", title: "我的目标", sub: "学习 · 健康 · 生活")
                    menuButton(.report, icon: "chart.bar.doc.horizontal", title: "数据报告", sub: "第二期，尚未上线")
                    menuButton(.reminders, icon: "bell.fill", title: "智能提醒", sub: "待妈妈定，尚未排程")
                    menuButton(.settings, icon: "gearshape.fill", title: "更多设置", sub: "服务器配置在 NekoMoni 设置页")
                }
            }
            Text("更好的你，正在路上 ✨")
                .font(.footnote).foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .sheet(item: $sheet) { which in
            meDetail(which)
                .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private var pointsCard: some View {
        if let p = store.summary?.points, p.ok == true {
            LifeOSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("积分预算").font(.headline).foregroundStyle(.white)
                    HStack {
                        Text("今日已用").foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Text(p.todayUsed.map { String(format: "%.2f / %d 分", $0, p.teamBudget ?? 300) }
                             ?? "暂无 / \(p.teamBudget ?? 300) 分")
                            .fontWeight(.semibold).foregroundStyle(.white)
                    }
                    if let used = p.todayUsed {
                        ProgressView(value: min(used / Double(max(p.teamBudget ?? 300, 1)), 1))
                            .tint(.cyan)
                    }
                    HStack {
                        Text("宝宝额度").foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Text(p.babyUsed.map { String(format: "%.2f / %d 分", $0, p.babyBudget ?? 50) }
                             ?? "未单独记账 / \(p.babyBudget ?? 50) 分")
                            .foregroundStyle(.white)
                    }
                    if let bal = p.balance {
                        HStack {
                            Text("wb2api 余额").foregroundStyle(.white.opacity(0.9))
                            Spacer()
                            Text(String(format: "%.2f 分（快照）", bal)).foregroundStyle(.white)
                        }
                    } else {
                        HStack {
                            Text("wb2api 余额").foregroundStyle(.white.opacity(0.9))
                            Spacer()
                            Text(p.balanceError.map { "暂无（\($0)）" } ?? "暂无").foregroundStyle(.white)
                        }
                    }
                    if let note = p.note {
                        Text(note).font(.caption).foregroundStyle(.white.opacity(0.75))
                    }
                    if let bn = p.babyNote {
                        Text(bn).font(.caption2).foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
        } else {
            LifeOSCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("积分预算").font(.headline).foregroundStyle(.white)
                    Text("今日已用：暂无").foregroundStyle(.white)
                    Text("宝宝额度：未单独记账").foregroundStyle(.white)
                    LifeOSEmpty(text: store.summary?.points?.error ?? store.loadError ?? "积分数据加载中…")
                }
            }
        }
    }

    private func menuButton(_ which: LifeOSMeSheet, icon: String, title: String, sub: String) -> some View {
        Button { sheet = which } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(.cyan).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.white)
                    Text(sub).font(.caption).foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func meDetail(_ which: LifeOSMeSheet) -> some View {
        LifeOSMeDetailView(which: which)
    }
}

private struct LifeOSMeDetailView: View {
    var which: LifeOSMeSheet
    var body: some View {
        NavigationStack {
            List {
                switch which {
                case .goals:
                    Section("当前目标（本地展示）") {
                        LabeledContent("今日学习", value: "2 小时")
                        LabeledContent("步数", value: "6,000 步")
                        LabeledContent("饮食热量", value: "1,400 kcal")
                        LabeledContent("喝水", value: "1,500 ml")
                        LabeledContent("睡眠", value: "7.5 小时")
                    }
                    Section {
                        Text("目标自定义与编辑：第二期。")
                    }
                case .report:
                    Section("数据报告") {
                        Text("第二期功能，尚未上线。")
                        Text("当前可在学习/健康/生活页查看今日与本周真实数据。")
                    }
                case .reminders:
                    Section("智能提醒") {
                        Text("尚未启用、尚未排程。")
                        Text("晨报/晚复盘时间待妈妈确定；确定前不发送任何 LifeOS 提醒。")
                    }
                case .settings:
                    Section("服务器配置") {
                        let cfg = AppStore.shared.config
                        LabeledContent("服务器", value: cfg.isReady ? "已配置" : "未配置")
                        Text("修改地址与 token 请到 NekoMoni 设置页。")
                    }
                }
            }
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
