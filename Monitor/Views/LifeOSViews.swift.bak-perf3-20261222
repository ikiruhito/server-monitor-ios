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

/// 健康趋势单日数据。value == nil 表示当天无数据（不是 0）。
struct LifeOSDailyMetric: Identifiable, Equatable {
    var date: Date
    var value: Int?
    var id: Date { date }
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
    @Published var waterRecorded = false
    @Published var dietRecorded = false
    /// 生活页睡眠手动记录（分钟），nil = 未手动记录
    @Published var manualSleepMinutes: Int?
    // HealthKit
    @Published var steps: Int?
    @Published var sleepMinutes: Int?
    @Published var activeKcal: Int?
    @Published var healthNote: String?
    /// 近 7 日步数（含今天，按日期升序；无数据的日期为 nil，不补 0）
    @Published var weekSteps: [LifeOSDailyMetric] = []
    @Published var trendNote: String?
    /// HealthKit 查询进行中：用于如实显示「读取中」，避免与真无数据混淆
    @Published var healthLoading = false

    private var loadedDay: String = ""
    private var healthDay: String = ""
    private let healthStore = HKHealthStore()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }()
    private var todayKey: String {
        Self.dayFormatter.string(from: Date())
    }

    init() {
        loadLocal()
        let center = NotificationCenter.default
        center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshDayIfNeeded()
                await self.refreshHealth()
            }
        }
        center.addObserver(forName: Notification.Name("UIApplicationDidBecomeActiveNotification"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshDayIfNeeded()
                await self.refreshHealth()
            }
        }
    }

    private func refreshDayIfNeeded() {
        guard loadedDay != todayKey else { return }
        loadLocal()
    }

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
        let day = todayKey
        loadedDay = day
        todos = allStoredTodos().filter { $0.day == day }
        let waterKey = "lifeos.water.\(day)"
        let dietKey = "lifeos.diet.\(day)"
        waterRecorded = d.object(forKey: waterKey) != nil
        dietRecorded = d.object(forKey: dietKey) != nil
        waterML = d.integer(forKey: waterKey)
        dietKcal = d.integer(forKey: dietKey)
        if d.object(forKey: "lifeos.sleep.\(day)") != nil {
            manualSleepMinutes = d.integer(forKey: "lifeos.sleep.\(day)")
        } else {
            manualSleepMinutes = nil
        }
    }
    private func saveLocal() {
        // 以内存状态所属的 loadedDay 落盘，避免跨日瞬间丢弃刚完成的勾选/记录
        let day = loadedDay
        guard !day.isEmpty else {
            loadLocal()
            return
        }
        let d = UserDefaults.standard
        // 保留其它日期的待办，只替换今天的部分，实现按天持久化
        let existing = d.data(forKey: "lifeos.todos")
        let stored: [LifeOSTodo]?
        if let existing = existing {
            stored = try? JSONDecoder().decode([LifeOSTodo].self, from: existing)
        } else {
            stored = []
        }
        let others = (stored ?? []).filter { $0.day != day }
        if existing == nil || stored != nil,
           let data = try? JSONEncoder().encode(others + todos) {
            d.set(data, forKey: "lifeos.todos")
        }
        if waterRecorded { d.set(waterML, forKey: "lifeos.water.\(day)") }
        if dietRecorded { d.set(dietKcal, forKey: "lifeos.diet.\(day)") }
        d.set(manualSleepMinutes, forKey: "lifeos.sleep.\(day)")
    }
    func addTodo(_ title: String) {
        refreshDayIfNeeded()
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        todos.append(LifeOSTodo(title: t, day: loadedDay)); saveLocal()
    }
    @discardableResult
    func toggleTodo(_ todo: LifeOSTodo) -> Bool {
        if let i = todos.firstIndex(where: { $0.id == todo.id }) {
            let newDone = !todos[i].done
            todos[i].done = newDone
            saveLocal()
            return newDone
        }
        return false
    }
    func deleteTodo(_ todo: LifeOSTodo) {
        todos.removeAll { $0.id == todo.id }; saveLocal()
    }
    func addWater(_ ml: Int) { refreshDayIfNeeded(); waterRecorded = true; waterML = max(0, waterML + ml); saveLocal() }
    func addDiet(_ kcal: Int) { refreshDayIfNeeded(); dietRecorded = true; dietKcal = max(0, dietKcal + kcal); saveLocal() }
    /// 手动调整睡眠（分钟）。未手动记录时以 HealthKit 今日睡眠为起点（拿不到则从 0 起）。
    func adjustSleep(_ deltaMinutes: Int) {
        refreshDayIfNeeded()
        let base = manualSleepMinutes ?? (healthDay == todayKey ? sleepMinutes : nil) ?? 0
        manualSleepMinutes = max(0, base + deltaMinutes)
        saveLocal()
    }

    // ---- 统一接口：LifeOSStore 不再作为网络聚合入口 ----
    // 学习/新闻/积分/DeepTutor 由 SuperAppStore 从 /api/v1/superapp/overview 注入；
    // 本 Store 只负责 HealthKit 与本地 UserDefaults（待办/喝水/饮食/睡眠）。
    func inject(summary: LifeOSSummary?) {
        self.summary = summary
        loadError = nil
    }

    // ---- HealthKit ----
    /// 仅在用户主动刷新/操作时申请 HealthKit 读取权限，避免首帧无上下文弹窗。
    func requestHealthAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            healthNote = "此设备不支持 HealthKit"
            trendNote = "此设备不支持 HealthKit"
            return
        }
        let stepType = HKQuantityType(.stepCount)
        let energyType = HKQuantityType(.activeEnergyBurned)
        let sleepType = HKCategoryType(.sleepAnalysis)
        do {
            try await healthStore.requestAuthorization(toShare: [], read: [stepType, energyType, sleepType])
        } catch {
            healthNote = "健康权限申请失败：\(error.localizedDescription)"
            trendNote = "健康权限申请失败，无法查询近 7 日步数"
            return
        }
        await refreshHealth()
    }

    func refreshHealth() async {
        // 进行中防重：下拉刷新与 .task / 回前台刷新并发时只跑一次，避免重复申请权限与状态竞态
        guard !healthLoading else { return }
        healthLoading = true
        defer { healthLoading = false }
        guard HKHealthStore.isHealthDataAvailable() else {
            healthNote = "此设备不支持 HealthKit"
            trendNote = "此设备不支持 HealthKit"
            return
        }
        let stepType = HKQuantityType(.stepCount)
        let energyType = HKQuantityType(.activeEnergyBurned)
        let sleepType = HKCategoryType(.sleepAnalysis)
        let cal = Calendar.current
        let day = todayKey
        if healthDay != day {
            steps = nil
            activeKcal = nil
            sleepMinutes = nil
        }
        let start = cal.startOfDay(for: Date())
        let stepRes = await sumQuantity(stepType, unit: .count(), from: start)
        let energyRes = await sumQuantity(energyType, unit: .kilocalorie(), from: start)
        let sleepRes = await sleepDuration(from: cal.date(byAdding: .hour, value: -18, to: start) ?? start)
        steps = stepRes.value
        activeKcal = energyRes.value
        sleepMinutes = sleepRes.value
        healthDay = day
        var failed: [String] = []
        if let e = stepRes.error { failed.append("步数（\(e)）") }
        if let e = energyRes.error { failed.append("活动消耗（\(e)）") }
        if let e = sleepRes.error { failed.append("睡眠（\(e)）") }
        if !failed.isEmpty {
            healthNote = "HealthKit 查询失败：" + failed.joined(separator: "；")
        } else if steps == nil && sleepMinutes == nil && activeKcal == nil {
            healthNote = "健康 App 里暂无今日数据（或未授权读取）"
        } else {
            healthNote = nil
        }
        // 近 7 日步数趋势：与今日相同的真实 HealthKit 授权（stepCount），不造数
        let trendRes = await dailySteps(days: 7)
        weekSteps = trendRes.value
        if let err = trendRes.error {
            trendNote = "近 7 日步数查询失败：\(err)"
        } else if trendRes.value.allSatisfy({ $0.value == nil }) {
            trendNote = "近 7 日暂无步数数据（或未授权读取）"
        } else {
            trendNote = nil
        }
        if day != todayKey {
            healthLoading = false
            await refreshHealth()
            return
        }
    }

    /// 近 N 日（含今天）每日步数合计，按日期升序。当天无样本时为 nil，不补 0。
    private func dailySteps(days: Int) async -> (value: [LifeOSDailyMetric], error: String?) {
        let stepType = HKQuantityType(.stepCount)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let first = cal.date(byAdding: .day, value: -(days - 1), to: today) else {
            return ([], "日期计算失败")
        }
        let pred = HKQuery.predicateForSamples(withStart: first, end: Date())
        return await withCheckedContinuation { cont in
            let q = HKStatisticsCollectionQuery(quantityType: stepType,
                                                quantitySamplePredicate: pred,
                                                options: .cumulativeSum,
                                                anchorDate: today,
                                                intervalComponents: DateComponents(day: 1))
            q.initialResultsHandler = { _, collection, err in
                if let err = err {
                    cont.resume(returning: ([], err.localizedDescription)); return
                }
                guard let collection = collection else {
                    cont.resume(returning: ([], nil)); return
                }
                var out: [LifeOSDailyMetric] = []
                for offset in 0..<days {
                    guard let day = cal.date(byAdding: .day, value: offset, to: first) else { continue }
                    let sum = collection.statistics(for: day)?.sumQuantity()?.doubleValue(for: .count())
                    let value: Int? = sum.flatMap { raw in
                        guard raw.isFinite else { return nil }
                        if raw >= Double(Int.max) { return Int.max }
                        if raw <= Double(Int.min) { return Int.min }
                        return Int(raw.rounded())
                    }
                    out.append(LifeOSDailyMetric(date: day, value: value))
                }
                cont.resume(returning: (out, nil))
            }
            healthStore.execute(q)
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
                    let raw = sum.doubleValue(for: unit)
                    guard raw.isFinite else { cont.resume(returning: (nil, nil)); return }
                    let value = raw >= Double(Int.max) ? Int.max
                        : (raw <= Double(Int.min) ? Int.min : Int(raw.rounded()))
                    cont.resume(returning: (value, nil))
                } else { cont.resume(returning: (nil, nil)) }
            }
            healthStore.execute(q)
        }
    }
    private func sleepDuration(from: Date) async -> (value: Int?, error: String?) {
        let type = HKCategoryType(.sleepAnalysis)
        let pred = HKQuery.predicateForSamples(withStart: from, end: Date(), options: .strictStartDate)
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
                // 多来源（Watch/iPhone）同一晚睡眠样本会重叠，先按开始时间排序并合并重叠区间再累加
                let intervals = asleep.map { ($0.startDate, $0.endDate) }.sorted { $0.0 < $1.0 }
                var secs: TimeInterval = 0
                var curStart = intervals[0].0
                var curEnd = intervals[0].1
                for (s, e) in intervals.dropFirst() {
                    if s <= curEnd { curEnd = max(curEnd, e) }
                    else { secs += curEnd.timeIntervalSince(curStart); curStart = s; curEnd = e }
                }
                secs += curEnd.timeIntervalSince(curStart)
                let minutes = secs / 60
                guard minutes.isFinite else { cont.resume(returning: (nil, nil)); return }
                let value = minutes >= Double(Int.max) ? Int.max
                    : (minutes <= Double(Int.min) ? Int.min : Int(minutes))
                cont.resume(returning: (value, nil))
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
    static let card = Palette.panel
    static let stroke = Palette.stroke
}

