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
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Trending 热榜",
                              trailing: current?.stale == true ? "数据较旧" : nil,
                              symbol: "flame")
                if sections.isEmpty && (store.isLoading || (!store.hasLoadedOnce && store.error == nil)) {
                    LoadingRow(text: "读取热榜…")
                } else if let err = store.error, sections.isEmpty {
                    Text(err).font(Typo.ui(12.5)).foregroundStyle(Palette.danger)
                    Button {
                        Task { await store.load() }
                    } label: {
                        Text("重试")
                            .font(Typo.ui(12, .semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                } else {
                    if let err = store.error {
                        HStack(spacing: 8) {
                            Text("刷新失败，以下为旧数据：\(err)")
                                .font(Typo.mono(10))
                                .foregroundStyle(Palette.warn)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                Task { await store.load() }
                            } label: {
                                Text("重试")
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.accent)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sections) { s in
                                Button(s.label) { selected = s.platform }
                                    .font(Typo.ui(12, s.platform == current?.platform ? .semibold : .regular))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(s.platform == current?.platform
                                                ? Palette.accent.opacity(0.22) : Palette.dim.opacity(0.12))
                                    .clipShape(Capsule())
                                    .foregroundStyle(s.ok ? Palette.text : Palette.warn)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                        }
                    }
                    if let s = current {
                        if !s.ok {
                            Text(s.error.flatMap { $0.isEmpty ? nil : "该平台暂不可用：\($0)" } ?? "该平台暂不可用")
                                .font(Typo.ui(12.5)).foregroundStyle(Palette.warn)
                        }
                        if s.items.isEmpty {
                            if s.ok {
                                Text("这个平台现在没内容，稍后再来看看。").font(Typo.ui(12.5)).foregroundStyle(Palette.dim)
                            }
                        } else {
                            ForEach(s.items.prefix(10)) { item in
                                Button {
                                    if let u = item.url, let url = URL(string: u), ["http","https"].contains(url.scheme?.lowercased() ?? "") { openURL(url) }
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text("\(item.rank)")
                                            .font(Typo.mono(11, .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(item.rank <= 3 ? Palette.accent : Palette.dim)
                                            .frame(width: 20, alignment: .trailing)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(Typo.ui(13))
                                                .foregroundStyle(Palette.text)
                                                .multilineTextAlignment(.leading)
                                            if item.urlFallback == true {
                                                Text("搜索链接")
                                                    .font(Typo.mono(9))
                                                    .foregroundStyle(Palette.dim)
                                            }
                                            if let why = item.whyMatters, !why.isEmpty {
                                                Text(why).font(Typo.ui(11.5))
                                                    .foregroundStyle(Palette.dim)
                                                    .multilineTextAlignment(.leading)
                                            }
                                        }
                                        Spacer()
                                        if let hot = item.hot {
                                            Text(hot).font(Typo.mono(10))
                                                .monospacedDigit()
                                                .foregroundStyle(Palette.dim)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(!(item.url.flatMap { URL(string: $0) }.map { ["http", "https"].contains($0.scheme?.lowercased() ?? "") } ?? false))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                        }
                        if (s.stale == true || !s.ok), !s.items.isEmpty {
                            Text(s.ok ? "数据较旧，显示缓存数据" : "数据源不可用，显示缓存数据")
                                .font(Typo.ui(11)).foregroundStyle(Palette.warn)
                        }
                    }
                    if sections.isEmpty {
                        Text("热榜还没内容，稍后再来看看。")
                            .font(Typo.ui(12.5)).foregroundStyle(Palette.dim)
                    }
                }
            }
        }
        .padding(.bottom, 80)
        .task { await store.load() }
    }
}
