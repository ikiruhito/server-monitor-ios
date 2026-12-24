import SwiftUI
import UIKit
import Charts

// MARK: - AllTime 步骤5 健康栏
//
// 今日步数/活动消耗/睡眠走 HealthKit 设备端真读（复用 LifeOSStore，不上传）；
// 7 日步数趋势同源，无数据日期如实显示「—」不补 0。
// 体重手动录入存服务器 health 域（health/weight），衔接增肌目标 70kg。
// 数据没有就显示暂无，不编造。

extension SuperAppEndpoint {
    static let healthWeight = base + "/health/weight"
    static let healthWeightDelete = base + "/health/weight/delete"
    static let healthGlucose = base + "/health/glucose"
    static let healthGlucoseDelete = base + "/health/glucose/delete"
    static let healthRecords = base + "/health/records"
}

struct WeightEntry: Decodable, Identifiable, Equatable {
    let id: String
    let date: String
    let kg: Double
    let note: String?
}

struct WeightList: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [WeightEntry]?
    let latest: WeightEntry?
    let targetKg: Double?
    let deltaToTarget: Double?
    enum CodingKeys: String, CodingKey {
        case ok, error, items, latest
        case targetKg = "target_kg"
        case deltaToTarget = "delta_to_target"
    }
}

struct WeightChartPoint: Identifiable, Equatable {
    let id: String
    let date: Date
    let kg: Double
}

struct GlucoseChartPoint: Identifiable, Equatable {
    let id: String
    let date: Date
    let value: Double
    let contextLabel: String
}

@MainActor
final class HealthWeightStore: ObservableObject {
    @Published private(set) var list: WeightList?
    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published private(set) var isDeleting = false
    @Published var error: String?

    func load() async {
        guard !isLoading, !isSaving, !isDeleting else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let r: (data: WeightList, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.healthWeight)
            if r.data.ok == false {
                error = r.data.error?.message ?? "体重数据不可用"
            } else {
                apply(r.data)
                error = nil
            }
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "读取体重失败"
        }
    }

    private(set) var recentItems: [WeightEntry] = []
    private(set) var latestEntry: WeightEntry?
    private(set) var chartPoints: [WeightChartPoint] = []

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }()

    private func apply(_ newList: WeightList) {
        list = newList
        let items = newList.items ?? []
        recentItems = HealthModuleView.recentWeightItems(items)
        latestEntry = newList.latest ?? items.max(by: { $0.date < $1.date })
        chartPoints = HealthModuleView.weightChartPoints(items)
    }

    func add(kg: Double) async -> Bool {
        guard !isSaving, !isDeleting, !isLoading else { return false }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return false
        }
        isSaving = true
        defer { isSaving = false }
        let dateString = Self.dayFormatter.string(from: Date())
        do {
            let r: (data: WeightList, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthWeight,
                                   body: ["date": dateString, "kg": kg])
            if r.data.ok == false {
                error = r.data.error?.message ?? "保存失败"
                return false
            } else {
                apply(r.data)
                error = nil
                return true
            }
        } catch let e as SuperAppAPIError {
            error = e.message
            return false
        } catch {
            self.error = "保存体重失败"
            return false
        }
    }

    func delete(id: String) async {
        guard !isDeleting, !isSaving, !isLoading else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return
        }
        isDeleting = true
        defer { isDeleting = false }
        do {
            let r: (data: WeightList, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthWeightDelete, body: ["id": id])
            if r.data.ok == false {
                error = r.data.error?.message ?? "删除失败"
            } else {
                apply(r.data)
                error = nil
            }
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "删除失败"
        }
    }
}

struct GlucoseEntry: Decodable, Identifiable, Equatable {
    let id: String
    let measuredAt: String
    let valueMmol: Double
    let context: String
    let note: String?
    let createdAt: String?
    enum CodingKeys: String, CodingKey {
        case id, context, note
        case measuredAt = "measured_at"
        case valueMmol = "value_mmol"
        case createdAt = "created_at"
    }
}

struct GlucoseList: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [GlucoseEntry]?
    let latest: GlucoseEntry?
}

@MainActor
final class HealthGlucoseStore: ObservableObject {
    @Published private(set) var list: GlucoseList?
    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published private(set) var isDeleting = false
    @Published var error: String?