// MARK: 动效基础（全部尊重「减少动态效果」）

/// 轻量 spring：入场/生长用。减少动态效果时直接取终点（duration 0）。
private func lifeOSSpring(_ reduceMotion: Bool) -> Animation {
    reduceMotion ? .easeOut(duration: 0.01) : .spring(response: 0.55, dampingFraction: 0.82)
}

/// 页面/元素出现后才置 true，用于驱动一次性入场动画。
private struct LifeOSAppearedKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    /// 当前页签/元素是否已入场。页签首次激活后的下一帧置 true（减少动态效果时恒 true），
    /// 子视图据此只播放一次入场动画（不会因页签来回切换/滚动反复触发）。
    var lifeOSAppeared: Bool {
        get { self[LifeOSAppearedKey.self] }
        set { self[LifeOSAppearedKey.self] = newValue }
    }
}

/// 让自身在所在页签首次激活后（或减少动态效果时立即）进入“已入场”状态。
private struct LifeOSAppearModifier: ViewModifier {
    var active: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.superAppTabActive) private var superAppTabActive
    @State private var appeared = false
    func body(content: Content) -> some View {
        content
            .environment(\.lifeOSAppeared, (appeared || reduceMotion) && active && superAppTabActive)
            .onAppear { scheduleAppear() }
            .onChange(of: active) { _, now in
                if now { scheduleAppear() }
            }
            .onChange(of: superAppTabActive) { _, now in
                if now { scheduleAppear() }
            }
            .onChange(of: reduceMotion) { _, reduce in
                if reduce { appeared = true }
            }
    }

    private func scheduleAppear() {
        guard active, superAppTabActive, !reduceMotion, !appeared else { return }
        // 下一帧再切换，保证首次渲染从初始态过渡到终态
        DispatchQueue.main.async { appeared = true }
    }
}

