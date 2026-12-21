import SwiftUI

// MARK: - AllTime 步骤5 健康栏
//
// 今日步数/活动消耗/睡眠走 HealthKit 设备端真读（复用 LifeOSStore，不上传）；
// 7 日步数趋势同源，无数据日期如实显示「—」不补 0。
// 体重手动录入存服务器 health 域（health/weight），衔接增肌目标 70kg。
// 数据没有就显示暂无，不编造。

extension SuperAppEndpoint {
    static let healthWeight = base + "/health/weight"
    static let healthWeightDelete = base + "/health/weight/delete"
}

struct WeightEntry: Decodable, Identifiable {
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

@MainActor
final class HealthWeightStore: ObservableObject {
    @Published private(set) var list: WeightList?
    @Published private(set) var isLoading = false
    @Published var error: String?

    func load() async {
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let r: (data: WeightList, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.healthWeight)
            list = r.data
            error = r.data.ok == false ? (r.data.error?.message ?? "体重数据不可用") : nil
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "读取体重失败"
        }
    }

    func add(kg: Double) async {
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "尚未配置服务器"
            return
        }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        do {
            let r: (data: WeightList, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthWeight,
                                   body: ["date": f.string(from: Date()), "kg": kg])
            list = r.data
            error = r.data.ok == false ? (r.data.error?.message ?? "保存失败") : nil
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "保存体重失败"
        }
    }

    func delete(id: String) async {
        guard let api = SuperAppAPI(config: AppStore.shared.config) else { return }
        do {
            let r: (data: WeightList, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthWeightDelete, body: ["id": id])
            list = r.data
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "删除失败"
        }
    }
}

struct HealthModuleView: View {
    @StateObject private var life = LifeOSStore()
    @StateObject private var weight = HealthWeightStore()
    @State private var kgText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    OverviewStatusBanner()
                    todayPanel
                    trendPanel
                    weightPanel
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 92)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("健康")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await life.refreshHealth()
                await weight.load()
            }
            .task {
                await life.refreshHealth()
                await weight.load()
            }
        }
    }

    private var todayPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "今日", trailing: "HealthKit · 设备端", symbol: "heart.fill")
                MetricRow(label: "步数", value: life.steps.map { "\($0)" } ?? "暂无")
                MetricRow(label: "活动消耗", value: life.activeKcal.map { "\($0) kcal" } ?? "暂无")
                MetricRow(label: "睡眠",
                          value: life.sleepMinutes.map { "\($0 / 60)h \($0 % 60)min" } ?? "暂无")
                if let note = life.healthNote {
                    Text(note).font(Typo.ui(11.5)).foregroundStyle(Palette.dim)
                }
                Text("健康数据仅设备端读取，不上传服务器。")
                    .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
            }
        }
    }

    private var trendPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "近 7 日步数", symbol: "chart.line.uptrend.xyaxis")
                if life.weekSteps.isEmpty {
                    Text(life.trendNote ?? "暂无近 7 日步数数据")
                        .font(Typo.ui(12.5)).foregroundStyle(Palette.dim)
                } else {
                    ForEach(life.weekSteps) { day in
                        MetricRow(label: Self.dayLabel(day.date),
                                  value: day.value.map { "\($0)" } ?? "—")
                    }
                    Text("— 表示当天无数据（未补 0）")
                        .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                }
            }
        }
    }

    private var weightPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "体重 · 增肌", trailing: "目标 70 kg", symbol: "scalemass.fill")
                if let latest = weight.list?.latest {
                    MetricRow(label: "最近体重（\(latest.date)）",
                              value: String(format: "%.1f kg", latest.kg))
                    if let delta = weight.list?.deltaToTarget {
                        MetricRow(label: "距 70kg 目标",
                                  value: delta <= 0 ? "已达标" : String(format: "还差 %.1f kg", delta))
                    }
                } else {
                    Text("还没有体重记录，录入第一条开始追踪增肌进度。")
                        .font(Typo.ui(12.5)).foregroundStyle(Palette.dim)
                }
                HStack(spacing: 8) {
                    TextField("今日体重 kg，如 68.5", text: $kgText)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                    Button("保存") {
                        guard let kg = Double(kgText), (30...300).contains(kg) else {
                            weight.error = "请输入 30–300 之间的体重"
                            return
                        }
                        Task {
                            await weight.add(kg: kg)
                            if weight.error == nil { kgText = "" }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let error = weight.error {
                    Text(error).font(Typo.ui(11.5)).foregroundStyle(.orange)
                }
                if let items = weight.list?.items, items.count > 1 {
                    Divider()
                    ForEach(Array(items.reversed().prefix(7))) { item in
                        HStack {
                            Text(item.date).font(Typo.mono(11)).foregroundStyle(Palette.dim)
                            Spacer()
                            Text(String(format: "%.1f kg", item.kg))
                                .font(Typo.mono(12)).foregroundStyle(Palette.text)
                            Button(role: .destructive) {
                                Task { await weight.delete(id: item.id) }
                            } label: {
                                Image(systemName: "trash").font(.caption)
                            }
                        }
                    }
                }
            }
        }
    }

    private static func dayLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd EEE"
        f.locale = Locale(identifier: "zh_CN")
        return f.string(from: date)
    }
}