    func load() async {
        guard !isLoading, !isSaving, !isDeleting else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let r: (data: GlucoseList, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.healthGlucose)
            if r.data.ok == false {
                error = r.data.error?.message ?? "血糖数据不可用"
            } else {
                apply(r.data)
                error = nil
            }
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "读取血糖失败"
        }
    }

    private(set) var recentItems: [GlucoseEntry] = []
    private(set) var chartPoints: [GlucoseChartPoint] = []

    private func apply(_ newList: GlucoseList) {
        list = newList
        let items = newList.items ?? []
        recentItems = HealthModuleView.recentGlucoseItems(items)
        chartPoints = HealthModuleView.glucoseChartPoints(items)
    }

    func add(value: Double, context: String) async -> Bool {
        guard !isSaving, !isDeleting, !isLoading else { return false }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return false
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let r: (data: GlucoseList, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthGlucose,
                                   body: ["value_mmol": value, "context": context])
            if r.data.ok == false {
                error = r.data.error?.message ?? "保存失败"
                return false
            } else {
                apply(r.data)
                error = nil
                return true
            }
        } catch let e as SuperAppAPIError {
            error = e.message
            return false
        } catch {
            self.error = "保存血糖失败"
            return false
        }
    }

    func delete(id: String) async {
        guard !isDeleting, !isSaving, !isLoading else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return
        }
        isDeleting = true
        defer { isDeleting = false }
        do {
            let r: (data: GlucoseList, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthGlucoseDelete, body: ["id": id])
            if r.data.ok == false {
                error = r.data.error?.message ?? "删除失败"
            } else {
                apply(r.data)
                error = nil
            }
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "删除失败"
        }
    }
}

