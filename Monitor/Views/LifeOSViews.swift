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
                    out.append(LifeOSDailyMetric(date: day, value: sum.map { Int($0.rounded()) }))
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
    @State private var appeared = false
    func body(content: Content) -> some View {
        content
            .environment(\.lifeOSAppeared, appeared || reduceMotion)
            .onAppear { scheduleAppear() }
            .onChange(of: active) { _, now in
                if now { scheduleAppear() }
            }
            .onChange(of: reduceMotion) { _, reduce in
                if reduce { appeared = true }
            }
    }

    private func scheduleAppear() {
        guard active, !reduceMotion, !appeared else { return }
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
    var format: (Double) -> String
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        Text(format(value))
            .monospacedDigit()
    }
}

/// 数字滚动：有真实数值时从 0 滚动到目标；nil 由调用方显示「暂无/未记录」，绝不滚动成 0。
private struct LifeOSRollingNumber: View {
    var target: Double?
    var format: (Double) -> String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeOSAppeared) private var appeared
    @State private var shown: Double = 0
    @State private var entered = false

    var body: some View {
        if let target {
            RollingNumberText(value: shown, format: format)
                .onAppear {
                    if reduceMotion {
                        shown = target
                        entered = true
                    } else if appeared && !entered {
                        // 数据先到、页签后激活：同样从 0 滚到目标
                        entered = true
                        shown = 0
                        withAnimation(lifeOSSpring(reduceMotion)) { shown = target }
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
                    else { withAnimation(lifeOSSpring(reduceMotion)) { shown = newValue } }
                }
                .onChange(of: reduceMotion) { _, reduce in
                    if reduce { shown = target }
                }
        } else {
            Text("—").foregroundStyle(.white.opacity(0.6))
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

/// 卡片按压弹性 + 触摸位置倾斜视差。用 simultaneousGesture 低侵入叠加，
/// 不阻塞 ScrollView 纵向滚动。减少动态效果时仅保留极轻按压反馈、不倾斜。
private struct LifeOSCardPressModifier: ViewModifier {
    var cornerRadius: CGFloat
    var enabled: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressing = false
    @State private var tilt: CGSize = .zero
    @State private var size: CGSize = .zero

    private func clamp(_ v: CGFloat) -> CGFloat { min(max(v, -1), 1) }

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            interactive(content)
        } else {
            content
        }
    }

    private func interactive(_ content: Content) -> some View {
        content
            .scaleEffect(pressing ? (reduceMotion ? 0.99 : 0.975) : 1)
            .rotation3DEffect(.degrees(Double(tilt.height) * (reduceMotion ? 0 : 3.5)),
                              axis: (x: 1, y: 0, z: 0), perspective: 0.55)
            .rotation3DEffect(.degrees(Double(-tilt.width) * (reduceMotion ? 0 : 3.5)),
                              axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            .overlay {
                // 高光视差：跟随触摸位置的小块柔光，不拦截点击
                if pressing && !reduceMotion {
                    GeometryReader { geo in
                        let w = max(geo.size.width, 1), h = max(geo.size.height, 1)
                        RadialGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0)],
                                       center: .init(x: min(max((tilt.width + 1) / 2, 0), 1),
                                                     y: min(max((tilt.height + 1) / 2, 0), 1)),
                                       startRadius: 2, endRadius: max(w, h) * 0.55)
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    }
                    .allowsHitTesting(false)
                }
            }
            .background {
                GeometryReader { geo in
                    Color.clear.preference(key: LifeOSCardSizeKey.self, value: geo.size)
                }
            }
            .onPreferenceChange(LifeOSCardSizeKey.self) { size = $0 }
            .onDisappear { pressing = false; tilt = .zero }
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.35, dampingFraction: 0.68), value: pressing)
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .interactiveSpring(response: 0.3, dampingFraction: 0.8), value: tilt)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        // 手指大幅移动（纵向滚动）时立即回正，避免滚动中一直保持按压态
                        if abs(value.translation.height) > 24 || abs(value.translation.width) > 24 {
                            pressing = false
                            tilt = .zero
                            return
                        }
                        if !pressing { pressing = true }
                        guard !reduceMotion, size.width > 0, size.height > 0 else { return }
                        // 以卡片中心为原点，归一化到 [-1, 1]
                        let nx = clamp((value.location.x / size.width) * 2 - 1)
                        let ny = clamp((value.location.y / size.height) * 2 - 1)
                        tilt = CGSize(width: nx, height: ny)
                    }
                    .onEnded { _ in
                        pressing = false
                        tilt = .zero
                    }
            )
    }
}