extension View {
    /// 入场动画开关：`active` 变为 true（例如所在页签首次被选中）时播放一次。
    func lifeOSAppear(active: Bool = true) -> some View {
        modifier(LifeOSAppearModifier(active: active))
    }
}

/// 可动画数字文本：Double 参与 Animatable 插值，随动画从 0 滚动到目标值。
private struct RollingNumberText: View, Animatable {
    var value: Double
    var suffix: String
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    private var displayValue: Int {
        guard value.isFinite else { return 0 }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value.rounded())
    }
    var body: some View {
        Text("\(displayValue) \(suffix)")
            .monospacedDigit()
    }
}

/// 数字滚动：有真实数值时从 0 滚动到目标；nil 由调用方显示「暂无/未记录」，绝不滚动成 0。
private struct LifeOSRollingNumber: View {
    var target: Double?
    var suffix: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeOSAppeared) private var appeared
    @State private var shown: Double = 0
    @State private var entered = false

    var body: some View {
        if let target {
            RollingNumberText(value: shown, suffix: suffix)
                .onAppear {
                    if reduceMotion {
                        shown = target
                        entered = true
                    } else if appeared && !entered {
                        // 数据先到、页签后激活：同样从 0 滚到目标
                        entered = true
                        shown = 0
                        withAnimation(lifeOSSpring(reduceMotion)) { shown = target }
                    } else if entered {
                        // 目标变为 nil（显示「—」）后重新出现：同步到最新值，不沿用旧数字
                        shown = target
                    }
                }
                .onChange(of: appeared) { _, now in
                    guard now, !entered else { return }
                    entered = true
                    if reduceMotion {
                        shown = target
                    } else {
                        withAnimation(lifeOSSpring(reduceMotion)) { shown = target }
                    }
                }
                .onChange(of: target) { _, newValue in
                    if reduceMotion { shown = newValue }
                    else if appeared { withAnimation(lifeOSSpring(reduceMotion)) { shown = newValue } }
                    else if entered { shown = newValue }
                }
                .onChange(of: reduceMotion) { _, reduce in
                    if reduce { shown = target }
                }
        } else {
            Text("—").foregroundStyle(Palette.dim)
        }
    }
}

/// 可动画的环形进度：progress 参与 Animatable 插值。
private struct AnimatableRing: View, Animatable {
    var progress: Double
    var color: Color
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    var body: some View {
        Circle()
            .trim(from: 0, to: min(max(progress, 0), 1))
            .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
}

/// 玻璃拟态流光：只在卡片表面叠一层低透明度斜向高光带，仅动画位置/透明度，
/// 不动画化材质或大半径 blur。用 repeatForever 的 offset 动画由渲染层插值，
/// 不触发 SwiftUI body 重算。减少动态效果时不循环。
private struct GlassSheen: View {
    var cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeping = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.0), location: 0.0),
                        .init(color: .white.opacity(0.13), location: 0.42),
                        .init(color: .white.opacity(0.20), location: 0.50),
                        .init(color: .white.opacity(0.13), location: 0.58),
                        .init(color: .white.opacity(0.0), location: 1.0),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .rotationEffect(.degrees(18))
            .offset(x: reduceMotion ? 0 : (sweeping ? 300 : -300))
            .opacity(reduceMotion ? 0.35 : 1)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
            .onAppear { startIfNeeded() }
            .onChange(of: reduceMotion) { _, reduce in
                if reduce { sweeping = false } else { startIfNeeded() }
            }
    }

    private func startIfNeeded() {
        guard !reduceMotion, !sweeping else { return }
        withAnimation(.linear(duration: 3.2).repeatForever(autoreverses: false)) {
            sweeping = true
        }
    }
}

private struct LifeOSCardSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

/// 卡片容器修饰（2026-12-21 真机反馈修复）：原按压倾斜用
/// DragGesture(minimumDistance: 0) 挂在每张卡上，与 ScrollView 纵向
/// 滚动抢手势，三屏都很难滑动。已移除手势与倾斜，只保留静态卡面。
private struct LifeOSCardPressModifier: ViewModifier {
    var cornerRadius: CGFloat
    var enabled: Bool = true
    func body(content: Content) -> some View { content }
}

/// 一次性粒子爆发：待办完成时触发，Canvas 绘制 20 粒、约 0.8 秒自动清理。
/// 不使用 Timer：由 Animatable 进度驱动，结束后视图被移除。
private struct LifeOSBurst: View, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    private static let count = 20
    private static let seeds: [(angle: Double, speed: Double, hue: Double, size: Double)] = {
        var out: [(angle: Double, speed: Double, hue: Double, size: Double)] = []
        for i in 0..<count {
            let t = Double(i)
            out.append((angle: t / Double(count) * .pi * 2 + 0.17,
                        speed: 0.55 + Double((i * 37) % 11) / 18.0,
                        hue: (Double(i) * 0.137).truncatingRemainder(dividingBy: 1),
                        size: 3.5 + Double((i * 13) % 5) * 0.7))
        }
        return out
    }()

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * 0.42
            let p = min(max(progress, 0), 1)
            let travel = 1 - pow(1 - p, 2.2)
            let fade = max(0, 1 - p * p)
            for s in Self.seeds {
                let dist = radius * s.speed * travel
                let pt = CGPoint(x: center.x + CGFloat(cos(s.angle)) * dist,
                                 y: center.y + CGFloat(sin(s.angle)) * dist + CGFloat(p * p) * 14)
                let r = CGFloat(s.size * (1 - p * 0.6))
                let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                let color = Color(hue: s.hue, saturation: 0.55, brightness: 1.0).opacity(fade)
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}

struct LifeOSCard<Content: View>: View {
    /// 内容卡片默认带按压弹性/倾斜视差；内嵌按钮的卡片如不需要可传 false。
    var interactive: Bool = true
    var content: Content
    @Environment(\.lifeOSAppeared) private var appeared

    init(interactive: Bool = true, @ViewBuilder content: () -> Content) {
        self.interactive = interactive
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.ultraThinMaterial.opacity(0.55))
            .background(LifeOSStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(LifeOSStyle.stroke, lineWidth: 1))
            .overlay {
                // 流光只裁在卡片内，不遮挡文字；隐藏页签移除流光层，避免持续离屏混合
                if appeared {
                    GlassSheen(cornerRadius: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .opacity(0.6)
                }
            }
            .modifier(LifeOSCardPressModifier(cornerRadius: 22, enabled: interactive))
            .compositingGroup()
    }
}

