import SwiftUI

// MARK: - AllTime 步骤6/6b Trending 聚合（国内热榜 + 国际大事 + X热门）
//
// 归属合理默认：总览区块（她可改）。国内 11 平台经后端 lifeos/trending
// （newsnow 公开 API，服务端 30 分钟缓存，stale 如实标注）；国际大事吃
// news-radar clusters；X热门主源 FxTwitter 第三方公开 API、备源 getdaytrends 美国区，服务端 30 分钟缓存。

extension SuperAppEndpoint {
    static let lifeosTrending = base + "/lifeos/trending"
}

struct TrendingItem: Decodable, Identifiable {
    let rank: Int
    let title: String
    let url: String?
    let urlFallback: Bool?
    let hot: String?
    let whyMatters: String?
    let country: String?
    let severity: Int?
    let sourceCount: Int?
    var id: String { "\(rank)-\(title)" }
    enum CodingKeys: String, CodingKey {
        case rank, title, url, hot, country, severity
        case urlFallback = "url_fallback"
        case whyMatters = "why_matters"
        case sourceCount = "source_count"
    }
}

struct TrendingSection: Decodable, Identifiable {
    let platform: String
    let label: String
    let ok: Bool
    let stale: Bool?
    let error: String?
    let updatedAt: Double?
    let items: [TrendingItem]
    var id: String { platform }
    enum CodingKeys: String, CodingKey {
        case platform, label, ok, stale, error, items
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        platform = try c.decode(String.self, forKey: .platform)
        label = try c.decode(String.self, forKey: .label)
        ok = try c.decode(Bool.self, forKey: .ok)
        stale = try c.decodeIfPresent(Bool.self, forKey: .stale)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        updatedAt = try c.decodeIfPresent(Double.self, forKey: .updatedAt)
        items = try c.decodeIfPresent([TrendingItem].self, forKey: .items) ?? []
    }
}

struct TrendingPayload: Decodable {
    let generatedAt: Double?
    let sourceNote: String?
    let sections: [TrendingSection]
    enum CodingKeys: String, CodingKey {
        case sections
        case generatedAt = "generated_at"
        case sourceNote = "source_note"
    }
}

@MainActor
final class TrendingStore: ObservableObject {
    static let shared = TrendingStore()

    @Published private(set) var payload: TrendingPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoadedOnce = false
    @Published var error: String?

    func load() async {
        guard !isLoading else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "还没连接服务器，去设置里配置基础设施"
            return
        }
        isLoading = true
        error = nil
        defer {
            isLoading = false
            hasLoadedOnce = true
        }
        do {
            let r: (data: TrendingPayload, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.lifeosTrending,
                                  query: [URLQueryItem(name: "limit", value: "10")])
            payload = r.data
            error = nil
        } catch let e as SuperAppAPIError {
            error = e.message
        } catch {
            self.error = "读取热榜失败"
        }
    }
}

struct TrendingPanel: View {
    @StateObject private var store = TrendingStore.shared
    @SceneStorage("perf3.trending.selected") private var selected = "weibo"
    @Environment(\.openURL) private var openURL