/// 一次性粒子爆发：待办完成时触发，Canvas 绘制 20 粒、约 0.8 秒自动清理。
/// 不使用 Timer：由 Animatable 进度驱动，结束后视图被移除。
private struct LifeOSBurst: View {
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

    init(interactive: Bool = true, @ViewBuilder content: () -> Content) {
        self.interactive = interactive
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(.ultraThinMaterial.opacity(0.55))
            .background(LifeOSStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(LifeOSStyle.stroke, lineWidth: 1))
            .overlay {
                // 流光只裁在卡片内，不遮挡文字
                GlassSheen(cornerRadius: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .opacity(0.6)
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
            Circle().stroke(Color.white.opacity(0.25), lineWidth: 9)
            if let p = target {
                AnimatableRing(progress: shown, color: color)
                    .onAppear {
                        if reduceMotion {
                            shown = p; entered = true
                        } else if appeared && !entered {
                            entered = true
                            withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(delay)) { shown = p }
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
                        else { withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) { shown = newP } }
                    }
                    .onChange(of: reduceMotion) { _, reduce in
                        if reduce { shown = p }
                    }
            }
            Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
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
                else { withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { height = newTarget } }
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

// MARK: 背景（蓝紫渐变缓慢流动）

/// 全屏铺底的蓝紫渐变。流动只靠两层渐变叠层的 offset 动画（轻量 transform），
/// 不重建大模糊、不触发整页重算；减少动态效果时静止。
private struct LifeOSFlowingBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        .onAppear { startIfNeeded() }
        .onChange(of: reduceMotion) { _, reduce in
            if reduce { drift = false } else { startIfNeeded() }
        }
    }

    private func startIfNeeded() {
        guard !reduceMotion, !drift else { return }
        withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
            drift = true
        }
    }
}

// MARK: 根（五页签）

private struct LifeOSTabSpec: Identifiable {
    var id: Int
    var title: String
    var icon: String
}

struct LifeOSRootView: View {
    @StateObject private var store = LifeOSStore()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab = 0

    private static let tabs: [LifeOSTabSpec] = [
        .init(id: 0, title: "首页", icon: "house.fill"),
        .init(id: 1, title: "学习", icon: "book.fill"),
        .init(id: 2, title: "健康", icon: "heart.fill"),
        .init(id: 3, title: "生活", icon: "square.grid.2x2.fill"),
        .init(id: 4, title: "我的", icon: "person.crop.circle.fill"),
    ]

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LifeOSFlowingBackground()
            GeometryReader { geo in
                ZStack {
                    // 五个页面常驻，只切换透明度/位移：保留各页状态（输入框、滚动、待办等）
                    LifeOSHomeView(store: store).lifeOSAppear(active: tab == 0)
                        .tabLayer(0, current: tab, width: geo.size.width, reduceMotion: reduceMotion)
                    LifeOSStudyView(store: store).lifeOSAppear(active: tab == 1)
                        .tabLayer(1, current: tab, width: geo.size.width, reduceMotion: reduceMotion)
                    LifeOSHealthView(store: store).lifeOSAppear(active: tab == 2)
                        .tabLayer(2, current: tab, width: geo.size.width, reduceMotion: reduceMotion)
                    LifeOSLifeView(store: store).lifeOSAppear(active: tab == 3)
                        .tabLayer(3, current: tab, width: geo.size.width, reduceMotion: reduceMotion)
                    LifeOSMeView(store: store).lifeOSAppear(active: tab == 4)
                        .tabLayer(4, current: tab, width: geo.size.width, reduceMotion: reduceMotion)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.42, dampingFraction: 0.86), value: tab)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 26)).foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 4)
            }
            .padding(.top, 54).padding(.trailing, 16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .task {
            await store.refresh()
            await store.refreshHealth()
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(Self.tabs) { spec in
                Button {
                    guard tab != spec.id else { return }
                    tab = spec.id
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: spec.icon)
                            .font(.system(size: 17, weight: tab == spec.id ? .semibold : .regular))
                        Text(spec.title).font(.caption2)
                    }
                    .foregroundStyle(tab == spec.id ? Color.white : Color.white.opacity(0.62))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .background(.ultraThinMaterial.opacity(0.6))
        .background(Color.black.opacity(0.18))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5)
        }
    }
}

