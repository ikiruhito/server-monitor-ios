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
        var stale: Bool?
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
            case ok, error, note, balance, stale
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
    @Published var localTodosError: String? = nil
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

    private(set) var loadedDay: String = ""
    private var healthDay: String = ""
    private var healthRefreshPending = false
    private var notificationObservers: [NSObjectProtocol] = []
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
        notificationObservers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshDayIfNeeded()
                await self.refreshHealth()
            }
        })
        notificationObservers.append(center.addObserver(forName: Notification.Name("UIApplicationDidBecomeActiveNotification"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshDayIfNeeded()
                await self.refreshHealth()
            }
        })
    }

    deinit {
        for token in notificationObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func refreshDayIfNeeded() {
        guard loadedDay != todayKey else { return }
        loadLocal()
        if healthDay != todayKey {
            steps = nil
            activeKcal = nil
            sleepMinutes = nil
            weekSteps = []
            healthNote = nil
            trendNote = nil
        }
    }

    // ---- 本地记录（待办/喝水/饮食/睡眠，按天存 UserDefaults）----
    private func allStoredTodos() -> [LifeOSTodo]? {
        let d = UserDefaults.standard
        guard d.object(forKey: "lifeos.todos") != nil else { return [] }
        guard let data = d.data(forKey: "lifeos.todos") else { return nil }
        return try? JSONDecoder().decode([LifeOSTodo].self, from: data)
    }
    private func loadLocal() {
        let d = UserDefaults.standard
        let day = todayKey
        loadedDay = day
        let storedTodos = allStoredTodos()
        todos = (storedTodos ?? []).filter { $0.day == day }
        localTodosError = storedTodos == nil ? "本地计划读取失败，请稍后重试" : nil
        let waterKey = "lifeos.water.\(day)"
        let dietKey = "lifeos.diet.\(day)"
        let waterValue = d.object(forKey: waterKey) as? Int
        let dietValue = d.object(forKey: dietKey) as? Int
        waterRecorded = waterValue != nil
        dietRecorded = dietValue != nil
        waterML = waterValue ?? 0
        dietKcal = dietValue ?? 0
        manualSleepMinutes = d.object(forKey: "lifeos.sleep.\(day)") as? Int
    }
    @discardableResult
    private func saveLocal() -> Bool {
        // 以内存状态所属的 loadedDay 落盘，避免跨日瞬间丢弃刚完成的勾选/记录
        let day = loadedDay
        guard !day.isEmpty else {
            loadLocal()
            return false
        }
        let d = UserDefaults.standard
        // 保留其它日期的待办，只替换今天的部分，实现按天持久化
        let hasExisting = d.object(forKey: "lifeos.todos") != nil
        let existing = d.data(forKey: "lifeos.todos")
        let stored: [LifeOSTodo]?
        if let existing = existing {
            stored = try? JSONDecoder().decode([LifeOSTodo].self, from: existing)
        } else if hasExisting {
            stored = nil
        } else {
            stored = []
        }
        let others = (stored ?? []).filter { $0.day != day }
        var todoSaved = true
        if !hasExisting || stored != nil,
           let data = try? JSONEncoder().encode(others + todos) {
            d.set(data, forKey: "lifeos.todos")
            localTodosError = nil
        } else {
            todoSaved = false
            let reloaded = allStoredTodos()
            todos = (reloaded ?? []).filter { $0.day == day }
            localTodosError = reloaded == nil ? "本地计划读取失败，请稍后重试" : "本地计划保存失败，请稍后重试"
        }
        if waterRecorded { d.set(waterML, forKey: "lifeos.water.\(day)") }
        if dietRecorded { d.set(dietKcal, forKey: "lifeos.diet.\(day)") }
        d.set(manualSleepMinutes, forKey: "lifeos.sleep.\(day)")
        return todoSaved
    }
    @discardableResult
    func addTodo(_ title: String) -> Bool {
        refreshDayIfNeeded()
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        todos.append(LifeOSTodo(title: t, day: loadedDay))
        return saveLocal()
    }
    @discardableResult
    func toggleTodo(_ todo: LifeOSTodo) -> Bool {
        refreshDayIfNeeded()
        if let i = todos.firstIndex(where: { $0.id == todo.id }) {
            let newDone = !todos[i].done
            todos[i].done = newDone
            if saveLocal() { return newDone }
            return todos.first(where: { $0.id == todo.id })?.done ?? todo.done
        }
        return false
    }
    @discardableResult
    func deleteTodo(_ todo: LifeOSTodo) -> Bool {
        refreshDayIfNeeded()
        todos.removeAll { $0.id == todo.id }
        return saveLocal()
    }
    @discardableResult
    func restoreTodo(_ todo: LifeOSTodo) -> Bool {
        refreshDayIfNeeded()
        guard todo.day == loadedDay else { return false }
        guard !todos.contains(where: { $0.id == todo.id }) else { return true }
        var item = todo
        item.day = loadedDay
        todos.append(item)
        return saveLocal()
    }
    func addWater(_ ml: Int) {
        refreshDayIfNeeded()
        guard waterRecorded || ml >= 0 else { return }
        waterRecorded = true; waterML = max(0, waterML + ml); saveLocal()
    }
    func addDiet(_ kcal: Int) {
        refreshDayIfNeeded()
        guard dietRecorded || kcal >= 0 else { return }
        dietRecorded = true; dietKcal = max(0, dietKcal + kcal); saveLocal()
    }
    /// 手动调整睡眠（分钟）。未手动记录时以 HealthKit 今日睡眠为起点；健康数据未知时不假设为 0，仅记录本次新增分钟。
    func adjustSleep(_ deltaMinutes: Int) {
        refreshDayIfNeeded()
        let baseMinutes = manualSleepMinutes ?? (healthDay == todayKey ? sleepMinutes : nil)
        if let base = baseMinutes {
            manualSleepMinutes = max(0, base + deltaMinutes)
        } else if deltaMinutes > 0 {
            // 健康数据未知时不假设为 0：仅记录用户本次新增的睡眠分钟
            manualSleepMinutes = deltaMinutes
        } else {
            return
        }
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
            steps = nil
            activeKcal = nil
            sleepMinutes = nil
            weekSteps = []
            healthNote = "此设备不支持 HealthKit"
            trendNote = "此设备不支持 HealthKit"
            healthDay = todayKey
            return
        }
        let stepType = HKQuantityType(.stepCount)
        let energyType = HKQuantityType(.activeEnergyBurned)
        let sleepType = HKCategoryType(.sleepAnalysis)
        do {
            try await healthStore.requestAuthorization(toShare: [], read: [stepType, energyType, sleepType])
        } catch {
            steps = nil
            activeKcal = nil
            sleepMinutes = nil
            weekSteps = []
            healthNote = "健康权限申请失败，请在系统设置中允许访问健康数据"
            trendNote = "健康权限申请失败，无法查询近 7 日步数"
            healthDay = todayKey
            return
        }
        await refreshHealth()
    }

    func refreshHealth() async {
        // 进行中防重：下拉刷新与 .task / 回前台刷新并发时只跑一次，避免重复申请权限与状态竞态
        guard !healthLoading else {
            healthRefreshPending = true
            return
        }
        healthLoading = true
        healthRefreshPending = false
        healthNote = nil
        trendNote = "读取中"
        steps = nil
        activeKcal = nil
        sleepMinutes = nil
        weekSteps = []
        defer { healthLoading = false }
        guard HKHealthStore.isHealthDataAvailable() else {
            steps = nil
            activeKcal = nil
            sleepMinutes = nil
            weekSteps = []
            healthNote = "此设备不支持 HealthKit"
            trendNote = "此设备不支持 HealthKit"
            healthDay = todayKey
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
            weekSteps = []
        }
        let start = cal.startOfDay(for: Date())
        let stepRes = await sumQuantity(stepType, unit: .count(), from: start)
        let energyRes = await sumQuantity(energyType, unit: .kilocalorie(), from: start)
        let sleepRes = await sleepDuration(from: cal.date(byAdding: .hour, value: -6, to: start) ?? start)
        steps = stepRes.value
        activeKcal = energyRes.value
        sleepMinutes = sleepRes.value
        healthDay = day
        var failed: [String] = []
        if stepRes.error != nil { failed.append("步数") }
        if energyRes.error != nil { failed.append("活动消耗") }
        if sleepRes.error != nil { failed.append("睡眠") }
        if !failed.isEmpty {
            healthNote = failed.joined(separator: "、") + "读取失败，请检查健康权限后重试"
        } else if steps == nil && sleepMinutes == nil && activeKcal == nil {
            healthNote = "今天还没有健康数据，允许读取健康 App 后再刷新试试。"
        } else {
            healthNote = nil
        }
        // 近 7 日步数趋势：与今日相同的真实 HealthKit 授权（stepCount），不造数
        let trendRes = await dailySteps(days: 7)
        weekSteps = trendRes.value
        if trendRes.error != nil {
            trendNote = "近 7 日步数读取失败，请检查健康权限后重试"
        } else if trendRes.value.isEmpty {
            trendNote = "近 7 日步数暂未获取"
        } else if trendRes.value.allSatisfy({ $0.value == nil }) {
            trendNote = "最近 7 天没有步数记录，允许读取健康 App 后再刷新试试。"
        } else {
            trendNote = nil
        }
        if healthRefreshPending || day != todayKey {
            healthRefreshPending = false
            healthLoading = false
            await refreshHealth()
        }
    }

    /// 区分 HealthKit 读取失败与真无数据；healthNote 的失败项由中文名顿号连接。
    func healthItemFailed(_ name: String) -> Bool {
        let suffix = "读取失败，请检查健康权限后重试"
        guard let note = healthNote, note.hasSuffix(suffix) else { return false }
        return note.dropLast(suffix.count).split(separator: "、").contains { String($0) == name }
    }
    func healthUnavailableText(for name: String) -> String? {
        if healthLoading { return "读取中" }
        if !HKHealthStore.isHealthDataAvailable() { return "不可用" }
        if let note = healthNote {
            if note.hasPrefix("健康权限申请失败") { return "读取失败" }
            if note.hasPrefix("此设备不支持 HealthKit") { return "不可用" }
        }
        if healthDay != todayKey { return "暂未获取" }
        if healthItemFailed(name) { return "读取失败" }
        return nil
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
                                                anchorDate: first,
                                                intervalComponents: DateComponents(day: 1))
            q.initialResultsHandler = { _, collection, err in
                if let err = err {
                    cont.resume(returning: ([], err.localizedDescription)); return
                }
                guard let collection = collection else {
                    cont.resume(returning: ([], "查询结果为空")); return
                }
                var out: [LifeOSDailyMetric] = []
                var hadInvalid = false
                for offset in 0..<days {
                    guard let day = cal.date(byAdding: .day, value: offset, to: first) else { continue }
                    let sum = collection.statistics(for: day)?.sumQuantity()?.doubleValue(for: .count())
                    let value: Int? = sum.flatMap { raw in
                        guard raw.isFinite else { hadInvalid = true; return nil }
                        if raw >= Double(Int.max) { return Int.max }
                        if raw <= Double(Int.min) { return Int.min }
                        return Int(raw.rounded())
                    }
                    out.append(LifeOSDailyMetric(date: day, value: value))
                }
                if hadInvalid && out.allSatisfy({ $0.value == nil }) {
                    cont.resume(returning: ([], "数据异常")); return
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
                    guard raw.isFinite else { cont.resume(returning: (nil, "数据异常")); return }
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
                guard let samples = samples as? [HKCategorySample] else {
                    cont.resume(returning: (nil, "睡眠样本类型异常")); return
                }
                guard !samples.isEmpty else {
                    cont.resume(returning: (nil, nil)); return
                }
                let asleep = samples.filter {
                    $0.value == HKCategoryValueSleepAnalysis.asleepCore.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepREM.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleep.rawValue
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
                guard minutes.isFinite else { cont.resume(returning: (nil, "睡眠样本类型异常")); return }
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
    static let bg = LinearGradient(colors: [Palette.bg, Palette.bg],
                                   startPoint: .top, endPoint: .bottom)
    static let card = Palette.panel
    static let stroke = Palette.stroke
}

// MARK: 动效基础（全部尊重「减少动态效果」）

/// 页面/元素出现后才置 true，用于驱动一次性入场动画。
private struct LifeOSAppearedKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    /// 当前页签/元素是否已入场。性能大改后恒为已入场，仅保留环境键以兼容调用方。
    var lifeOSAppeared: Bool {
        get { self[LifeOSAppearedKey.self] }
        set { self[LifeOSAppearedKey.self] = newValue }
    }
}

/// 入场动画已砍掉：保留修饰符签名兼容调用方，不再调度动画状态。
private struct LifeOSAppearModifier: ViewModifier {
    var active: Bool = true
    @Environment(\.superAppTabActive) private var superAppTabActive
    func body(content: Content) -> some View {
        content.environment(\.lifeOSAppeared, active && superAppTabActive)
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
    private var displayValue: Int? {
        guard value.isFinite else { return nil }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value.rounded())
    }
    var body: some View {
        if let displayValue {
            Text("\(displayValue) \(suffix)")
                .monospacedDigit()
        } else {
            Text("—")
                .monospacedDigit()
        }
    }
}

/// 数字显示：性能大改后直接展示终值，不做滚动动画；nil 由调用方显示「暂无/未记录」。
private struct LifeOSRollingNumber: View {
    var target: Double?
    var suffix: String

    var body: some View {
        if let target {
            RollingNumberText(value: target, suffix: suffix)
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

struct LifeOSCard<Content: View>: View {
    /// 内容卡片默认带按压弹性/倾斜视差；内嵌按钮的卡片如不需要可传 false。
    var interactive: Bool = true
    var content: Content

    init(interactive: Bool = true, @ViewBuilder content: () -> Content) {
        self.interactive = interactive
        self.content = content()
    }

    var body: some View {
        ATCard {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct LifeOSRing: View {
    var progress: Double?
    var color: Color
    var icon: String
    var delay: Double = 0

    private var target: Double? { progress.map { min(max($0, 0), 1) } }

    var body: some View {
        ZStack {
            Circle().stroke(Palette.stroke, lineWidth: 9)
            if let p = target {
                AnimatableRing(progress: p, color: color)
            }
            Image(systemName: icon).font(.title2.weight(.semibold))
                .foregroundStyle(Palette.text)
                .accessibilityHidden(true)
        }
        .frame(width: 86, height: 86)
    }
}

/// 周柱状图柱子：直接展示目标高度，不再做错峰生长动画。
private struct GrowingBar: View {
    var target: CGFloat
    var color: Color
    var delay: Double

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.xs)
            .fill(color)
            .frame(width: 22, height: max(target, 0))
    }
}

// MARK: 背景（蓝紫静态渐变）

/// 全屏铺底的蓝紫渐变。性能大改后移除渐变漂移动画，仅保留静态背景。
private struct LifeOSFlowingBackground: View {
    var body: some View {
        LifeOSStyle.bg
            .ignoresSafeArea()
    }
}

private struct LifeOSScreen<Content: View>: View {
    var title: String
    var icon: String
    var content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }
    var body: some View {
        // 单层滚动：外层模块 ScrollView 负责滚动，此处不再嵌套同向 ScrollView
        // （嵌套曾导致健康/生活屏滑不动、内容横向溢出，2026-12-21 真机反馈）。
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.sm) {
                Image(systemName: icon).font(Typo.moduleTitle).accessibilityHidden(true)
                Text(title).font(Typo.pageTitle).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .foregroundStyle(Palette.text)
            .padding(.top, Space.sm)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 首页

struct LifeOSHomeView: View {
    @ObservedObject var store: LifeOSStore
    @SceneStorage("perf3.lifeos.home.newTodo") private var newTodo = ""
    @State private var removedTodo: LifeOSTodo?
    @State private var pendingDelete: LifeOSTodo?
    @AppStorage("lifeos.goal.studyMinutes") private var studyGoalMinutes = 120
    @AppStorage("lifeos.goal.steps") private var stepsGoal = 6000
    @AppStorage("lifeos.goal.dietKcal") private var dietGoalKcal = 1400

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()
    private var dateText: String {
        Self.dateFormatter.string(from: Date())
    }
    private var studyGoalText: String {
        studyGoalMinutes % 60 == 0 ? "\(studyGoalMinutes / 60)h" : "\(studyGoalMinutes) 分钟"
    }
    private var stepsGoalText: String {
        stepsGoal >= 1000 && stepsGoal % 1000 == 0 ? "\(stepsGoal / 1000)k" : stepsGoal.formatted()
    }
    private var studyMinutes: Double? {
        guard let a = store.summary?.anki, a.ok == true,
              (a.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              a.stale != true else { return nil }
        guard let minutes = a.todayMinutes, minutes.isFinite else { return nil }
        return minutes
    }
    private var studyFallback: String {
        if store.summary == nil {
            if store.loadError != nil { return "加载失败" }
            return store.loading ? "读取中" : "暂未获取"
        }
        guard let a = store.summary?.anki else { return "暂未获取" }
        if a.ok == false || !((a.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { return "暂不可用" }
        if a.stale == true { return "数据已过期" }
        return "暂未获取"
    }
    private var doneTodoCount: Int {
        store.todos.reduce(0) { $0 + ($1.done ? 1 : 0) }
    }
    var body: some View {
        // 单层滚动：外层负责滚动，不再嵌套（见 LifeOSScreen 说明）。
        VStack(alignment: .leading, spacing: Space.lg) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("LifeOS").font(Typo.pageTitle).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                        Text(dateText).font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                    .accessibilityElement(children: .combine)
                    if store.loadError != nil {
                        LifeOSCard { ATEmptyState(symbol: "exclamationmark.triangle", message: store.summary == nil ? "数据加载失败，请稍后重试" : "数据刷新失败，显示的是上次数据", actionTitle: nil, action: nil) }
                    }
                    if let localError = store.localTodosError {
                        LifeOSCard { ATEmptyState(symbol: "exclamationmark.triangle", message: localError, actionTitle: nil, action: nil) }
                    }
                    LifeOSCard {
                        HStack(alignment: .top) {
                            ringColumn(icon: "book.fill", color: Palette.accent,
                                       progress: studyMinutes.map { $0 / Double(max(studyGoalMinutes, 1)) },
                                       title: "今日学习",
                                       number: studyMinutes,
                                       suffix: "分钟",
                                       fallback: studyFallback,
                                       delay: 0.0,
                                       sub: "目标 \(studyGoalText)")
                            Spacer()
                            ringColumn(icon: "figure.run", color: Palette.accent,
                                       progress: (store.healthUnavailableText(for: "步数") == nil ? store.steps : nil).map { Double($0) / Double(max(stepsGoal, 1)) },
                                       title: "运动",
                                       number: (store.healthUnavailableText(for: "步数") == nil ? store.steps : nil).map { Double($0) },
                                       suffix: "步",
                                       fallback: store.healthUnavailableText(for: "步数") ?? "暂无",
                                       delay: 0.12,
                                       sub: "目标 \(stepsGoalText)")
                            Spacer()
                            ringColumn(icon: "fork.knife", color: Palette.ok,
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
                        VStack(alignment: .leading, spacing: Space.md) {
                            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                                Text("今日计划")
                                    .font(Typo.moduleTitle)
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                if !store.todos.isEmpty {
                                    Text("\(doneTodoCount) / \(store.todos.count) ")
                                        .font(Typo.ui(14, .semibold))
                                        .foregroundStyle(Palette.text)
                                    + Text("已完成")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                }
                            }
                            if !store.todos.isEmpty {
                                ProgressView(value: Double(doneTodoCount), total: Double(store.todos.count))
                                    .tint(Palette.accent)
                                    .accessibilityLabel("今日计划完成进度")
                            } else if store.localTodosError == nil {
                                Text("今天还没有计划")
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.dim)
                            }
                            if let removed = removedTodo {
                                HStack(spacing: Space.sm) {
                                    Text("已移除「\(removed.title)」")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .lineLimit(1)
                                    Spacer()
                                    Button("撤销") {
                                        if store.restoreTodo(removed) {
                                            removedTodo = nil
                                        }
                                    }
                                    .font(Typo.ui(13, .semibold))
                                    .foregroundStyle(Palette.accent)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                            }
                            VStack(alignment: .leading, spacing: Space.sm) {
                                ForEach(store.todos) { todo in
                                    LifeOSTodoRow(todo: todo,
                                                  onToggle: { store.toggleTodo(todo) },
                                                  onDelete: { pendingDelete = todo })
                                    if todo.id != store.todos.last?.id {
                                        Divider().overlay(Palette.stroke)
                                            .padding(.leading, Space.xl + Space.sm)
                                    }
                                }
                            }
                            HStack(spacing: Space.sm) {
                                LuxuryTextField("添加计划标题", text: $newTodo)
                                Button("添加") {
                                    let trimmed = newTodo.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty else { return }
                                    if store.addTodo(trimmed) { newTodo = "" }
                                }
                                    .buttonStyle(LuxuryButtonStyle())
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                    .accessibilityLabel("添加计划")
                                    .disabled(newTodo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                    }
                    .confirmationDialog("移除这条计划？", isPresented: Binding(
                        get: { pendingDelete != nil },
                        set: { isPresented in if !isPresented { pendingDelete = nil } }
                    ), titleVisibility: .visible) {
                        if let target = pendingDelete {
                            Button("移除", role: .destructive) {
                                pendingDelete = nil
                                if store.deleteTodo(target) {
                                    removedTodo = target
                                    Task {
                                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                                        guard !Task.isCancelled, removedTodo?.id == target.id else { return }
                                        removedTodo = nil
                                    }
                                }
                            }
                        }
                        Button("取消", role: .cancel) { pendingDelete = nil }
                    } message: {
                        Text(pendingDelete?.title ?? "")
                    }
                    if let news = store.summary?.news {
                        if news.ok == true,
                           (news.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           let pushes = news.todayPushes, !pushes.isEmpty {
                            LifeOSCard {
                                VStack(alignment: .leading, spacing: Space.sm) {
                                    ATSectionHeader(title: "今日大事", symbol: "newspaper")
                                    ForEach(Array(pushes.enumerated()), id: \.offset) { _, p in
                                        Text("• \(p.title)").font(Typo.bodyText).foregroundStyle(Palette.text)
                                    }
                                }
                            }
                        } else if news.ok == true,
                                  (news.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            LifeOSCard { ATEmptyState(symbol: "tray", message: news.todayPushes == nil ? "今日新闻列表暂未获取" : "今天还没有新闻推送", actionTitle: nil, action: nil) }
                        } else if news.ok == false || !((news.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                            LifeOSCard { ATEmptyState(symbol: "exclamationmark.triangle", message: "今日新闻暂时不可用，请稍后再试", actionTitle: nil, action: nil) }
                        } else {
                            LifeOSCard { ATEmptyState(symbol: "tray", message: "新闻状态暂未获取", actionTitle: nil, action: nil) }
                        }
                    } else if store.summary != nil {
                        LifeOSCard { ATEmptyState(symbol: "tray", message: "新闻状态暂未获取", actionTitle: nil, action: nil) }
                    }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: store.loadedDay) { _, _ in
            removedTodo = nil
            pendingDelete = nil
        }
    }
    private func ringColumn(icon: String, color: Color, progress: Double?,
                            title: String, number: Double?, suffix: String,
                            fallback: String, delay: Double, sub: String) -> some View {
        VStack(spacing: Space.xs) {
            LifeOSRing(progress: progress, color: color, icon: icon, delay: delay)
            Text(title).font(Typo.auxText).foregroundStyle(Palette.dim)
            if number != nil {
                LifeOSRollingNumber(target: number, suffix: suffix)
                    .font(Typo.mono(20, .semibold)).foregroundStyle(Palette.text)
                    .lineLimit(1).minimumScaleFactor(0.65)
            } else {
                Text(fallback).font(Typo.bodyText).foregroundStyle(Palette.dim)
            }
            Text(sub).font(Typo.auxText).foregroundStyle(Palette.dim)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 待办行：整行可勾选，移除收进长按菜单并二次确认，不常驻垃圾桶。
private struct LifeOSTodoRow: View {
    var todo: LifeOSTodo
    var onToggle: () -> Bool
    var onDelete: () -> Void

    var body: some View {
        Button {
            _ = onToggle()
        } label: {
            HStack(alignment: .top, spacing: Space.sm) {
                Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(todo.done ? Palette.accent : Palette.dim)
                    .frame(width: Space.xl, height: Space.xl)
                    .accessibilityHidden(true)
                Text(todo.title)
                    .font(Typo.ui(16, .regular))
                    .foregroundStyle(todo.done ? Palette.dim : Palette.text)
                    .strikethrough(todo.done, color: Palette.dim)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Space.xs)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(todo.title)
        .accessibilityValue(todo.done ? "已完成" : "未完成")
        .accessibilityHint("轻点切换完成状态，长按可移除")
        .contextMenu {
            Button(todo.done ? "取消完成" : "标记完成") { _ = onToggle() }
            Button("移除", role: .destructive) { onDelete() }
        }
    }
}

// MARK: 学习

struct LifeOSStudyView: View {
    @ObservedObject var store: LifeOSStore
    var body: some View {
        LifeOSScreen(title: "学习", icon: "chart.bar.fill") {
            if store.loadError != nil && store.summary != nil {
                LifeOSCard { ATEmptyState(symbol: "exclamationmark.triangle", message: "数据刷新失败，显示的是上次数据", actionTitle: nil, action: nil) }
            }
            if let a = store.summary?.anki, a.ok == true,
               (a.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                LifeOSCard {
                    VStack(alignment: .leading, spacing: Space.md) {
                        Text("今日学习时长").font(Typo.bodyText).foregroundStyle(Palette.dim)
                        Text(a.todayMinutes.map { String(format: "%.0f 分钟", $0) } ?? "—")
                            .font(Typo.coreNumber).monospacedDigit()
                            .foregroundStyle(a.todayMinutes == nil ? Palette.dim : Palette.text)
                        Text(a.todayReviews.map { "今日复习 \($0) 张" } ?? "今日复习数据暂无")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                        if let week = a.week {
                            if week.isEmpty {
                                ATEmptyState(symbol: "tray", message: a.stale == true ? "本周学习数据可能已过期" : "这一周还没有学习记录", actionTitle: nil, action: nil)
                            } else if week.allSatisfy({ $0.minutes == nil }) {
                                ATEmptyState(symbol: "tray", message: a.stale == true ? "本周学习数据可能已过期" : "本周学习时长明细暂未获取", actionTitle: nil, action: nil)
                            } else {
                                weekChart(week)
                            }
                        } else {
                            ATEmptyState(symbol: "tray", message: a.stale == true ? "本周学习数据可能已过期" : "本周学习记录暂未获取", actionTitle: nil, action: nil)
                        }
                        if let age = a.ageS, age >= 0 {
                            Text("Anki 数据 \(age >= 60 ? "\(age / 60) 分钟" : "\(age) 秒")前更新")
                                .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                        }
                        if a.stale == true {
                            ATStatusDot(color: Palette.warn, text: "数据可能已过期")
                        }
                    }
                }
                LifeOSCard {
                    VStack(alignment: .leading, spacing: Space.md) {
                        ATSectionHeader(title: "Anki 牌组状态", symbol: "rectangle.stack")
                        if a.stale == true {
                            ATStatusDot(color: Palette.warn, text: "数据可能已过期")
                        }
                        row("待复习", a.dueReview.map { "\($0) 张" } ?? "—")
                        row("学习中", a.learning.map { "\($0) 张" } ?? "—")
                        row("新卡", a.newCards.map { "\($0) 张" } ?? "—")
                        row("总卡片", a.cardsTotal.map { "\($0) 张" } ?? "—")
                    }
                }
                HStack(spacing: Space.md) {
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("总学习时长").font(Typo.auxText).foregroundStyle(Palette.dim)
                            Text(a.totalHours.map { String(format: "%.1f h", $0) } ?? "—")
                                .font(Typo.coreNumber).monospacedDigit().foregroundStyle(Palette.text)
                        }
                    }
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("连续学习").font(Typo.auxText).foregroundStyle(Palette.dim)
                            Text(a.streakDays.map { "\($0) 天" } ?? "—")
                                .font(Typo.coreNumber).monospacedDigit().foregroundStyle(Palette.text)
                        }
                    }
                }
                if a.stale == true {
                    ATStatusDot(color: Palette.warn, text: "数据可能已过期")
                }
            } else {
                LifeOSCard {
                    if store.summary == nil, store.loadError == nil, store.loading {
                        ATLoadingRow(text: "正在加载学习数据…")
                    } else {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: store.summary == nil && store.loadError != nil ? "学习数据加载失败，请稍后重试" : ((store.summary?.anki?.ok == false || !((store.summary?.anki?.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) ? "学习数据暂时不可用，请稍后再试" : (store.summary?.anki?.stale == true ? "学习数据可能已过期，请稍后重试" : "学习数据暂未获取")), actionTitle: nil, action: nil)
                    }
                }
            }
            deepTutorCard
        }
    }
    private func weekChart(_ week: [LifeOSSummary.WeekDay]) -> some View {
        let maxMin = max(week.compactMap { (d: LifeOSSummary.WeekDay) -> Double? in d.minutes }.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: Space.sm) {
            ForEach(week) { d in
                let mins = d.minutes
                VStack(spacing: Space.xs) {
                    Text(mins.map { String(format: "%.0f", $0) } ?? "—")
                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if let m = mins {
                        GrowingBar(target: CGFloat(max(6, min(90, m / maxMin * 90))),
                                   color: d.date == week.last?.date ? Palette.accent : Palette.dim.opacity(0.55),
                                   delay: 0)
                    } else {
                        // nil 不画成 0 分钟柱子，用低透明度占位表示「暂无」
                        RoundedRectangle(cornerRadius: Radius.xs)
                            .fill(Palette.dim.opacity(0.18))
                            .frame(width: 22, height: 6)
                    }
                    Text(String(d.date.suffix(5)).replacingOccurrences(of: "-", with: "/")).font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }
    private var deepTutorCard: some View {
        LifeOSCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "DeepTutor", symbol: "sparkles")
                if let dt = store.summary?.deeptutor {
                    let dtError = (dt.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if dt.ok == true, dtError.isEmpty {
                        row("可用性", "可用")
                    } else if dt.ok == false || !dtError.isEmpty {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: "DeepTutor 暂不可用，请稍后再试", actionTitle: nil, action: nil)
                    } else {
                        ATEmptyState(symbol: "tray", message: "DeepTutor 状态暂未获取", actionTitle: nil, action: nil)
                    }
                } else {
                    if store.summary == nil, store.loadError == nil, store.loading {
                        ATLoadingRow(text: "正在加载 DeepTutor…")
                    } else {
                        ATEmptyState(symbol: "tray", message: store.summary == nil && store.loadError != nil ? "DeepTutor 数据加载失败，请稍后重试" : "DeepTutor 数据暂未获取", actionTitle: nil, action: nil)
                    }
                }
            }
        }
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(k).font(Typo.bodyText).foregroundStyle(Palette.dim)
            Spacer()
            Text(v).font(Typo.bodyText).fontWeight(.semibold).monospacedDigit().foregroundStyle(Palette.text)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: 健康

struct LifeOSHealthView: View {
    @ObservedObject var store: LifeOSStore
    @AppStorage("lifeos.goal.dietKcal") private var dietGoalKcal = 1400
    var body: some View {
        LifeOSScreen(title: "健康", icon: "heart.fill") {
            if store.loadError != nil {
                LifeOSCard { ATEmptyState(symbol: "exclamationmark.triangle", message: store.summary == nil ? "数据加载失败，请稍后重试" : "数据刷新失败，显示的是上次数据", actionTitle: nil, action: nil) }
            }
            HStack(spacing: Space.sm) {
                metric(icon: "flame.fill", color: Palette.warn, title: "活动消耗",
                       value: store.healthUnavailableText(for: "活动消耗") ?? store.activeKcal.map { "\($0) kcal" })
                metric(icon: "shoeprints.fill", color: Palette.blue, title: "步数",
                       value: store.healthUnavailableText(for: "步数") ?? store.steps.map { "\($0)" })
                metric(icon: "moon.fill", color: Palette.purple, title: "睡眠",
                       value: store.manualSleepMinutes.map { "\($0 / 60)h \($0 % 60)min" } ?? (store.healthUnavailableText(for: "睡眠") ?? store.sleepMinutes.map { "\($0 / 60)h \($0 % 60)min" }))
            }
            if let note = store.healthNote, !note.isEmpty {
                let healthFailed = note.contains("失败") || note.contains("不支持") || note.contains("不可用") || note.contains("未授权")
                LifeOSCard {
                    ATEmptyState(symbol: healthFailed ? "exclamationmark.triangle" : "tray", message: note,
                                 actionTitle: HKHealthStore.isHealthDataAvailable() ? "授权并刷新健康数据" : nil,
                                 action: HKHealthStore.isHealthDataAvailable() ? { Task { await store.requestHealthAuthorization() } } : nil)
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "近 7 日步数趋势", symbol: "chart.line.uptrend.xyaxis")
                    if let trendNote = store.trendNote, !trendNote.isEmpty, trendNote != "读取中",
                       (trendNote.contains("失败") || trendNote.contains("不支持") || trendNote.contains("不可用") || trendNote.contains("未授权")) {
                        let trendFailed = trendNote.contains("失败") || trendNote.contains("不支持") || trendNote.contains("不可用") || trendNote.contains("未授权")
                        let trendNeedsAuth = trendNote.hasPrefix("健康权限申请失败") || trendNote.contains("未授权")
                        let hasOldTrend = !store.weekSteps.isEmpty && store.weekSteps.contains(where: { $0.value != nil })
                        if hasOldTrend {
                            LifeOSStepTrend(points: store.weekSteps)
                            ATStatusDot(color: Palette.warn, text: trendNote)
                        } else {
                            ATEmptyState(symbol: trendFailed ? "exclamationmark.triangle" : "tray", message: trendNote, actionTitle: trendFailed && HKHealthStore.isHealthDataAvailable() ? "重试" : nil, action: trendFailed && HKHealthStore.isHealthDataAvailable() ? { Task { if trendNeedsAuth { await store.requestHealthAuthorization() } else { await store.refreshHealth() } } } : nil)
                        }
                    } else if !store.healthLoading,
                       !(store.trendNote ?? "").contains("失败"),
                       !(store.trendNote ?? "").contains("不支持"),
                       (store.trendNote ?? "") != "读取中",
                       HKHealthStore.isHealthDataAvailable(),
                       !store.weekSteps.isEmpty, store.weekSteps.contains(where: { $0.value != nil }) {
                        LifeOSStepTrend(points: store.weekSteps)
                        if let note = store.trendNote, !note.isEmpty {
                            ATStatusDot(color: Palette.warn, text: note)
                        }
                    } else if (store.trendNote ?? "").isEmpty || (store.trendNote ?? "") == "读取中" {
                        if store.healthLoading {
                            ATLoadingRow(text: "正在读取步数趋势…")
                        } else {
                            ATEmptyState(symbol: "tray", message: store.healthUnavailableText(for: "步数") ?? "近 7 日步数暂未获取", actionTitle: nil, action: nil)
                        }
                    } else {
                        ATEmptyState(symbol: (store.trendNote ?? "").contains("失败") ? "exclamationmark.triangle" : "tray", message: store.trendNote ?? (store.healthUnavailableText(for: "步数") ?? "近 7 日步数暂未获取"), actionTitle: nil, action: nil)
                    }
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "今日饮食", symbol: "fork.knife")
                    Text(store.dietRecorded ? "\(store.dietKcal) kcal" : "未记录")
                        .font(Typo.coreNumber).monospacedDigit()
                        .foregroundStyle(store.dietRecorded ? Palette.text : Palette.dim)
                    if store.dietRecorded {
                        ProgressView(value: min(Double(store.dietKcal) / Double(max(dietGoalKcal, 1)), 1))
                            .tint(Palette.ok)
                            .accessibilityLabel("今日饮食热量进度")
                    }
                    Text("目标 \(dietGoalKcal.formatted()) kcal")
                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                }
            }
        }
    }
    private func metric(icon: String, color: Color, title: String, value: String?) -> some View {
        let fallback = store.healthUnavailableText(for: title) ?? "暂无"
        let isPlaceholder = value == nil || value?.isEmpty == true
        let displayValue = (value?.isEmpty == true ? nil : value) ?? fallback
        return LifeOSCard {
            VStack(spacing: Space.xs) {
                Image(systemName: icon).foregroundStyle(color).font(.title3).accessibilityHidden(true)
                Text(title).font(Typo.auxText).foregroundStyle(Palette.dim)
                Text(displayValue).font(Typo.mono(18, .semibold)).foregroundStyle(isPlaceholder ? Palette.dim : Palette.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// 近 7 日步数趋势线：Path + trim 描边生长，附数据点与日期。
/// 缺失日（nil）保持缺口、不插值、不补 0；全部无数据时由调用方显示空状态。
private struct LifeOSStepTrend: View {
    var points: [LifeOSDailyMetric]

    private var values: [Int] { points.compactMap { (p: LifeOSDailyMetric) -> Int? in p.value } }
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
                // 孤立点：极短线段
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
        VStack(alignment: .leading, spacing: Space.sm) {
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
                        .stroke(Palette.accent,
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                    ForEach(Array(points.enumerated()), id: \.element.id) { i, p in
                        if let v = p.value {
                            let pt = position(index: i, value: v, size: size)
                            Circle()
                                .fill(Palette.accent)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                                .position(pt)
                        }
                    }
                }
            }
            .frame(height: 96)

            HStack {
                ForEach(points) { p in
                    VStack(spacing: Space.xxs) {
                        Text(p.value.map { "\($0)" } ?? "—")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Text(Self.dayFormatter.string(from: p.date))
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .combine)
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
        if let manual = store.manualSleepMinutes {
            return "\(manual / 60)h \(manual % 60)min"
        }
        if let unavailable = store.healthUnavailableText(for: "睡眠") { return unavailable }
        guard HKHealthStore.isHealthDataAvailable(),
              let m = store.sleepMinutes, m > 0 else { return "暂无" }
        return "\(m / 60)h \(m % 60)min"
    }
    private var sleepSource: String {
        if store.manualSleepMinutes != nil { return "手动记录" }
        if let unavailable = store.healthUnavailableText(for: "睡眠") { return unavailable }
        guard HKHealthStore.isHealthDataAvailable() else { return "暂未获取" }
        guard let m = store.sleepMinutes else { return "暂未获取" }
        return m > 0 ? "健康 App" : "未记录"
    }
    var body: some View {
        LifeOSScreen(title: "生活", icon: "square.grid.2x2.fill") {
            if store.loadError != nil && store.summary != nil {
                LifeOSCard { ATEmptyState(symbol: "exclamationmark.triangle", message: "数据刷新失败，显示的是上次数据", actionTitle: nil, action: nil) }
            }
            VStack(alignment: .leading, spacing: Space.md) {
                LifeOSCard {
                    VStack(spacing: Space.xs) {
                        Image(systemName: "cup.and.saucer.fill").foregroundStyle(Palette.blue).font(.title3).accessibilityHidden(true)
                        Text("喝水").font(Typo.auxText).foregroundStyle(Palette.dim)
                        Text(store.waterRecorded ? "\(store.waterML) ml" : "未记录").font(Typo.coreNumber).monospacedDigit().foregroundStyle(store.waterRecorded ? Palette.text : Palette.dim).lineLimit(1).minimumScaleFactor(0.7)
                        Text("目标 \(waterGoalML.formatted())").font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                        HStack(spacing: Space.xs) {
                            Button { store.addWater(250) } label: { Text("+250").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44) }
                                .accessibilityLabel("增加 250 毫升水")
                            Button { store.addWater(-250) } label: { Text("-250").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44) }
                                .accessibilityLabel("减少 250 毫升水")
                                .disabled(!store.waterRecorded)
                        }.font(Typo.ui(13, .semibold)).buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity)
                }
                LifeOSCard {
                    VStack(spacing: Space.xs) {
                        Image(systemName: "carrot.fill").foregroundStyle(Palette.warn).font(.title3).accessibilityHidden(true)
                        Text("饮食").font(Typo.auxText).foregroundStyle(Palette.dim)
                        Text(store.dietRecorded ? "\(store.dietKcal) kcal" : "未记录").font(Typo.coreNumber).monospacedDigit().foregroundStyle(store.dietRecorded ? Palette.text : Palette.dim).lineLimit(1).minimumScaleFactor(0.7)
                        Text("目标 \(dietGoalKcal.formatted())").font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                        HStack(spacing: Space.xs) {
                            Button { store.addDiet(100) } label: { Text("+100").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44) }
                                .accessibilityLabel("增加 100 千卡饮食热量")
                            Button { store.addDiet(-100) } label: { Text("-100").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44) }
                                .accessibilityLabel("减少 100 千卡饮食热量")
                                .disabled(!store.dietRecorded)
                        }.font(Typo.ui(13, .semibold)).buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity)
                }
                LifeOSCard {
                    VStack(spacing: Space.xs) {
                        Image(systemName: "bed.double.fill").foregroundStyle(Palette.purple).font(.title3).accessibilityHidden(true)
                        Text("睡眠").font(Typo.auxText).foregroundStyle(Palette.dim)
                        Text(sleepText).font(Typo.coreNumber).monospacedDigit().foregroundStyle((store.manualSleepMinutes != nil || (store.healthUnavailableText(for: "睡眠") == nil && HKHealthStore.isHealthDataAvailable() && store.sleepMinutes.map { $0 > 0 } == true)) ? Palette.text : Palette.dim)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("目标 \(sleepGoalText) · \(sleepSource)")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        HStack(spacing: Space.xs) {
                            Button { store.adjustSleep(30) } label: { Text("+30").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44) }
                                .accessibilityLabel("增加 30 分钟睡眠记录")
                            Button { store.adjustSleep(-30) } label: { Text("-30").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44) }
                                .accessibilityLabel("减少 30 分钟睡眠记录")
                                .disabled(store.manualSleepMinutes == nil && !(store.healthUnavailableText(for: "睡眠") == nil && HKHealthStore.isHealthDataAvailable() && (store.sleepMinutes.map { $0 > 0 } == true)))
                        }.font(Typo.ui(13, .semibold)).buttonStyle(.bordered)
                    }.frame(maxWidth: .infinity)
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "本周学习", symbol: "calendar")
                    if let a = store.summary?.anki, a.ok == true,
                       (a.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       let week = a.week, !week.isEmpty {
                        let minsList = week.compactMap { (d: LifeOSSummary.WeekDay) -> Double? in d.minutes }
                        let reviewsList = week.compactMap { (d: LifeOSSummary.WeekDay) -> Int? in d.reviews }
                        if minsList.isEmpty && reviewsList.isEmpty {
                            ATEmptyState(symbol: "tray", message: a.stale == true ? "本周学习数据可能已过期" : "本周学习明细暂未获取", actionTitle: nil, action: nil)
                        } else {
                            // 任一天缺字段则本周合计未知，显示「—」，不把缺失当成 0
                            let minsComplete = week.count == 7 && week.allSatisfy { $0.minutes != nil }
                            let reviewsComplete = week.count == 7 && week.allSatisfy { $0.reviews != nil }
                            let minsText = minsComplete ? String(format: "%.0f", Double(minsList.reduce(0, +))) : "—"
                            let reviewsText = reviewsComplete ? "\(reviewsList.reduce(0, +))" : "—"
                            Text("学习 \(minsText) 分钟 · 复习 \(reviewsText) 张")
                                .font(Typo.bodyText).fontWeight(.semibold).monospacedDigit().foregroundStyle(Palette.text)
                            if a.stale == true {
                                ATStatusDot(color: Palette.warn, text: "数据可能已过期")
                            }
                        }
                    } else if let anki = store.summary?.anki, anki.ok == true,
                              (anki.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ATEmptyState(symbol: "tray", message: anki.stale == true ? "本周学习数据可能已过期" : (anki.week == nil ? "本周学习数据暂未获取" : "本周还没有学习数据"), actionTitle: nil, action: nil)
                    } else {
                        if store.summary == nil, store.loadError == nil, store.loading {
                            ATLoadingRow(text: "学习数据加载中…")
                        } else {
                            ATEmptyState(symbol: "exclamationmark.triangle", message: store.summary == nil && store.loadError != nil ? "本周学习数据加载失败，请稍后重试" : ((store.summary?.anki?.ok == false || !((store.summary?.anki?.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) ? "本周学习数据暂时不可用" : (store.summary?.anki?.stale == true ? "本周学习数据可能已过期" : "本周学习数据暂未获取")), actionTitle: nil, action: nil)
                        }
                    }
                }
            }
            LifeOSCard {
                HStack(spacing: Space.sm) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(Palette.warn).accessibilityHidden(true)
                    Text("睡前一小时远离屏幕，睡眠更好")
                        .font(Typo.auxText)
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
            if store.loadError != nil && store.summary != nil {
                LifeOSCard { ATEmptyState(symbol: "exclamationmark.triangle", message: "数据刷新失败，显示的是上次数据", actionTitle: nil, action: nil) }
            }
            LifeOSCard {
                HStack(spacing: Space.md) {
                    Image(systemName: "cat.fill").font(.title).foregroundStyle(Palette.text).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("妈妈").font(Typo.moduleTitle).foregroundStyle(Palette.text)

                    }
                    Spacer()
                }
            }
            pointsCard
            LifeOSCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    menuButton(.goals, icon: "target", title: "我的目标", sub: "学习 · 健康 · 生活")
                    menuButton(.report, icon: "chart.bar.doc.horizontal", title: "数据报告", sub: "尚未上线")
                    menuButton(.reminders, icon: "bell.fill", title: "智能提醒", sub: "尚未排程")
                    menuButton(.settings, icon: "gearshape.fill", title: "更多设置", sub: "")
                }
            }

        }
        .sheet(item: $sheet) { which in
            meDetail(which)
                .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private var pointsCard: some View {
        if let p = store.summary?.points, p.ok == true,
           (p.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            LifeOSCard { pointsBudgetContent(p) }
        } else {
            LifeOSCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ATSectionHeader(title: "积分预算", symbol: "wallet.pass")
                    if store.summary == nil, store.loadError == nil, store.loading {
                        ATLoadingRow(text: "积分数据加载中…")
                    } else {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: store.summary == nil && store.loadError != nil ? "积分数据加载失败，请稍后重试" : ((store.summary?.points?.ok == false || !((store.summary?.points?.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) ? "积分数据暂时不可用，请稍后再试" : (store.summary?.points?.stale == true ? "积分数据可能已过期" : "积分数据暂未获取")), actionTitle: nil, action: nil)
                    }
                }
            }
        }
    }

    private func pointsBudgetContent(_ p: LifeOSSummary.PointsPart) -> some View {
        let rawBudget = p.teamBudget.map { Double($0) }
        let budget = rawBudget.flatMap { $0 > 0 ? $0 : nil }
        let usedRatio = (p.todayUsed != nil && budget != nil) ? min(max(p.todayUsed! / budget!, 0), 1) : nil
        let overBudget = p.todayUsed != nil && rawBudget != nil && p.todayUsed! > rawBudget!
        return VStack(alignment: .leading, spacing: Space.md) {
            ATSectionHeader(title: "预算", symbol: "wallet.pass")
            if p.stale == true {
                ATStatusDot(color: Palette.warn, text: "数据可能已过期")
            }

            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text("今日已用").font(Typo.bodyText).foregroundStyle(Palette.dim)
                    Spacer()
                    if let used = p.todayUsed {
                        Text(String(format: "%.2f", used))
                            .font(Typo.ui(16, .semibold))
                            .foregroundStyle(Palette.text)
                        if let total = p.teamBudget {
                            Text(" / \(total) 分")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                        } else {
                            Text(" 分").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    } else {
                        Text("—").font(Typo.ui(16, .semibold)).foregroundStyle(Palette.dim)
                    }
                }
                if let usedRatio {
                    ProgressView(value: usedRatio)
                        .tint(overBudget ? Palette.warn : Palette.accent)
                        .accessibilityLabel("今日预算使用进度")
                    if let used = p.todayUsed, let rawBudget = p.teamBudget {
                        Text(overBudget
                             ? "已超出 \(String(format: "%.2f", used - Double(rawBudget))) 分"
                             : "剩余 \(String(format: "%.2f", max(Double(rawBudget) - used, 0))) 分")
                            .font(Typo.auxText).monospacedDigit()
                            .foregroundStyle(overBudget ? Palette.warn : Palette.dim)
                    }
                } else {
                    Text(p.teamBudget == nil ? "未设置团队预算，暂不计算剩余额度" : (budget == nil ? "团队预算非正数，暂不计算使用进度" : "今日用量暂无，暂不计算使用进度"))
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                }
            }

            Divider().overlay(Palette.stroke)

            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.sm) {
                    Text("宝宝额度").font(Typo.bodyText).foregroundStyle(Palette.dim)
                    Spacer()
                    if let used = p.babyUsed {
                        Text(p.babyBudget.map { String(format: "%.2f", used) + " / \($0) 分" } ?? String(format: "已用 %.2f 分", used))
                            .font(Typo.ui(14, .semibold)).monospacedDigit().foregroundStyle(Palette.text)
                    } else {
                        Text(p.babyBudget == nil ? "未单独记账" : "暂未获取")
                            .font(Typo.ui(14, .semibold)).foregroundStyle(Palette.dim)
                    }
                }
                if let bn = p.babyNote, !bn.isEmpty {
                    Text(bn).font(Typo.auxText).foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider().overlay(Palette.stroke)

            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text("账户余额").font(Typo.bodyText).foregroundStyle(Palette.dim)
                    Spacer()
                    if let bal = p.balance {
                        Text(String(format: "%.2f", bal))
                            .font(Typo.ui(16, .semibold)).monospacedDigit().foregroundStyle(Palette.text)
                    } else {
                        Text((p.balanceError ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "暂未获取" : "获取失败")
                            .font(Typo.ui(14, .semibold)).foregroundStyle(Palette.dim)
                    }
                }
                if p.balance != nil {
                    Text(!(p.balanceError ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "账户余额更新失败，以上数值可能不是最新"
                         : (p.balanceNote.flatMap { $0.isEmpty ? nil : $0 } ?? "账户余额与今日预算分开计算"))
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let note = p.note, !note.isEmpty {
                Text(note).font(Typo.auxText).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func menuButton(_ which: LifeOSMeSheet, icon: String, title: String, sub: String) -> some View {
        Button { sheet = which } label: {
            HStack(spacing: Space.md) {
                Image(systemName: icon).foregroundStyle(Palette.accent).frame(width: 24)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(Typo.bodyText).foregroundStyle(Palette.text)
                    if !sub.isEmpty {
                        Text(sub).font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.dim).accessibilityHidden(true)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sub.isEmpty ? title : "\(title)，\(sub)")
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
    private var navTitle: String {
        switch which {
        case .goals: return "我的目标"
        case .report: return "数据报告"
        case .reminders: return "智能提醒"
        case .settings: return "更多设置"
        }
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
                    .monospacedDigit()
                case .report:
                    Section("数据报告") {
                        Text("第二期功能，尚未上线。")
                    }
                case .reminders:
                    Section("智能提醒") {

                        Text("晨报/晚复盘时间待妈妈确定；确定前不发送任何 LifeOS 提醒。")
                    }
                case .settings:
                    Section("服务器配置") {
                        let cfg = AppStore.shared.config
                        LabeledContent("服务器", value: cfg.isReady ? "已配置" : "未配置")
                        Text("修改服务器地址与访问令牌请到 AllTime 设置页。")
                    }
                }
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
