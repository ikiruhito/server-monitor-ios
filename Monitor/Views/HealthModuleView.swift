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
            if r.data.ok != true || r.data.error != nil {
                let raw = r.data.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = r.data.error != nil ? "体重数据不可用" : (r.data.ok == nil ? "体重数据状态未知" : "体重数据不可用")
                error = (raw?.isEmpty == false ? raw : nil) ?? fallback
            } else if r.data.items != nil {
                apply(r.data)
                error = nil
            } else {
                error = "体重数据状态未知"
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
        guard let items = newList.items else { return }
        list = newList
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
            if r.data.ok != true || r.data.error != nil {
                let raw = r.data.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = r.data.error != nil ? "保存失败" : (r.data.ok == nil ? "保存结果未知" : "保存失败")
                error = (raw?.isEmpty == false ? raw : nil) ?? fallback
                return false
            } else if r.data.items != nil {
                apply(r.data)
                error = nil
                return true
            } else {
                error = "保存结果未知"
                return false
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
            if r.data.ok != true || r.data.error != nil {
                let raw = r.data.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = r.data.error != nil ? "删除失败" : (r.data.ok == nil ? "删除结果未知" : "删除失败")
                error = (raw?.isEmpty == false ? raw : nil) ?? fallback
            } else if r.data.items != nil {
                apply(r.data)
                error = nil
            } else {
                error = "删除结果未知"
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

struct HealthRecordItem: Decodable, Identifiable {
    let id: String
    let type: String?
    let date: String?
    let time: String?
    let value: Double?
    let unit: String?
    let systolic: Double?
    let diastolic: Double?
    let pulse: Double?
    let context: String?
    let food: String?
    let note: String?
}

struct HealthRecordsResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [HealthRecordItem]?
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
            if r.data.ok != true || r.data.error != nil {
                let raw = r.data.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = r.data.error != nil ? "血糖数据不可用" : (r.data.ok == nil ? "血糖数据状态未知" : "血糖数据不可用")
                error = (raw?.isEmpty == false ? raw : nil) ?? fallback
            } else if r.data.items != nil {
                apply(r.data)
                error = nil
            } else {
                error = "血糖数据状态未知"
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
        guard let items = newList.items else { return }
        list = newList
        recentItems = HealthModuleView.recentGlucoseItems(items)
        chartPoints = HealthModuleView.glucoseChartPoints(items)
    }

    func add(value: Double, context: String, note: String? = nil) async -> Bool {
        guard !isSaving, !isDeleting, !isLoading else { return false }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return false
        }
        isSaving = true
        defer { isSaving = false }
        var payload: [String: Any] = ["value_mmol": value, "context": context]
        if let note, !note.isEmpty {
            payload["note"] = note
        }
        do {
            let r: (data: GlucoseList, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthGlucose, body: payload)
            if r.data.ok != true || r.data.error != nil {
                let raw = r.data.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = r.data.error != nil ? "保存失败" : (r.data.ok == nil ? "保存结果未知" : "保存失败")
                error = (raw?.isEmpty == false ? raw : nil) ?? fallback
                return false
            } else if r.data.items != nil {
                apply(r.data)
                error = nil
                return true
            } else {
                error = "保存结果未知"
                return false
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
            if r.data.ok != true || r.data.error != nil {
                let raw = r.data.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = r.data.error != nil ? "删除失败" : (r.data.ok == nil ? "删除结果未知" : "删除失败")
                error = (raw?.isEmpty == false ? raw : nil) ?? fallback
            } else if r.data.items != nil {
                apply(r.data)
                error = nil
            } else {
                error = "删除结果未知"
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
    @AppStorage("alltime.health.allergens") private var allergenText = "牛奶、牛羊肉"
    @State private var showingAllergyEditor = false
    @State private var allergenDraft = ""
    @State private var selectedTrendDate: Date?
    @State private var showTrendDetails = false
    @State private var showWeightRecords = false
    @State private var showGlucoseRecords = false
    @State private var pendingWeightDelete: WeightEntry?
    @State private var pendingGlucoseDelete: GlucoseEntry?
    @State private var postprandialDuration = ""
    @State private var healthRecords: [HealthRecordItem] = []
    @State private var healthRecordsFailed = false
    @State private var healthRecordsUnknown = true
    @State private var isLoadingHealthRecords = false
    @State private var isRefreshingAll = false

    private var weightDeleteConfirmation: Binding<Bool> {
        Binding(get: { pendingWeightDelete != nil }, set: { if !$0 { pendingWeightDelete = nil } })
    }

    private var glucoseDeleteConfirmation: Binding<Bool> {
        Binding(get: { pendingGlucoseDelete != nil }, set: { if !$0 { pendingGlucoseDelete = nil } })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.md) {
                    healthSummaryPanel
                    if !(life.healthNote?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                        todayPanel
                    }
                    photoAndAllergyPanel
                    weightPanel
                    glucosePanel
                    trendPanel
                    healthRecordsPanel
                    Text("数据用于个人记录与趋势参考，不提供医疗诊断。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.xs)
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("健康")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .refreshable { await refreshAll() }
            .task(id: tabActive) {
                guard tabActive else { return }
                await refreshAll()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, tabActive else { return }
                Task { await refreshAll() }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await refreshAll() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(life.healthLoading || isRefreshingAll)
                    .accessibilityLabel("更新健康数据")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .confirmationDialog("删除这条体重记录？", isPresented: weightDeleteConfirmation, presenting: pendingWeightDelete) { item in
            Button("删除", role: .destructive) { Task { await weight.delete(id: item.id) } }
            Button("取消", role: .cancel) { }
        } message: { item in
            Text("\(Self.humanDayLabel(item.date)) · \(String(format: "%.1f", item.kg)) kg，删除后不可恢复。")
        }
        .confirmationDialog("删除这条血糖记录？", isPresented: glucoseDeleteConfirmation, presenting: pendingGlucoseDelete) { item in
            Button("删除", role: .destructive) { Task { await glucose.delete(id: item.id) } }
            Button("取消", role: .cancel) { }
        } message: { item in
            Text("\(Self.glucoseTimeLabel(item.measuredAt)) · \(String(format: "%.1f", item.valueMmol)) mmol/L，删除后不可恢复。")
        }
        .sheet(isPresented: $showingAllergyEditor) {
            NavigationStack {
                Form {
                    Section {
                        TextField("例如：牛奶、牛羊肉", text: $allergenDraft)
                            .textInputAutocapitalization(.never)
                    } header: {
                        Text("过敏提醒")
                    } footer: {
                        Text("多项请用逗号分隔；留空表示暂不设置过敏提醒。饮食识别时仍需核对配料。")
                    }
                }
                .navigationTitle("编辑过敏提醒")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showingAllergyEditor = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            allergenText = allergenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            showingAllergyEditor = false
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func refreshAll() async {
        guard !isRefreshingAll else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }
        await life.refreshHealth()
        await weight.load()
        await glucose.load()
        await loadHealthRecords()
    }

    private func loadHealthRecords() async {
        guard !isLoadingHealthRecords else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            healthRecordsFailed = true
            healthRecordsUnknown = false
            return
        }
        isLoadingHealthRecords = true
        defer { isLoadingHealthRecords = false }
        do {
            let r: (data: HealthRecordsResponse, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.healthRecords)
            if r.data.ok == nil && r.data.error == nil {
                healthRecordsFailed = false
                healthRecordsUnknown = true
            } else if r.data.ok != true || r.data.error != nil {
                healthRecordsFailed = true
                healthRecordsUnknown = false
            } else if let items = r.data.items {
                let otherRecords = items.filter { $0.type != "weight" && $0.type != "glucose" }
                healthRecords = Array(otherRecords.sorted { lhs, rhs in
                    let leftDate = lhs.date ?? ""
                    let rightDate = rhs.date ?? ""
                    if leftDate != rightDate { return leftDate > rightDate }
                    let leftTime = lhs.time ?? ""
                    let rightTime = rhs.time ?? ""
                    return leftTime == rightTime ? lhs.id > rhs.id : leftTime > rightTime
                }.prefix(10))
                healthRecordsFailed = false
                healthRecordsUnknown = false
            } else {
                healthRecordsFailed = false
                healthRecordsUnknown = true
            }
        } catch {
            healthRecordsFailed = true
            healthRecordsUnknown = false
        }
    }

    private var healthRecordsPanel: some View {
        Group {
            if !healthRecords.isEmpty || healthRecordsFailed || healthRecordsUnknown || isLoadingHealthRecords {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ATSectionHeader(title: "其他健康记录", symbol: "clock.arrow.circlepath")
                        if isLoadingHealthRecords {
                            ATLoadingRow(text: healthRecords.isEmpty ? "正在读取…" : "正在更新…")
                        }
                        if (healthRecordsFailed || healthRecordsUnknown) && (!isLoadingHealthRecords || !healthRecords.isEmpty) {
                            HStack(spacing: Space.sm) {
                                Label(healthRecordsFailed ? (healthRecords.isEmpty ? "其他健康记录读取失败" : "本次未更新，以下为上次记录") : (healthRecords.isEmpty ? "其他健康记录状态未知" : "本次状态未知，以下为上次记录"), systemImage: "exclamationmark.circle")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.warn)
                                Spacer(minLength: Space.xs)
                                Button("重试") { Task { await loadHealthRecords() } }
                                    .font(Typo.ui(13, .medium))
                                    .foregroundStyle(Palette.accent)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .disabled(isLoadingHealthRecords)
                            }
                        }
                        ForEach(healthRecords) { item in
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                                    Text(Self.healthRecordTypeLabel(item.type))
                                        .font(Typo.ui(14, .semibold))
                                        .foregroundStyle(Palette.text)
                                    Spacer(minLength: Space.xs)
                                    Text(Self.healthRecordValueText(item))
                                        .font(Typo.mono(14, .regular))
                                        .foregroundStyle(Palette.text)
                                }
                                let detail = Self.healthRecordDetailText(item)
                                if !detail.isEmpty {
                                    Text(detail)
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, Space.xxs)
                        }
                    }
                }
            }
        }
    }

    private static func healthRecordTypeLabel(_ type: String?) -> String {
        switch type {
        case "weight": return "体重"
        case "glucose": return "血糖"
        case "blood_pressure": return "血压"
        case "heart_rate": return "心率"
        case "temperature": return "体温"
        case "food": return "饮食"
        default: return "其他记录"
        }
    }

    private static func recordNumberText(_ value: Double) -> String {
        value.rounded() == value ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }

    private static func healthRecordValueText(_ item: HealthRecordItem) -> String {
        let fallbackUnit: String?
        switch item.type {
        case "weight": fallbackUnit = "kg"
        case "glucose": fallbackUnit = "mmol/L"
        case "blood_pressure": fallbackUnit = "mmHg"
        case "heart_rate": fallbackUnit = "次/分"
        case "temperature": fallbackUnit = "°C"
        default: fallbackUnit = nil
        }
        let rawUnit = item.unit?.trimmingCharacters(in: .whitespaces)
        let unit = (rawUnit?.isEmpty == false) ? rawUnit : fallbackUnit
        let suffix = unit.map { " \($0)" } ?? ""
        if item.type == "blood_pressure" {
            guard item.systolic != nil || item.diastolic != nil else { return "—" }
            let high = item.systolic.map(recordNumberText) ?? "—"
            let low = item.diastolic.map(recordNumberText) ?? "—"
            return "\(high)/\(low)\(suffix.isEmpty ? " mmHg" : suffix)"
        }
        guard let value = item.value else { return "—" }
        return recordNumberText(value) + suffix
    }

    private static func healthRecordDetailText(_ item: HealthRecordItem) -> String {
        let datePart: String
        if let date = item.date {
            datePart = humanDayLabel(date)
        } else {
            datePart = "日期未知"
        }
        let timePart: String
        if let rawTime = item.time, rawTime.count >= 5 {
            let chars = Array(rawTime.prefix(5))
            timePart = chars[0].isNumber && chars[1].isNumber && chars[2] == ":" && chars[3].isNumber && chars[4].isNumber ? String(rawTime.prefix(5)) : ""
        } else {
            timePart = ""
        }
        let scene: String?
        switch item.context {
        case "fasting": scene = "空腹"
        case "postprandial": scene = "餐后"
        case "random": scene = "随机"
        default: scene = nil
        }
        return [datePart, timePart, scene ?? "", item.food ?? "", item.note ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var photoAndAllergyPanel: some View {
        let allergens = allergenText
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "、" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return VStack(spacing: Space.xs) {
            HealthPhotoEntryButton {
                Task {
                    await weight.load()
                    await glucose.load()
                    await loadHealthRecords()
                }
            }
            HStack(spacing: Space.sm) {
                Image(systemName: allergens.isEmpty ? "info.circle" : "exclamationmark.triangle.fill")
                    .foregroundStyle(allergens.isEmpty ? Palette.dim : Palette.warn)
                Text(allergens.isEmpty ? "未设置过敏提醒" : "过敏提醒：\(allergens.joined(separator: "、"))")
                    .font(Typo.auxText)
                    .foregroundStyle(allergens.isEmpty ? Palette.dim : Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.xs)
                Button("编辑") {
                    allergenDraft = allergenText
                    showingAllergyEditor = true
                }
                .font(Typo.ui(13, .medium))
                .foregroundStyle(Palette.accent)
                .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .background((allergens.isEmpty ? Palette.dim : Palette.warn).opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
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
                    healthSummaryColumn("步数", life.steps.map { Self.groupedInt($0) } ?? "—", unit: nil)
                    healthSummaryColumn("活动", life.activeKcal.map { Self.groupedInt($0) } ?? "—", unit: life.activeKcal == nil ? nil : "千卡")
                    healthSummaryColumn("睡眠", life.sleepMinutes.map { String(format: "%.1f", Double($0) / 60) } ?? "—", unit: life.sleepMinutes == nil ? nil : "小时")
                }
                if life.sleepMinutes == nil && (life.steps != nil || life.activeKcal != nil) && (life.healthNote?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) && !life.healthLoading {
                    Text("睡眠暂无数据")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                if life.healthLoading {
                    Divider()
                    HStack(spacing: Space.xs) {
                        Text("正在更新…")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        Spacer(minLength: 0)
                    }
                } else if (life.healthNote?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) && life.steps != nil && life.activeKcal != nil && life.sleepMinutes != nil {
                    Divider()
                    OverviewStatusBanner()
                }
            }
        }
    }

    private func healthSummaryColumn(_ label: String, _ value: String, unit: String?) -> some View {
        VStack(alignment: .center, spacing: Space.xs) {
            HStack(alignment: .lastTextBaseline, spacing: Space.xxs) {
                Text(value)
                    .font(Typo.coreNumber)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(Palette.text)
                if let unit {
                    Text(unit)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
            }
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label)：\(value)\(unit.map { " \($0)" } ?? "")")
    }

    private var todayPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "健康数据状态", symbol: "heart.fill")
                if let note = life.healthNote, !note.contains("未授权") {
                    let hasData = life.steps != nil || life.activeKcal != nil || life.sleepMinutes != nil
                    let oldSuffix = (hasData && !note.contains("上次成功数据")) ? "，当前为上次成功数据" : ""
                    Text(note + oldSuffix).font(Typo.auxText).foregroundStyle(Palette.dim)
                }
                if let note = life.healthNote, note.contains("未授权") {
                    ATStatusDot(color: Palette.warn, text: note)
                        .accessibilityLabel("健康数据状态：\(note)")
                    if (life.steps != nil || life.activeKcal != nil || life.sleepMinutes != nil) && !note.contains("上次成功数据") {
                        Text("当前为上次成功数据")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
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
                HStack {
                    ATSectionHeader(title: "近 7 日步数", symbol: "chart.bar.fill")
                    Spacer(minLength: Space.xs)
                    Text("步")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
                if life.weekSteps.isEmpty {
                    if life.healthLoading {
                        ATLoadingRow(text: "正在更新…")
                    } else {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            Text([life.trendNote, life.healthNote].compactMap { value -> String? in value?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? "近 7 日暂无步数数据")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                            Button("重新更新") { Task { await refreshAll() } }
                                .font(Typo.ui(14, .medium))
                                .foregroundStyle(Palette.accent)
                                .frame(minHeight: 44)
                        }
                    }
                } else {
                    let items = life.weekSteps
                    let recorded = items.compactMap { item -> Int? in item.value }
                    if recorded.isEmpty {
                        if life.healthLoading {
                            ATLoadingRow(text: "正在更新…")
                        } else {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                Text([life.trendNote, life.healthNote].compactMap { value -> String? in value?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? "近 7 日暂无步数数据")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                Button("重新更新") { Task { await refreshAll() } }
                                    .font(Typo.ui(14, .medium))
                                    .foregroundStyle(Palette.accent)
                                    .frame(minHeight: 44)
                            }
                        }
                    } else {
                        let selected = items.first(where: { $0.date == selectedTrendDate })
                            ?? items[items.count - 1]
                        let latestDate = items.last?.date
                        let average = Int((Double(recorded.reduce(0, +)) / Double(recorded.count)).rounded())
                        let maxSteps = max(recorded.max() ?? 0, 1)
                        if life.healthLoading {
                            ATLoadingRow(text: "正在更新…")
                        }
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(Self.dayLabel(selected.date)) · \(selected.value.map { Self.groupedInt($0) } ?? "无数据")\(selected.value == nil ? "" : " 步")")
                                .font(Typo.ui(14, .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: Space.xs)
                            Text("日均 \(Self.groupedInt(average))")
                                .font(Typo.auxText)
                                .monospacedDigit()
                                .foregroundStyle(Palette.dim)
                        }
                        if let note = [life.trendNote, life.healthNote]
                            .compactMap({ value -> String? in
                                guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
                                return text
                            })
                            .first, !life.healthLoading {
                            let oldSuffix = note.contains("上次成功数据") ? "" : "，当前为上次成功数据"
                            HStack(spacing: Space.sm) {
                                Label(note + oldSuffix, systemImage: "exclamationmark.circle")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: Space.xs)
                                Button("重新更新") { Task { await refreshAll() } }
                                    .font(Typo.ui(13, .medium))
                                    .foregroundStyle(Palette.accent)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                        }
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(items) { day in
                                Button {
                                    selectedTrendDate = day.date
                                } label: {
                                    VStack(spacing: Space.xs) {
                                        ZStack(alignment: .bottom) {
                                            RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                                                .fill(Palette.fieldBackground)
                                                .frame(height: 112)
                                            if let value = day.value {
                                                RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                                                    .fill(day.date == latestDate ? Palette.accent : Palette.accent.opacity(0.38))
                                                    .frame(height: max(4, 112 * Double(value) / Double(maxSteps)))
                                            }
                                        }
                                        .overlay(alignment: .top) {
                                            if day.date == selected.date {
                                                Capsule().fill(Palette.accent).frame(width: 16, height: 3).offset(y: -5)
                                            }
                                        }
                                        .overlay {
                                            if day.value == nil {
                                                Text("无数据")
                                                    .font(Typo.ui(9))
                                                    .foregroundStyle(Palette.dim)
                                            }
                                        }
                                        Text(Self.axisDayLabel(day.date))
                                            .font(Typo.auxText)
                                            .foregroundStyle(day.date == selected.date ? Palette.text : Palette.dim)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.6)
                                    }
                                    .padding(.horizontal, 1)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .frame(maxWidth: .infinity)
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(Self.dayLabel(day.date))，\(day.value.map { "\(Self.groupedInt($0)) 步" } ?? "无数据")")
                                .accessibilityAddTraits(day.date == selected.date ? [.isSelected] : [])
                            }
                        }
                        DisclosureGroup("每日明细", isExpanded: $showTrendDetails) {
                            VStack(spacing: Space.xs) {
                                ForEach(items) { day in
                                    HStack {
                                        Text(Self.dayLabel(day.date)).foregroundStyle(Palette.dim)
                                        Spacer()
                                        Text(day.value.map { "\(Self.groupedInt($0)) 步" } ?? "无数据")
                                            .monospacedDigit()
                                            .foregroundStyle(day.value == nil ? Palette.inactive : Palette.text)
                                    }
                                    .font(Typo.auxText)
                                    .frame(minHeight: 32)
                                }
                            }
                            .padding(.top, Space.xs)
                        }
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
        }
    }

    private var weightPanel: some View {
        let recentItems = weight.recentItems
        return ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    ATSectionHeader(title: "体重", symbol: "scalemass.fill")
                    Text(String(format: "目标 %.0f kg · 增肌", targetKg))
                        .font(Typo.auxText)
                        .monospacedDigit()
                        .foregroundStyle(Palette.dim)
                }
                if let latest = weight.latestEntry ?? recentItems.first {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(alignment: .lastTextBaseline, spacing: Space.xs) {
                            Text(String(format: "%.1f", latest.kg))
                                .font(Typo.ui(32, .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Palette.text)
                            Text("kg").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                        Text("\(Self.humanDayLabel(latest.date))记录")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("最近体重 \(String(format: "%.1f", latest.kg)) 公斤，\(Self.humanDayLabel(latest.date))")
                    let target = targetKg
                    let delta = target - latest.kg
                    Text(abs(delta) < 0.05 ? "已到目标体重" : delta > 0 ? String(format: "距目标还差 %.1f kg", delta) : String(format: "已高于目标 %.1f kg", abs(delta)))
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                } else if (weight.isLoading && weight.list == nil) || (isRefreshingAll && weight.list == nil && weight.error == nil) {
                    ATLoadingRow(text: "正在读取…")
                } else if weight.list == nil && weight.error == nil {
                    Text("体重数据状态未知")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                } else if weight.list != nil && weight.error == nil && !weight.isLoading {
                    Text("暂无体重记录")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
                if weight.isLoading && weight.list != nil {
                    ATLoadingRow(text: "正在更新…")
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("今日体重").font(Typo.auxText).foregroundStyle(Palette.dim)
                    HStack(spacing: Space.sm) {
                        LuxuryTextField("68.5", text: $kgText, keyboard: .decimalPad)
                            .frame(minHeight: 44)
                            .accessibilityLabel("今日体重，单位 kg")
                        Text("kg").font(Typo.auxText).foregroundStyle(Palette.dim)
                        Button("记录") {
                            let submittedText = kgText
                            guard let kg = weightInputValue else { return }
                            Task {
                                if await weight.add(kg: kg), kgText == submittedText {
                                    kgText = ""
                                }
                            }
                        }
                        .buttonStyle(LuxuryButtonStyle())
                        .frame(minWidth: 72, minHeight: 44)
                        .disabled(weightInputValue == nil || weight.isLoading || weight.isSaving || weight.isDeleting)
                    }
                    if let hint = weightInputHint {
                        Text(hint).font(Typo.auxText).foregroundStyle(Palette.warn)
                    }
                }
                if weight.error != nil && (!weight.isLoading || weight.latestEntry != nil || !recentItems.isEmpty) {
                    HStack {
                        Label((weight.latestEntry == nil && recentItems.isEmpty) ? (weight.error.flatMap { value -> String? in value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value } ?? "操作失败，请重试") : ((weight.error?.contains("未知") == true) ? "\(weight.error ?? "")，当前为上次成功数据" : "操作未完成，当前为上次成功数据"), systemImage: "exclamationmark.circle")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Space.xs)
                        Button("重新读取") { Task { await weight.load() } }
                            .font(Typo.ui(13, .medium))
                            .foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                weightChart
                if let newest = weight.latestEntry ?? recentItems.first,
                   let previous = recentItems.first(where: { $0.date < newest.date }) {
                    Text("较上一条 " + String(format: "%+.1f kg", newest.kg - previous.kg))
                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                }
                if !recentItems.isEmpty {
                    DisclosureGroup("查看记录（最近 \(recentItems.count) 条）", isExpanded: $showWeightRecords) {
                        VStack(spacing: 0) {
                            ForEach(recentItems) { item in
                                HStack(spacing: Space.sm) {
                                    Text(Self.humanDayLabel(item.date)).font(Typo.auxText).foregroundStyle(Palette.dim)
                                    Spacer(minLength: Space.xs)
                                    Text(String(format: "%.1f kg", item.kg))
                                        .font(Typo.mono(15, .regular)).foregroundStyle(Palette.text)
                                    Button(role: .destructive) { pendingWeightDelete = item } label: {
                                        Image(systemName: "trash").font(Typo.ui(14))
                                    }
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                    .foregroundStyle(Palette.danger)
                                    .accessibilityLabel("删除 \(Self.humanDayLabel(item.date)) 的体重记录")
                                    .disabled(weight.isDeleting || weight.isSaving || weight.isLoading)
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .frame(minHeight: 44, alignment: .leading)
                }
            }
        }
    }

    private var weightInputValue: Double? {
        let normalized = kgText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "，", with: ".")
        guard let value = Double(normalized), value.isFinite, value > 0 else { return nil }
        return value
    }

    private var weightInputHint: String? {
        guard !kgText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, weightInputValue == nil else { return nil }
        return "请输入大于 0 的有效数值"
    }

    private var glucoseInputValue: Double? {
        let normalized = glucoseText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "，", with: ".")
        guard let value = Double(normalized), value.isFinite, value > 0 else { return nil }
        return value
    }

    private var glucoseInputHint: String? {
        guard !glucoseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, glucoseInputValue == nil else { return nil }
        return "请输入大于 0 的有效数值"
    }

    /// 体重列表按 date（yyyy-MM-dd）降序取最近 10 条，不依赖服务器返回顺序
    fileprivate static func recentWeightItems(_ items: [WeightEntry]?) -> [WeightEntry] {
        guard let items else { return [] }
        return Array(items.sorted { $0.date > $1.date }.prefix(10))
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd EEE"
        f.timeZone = shanghaiTimeZone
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

    private static let axisDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d"
        f.timeZone = shanghaiTimeZone
        f.locale = Locale(identifier: "zh_CN")
        return f
    }()

    private static let humanDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        f.timeZone = shanghaiTimeZone
        f.locale = Locale(identifier: "zh_CN")
        return f
    }()

    private static func axisDayLabel(_ date: Date) -> String {
        axisDayFormatter.string(from: date)
    }

    private static func humanDayLabel(_ raw: String) -> String {
        if let date = parseDay(raw) ?? parseISO8601(raw) {
            return humanDayFormatter.string(from: date)
        }
        return "日期未知"
    }

    private static let groupedNumberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "zh_CN")
        return f
    }()

    private static func groupedInt(_ value: Int) -> String {
        groupedNumberFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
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
        default: return "情境未注明"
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
        guard let d = parseISO8601(measuredAt) else { return "时间未知" }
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
        let pts: [WeightChartPoint] = items.compactMap { item -> WeightChartPoint? in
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
        let pts: [GlucoseChartPoint] = items.compactMap { item -> GlucoseChartPoint? in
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
                ATSectionHeader(title: "血糖", symbol: "drop.fill")
                if let latest = glucose.list?.latest ?? recentItems.first {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        HStack(alignment: .lastTextBaseline, spacing: Space.xs) {
                            Text(String(format: "%.1f", latest.valueMmol))
                                .font(Typo.ui(32, .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Palette.text)
                            Text("mmol/L").font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                        Text("最近记录 · \(Self.glucoseContextLabel(latest.context)) · \(Self.glucoseTimeLabel(latest.measuredAt))")
                            .font(Typo.auxText)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(Palette.dim)
                        if let note = latest.note, !note.isEmpty {
                            Text(note)
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("最近血糖 \(String(format: "%.1f", latest.valueMmol)) mmol/L，\(Self.glucoseContextLabel(latest.context))，\(Self.glucoseTimeLabel(latest.measuredAt))")
                } else if (glucose.isLoading && glucose.list == nil) || (isRefreshingAll && glucose.list == nil && glucose.error == nil) {
                    ATLoadingRow(text: "血糖数据读取中…")
                } else if glucose.list == nil && glucose.error == nil {
                    Text("血糖数据状态未知")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                } else if glucose.list != nil && glucose.error == nil && !glucose.isLoading && !isRefreshingAll {
                    Text("暂无血糖记录")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
                if (glucose.isLoading || isRefreshingAll) && (glucose.list != nil || !recentItems.isEmpty) {
                    ATLoadingRow(text: "正在更新…")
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
                    .onChange(of: glucoseContext) { _, newContext in
                        if newContext != "postprandial" {
                            postprandialDuration = ""
                        }
                    }
                    if glucoseContext == "postprandial" {
                        Picker("餐后时长", selection: $postprandialDuration) {
                            Text("不填").tag("")
                            Text("约30分钟").tag("约30分钟")
                            Text("约1小时").tag("约1小时")
                            Text("约1.5小时").tag("约1.5小时")
                            Text("约2小时").tag("约2小时")
                            Text("约3小时").tag("约3小时")
                        }
                        .font(Typo.auxText)
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .accessibilityLabel("餐后时长，可不填")
                    }
                    HStack(spacing: Space.sm) {
                        LuxuryTextField("5.6", text: $glucoseText, keyboard: .decimalPad)
                            .frame(minHeight: 44)
                            .accessibilityLabel("血糖数值，单位 mmol/L")
                        Text("mmol/L").font(Typo.auxText).foregroundStyle(Palette.dim)
                        Button("记录") {
                            let submittedText = glucoseText
                            let submittedContext = glucoseContext
                            let submittedDuration = postprandialDuration
                            let note = submittedContext == "postprandial" && !submittedDuration.isEmpty ? "餐后\(submittedDuration)" : nil
                            guard let value = glucoseInputValue else { return }
                            Task {
                                if await glucose.add(value: value, context: submittedContext, note: note) {
                                    if glucoseText == submittedText {
                                        glucoseText = ""
                                    }
                                    if postprandialDuration == submittedDuration {
                                        postprandialDuration = ""
                                    }
                                }
                            }
                        }
                        .buttonStyle(LuxuryButtonStyle())
                        .frame(minWidth: 72, minHeight: 44)
                        .disabled(glucoseInputValue == nil || glucose.isLoading || glucose.isSaving || glucose.isDeleting)
                    }
                    if let hint = glucoseInputHint {
                        Text(hint).font(Typo.auxText).foregroundStyle(Palette.warn)
                    }
                }
                if glucose.error != nil {
                    HStack(spacing: Space.sm) {
                        Label((glucose.list?.latest == nil && recentItems.isEmpty) ? (glucose.error.flatMap { value -> String? in value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value } ?? "操作失败，请重试") : ((glucose.error?.contains("未知") == true) ? "\(glucose.error ?? "")，当前为上次成功数据" : "操作未完成，当前为上次成功数据"), systemImage: "exclamationmark.circle")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Space.xs)
                        Button("重新读取") { Task { await glucose.load() } }
                            .font(Typo.ui(13, .medium))
                            .foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                glucoseChart
                if !recentItems.isEmpty {
                    DisclosureGroup("查看记录（最近 \(recentItems.count) 条）", isExpanded: $showGlucoseRecords) {
                        VStack(spacing: 0) {
                            ForEach(recentItems) { item in
                                HStack(spacing: Space.sm) {
                                    VStack(alignment: .leading, spacing: Space.xxs) {
                                        Text(String(format: "%.1f mmol/L", item.valueMmol))
                                            .font(Typo.mono(15, .regular)).foregroundStyle(Palette.text)
                                        Text("\(Self.glucoseContextLabel(item.context)) · \(Self.glucoseTimeLabel(item.measuredAt))")
                                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                                        if let note = item.note, !note.isEmpty {
                                            Text(note)
                                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .accessibilityElement(children: .combine)
                                    Spacer(minLength: Space.xs)
                                    Button(role: .destructive) {
                                        pendingGlucoseDelete = item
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
                        .padding(.top, Space.xs)
                    }
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .frame(minHeight: 44, alignment: .leading)
                }
            }
        }
    }
}