    private var sections: [TrendingSection] { store.payload?.sections ?? [] }
    private var current: TrendingSection? {
        sections.first { $0.platform == selected } ?? sections.first
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "热榜", symbol: "flame")
                if sections.isEmpty && (store.isLoading || (!store.hasLoadedOnce && store.error == nil)) {
                    ATLoadingRow(text: "读取热榜…")
                } else if let err = store.error, sections.isEmpty {
                    ATEmptyState(symbol: "exclamationmark.triangle", message: err, actionTitle: "重试") {
                        Task { await store.load() }
                    }
                } else {
                    if let err = store.error {
                        HStack(spacing: Space.xs) {
                            Text("刷新失败，以下为旧数据：\(err)")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                Task { await store.load() }
                            } label: {
                                Text("重试")
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.accent)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.xs) {
                            ForEach(sections) { s in
                                Button { selected = s.platform } label: {
                                    HStack(spacing: Space.xxs) {
                                        if s.platform == current?.platform {
                                            Image(systemName: "checkmark")
                                                .font(Typo.ui(11, .semibold))
                                                .accessibilityHidden(true)
                                        }
                                        Text(s.ok ? s.label : "\(s.label) · 不可用")
                                    }
                                }
                                    .font(Typo.ui(13, s.platform == current?.platform ? .semibold : .regular))
                                    .padding(.horizontal, Space.md).padding(.vertical, Space.xs)
                                    .background(s.platform == current?.platform
                                                ? Palette.accent.opacity(0.22) : Palette.dim.opacity(0.12))
                                    .clipShape(Capsule())
                                    .foregroundStyle(s.ok ? Palette.text : Palette.warn)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                    .accessibilityAddTraits(s.platform == current?.platform ? .isSelected : [])
                            }
                        }
                    }
                    if let s = current {
                        HStack(spacing: Space.xs) {
                            Text("共 \(min(s.items.count, 10)) 条")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                            if s.items.count == 1 {
                                Text("· 该平台本次仅返回 1 条")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            }
                            Spacer()
                            if store.isLoading {
                                ProgressView()
                                    .controlSize(.small)
                                    .accessibilityLabel("正在刷新热榜")
                            }
                        }
                        if s.items.isEmpty {
                            if !s.ok {
                                ATEmptyState(symbol: "exclamationmark.triangle", message: "这个平台暂时不可用，请稍后再试。", actionTitle: "重试") {
                                    Task { await store.load() }
                                }
                            } else if store.isLoading {
                                ATLoadingRow(text: "正在读取这个平台的热榜…")
                            } else {
                                ATEmptyState(symbol: "flame", message: "这个平台暂时没有热榜内容。", actionTitle: "重新读取") {
                                    Task { await store.load() }
                                }
                            }
                        } else {
                            if !s.ok {
                                ATStatusDot(color: Palette.warn, text: "该平台暂不可用，以下为其缓存内容")
                            }
                            VStack(spacing: 0) {
                                ForEach(Array(s.items.prefix(10).enumerated()), id: \.element.id) { index, item in
                                    Button {
                                        if let u = item.url, let url = URL(string: u), ["http","https"].contains(url.scheme?.lowercased() ?? "") { openURL(url) }
                                    } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                                            Text("\(item.rank)")
                                                .font(Typo.mono(12, .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(item.rank <= 3 ? Palette.accent : Palette.dim)
                                                .frame(width: 22, alignment: .trailing)
                                            VStack(alignment: .leading, spacing: Space.xxs) {
                                                Text(item.title)
                                                    .font(Typo.bodyText)
                                                    .foregroundStyle(Palette.text)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                if item.urlFallback == true {
                                                    Text("通过搜索打开")
                                                        .font(Typo.auxText)
                                                        .foregroundStyle(Palette.dim)
                                                }
                                                if let why = item.whyMatters, !why.isEmpty {
                                                    Text(why)
                                                        .font(Typo.auxText)
                                                        .foregroundStyle(Palette.dim)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)
                                                }
                                            }
                                            Spacer(minLength: Space.xs)
                                            if let hot = item.hot, !hot.isEmpty {
                                                Text(hot).font(Typo.mono(12, .medium))
                                                    .foregroundStyle(Palette.dim)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .padding(.vertical, Space.sm)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(!(item.url.flatMap { URL(string: $0) }.map { ["http", "https"].contains($0.scheme?.lowercased() ?? "") } ?? false))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                    .accessibilityLabel("第 \(item.rank) 名，\(item.title)\(item.hot.map { "，热度 \($0)" } ?? "")")
                                    .accessibilityHint((item.url.flatMap { URL(string: $0) }.map { ["http", "https"].contains($0.scheme?.lowercased() ?? "") } ?? false) ? "轻点打开链接" : "无可用链接")
                                    if index < min(s.items.count, 10) - 1 {
                                        Divider().padding(.leading, Space.lg)
                                    }
                                }
                            }
                        }
                        if s.stale == true, !s.items.isEmpty {
                            ATStatusDot(color: Palette.warn, text: "数据较旧，显示缓存内容")
                        }
                    }
                    if sections.isEmpty {
                        ATEmptyState(symbol: "flame", message: "热榜还没内容，稍后再来看看。")
                    }
                }
            }
        }
        .padding(.bottom, Space.xxl)
        .task { await store.load() }
    }
}
