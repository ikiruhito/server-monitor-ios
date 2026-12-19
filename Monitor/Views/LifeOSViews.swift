import SwiftUI
import HealthKit

// MARK: - LifeOS MVP（第一期）
// 数据原则：服务器聚合接口 /api/v1/lifeos/summary 给什么显示什么，
// 拿不到就空状态+原因，绝不编数字。健康数据走 HealthKit 真读。

// MARK: 模型

struct LifeOSSummary: Decodable {
    var generatedTs: Int?
    var anki: AnkiPart?
    var news: NewsPart?
    var points: PointsPart?
    var deeptutor: DeepTutorPart?
    enum CodingKeys: String, CodingKey {
        case generatedTs = "generated_ts", anki, news, points, deeptutor
    }
    struct AnkiPart: Decodable {
        var ok: Bool?
        var error: String?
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
            case ok, error, week
            case cardsTotal = "cards_total", dueReview = "due_review"
            case newCards = "new_cards", learning
            case todayReviews = "today_reviews", todayMinutes = "today_minutes"
            case totalHours = "total_hours", streakDays = "streak_days"
        }
    }
    struct WeekDay: Decodable, Identifiable {
        var date: String
        var reviews: Int
        var minutes: Double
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
        var note: String?
        enum CodingKeys: String, CodingKey {
            case ok, error, note, balance
            case todayUsed = "today_used", teamBudget = "team_budget"
            case babyBudget = "baby_budget", babyUsed = "baby_used"
        }
    }
    struct DeepTutorPart: Decodable {
        var ok: Bool?
        var status: String?
        var error: String?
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

    // ---- 本地记录（待办/喝水/饮食，按天存 UserDefaults）----
    private func loadLocal() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "lifeos.todos"),
           let list = try? JSONDecoder().decode([LifeOSTodo].self, from: data) {
            todos = list.filter { $0.day == todayKey }
        }
        waterML = d.integer(forKey: "lifeos.water.\(todayKey)")
        dietKcal = d.integer(forKey: "lifeos.diet.\(todayKey)")
    }
    private func saveLocal() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(todos) { d.set(data, forKey: "lifeos.todos") }
        d.set(waterML, forKey: "lifeos.water.\(todayKey)")
        d.set(dietKcal, forKey: "lifeos.diet.\(todayKey)")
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
            healthNote = "健康权限未授权：\(error.localizedDescription)"; return
        }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        steps = await sumQuantity(stepType, unit: .count(), from: start)
        activeKcal = await sumQuantity(energyType, unit: .kilocalorie(), from: start)
        sleepMinutes = await sleepDuration(from: cal.date(byAdding: .hour, value: -18, to: start) ?? start)
        if steps == nil && sleepMinutes == nil && activeKcal == nil {
            healthNote = "健康 App 里暂无今日数据（或未授权读取）"
        } else {
            healthNote = nil
        }
    }
    private func sumQuantity(_ type: HKQuantityType, unit: HKUnit, from: Date) async -> Int? {
        let pred = HKQuery.predicateForSamples(withStart: from, end: Date())
        return await withCheckedContinuation { cont in
            let q = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: pred,
                                      options: .cumulativeSum) { _, stats, _ in
                if let sum = stats?.sumQuantity() {
                    cont.resume(returning: Int(sum.doubleValue(for: unit).rounded()))
                } else { cont.resume(returning: nil) }
            }
            healthStore.execute(q)
        }
    }
    private func sleepDuration(from: Date) async -> Int? {
        let type = HKCategoryType(.sleepAnalysis)
        let pred = HKQuery.predicateForSamples(withStart: from, end: Date())
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: type, predicate: pred, limit: 200,
                                  sortDescriptors: [sort]) { _, samples, _ in
                guard let samples = samples as? [HKCategorySample], !samples.isEmpty else {
                    cont.resume(returning: nil); return
                }
                let asleep = samples.filter {
                    $0.value == HKCategoryValueSleepAnalysis.asleepCore.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepREM.rawValue
                    || $0.value == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
                }
                guard !asleep.isEmpty else { cont.resume(returning: nil); return }
                let secs = asleep.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
                cont.resume(returning: Int(secs / 60))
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
    var progress: Double
    var color: Color
    var icon: String
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.25), lineWidth: 9)
            Circle().trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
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
    var body: some View {
        ZStack {
            // 妈妈自己的雪景背景 + 渐变蒙版保证白字可读
            Image("lifeos-bg").resizable().scaledToFill().ignoresSafeArea()
            LinearGradient(colors: [Color.blue.opacity(0.45), Color.purple.opacity(0.55)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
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
                                       progress: (store.summary?.anki?.todayMinutes ?? 0) / 120,
                                       title: "今日学习",
                                       value: store.summary?.anki?.todayMinutes.map { String(format: "%.0f 分钟", $0) } ?? "暂无",
                                       sub: "目标 2h")
                            Spacer()
                            ringColumn(icon: "figure.run", color: .teal,
                                       progress: Double(store.steps ?? 0) / 6000,
                                       title: "运动",
                                       value: store.steps.map { "\($0) 步" } ?? "暂无",
                                       sub: "目标 6k")
                            Spacer()
                            ringColumn(icon: "fork.knife", color: .green,
                                       progress: Double(store.dietKcal) / 1400,
                                       title: "饮食热量",
                                       value: "\(store.dietKcal) kcal",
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
                    if let pushes = store.summary?.news?.todayPushes, !pushes.isEmpty {
                        LifeOSCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("今日大事").font(.headline).foregroundStyle(.white)
                                ForEach(pushes) { p in
                                    Text("• \(p.title)").font(.subheadline).foregroundStyle(.white.opacity(0.92))
                                }
                            }
                        }
                    }
                }
                .padding(18).padding(.bottom, 30)
            }
            .refreshable { await store.refresh(); await store.refreshHealth() }
        }
    }
    private func ringColumn(icon: String, color: Color, progress: Double,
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
                        Text(String(format: "%.0f 分钟", a.todayMinutes ?? 0))
                            .font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
                        Text("今日复习 \(a.todayReviews ?? 0) 张").font(.footnote)
                            .foregroundStyle(.white.opacity(0.85))
                        if let week = a.week, !week.isEmpty {
                            HStack(alignment: .bottom, spacing: 10) {
                                ForEach(week) { d in
                                    VStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(d.date == week.last?.date ? Color.cyan : Color.white.opacity(0.55))
                                            .frame(width: 22, height: max(6, min(90, d.minutes * 2.2)))
                                        Text(d.date).font(.caption2).foregroundStyle(.white.opacity(0.8))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                LifeOSCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Anki 牌组状态").font(.headline).foregroundStyle(.white)
                        row("待复习", "\(a.dueReview ?? 0) 张")
                        row("学习中", "\(a.learning ?? 0) 张")
                        row("新卡", "\(a.newCards ?? 0) 张")
                        row("总卡片", "\(a.cardsTotal ?? 0) 张")
                        row("DeepTutor", store.summary?.deeptutor?.ok == true ? "运行中" : "不可用")
                    }
                }
                HStack(spacing: 16) {
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("总学习时长").font(.caption).foregroundStyle(.white.opacity(0.85))
                            Text(String(format: "%.0f h", a.totalHours ?? 0))
                                .font(.title2.bold()).foregroundStyle(.white)
                        }
                    }
                    LifeOSCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("连续学习").font(.caption).foregroundStyle(.white.opacity(0.85))
                            Text("\(a.streakDays ?? 0) 天").font(.title2.bold()).foregroundStyle(.white)
                        }
                    }
                }
            } else {
                LifeOSCard {
                    LifeOSEmpty(text: store.summary?.anki?.error ?? store.loadError ?? "学习数据加载中…")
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
                    Text("\(store.dietKcal) kcal").font(.title.bold()).foregroundStyle(.white)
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
                        Text(store.sleepMinutes.map { "\($0 / 60)h \($0 % 60)min" } ?? "暂无")
                            .font(.headline).foregroundStyle(.white)
                        Text("目标 7.5h").font(.caption2).foregroundStyle(.white.opacity(0.7))
                    }.frame(maxWidth: .infinity)
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("本周学习").font(.headline).foregroundStyle(.white)
                    if let week = store.summary?.anki?.week {
                        let mins = week.reduce(0.0) { $0 + $1.minutes }
                        let reviews = week.reduce(0) { $0 + $1.reviews }
                        Text(String(format: "学习 %.0f 分钟 · 复习 %d 张", mins, reviews))
                            .foregroundStyle(.white.opacity(0.92))
                    } else {
                        LifeOSEmpty(text: "暂无本周学习数据")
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

struct LifeOSMeView: View {
    @ObservedObject var store: LifeOSStore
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
            if let p = store.summary?.points, p.ok == true {
                LifeOSCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("积分预算").font(.headline).foregroundStyle(.white)
                        HStack {
                            Text("今日已用").foregroundStyle(.white.opacity(0.9))
                            Spacer()
                            Text(String(format: "%.1f / %d 分", p.todayUsed ?? 0, p.teamBudget ?? 300))
                                .fontWeight(.semibold).foregroundStyle(.white)
                        }
                        ProgressView(value: min((p.todayUsed ?? 0) / Double(p.teamBudget ?? 300), 1))
                            .tint(.cyan)
                        HStack {
                            Text("宝宝额度").foregroundStyle(.white.opacity(0.9))
                            Spacer()
                            Text(p.babyUsed.map { String(format: "%.1f / %d 分", $0, p.babyBudget ?? 50) }
                                 ?? "未单独记账 / \(p.babyBudget ?? 50) 分")
                                .foregroundStyle(.white)
                        }
                        if let note = p.note {
                            Text(note).font(.caption).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
            } else {
                LifeOSCard {
                    LifeOSEmpty(text: store.summary?.points?.error ?? store.loadError ?? "积分数据加载中…")
                }
            }
            LifeOSCard {
                VStack(alignment: .leading, spacing: 14) {
                    menuRow(icon: "target", title: "我的目标", sub: "学习 · 健康 · 生活")
                    menuRow(icon: "chart.bar.doc.horizontal", title: "数据报告", sub: "第二期")
                    menuRow(icon: "bell.fill", title: "智能提醒", sub: "晨报时间待妈妈定")
                    menuRow(icon: "gearshape.fill", title: "更多设置", sub: "服务器配置在 NekoMoni 设置页")
                }
            }
            Text("更好的你，正在路上 ✨")
                .font(.footnote).foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }
    private func menuRow(icon: String, title: String, sub: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.cyan).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.white)
                Text(sub).font(.caption).foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.white.opacity(0.6))
        }
    }
}