struct LifeOSRing: View {
    var progress: Double?
    var color: Color
    var icon: String
    var delay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeOSAppeared) private var appeared
    @State private var shown: Double = 0
    @State private var entered = false

    private var target: Double? { progress.map { min(max($0, 0), 1) } }

    var body: some View {
        ZStack {
            Circle().stroke(Palette.stroke, lineWidth: 9)
            if let p = target {
                AnimatableRing(progress: shown, color: color)
                    .onAppear {
                        if reduceMotion {
                            shown = p; entered = true
                        } else if appeared && !entered {
                            entered = true
                            withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(delay)) { shown = p }
                        } else if entered {
                            shown = p
                        }
                    }
                    .onChange(of: appeared) { _, now in
                        guard now, !entered else { return }
                        entered = true
                        if reduceMotion { shown = p }
                        else {
                            withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(delay)) { shown = p }
                        }
                    }
                    .onChange(of: p) { _, newP in
                        if reduceMotion { shown = newP }
                        else if appeared { withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) { shown = newP } }
                        else if entered { shown = newP }
                    }
                    .onChange(of: reduceMotion) { _, reduce in
                        if reduce { shown = p }
                    }
            }
            Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Palette.text)
        }
        .frame(width: 86, height: 86)
    }
}

/// 周柱状图柱子：从 0 生长到目标高度，按日错峰。减少动态效果直接展示终态。
private struct GrowingBar: View {
    var target: CGFloat
    var color: Color
    var delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeOSAppeared) private var appeared
    @State private var height: CGFloat = 0
    @State private var entered = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(color)
            .frame(width: 22, height: reduceMotion ? target : max(height, 0))
            .onAppear {
                if reduceMotion {
                    height = target; entered = true
                } else if appeared && !entered {
                    entered = true
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.82).delay(delay)) { height = target }
                }
            }
            .onChange(of: appeared) { _, now in
                guard now, !entered else { return }
                entered = true
                if reduceMotion { height = target }
                else { withAnimation(.spring(response: 0.6, dampingFraction: 0.82).delay(delay)) { height = target } }
            }
            .onChange(of: target) { _, newTarget in
                if reduceMotion { height = newTarget }
                else if appeared { withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { height = newTarget } }
                else if entered { height = newTarget }
            }
            .onChange(of: reduceMotion) { _, reduce in
                if reduce { height = target }
            }
    }
}

struct LifeOSEmpty: View {
    var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray").foregroundStyle(Palette.dim)
            Text(text).font(.footnote).foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}

// MARK: 背景（蓝紫渐变缓慢流动）