struct HealthModuleView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.superAppTabActive) private var tabActive
    @StateObject private var life = LifeOSStore()
    @StateObject private var weight = HealthWeightStore()
    @StateObject private var glucose = HealthGlucoseStore()
    @State private var kgText = ""
    @State private var glucoseText = ""
    @SceneStorage("perf3.health.glucoseContext") private var glucoseContext = "fasting"

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.md) {
                    OverviewStatusBanner()
                    healthSummaryPanel
                    if life.healthNote != nil {
                        todayPanel
                    }
                    HealthPhotoEntryButton {
                        Task {
                            await weight.load()
                            await glucose.load()
                        }
                    }
                    trendPanel
                    weightPanel
                    glucosePanel
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, 92)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("健康")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await life.refreshHealth()
                await weight.load()
                await glucose.load()
            }
            .task(id: tabActive) {
                guard tabActive else { return }
                await life.refreshHealth()
                await weight.load()
                await glucose.load()
            }
            .onChange(of: scenePhase) { _, phase in
                // 跨天 / 切后台回来：刷新 HealthKit、体重与血糖（均有进行中防重）
                guard phase == .active, tabActive else { return }
                Task {
                    await life.refreshHealth()
                    await weight.load()
                    await glucose.load()
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
        }
        .background(Palette.bg.ignoresSafeArea())
    }

    /// 服务器 latest 缺失时用列表最新一条兜底，避免有记录却显示空态
    private var latestWeight: WeightEntry? {
        weight.latestEntry
    }

    /// 目标体重统一来源：服务器未返回时回退 70kg
    private static let defaultTargetKg: Double = 70

    private var targetKg: Double {
        weight.list?.targetKg ?? Self.defaultTargetKg
    }

    private var healthSummaryPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "健康总览", symbol: "heart.text.square")
                HStack(spacing: 0) {
                    healthSummaryColumn("步数", life.steps.map { "\($0)" } ?? "—")
                    healthSummaryColumn("活动 kcal", life.activeKcal.map { "\($0)" } ?? "—")
                    healthSummaryColumn("睡眠 h", life.sleepMinutes.map { String(format: "%.1f", Double($0) / 60) } ?? "—")
                }
                if life.sleepMinutes == nil {
                    Text("睡眠暂无记录")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
    }

    private func healthSummaryColumn(_ label: String, _ value: String) -> some View {
        VStack(alignment: .center, spacing: Space.xs) {
            Text(value)
                .font(Typo.coreNumber)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(Palette.text)
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label)：\(value)")
    }

    private var todayPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "健康数据状态", symbol: "heart.fill")
                if let note = life.healthNote, !note.contains("未授权") {
                    Text(note).font(Typo.auxText).foregroundStyle(Palette.dim)
                }
                if let note = life.healthNote, note.contains("未授权") {
                    ATStatusDot(color: Palette.warn, text: note)
                        .accessibilityLabel("健康数据状态：\(note)")
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Button("授权读取健康数据") {
                            Task { await life.requestHealthAuthorization() }
                        }
                        .font(Typo.ui(14))
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        Button("前往系统设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(Typo.ui(14))
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
        }
    }

    private var trendPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "近 7 日步数", symbol: "chart.line.uptrend.xyaxis")
                if life.weekSteps.isEmpty {
                    if life.healthLoading {
                        ATLoadingRow(text: "读取中…")
                    } else {
                        ATEmptyState(symbol: "figure.walk", message: life.trendNote ?? "还没有近 7 日步数数据", actionTitle: nil, action: nil)
                    }
                } else {
                    let recorded = life.weekSteps.compactMap { $0.value }
                    let average = recorded.isEmpty ? nil : recorded.reduce(0, +) / recorded.count
                    let total = recorded.reduce(0, +)
                    let maxSteps = max(recorded.max() ?? 0, 1)
                    HStack(spacing: Space.lg) {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(average.map { "\($0)" } ?? "—")
                                .font(Typo.ui(22, .semibold)).monospacedDigit().foregroundStyle(Palette.text)
                            Text("有记录日均步")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(recorded.isEmpty ? "—" : "\(total)")
                                .font(Typo.ui(22, .semibold)).monospacedDigit().foregroundStyle(Palette.text)
                            Text("累计步数")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(alignment: .bottom, spacing: Space.xs) {
                        ForEach(life.weekSteps) { day in
                            VStack(spacing: Space.xs) {
                                Text(day.value.map { "\($0)" } ?? "—")
                                    .font(Typo.auxText).monospacedDigit()
                                    .foregroundStyle(day.value == nil ? Palette.inactive : Palette.dim)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                ZStack(alignment: .bottom) {
                                    Rectangle()
                                        .fill(Palette.fieldBackground)
                                        .frame(height: 88)
                                    Rectangle()
                                        .fill(day.value == nil ? Palette.inactive.opacity(0.35) : Palette.accent)
                                        .frame(height: day.value.map { max(4, 88 * Double($0) / Double(maxSteps)) } ?? 3)
                                }
                                .frame(maxWidth: .infinity)
                                Text(Self.shortDayLabel(day.date))
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(Self.dayLabel(day.date))：\(day.value.map { "\($0) 步" } ?? "无记录")")
                        }
                    }
                    Text("仅汇总已有记录，缺失日期不补零")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
            }
        }
    }

    private var weightPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ATSectionHeader(title: "体重 · 增肌", symbol: "scalemass.fill")
                    Text(String(format: "目标 %.0f kg", targetKg))
                        .font(Typo.auxText)
                        .monospacedDigit()
                        .foregroundStyle(Palette.dim)
                }
                if let latest = latestWeight {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(String(format: "%.1f", latest.kg))
                            .font(Typo.ui(32, .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.text)
                        Text("最近体重 kg · \(latest.date)")
                            .font(Typo.auxText)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(Palette.dim)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("最近体重 \(String(format: "%.1f", latest.kg)) 公斤，日期 \(latest.date)")
                    let target = targetKg
                    // 服务器 delta_to_target 缺失时用 target - latest 本地兜底
                    let delta = weight.list?.deltaToTarget ?? (target - latest.kg)
                    MetricRow(label: String(format: "距 %.0fkg 目标", target),
                              value: delta <= 0 ? "已达标" : String(format: "还差 %.1f kg", delta))
                        .font(Typo.mono(14))
                        .frame(minHeight: 44)
                } else if weight.list == nil && weight.error == nil {
                    ATLoadingRow(text: "体重数据读取中…")
                } else if weight.list != nil && weight.error == nil {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "scalemass")
                            .font(Typo.ui(18))
                            .foregroundStyle(Palette.dim)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("暂无体重记录")
                                .font(Typo.ui(14, .medium)).foregroundStyle(Palette.text)
                            Text(String(format: "录入后与 %.0f kg 目标对比，并形成趋势", targetKg))
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: Space.sm) {
                    LuxuryTextField("今日体重 kg，如 68.5", text: $kgText, keyboard: .decimalPad)
                        .frame(minHeight: 44)
                        .accessibilityLabel("今日体重，单位公斤")
                    Button("记录体重") {
                        let submittedText = kgText
                        let normalized = submittedText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "，", with: ".")
                        guard let kg = Double(normalized), (30...300).contains(kg) else {
                            weight.error = "请输入 30–300 之间的体重"
                            return
                        }
                        Task {
                            if await weight.add(kg: kg), kgText == submittedText { kgText = "" }
                        }
                    }
                    .buttonStyle(LuxuryButtonStyle())
                    .frame(minWidth: 96, minHeight: 44)
                    .disabled(kgText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || weight.isLoading || weight.isSaving || weight.isDeleting)
                }
                if let error = weight.error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("错误：\(error)")
                }
                weightChart
                let recentItems = weight.recentItems
                if recentItems.count >= 2, let newest = recentItems.first, let oldest = recentItems.last {
                    let change = newest.kg - oldest.kg
                    Text("近 \(recentItems.count) 条变化 " + String(format: "%+.1f kg", change))
                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                }
                if !recentItems.isEmpty {
                    Divider()
                    ForEach(recentItems) { item in
                        HStack(spacing: Space.sm) {
                            Text(item.date).font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                            Spacer(minLength: Space.xs)
                            Text(String(format: "%.1f kg", item.kg))
                                .font(Typo.mono(15, .regular)).foregroundStyle(Palette.text)
                            Button(role: .destructive) {
                                Task { await weight.delete(id: item.id) }
                            } label: {
                                Image(systemName: "trash").font(Typo.ui(14))
                            }
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .foregroundStyle(Palette.danger)
                            .background(Palette.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                            .accessibilityLabel("删除 \(item.date) 的体重记录")
                            .disabled(weight.isDeleting || weight.isSaving || weight.isLoading)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
        }
    }

    /// 体重列表按 date（yyyy-MM-dd）降序取最近 10 条，不依赖服务器返回顺序
    fileprivate static func recentWeightItems(_ items: [WeightEntry]?) -> [WeightEntry] {
        guard let items else { return [] }
        return Array(items.sorted { $0.date > $1.date }.prefix(10))
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd EEE"
        f.locale = Locale(identifier: "zh_CN")
        return f
    }()

    private static func dayLabel(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private static let shortDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        f.locale = Locale(identifier: "zh_CN")
        return f
    }()

    private static func shortDayLabel(_ date: Date) -> String {
        shortDayFormatter.string(from: date)
    }

    // MARK: - 日期解析 / 展示

    private static let shanghaiTimeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone.current

    private static let shanghaiCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = shanghaiTimeZone
        return cal
    }()

    private static let parseDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = shanghaiTimeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }()

    /// 体重 date 为 yyyy-MM-dd，按上海时区解析为当天 0 点
    private static func parseDay(_ s: String) -> Date? {
        parseDayFormatter.date(from: s)
    }

    /// measured_at 为带时区 ISO8601（如 +08:00），兼容带/不带小数秒
    private static let iso8601WithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let iso8601Plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let iso8601Micro: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }()

    private static func parseISO8601(_ s: String) -> Date? {
        if let d = iso8601WithFraction.date(from: s) { return d }
        if let d = iso8601Plain.date(from: s) { return d }
        return iso8601Micro.date(from: s)
    }

    private static func glucoseContextLabel(_ context: String) -> String {
        switch context {
        case "fasting": return "空腹"
        case "postprandial": return "餐后"
        case "random": return "随机"
        default: return context
        }
    }

    /// measured_at 显示为 MM-dd HH:mm（Asia/Shanghai），解析失败如实回显原串
    private static let glucoseTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        f.timeZone = shanghaiTimeZone
        f.locale = Locale(identifier: "zh_CN")
        return f
    }()

    private static func glucoseTimeLabel(_ measuredAt: String) -> String {
        guard let d = parseISO8601(measuredAt) else { return measuredAt }
        return glucoseTimeFormatter.string(from: d)
    }

    /// 血糖列表按 measured_at 降序取最近 10 条，不依赖服务器返回顺序
    fileprivate static func recentGlucoseItems(_ items: [GlucoseEntry]?) -> [GlucoseEntry] {
        guard let items else { return [] }
        let sorted = items.map { item in
            (item, parseISO8601(item.measuredAt) ?? .distantPast)
        }.sorted { lhs, rhs in
            if lhs.1 == rhs.1 { return lhs.0.id > rhs.0.id }
            return lhs.1 > rhs.1
        }
        return Array(sorted.prefix(10).map { $0.0 })
    }

    // MARK: - 体重折线图（近 30 天）

    fileprivate static func weightChartPoints(_ items: [WeightEntry]) -> [WeightChartPoint] {
        let cal = shanghaiCalendar
        let today = cal.startOfDay(for: Date())
        guard let cutoff = cal.date(byAdding: .day, value: -29, to: today) else { return [] }
        let pts: [WeightChartPoint] = items.compactMap { item in
            guard let d = parseDay(item.date), d >= cutoff else { return nil }
            return WeightChartPoint(id: item.id, date: d, kg: item.kg)
        }
        return pts.sorted { $0.date < $1.date }
    }

    private struct WeightChartView: View, Equatable {
        let points: [WeightChartPoint]

        static func == (lhs: WeightChartView, rhs: WeightChartView) -> Bool {
            lhs.points == rhs.points
        }

        var body: some View {
            if points.count < 2 {
                EmptyView()
            } else {
                Chart(points) { p in
                    LineMark(
                        x: .value("日期", p.date),
                        y: .value("体重", p.kg)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Palette.accent)
                    PointMark(
                        x: .value("日期", p.date),
                        y: .value("体重", p.kg)
                    )
                    .foregroundStyle(Palette.accent)
                    .symbolSize(24)
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month().day())
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisGridLine()
                        AxisValueLabel()
                    }
                }
                .frame(height: 160)
                .accessibilityLabel("近 30 天体重趋势折线图")
                .accessibilityValue("\(points.count) 个数据点")
                .accessibilityHint("展示日期与体重公斤数的变化趋势")
            }
        }
    }

    @ViewBuilder
    private var weightChart: some View {
        if weight.recentItems.isEmpty {
            EmptyView()
        } else {
            WeightChartView(points: weight.chartPoints)
        }
    }

    // MARK: - 血糖面板

    fileprivate static func glucoseChartPoints(_ items: [GlucoseEntry]) -> [GlucoseChartPoint] {
        let cal = shanghaiCalendar
        let today = cal.startOfDay(for: Date())
        let cutoff = cal.date(byAdding: .day, value: -29, to: today) ?? today
        let pts: [GlucoseChartPoint] = items.compactMap { item in
            guard let d = parseISO8601(item.measuredAt), d >= cutoff else { return nil }
            return GlucoseChartPoint(id: item.id,
                                     date: d,
                                     value: item.valueMmol,
                                     contextLabel: glucoseContextLabel(item.context))
        }
        return pts.sorted { $0.date < $1.date }
    }

    private struct GlucoseChartView: View, Equatable {
        let points: [GlucoseChartPoint]

        static func == (lhs: GlucoseChartView, rhs: GlucoseChartView) -> Bool {
            lhs.points == rhs.points
        }

        var body: some View {
            if points.count < 2 {
                EmptyView()
            } else {
                Chart(points) { p in
                    LineMark(
                        x: .value("时间", p.date),
                        y: .value("血糖", p.value),
                        series: .value("类型", p.contextLabel)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(by: .value("类型", p.contextLabel))
                    .symbol(by: .value("类型", p.contextLabel))
                    PointMark(
                        x: .value("时间", p.date),
                        y: .value("血糖", p.value)
                    )
                    .foregroundStyle(by: .value("类型", p.contextLabel))
                    .symbol(by: .value("类型", p.contextLabel))
                    .symbolSize(28)
                }
                .chartForegroundStyleScale(["空腹": Palette.accent, "餐后": Palette.warn, "随机": Palette.purple])
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month().day())
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisGridLine()
                        AxisValueLabel()
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading)
                .frame(height: 170)
                .accessibilityLabel("近 30 天血糖趋势图")
                .accessibilityValue("\(points.count) 个数据点")
                .accessibilityHint("按空腹、餐后和随机三种测量场景展示血糖变化")
            }
        }
    }

    @ViewBuilder
    private var glucoseChart: some View {
        if glucose.recentItems.isEmpty {
            EmptyView()
        } else {
            GlucoseChartView(points: glucose.chartPoints)
        }
    }

    private var glucosePanel: some View {
        let recentItems = glucose.recentItems
        return ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ATSectionHeader(title: "血糖", symbol: "drop.fill")
                    Text("单位 mmol/L")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
                if let latest = glucose.list?.latest ?? recentItems.first {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(String(format: "%.1f", latest.valueMmol))
                            .font(Typo.ui(32, .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.text)
                        Text("最近血糖 mmol/L · \(Self.glucoseContextLabel(latest.context)) · \(Self.glucoseTimeLabel(latest.measuredAt))")
                            .font(Typo.auxText)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(Palette.dim)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("最近血糖 \(String(format: "%.1f", latest.valueMmol)) mmol/L，\(Self.glucoseContextLabel(latest.context))，\(Self.glucoseTimeLabel(latest.measuredAt))")
                } else if glucose.list == nil && glucose.error == nil {
                    ATLoadingRow(text: "血糖数据读取中…")
                } else if glucose.list != nil && glucose.error == nil {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "drop")
                            .font(Typo.ui(18))
                            .foregroundStyle(Palette.dim)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("暂无血糖记录")
                                .font(Typo.ui(14, .medium)).foregroundStyle(Palette.text)
                            Text("数值单位为 mmol/L，请同时选择空腹、餐后或随机场景")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    Picker("测量场景", selection: $glucoseContext) {
                        Text("空腹").tag("fasting")
                        Text("餐后").tag("postprandial")
                        Text("随机").tag("random")
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    .accessibilityLabel("血糖测量场景")
                    HStack(spacing: Space.sm) {
                        LuxuryTextField("血糖 mmol/L，如 5.6", text: $glucoseText, keyboard: .decimalPad)
                            .frame(minHeight: 44)
                            .accessibilityLabel("血糖数值，单位 mmol/L")
                        Button("记录血糖") {
                            let submittedText = glucoseText
                            let submittedContext = glucoseContext
                            let normalized = submittedText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "，", with: ".")
                            guard let value = Double(normalized), (1.0...33.3).contains(value) else {
                                glucose.error = "请输入 1.0–33.3 之间的血糖值"
                                return
                            }
                            Task {
                                if await glucose.add(value: value, context: submittedContext), glucoseText == submittedText {
                                    glucoseText = ""
                                }
                            }
                        }
                        .buttonStyle(LuxuryButtonStyle())
                        .frame(minWidth: 96, minHeight: 44)
                        .disabled(glucoseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || glucose.isLoading || glucose.isSaving || glucose.isDeleting)
                    }
                }
                if let error = glucose.error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("错误：\(error)")
                }
                glucoseChart
                if !recentItems.isEmpty {
                    Divider()
                    ForEach(recentItems) { item in
                        HStack(spacing: Space.sm) {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(String(format: "%.1f mmol/L", item.valueMmol))
                                    .font(Typo.mono(15, .regular)).foregroundStyle(Palette.text)
                                Text("\(Self.glucoseContextLabel(item.context)) · \(Self.glucoseTimeLabel(item.measuredAt))")
                                    .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                            }
                            .accessibilityElement(children: .combine)
                            Spacer(minLength: Space.xs)
                            Button(role: .destructive) {
                                Task { await glucose.delete(id: item.id) }
                            } label: {
                                Image(systemName: "trash").font(Typo.ui(14))
                            }
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .foregroundStyle(Palette.danger)
                            .background(Palette.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                            .accessibilityLabel("删除 \(Self.glucoseTimeLabel(item.measuredAt)) 的血糖记录")
                            .disabled(glucose.isDeleting || glucose.isSaving || glucose.isLoading)
                        }
                        .frame(minHeight: 44)
                        .padding(.vertical, Space.xxs)
                    }
                }
            }
        }
    }
}