private extension View {
    /// 五页签分层：选中页在中间；未选中页按方向偏移并淡出，形成有方向性的切换过渡。
    func tabLayer(_ index: Int, current: Int, width: CGFloat, reduceMotion: Bool) -> some View {
        let selected = index == current
        let direction: CGFloat = index < current ? -1 : 1
        let offset: CGFloat = selected ? 0 : (reduceMotion ? 0 : direction * width * 0.18)
        return self
            .opacity(selected ? 1 : 0)
            .offset(x: offset)
            .allowsHitTesting(selected)
            .accessibilityHidden(!selected)
            .zIndex(selected ? 1 : 0)
    }
}

private struct LifeOSScreen<Content: View>: View {
    var title: String
    var icon: String
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            // 背景由 LifeOSRootView 统一铺底（流动渐变）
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
                .padding(.bottom, 96)
            }
            .scrollIndicators(.hidden)
        }
        .background(Color.clear)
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
            // 背景由 LifeOSRootView 统一铺底（蓝紫流动渐变）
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
                                       number: studyMinutes,
                                       format: { String(format: "%.0f 分钟", $0) },
                                       fallback: "暂无",
                                       delay: 0.0,
                                       sub: "目标 2h")
                            Spacer()
                            ringColumn(icon: "figure.run", color: .teal,
                                       progress: store.steps.map { Double($0) / 6000 },
                                       title: "运动",
                                       number: store.steps.map { Double($0) },
                                       format: { "\(Int($0.rounded())) 步" },
                                       fallback: "暂无",
                                       delay: 0.12,
                                       sub: "目标 6k")
                            Spacer()
                            ringColumn(icon: "fork.knife", color: .green,
                                       progress: store.dietKcal > 0 ? Double(store.dietKcal) / 1400 : nil,
                                       title: "饮食热量",
                                       number: store.dietKcal > 0 ? Double(store.dietKcal) : nil,
                                       format: { "\(Int($0.rounded())) kcal" },
                                       fallback: "未记录",
                                       delay: 0.24,
                                       sub: "目标 1400")
                        }
                    }
                    LifeOSCard(interactive: false) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("今日待办 · \(store.todos.count)").font(.headline).foregroundStyle(.white)
                            if store.todos.isEmpty {
                                LifeOSEmpty(text: "还没有待办，在下面加一条")
                            }
                            ForEach(store.todos) { todo in
                                LifeOSTodoRow(todo: todo,
                                              onToggle: { store.toggleTodo(todo) },
                                              onDelete: { store.deleteTodo(todo) })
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
                .padding(18).padding(.bottom, 96)
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.refresh(); await store.refreshHealth() }
        }
    }
    private func ringColumn(icon: String, color: Color, progress: Double?,
                            title: String, number: Double?, format: @escaping (Double) -> String,
                            fallback: String, delay: Double, sub: String) -> some View {
        VStack(spacing: 6) {
            LifeOSRing(progress: progress, color: color, icon: icon, delay: delay)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.85))
            if number != nil {
                LifeOSRollingNumber(target: number, format: format)
                    .font(.headline).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.65)
            } else {
                Text(fallback).font(.headline).foregroundStyle(.white)
            }
            Text(sub).font(.caption2).foregroundStyle(.white.opacity(0.7))
        }
        .frame(width: 96)
    }
}