/// 全屏铺底的蓝紫渐变。流动只靠两层渐变叠层的 offset 动画（轻量 transform），
/// 不重建大模糊、不触发整页重算；减少动态效果时静止。
private struct LifeOSFlowingBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeOSAppeared) private var appeared
    @State private var drift = false

    var body: some View {
        ZStack {
            LifeOSStyle.bg
            LinearGradient(colors: [Color(red: 0.25, green: 0.20, blue: 0.65).opacity(0.55),
                                    Color.clear,
                                    Color(red: 0.20, green: 0.45, blue: 0.80).opacity(0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .offset(x: reduceMotion ? 0 : (drift ? 60 : -60), y: reduceMotion ? 0 : (drift ? 40 : -40))
                .scaleEffect(1.35)
            LinearGradient(colors: [Color(red: 0.55, green: 0.35, blue: 0.85).opacity(0.35),
                                    Color.clear,
                                    Color(red: 0.25, green: 0.30, blue: 0.70).opacity(0.35)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
                .offset(x: reduceMotion ? 0 : (drift ? -50 : 50), y: reduceMotion ? 0 : (drift ? -30 : 30))
                .scaleEffect(1.35)
        }
        .ignoresSafeArea()
        .onAppear { if appeared { startIfNeeded() } }
        .onChange(of: reduceMotion) { _, reduce in
            if reduce { drift = false } else if appeared { startIfNeeded() }
        }
        .onChange(of: appeared) { _, now in
            if now { startIfNeeded() } else { withAnimation(nil) { drift = false } }
        }
    }

    private func startIfNeeded() {
        guard !reduceMotion, !drift else { return }
        withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
            drift = true
        }
    }
}

private struct LifeOSScreen<Content: View>: View {
    var title: String
    var icon: String
    @ViewBuilder var content: Content
    var body: some View {
        // 单层滚动：外层模块 ScrollView 负责滚动，此处不再嵌套同向 ScrollView
        // （嵌套曾导致健康/生活屏滑不动、内容横向溢出，2026-12-21 真机反馈）。
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.title3.bold())
                Text(title).font(.title.bold())
                Spacer()
            }
            .foregroundStyle(Palette.text)
            .padding(.top, 8)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 首页

struct LifeOSHomeView: View {
    @ObservedObject var store: LifeOSStore
    @State private var newTodo = ""
    @AppStorage("lifeos.goal.studyMinutes") private var studyGoalMinutes = 120
    @AppStorage("lifeos.goal.steps") private var stepsGoal = 6000
    @AppStorage("lifeos.goal.dietKcal") private var dietGoalKcal = 1400

    private var dateText: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: Date())
    }
    private var studyGoalText: String {
        studyGoalMinutes % 60 == 0 ? "\(studyGoalMinutes / 60)h" : "\(studyGoalMinutes) 分钟"
    }
    private var stepsGoalText: String {
        stepsGoal >= 1000 && stepsGoal % 1000 == 0 ? "\(stepsGoal / 1000)k" : stepsGoal.formatted()
    }
    private var studyMinutes: Double? {
        guard let a = store.summary?.anki, a.ok == true else { return nil }
        return a.todayMinutes
    }
    var body: some View {
        // 单层滚动：外层负责滚动，不再嵌套（见 LifeOSScreen 说明）。
        VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("LifeOS").font(.largeTitle.bold()).foregroundStyle(Palette.text)
                        Text("Better You, Every Day").font(.subheadline).foregroundStyle(Palette.dim)
                    }
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(dateText).font(.headline).foregroundStyle(Palette.text)
                            Text("持续学习，健康生活 💜").font(.subheadline).foregroundStyle(Palette.dim)
                        }
                    }
                    if let err = store.loadError, !err.isEmpty {
                        LifeOSCard { LifeOSEmpty(text: err) }
                    }
                    LifeOSCard {
                        HStack(alignment: .top) {
                            ringColumn(icon: "book.fill", color: .cyan,
                                       progress: studyMinutes.map { $0 / Double(max(studyGoalMinutes, 1)) },
                                       title: "今日学习",
                                       number: studyMinutes,
                                       suffix: "分钟",
                                       fallback: "暂无",
                                       delay: 0.0,
                                       sub: "目标 \(studyGoalText)")
                            Spacer()
                            ringColumn(icon: "figure.run", color: .teal,
                                       progress: store.steps.map { Double($0) / Double(max(stepsGoal, 1)) },
                                       title: "运动",
                                       number: store.steps.map { Double($0) },
                                       suffix: "步",
                                       fallback: store.healthLoading ? "读取中" : "暂无",
                                       delay: 0.12,
                                       sub: "目标 \(stepsGoalText)")
                            Spacer()
                            ringColumn(icon: "fork.knife", color: .green,
                                       progress: store.dietRecorded ? Double(store.dietKcal) / Double(max(dietGoalKcal, 1)) : nil,
                                       title: "饮食热量",
                                       number: store.dietRecorded ? Double(store.dietKcal) : nil,
                                       suffix: "kcal",
                                       fallback: "未记录",
                                       delay: 0.24,
                                       sub: "目标 \(dietGoalKcal.formatted())")
                        }
                    }
                    LifeOSCard(interactive: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("今日待办 · \(store.todos.count)").font(.title3.weight(.bold)).foregroundStyle(Palette.text)
                            if store.todos.isEmpty {
                                LifeOSEmpty(text: "还没有待办，在下面加一条")
                            }
                            ForEach(Array(store.todos.enumerated()), id: \.element.id) { index, todo in
                                LifeOSTodoRow(todo: todo,
                                              onToggle: { store.toggleTodo(todo) },
                                              onDelete: { store.deleteTodo(todo) })
                                    .appearAnimation(delay: min(Double(index) * 0.05, 0.3))
                            }
                            HStack(spacing: 12) {
                                LuxuryTextField("新待办", text: $newTodo)
                                Button("添加") { store.addTodo(newTodo); newTodo = "" }
                                    .buttonStyle(LuxuryButtonStyle())
                            }
                        }
                    }
                    if let news = store.summary?.news {
                        if news.ok == true, let pushes = news.todayPushes, !pushes.isEmpty {
                            LifeOSCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("今日大事").font(.title3.weight(.bold)).foregroundStyle(Palette.text)
                                    ForEach(Array(pushes.enumerated()), id: \.element.id) { index, p in
                                        Text("• \(p.title)").font(.subheadline).foregroundStyle(Palette.dim)
                                            .appearAnimation(delay: min(Double(index) * 0.05, 0.3))
                                    }
                                }
                            }
                        } else if news.ok == true {
                            LifeOSCard { LifeOSEmpty(text: "今日暂无新闻推送") }
                        } else {
                            LifeOSCard { LifeOSEmpty(text: news.error.flatMap { $0.isEmpty ? nil : $0 } ?? "新闻雷达暂不可用") }
                        }
                    }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func ringColumn(icon: String, color: Color, progress: Double?,
                            title: String, number: Double?, suffix: String,
                            fallback: String, delay: Double, sub: String) -> some View {
        VStack(spacing: 6) {
            LifeOSRing(progress: progress, color: color, icon: icon, delay: delay)
            Text(title).font(.caption).foregroundStyle(Palette.dim)
            if number != nil {
                LifeOSRollingNumber(target: number, suffix: suffix)
                    .font(.headline).foregroundStyle(Palette.text)
                    .lineLimit(1).minimumScaleFactor(0.65)
            } else {
                Text(fallback).font(.headline).foregroundStyle(Palette.text)
            }
            Text(sub).font(.caption2).foregroundStyle(Palette.dim)
        }
        .frame(width: 96)
    }
}

/// 待办行：勾选从未完成 -> 已完成时触发一次性粒子爆发（约 0.8 秒后自动清理）。
private struct LifeOSTodoRow: View {
    var todo: LifeOSTodo
    var onToggle: () -> Bool
    var onDelete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = false
    @State private var burstProgress: Double = 0
    @State private var confirmDelete = false

    var body: some View {
        HStack {
            Button {
                if onToggle() && !reduceMotion { fireBurst() }
            } label: {
                Image(systemName: todo.done ? "checkmark.square.fill" : "square")
                    .foregroundStyle(todo.done ? .green : Palette.text)
            }
            .accessibilityLabel(todo.done ? "标记为未完成" : "标记为已完成")
            Text(todo.title)
                .foregroundStyle(Palette.text)
                .strikethrough(todo.done, color: Palette.dim)
            Spacer()
            Button { confirmDelete = true } label: {
                Image(systemName: "trash").foregroundStyle(Palette.dim)
            }
            .accessibilityLabel("删除待办")
            .confirmationDialog("删除这条待办？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) { onDelete() }
                Button("取消", role: .cancel) {}
            }
        }
        .background(alignment: .leading) {
            if burst {
                LifeOSBurst(progress: burstProgress)
                    .frame(width: 120, height: 56)
                    .offset(x: -4)
            }
        }
    }

    private func fireBurst() {
        // 单次触发：先归零再动画到 1，动画完成后移除视图；不驻留计时器
        burstProgress = 0
        burst = true
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.8)) {
                burstProgress = 1
            } completion: {
                burst = false
            }
        }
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
                        Text("今日学习时长").font(.subheadline).foregroundStyle(Palette.dim)
                        Text(a.todayMinutes.map { String(format: "%.0f 分钟", $0) } ?? "暂无")
                            .font(.system(size: 40, weight: .bold)).foregroundStyle(Palette.text)
                        Text(a.todayReviews.map { "今日复习 \($0) 张" } ?? "今日复习：暂无")
                            .font(.footnote).foregroundStyle(Palette.dim)
                        if let week = a.week, !week.isEmpty {
                            weekChart(week)
                        } else {
                            LifeOSEmpty(text: "暂无一周学习数据")
                        }
                        if let age = a.ageS {
                            Text("Anki 导出 \(age) 秒前更新" + (a.source.flatMap { $0.isEmpty ? nil : " · \($0)" } ?? ""))
                                .font(.caption2).foregroundStyle(Palette.dim)
                        }
                    }
                }
                LifeOSCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Anki 牌组状态").font(.headline).foregroundStyle(Palette.text)
                        row("待复习", a.dueReview.map { "\($0) 张" } ?? "暂无")
                        row("学习中", a.learning.map { "\($0) 张" } ?? "暂无")
                        row("新卡", a.newCards.map { "\($0) 张" } ?? "暂无")
                        row("总卡片", a.cardsTotal.map { "\($0) 张" } ?? "暂无")
                    }
                }
                HStack(spacing: 16) {
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("总学习时长").font(.caption).foregroundStyle(Palette.dim)
                            Text(a.totalHours.map { String(format: "%.1f h", $0) } ?? "暂无")
                                .font(.title2.bold()).foregroundStyle(Palette.text)
                        }
                    }
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("连续学习").font(.caption).foregroundStyle(Palette.dim)
                            Text(a.streakDays.map { "\($0) 天" } ?? "暂无")
                                .font(.title2.bold()).foregroundStyle(Palette.text)
                        }
                    }
                }
            } else {
                LifeOSCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("今日学习时长").font(.subheadline).foregroundStyle(Palette.dim)
                        Text("暂无").font(.system(size: 40, weight: .bold)).foregroundStyle(Palette.text)
                        LifeOSEmpty(text: (store.summary?.anki?.error).flatMap { $0.isEmpty ? nil : $0 } ?? (store.loadError).flatMap { $0.isEmpty ? nil : $0 } ?? (store.summary == nil ? "学习数据加载中…" : "该模块暂无数据"))
                    }
                }
            }
            deepTutorCard
        }
    }
    private func weekChart(_ week: [LifeOSSummary.WeekDay]) -> some View {
        let maxMin = max(week.compactMap { $0.minutes }.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(Array(week.indices), id: \.self) { index in
                let d = week[index]
                let mins = d.minutes
                VStack(spacing: 4) {
                    Text(mins.map { String(format: "%.0f", $0) } ?? "—")
                        .font(.system(size: 9)).foregroundStyle(Palette.dim)
                    if let m = mins {
                        // 真实数据：从 0 生长到目标高度，按日错峰；减少动态效果直接到终态
                        GrowingBar(target: CGFloat(max(6, min(90, m / maxMin * 90))),
                                   color: d.date == week.last?.date ? Color.cyan : Palette.dim.opacity(0.55),
                                   delay: Double(index) * 0.06)
                    } else {
                        // nil 不画成 0 分钟柱子，用低透明度占位表示「暂无」，不参与生长
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Palette.dim.opacity(0.18))
                            .frame(width: 22, height: 6)
                    }
                    Text(d.date).font(.caption2).foregroundStyle(Palette.dim)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
    private var deepTutorCard: some View {
        LifeOSCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("DeepTutor").font(.headline).foregroundStyle(Palette.text)
                if let dt = store.summary?.deeptutor {
                    if dt.ok == true {
                        row("状态", dt.status.flatMap { $0.isEmpty ? nil : $0 } ?? "状态未知")
                    } else {
                        LifeOSEmpty(text: "DeepTutor 不可用：" + (dt.error.flatMap { $0.isEmpty ? nil : $0 } ?? dt.status.flatMap { $0.isEmpty ? nil : $0 } ?? "未知原因"))
                    }
                } else {
                    LifeOSEmpty(text: (store.loadError).flatMap { $0.isEmpty ? nil : $0 } ?? (store.summary == nil ? "DeepTutor 状态加载中…" : "该模块暂无数据"))
                }
            }
        }
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(Palette.dim)
            Spacer()
            Text(v).fontWeight(.semibold).foregroundStyle(Palette.text)
        }
    }
}

// MARK: 健康