/// 待办行：勾选从未完成 -> 已完成时触发一次性粒子爆发（约 0.8 秒后自动清理）。
private struct LifeOSTodoRow: View {
    var todo: LifeOSTodo
    var onToggle: () -> Void
    var onDelete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = false
    @State private var burstProgress: Double = 0

    var body: some View {
        HStack {
            Button {
                let willComplete = !todo.done
                onToggle()
                if willComplete && !reduceMotion { fireBurst() }
            } label: {
                Image(systemName: todo.done ? "checkmark.square.fill" : "square")
                    .foregroundStyle(todo.done ? .green : .white)
            }
            Text(todo.title)
                .foregroundStyle(.white)
                .strikethrough(todo.done, color: .white.opacity(0.6))
            Spacer()
            Button { onDelete() } label: {
                Image(systemName: "trash").foregroundStyle(.white.opacity(0.6))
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
        withAnimation(.easeOut(duration: 0.8)) {
            burstProgress = 1
        } completion: {
            burst = false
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
            ForEach(Array(week.indices), id: \.self) { index in
                let d = week[index]
                let mins = d.minutes
                VStack(spacing: 4) {
                    Text(mins.map { String(format: "%.0f", $0) } ?? "—")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.75))
                    if let m = mins {
                        // 真实数据：从 0 生长到目标高度，按日错峰；减少动态效果直接到终态
                        GrowingBar(target: max(6, min(90, m / maxMin * 90)),
                                   color: d.date == week.last?.date ? Color.cyan : Color.white.opacity(0.55),
                                   delay: Double(index) * 0.06)
                    } else {
                        // nil 不画成 0 分钟柱子，用低透明度占位表示「暂无」，不参与生长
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
                    Text("近 7 日步数趋势").font(.headline).foregroundStyle(.white)
                    if let trendNote = store.trendNote {
                        LifeOSEmpty(text: trendNote)
                    }
                    if !store.weekSteps.isEmpty && store.weekSteps.contains(where: { $0.value != nil }) {
                        LifeOSStepTrend(points: store.weekSteps)
                    } else if store.trendNote == nil && store.weekSteps.isEmpty {
                        LifeOSEmpty(text: "暂无近 7 日步数数据")
                    }
                }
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

    private var dayFormat: (Date) -> String {
        let f = DateFormatter(); f.dateFormat = "M/d"
        return { f.string(from: $0) }
    }

    private func position(index: Int, value: Int, size: CGSize) -> CGPoint {
        let n = max(points.count - 1, 1)
        let x = size.width * CGFloat(index) / CGFloat(n)
        let y = size.height * (1 - CGFloat(value) / CGFloat(maxValue))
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
                    .stroke(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    line
                        .trim(from: 0, to: reduceMotion ? 1 : progress)
                        .stroke(LinearGradient(colors: [.cyan, .teal], startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                    ForEach(Array(points.indices), id: \.self) { i in
                        let p = points[i]
                        if let v = p.value {
                            let pt = position(index: i, value: v, size: size)
                            Circle()
                                .fill(Color.white)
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
                            .font(.system(size: 9)).foregroundStyle(.white.opacity(p.value == nil ? 0.45 : 0.85))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(dayFormat(p.date))
                            .font(.system(size: 8)).foregroundStyle(.white.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("数据来自 HealthKit 步数；— 表示当天无数据（未补 0）")
                .font(.caption2).foregroundStyle(.white.opacity(0.65))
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