struct LifeOSHealthView: View {
    @ObservedObject var store: LifeOSStore
    @AppStorage("lifeos.goal.dietKcal") private var dietGoalKcal = 1400
    var body: some View {
        LifeOSScreen(title: "健康", icon: "heart.fill") {
            HStack(spacing: 12) {
                metric(icon: "flame.fill", color: .orange, title: "活动消耗",
                       value: store.activeKcal.map { "\($0) kcal" } ?? (store.healthLoading ? "读取中" : nil))
                metric(icon: "shoeprints.fill", color: .cyan, title: "步数",
                       value: store.steps.map { "\($0)" } ?? (store.healthLoading ? "读取中" : nil))
                metric(icon: "moon.fill", color: .indigo, title: "睡眠",
                       value: (store.manualSleepMinutes ?? store.sleepMinutes).map { "\($0 / 60)h \($0 % 60)min" } ?? (store.healthLoading ? "读取中" : nil))
            }
            if let note = store.healthNote, !note.isEmpty {
                LifeOSCard { LifeOSEmpty(text: note) }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("近 7 日步数趋势").font(.headline).foregroundStyle(Palette.text)
                    if let trendNote = store.trendNote, !trendNote.isEmpty {
                        LifeOSEmpty(text: trendNote)
                    }
                    if !store.weekSteps.isEmpty && store.weekSteps.contains(where: { $0.value != nil }) {
                        LifeOSStepTrend(points: store.weekSteps)
                    } else if (store.trendNote ?? "").isEmpty {
                        LifeOSEmpty(text: "暂无近 7 日步数数据")
                    }
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("今日饮食").font(.headline).foregroundStyle(Palette.text)
                    Text(store.dietRecorded ? "\(store.dietKcal) kcal" : "未记录")
                        .font(.title.bold()).foregroundStyle(Palette.text)
                    if store.dietRecorded {
                        ProgressView(value: min(Double(store.dietKcal) / Double(max(dietGoalKcal, 1)), 1))
                            .tint(.green)
                    }
                    Text("目标 \(dietGoalKcal.formatted()) kcal（生活页手动记录）")
                        .font(.caption).foregroundStyle(Palette.dim)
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
                Text(title).font(.caption).foregroundStyle(Palette.dim)
                Text(value ?? "暂无").font(.headline).foregroundStyle(Palette.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// 近 7 日步数趋势线：Path + trim 描边生长，附数据点与日期。
/// 缺失日（nil）保持缺口、不插值、不补 0；全部无数据时由调用方显示空状态。
private struct LifeOSStepTrend: View {
    var points: [LifeOSDailyMetric]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeOSAppeared) private var appeared
    @State private var progress: CGFloat = 0
    @State private var entered = false

    private var values: [Int] { points.compactMap { $0.value } }
    private var maxValue: Int { max(values.max() ?? 0, 1) }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d"
        return f
    }()

    private func position(index: Int, value: Int, size: CGSize) -> CGPoint {
        // 与下方等宽日期标签居中对齐：首末点各内缩半个单元格
        let cell = size.width / CGFloat(max(points.count, 1))
        let n = max(points.count - 1, 1)
        let x = cell / 2 + (size.width - cell) * CGFloat(index) / CGFloat(n)
        let y = 3 + (size.height - 3) * (1 - CGFloat(value) / CGFloat(maxValue))
        return CGPoint(x: x, y: y)
    }

    /// 按连续有数据的片段生成路径（遇到 nil 断开，不跨缺口连线）
    private func path(in size: CGSize) -> Path {
        var path = Path()
        var segment: [CGPoint] = []
        func flush() {
            guard !segment.isEmpty else { return }
            if segment.count == 1 {
                // 孤立点：极短线段，仍可被 trim 描出点
                path.move(to: segment[0])
                path.addLine(to: CGPoint(x: segment[0].x + 0.5, y: segment[0].y))
            } else {
                path.move(to: segment[0])
                for p in segment.dropFirst() { path.addLine(to: p) }
            }
            segment.removeAll()
        }
        for (i, p) in points.enumerated() {
            if let v = p.value { segment.append(position(index: i, value: v, size: size)) }
            else { flush() }
        }
        flush()
        return path
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let size = geo.size
                let line = path(in: size)
                ZStack(alignment: .topLeading) {
                    // 基线
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: size.height))
                        p.addLine(to: CGPoint(x: size.width, y: size.height))
                    }
                    .stroke(Palette.stroke, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    line
                        .trim(from: 0, to: reduceMotion ? 1 : progress)
                        .stroke(LinearGradient(colors: [.cyan, .teal], startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                    ForEach(Array(points.indices), id: \.self) { i in
                        let p = points[i]
                        if let v = p.value {
                            let pt = position(index: i, value: v, size: size)
                            Circle()
                                .fill(Palette.text)
                                .frame(width: 6, height: 6)
                                .position(pt)
                                .opacity(reduceMotion ? 1 : Double(min(max(progress * 2 - 0.5, 0), 1)))
                        }
                    }
                }
            }
            .frame(height: 96)

            HStack {
                ForEach(points) { p in
                    VStack(spacing: 2) {
                        Text(p.value.map { "\($0)" } ?? "—")
                            .font(.system(size: 9)).foregroundStyle(Palette.dim)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(Self.dayFormatter.string(from: p.date))
                            .font(.system(size: 8)).foregroundStyle(Palette.dim)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("数据来自 HealthKit 步数；— 表示当天无数据（未补 0）")
                .font(.caption2).foregroundStyle(Palette.dim)
        }
        .onAppear {
            if reduceMotion {
                progress = 1; entered = true
            } else if appeared && !entered {
                entered = true
                withAnimation(.easeOut(duration: 0.9)) { progress = 1 }
            }
        }
        .onChange(of: appeared) { _, now in
            guard now, !entered else { return }
            entered = true
            if reduceMotion { progress = 1 }
            else { withAnimation(.easeOut(duration: 0.9)) { progress = 1 } }
        }
        .onChange(of: points) { _, _ in
            // 新数据到达：重新描边（减少动态效果时直接终态）
            if reduceMotion { progress = 1 }
            else {
                progress = 0
                withAnimation(.easeOut(duration: 0.9)) { progress = 1 }
            }
        }
        .onChange(of: reduceMotion) { _, reduce in
            if reduce { progress = 1 }
        }
    }
}

// MARK: 生活

struct LifeOSLifeView: View {
    @ObservedObject var store: LifeOSStore
    @AppStorage("lifeos.goal.waterML") private var waterGoalML = 1500
    @AppStorage("lifeos.goal.dietKcal") private var dietGoalKcal = 1400
    @AppStorage("lifeos.goal.sleepMinutes") private var sleepGoalMinutes = 450
    private var sleepGoalText: String {
        sleepGoalMinutes % 60 == 0 ? "\(sleepGoalMinutes / 60)h" : String(format: "%.1fh", Double(sleepGoalMinutes) / 60)
    }
    private var sleepText: String {
        guard let m = store.manualSleepMinutes ?? store.sleepMinutes else {
            return store.healthLoading ? "读取中" : "暂无"
        }
        return "\(m / 60)h \(m % 60)min"
    }
    private var sleepSource: String {
        if store.manualSleepMinutes != nil { return "手动记录" }
        if store.sleepMinutes != nil { return "HealthKit" }
        return store.healthLoading ? "读取中" : "未记录"
    }
    var body: some View {
        LifeOSScreen(title: "生活", icon: "square.grid.2x2.fill") {
            HStack(spacing: 12) {
                LifeOSCard {
                    VStack(spacing: 6) {
                        Image(systemName: "cup.and.saucer.fill").foregroundStyle(.cyan).font(.title3)
                        Text("喝水").font(.caption).foregroundStyle(Palette.dim)
                        Text(store.waterRecorded ? "\(store.waterML) ml" : "未记录").font(.headline).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.7)
                        Text("目标 \(waterGoalML.formatted())").font(.caption2).foregroundStyle(Palette.dim)
                        HStack {
                            Button { store.addWater(250) } label: { Text("+250").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
                            Button { store.addWater(-250) } label: { Text("-250").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
                        }.font(.caption2).buttonStyle(.bordered).controlSize(.small)
                    }.frame(maxWidth: .infinity)
                }
                LifeOSCard {
                    VStack(spacing: 6) {
                        Image(systemName: "carrot.fill").foregroundStyle(.orange).font(.title3)
                        Text("饮食").font(.caption).foregroundStyle(Palette.dim)
                        Text(store.dietRecorded ? "\(store.dietKcal) kcal" : "未记录").font(.headline).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.7)
                        Text("目标 \(dietGoalKcal.formatted())").font(.caption2).foregroundStyle(Palette.dim)
                        HStack {
                            Button { store.addDiet(100) } label: { Text("+100").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
                            Button { store.addDiet(-100) } label: { Text("-100").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
                        }.font(.caption2).buttonStyle(.bordered).controlSize(.small)
                    }.frame(maxWidth: .infinity)
                }
                LifeOSCard {
                    VStack(spacing: 6) {
                        Image(systemName: "bed.double.fill").foregroundStyle(.indigo).font(.title3)
                        Text("睡眠").font(.caption).foregroundStyle(Palette.dim)
                        Text(sleepText).font(.headline).foregroundStyle(Palette.text)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("目标 \(sleepGoalText) · \(sleepSource)")
                            .font(.caption2).foregroundStyle(Palette.dim)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        HStack {
                            Button { store.adjustSleep(30) } label: { Text("+30").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
                            Button { store.adjustSleep(-30) } label: { Text("-30").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
                        }.font(.caption2).buttonStyle(.bordered).controlSize(.small)
                    }.frame(maxWidth: .infinity)
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("本周学习").font(.headline).foregroundStyle(Palette.text)
                    if let a = store.summary?.anki, a.ok == true, let week = a.week, !week.isEmpty {
                        let minsList = week.compactMap { $0.minutes }
                        let reviewsList = week.compactMap { $0.reviews }
                        if minsList.isEmpty && reviewsList.isEmpty {
                            LifeOSEmpty(text: "本周学习数据字段缺失（暂无）")
                        } else {
                            // 任一天缺字段则本周合计未知，显示「—」，不把缺失当成 0
                            let minsComplete = week.allSatisfy { $0.minutes != nil }
                            let reviewsComplete = week.allSatisfy { $0.reviews != nil }
                            let minsText = minsComplete ? String(format: "%.0f", minsList.reduce(0, +)) : "—"
                            let reviewsText = reviewsComplete ? "\(reviewsList.reduce(0, +))" : "—"
                            Text("学习 \(minsText) 分钟 · 复习 \(reviewsText) 张")
                                .foregroundStyle(Palette.dim)
                        }
                    } else {
                        LifeOSEmpty(text: (store.summary?.anki?.error).flatMap { $0.isEmpty ? nil : $0 } ?? (store.loadError).flatMap { $0.isEmpty ? nil : $0 } ?? (store.summary == nil ? "学习数据加载中…" : "暂无本周学习数据"))
                    }
                }
            }
            LifeOSCard {
                HStack(spacing: 10) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                    Text("睡前一小时远离屏幕，帮助提升睡眠质量～")
                        .foregroundStyle(Palette.dim)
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
                    Image(systemName: "cat.fill").font(.title).foregroundStyle(Palette.text)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("妈妈").font(.headline).foregroundStyle(Palette.text)
                        Text("持续成长的学习者 ✨").font(.caption).foregroundStyle(Palette.dim)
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
                    menuButton(.settings, icon: "gearshape.fill", title: "更多设置", sub: "服务器配置在 AllTime 设置页")
                }
            }
            Text("更好的你，正在路上 ✨")
                .font(.footnote).foregroundStyle(Palette.dim)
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
                    Text("积分预算").font(.headline).foregroundStyle(Palette.text)
                    HStack {
                        Text("今日已用").foregroundStyle(Palette.dim)
                        Spacer()
                        Text(p.todayUsed.map { used in
                            p.teamBudget.map { String(format: "%.2f / %d 分", used, $0) }
                                ?? String(format: "%.2f 分", used)
                        } ?? (p.teamBudget.map { "暂无 / \($0) 分" } ?? "暂无"))
                            .fontWeight(.semibold).foregroundStyle(Palette.text)
                    }
                    if let used = p.todayUsed, let budget = p.teamBudget {
                        ProgressView(value: min(used / Double(max(budget, 1)), 1))
                            .tint(.cyan)
                    }
                    HStack {
                        Text("宝宝额度").foregroundStyle(Palette.dim)
                        Spacer()
                        Text(p.babyUsed.map { used in
                            p.babyBudget.map { String(format: "%.2f / %d 分", used, $0) }
                                ?? String(format: "%.2f 分", used)
                        } ?? (p.babyBudget.map { "未单独记账 / \($0) 分" } ?? "未单独记账"))
                            .foregroundStyle(Palette.text)
                    }
                    if let bal = p.balance {
                        HStack {
                            Text("wb2api 余额").foregroundStyle(Palette.dim)
                            Spacer()
                            Text(String(format: "%.2f 分（快照）", bal)).foregroundStyle(Palette.text)
                        }
                    } else {
                        HStack {
                            Text("wb2api 余额").foregroundStyle(Palette.dim)
                            Spacer()
                            Text(p.balanceError.flatMap { $0.isEmpty ? nil : "暂无（\($0)）" } ?? "暂无").foregroundStyle(Palette.text)
                        }
                    }
                    if let note = p.note, !note.isEmpty {
                        Text(note).font(.caption).foregroundStyle(Palette.dim)
                    }
                    if let bn = p.babyNote, !bn.isEmpty {
                        Text(bn).font(.caption2).foregroundStyle(Palette.dim)
                    }
                }
            }
        } else {
            LifeOSCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("积分预算").font(.headline).foregroundStyle(Palette.text)
                    Text("今日已用：暂无").foregroundStyle(Palette.text)
                    Text(store.summary == nil ? "宝宝额度：加载中…" : "宝宝额度：暂无").foregroundStyle(Palette.text)
                    LifeOSEmpty(text: (store.summary?.points?.error).flatMap { $0.isEmpty ? nil : $0 } ?? (store.loadError).flatMap { $0.isEmpty ? nil : $0 } ?? (store.summary == nil ? "积分数据加载中…" : "该模块暂无数据"))
                }
            }
        }
    }

    private func menuButton(_ which: LifeOSMeSheet, icon: String, title: String, sub: String) -> some View {
        Button { sheet = which } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(.cyan).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Palette.text)
                    Text(sub).font(.caption).foregroundStyle(Palette.dim)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.dim)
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
    @AppStorage("lifeos.goal.studyMinutes") private var studyGoalMinutes = 120
    @AppStorage("lifeos.goal.steps") private var stepsGoal = 6000
    @AppStorage("lifeos.goal.dietKcal") private var dietGoalKcal = 1400
    @AppStorage("lifeos.goal.waterML") private var waterGoalML = 1500
    @AppStorage("lifeos.goal.sleepMinutes") private var sleepGoalMinutes = 450
    private var sleepGoalText: String {
        sleepGoalMinutes % 60 == 0 ? "\(sleepGoalMinutes / 60)h" : String(format: "%.1fh", Double(sleepGoalMinutes) / 60)
    }
    var body: some View {
        NavigationStack {
            List {
                switch which {
                case .goals:
                    Section("目标设置") {
                        Stepper("今日学习：\(studyGoalMinutes) 分钟", value: $studyGoalMinutes, in: 15...600, step: 15)
                        Stepper("步数：\(stepsGoal.formatted()) 步", value: $stepsGoal, in: 1000...30000, step: 500)
                        Stepper("饮食热量：\(dietGoalKcal.formatted()) kcal", value: $dietGoalKcal, in: 800...4000, step: 50)
                        Stepper("喝水：\(waterGoalML.formatted()) ml", value: $waterGoalML, in: 500...5000, step: 100)
                        Stepper("睡眠：\(sleepGoalText)", value: $sleepGoalMinutes, in: 240...720, step: 30)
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
                        Text("修改地址与 token 请到 AllTime 设置页。")
                    }
                }
            }
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
