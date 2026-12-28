import SwiftUI

// MARK: - AllTime 步骤6/6b Trending 聚合（百度热搜 + X + 微博热搜 + 新闻社热点）
//
// 归属合理默认：总览区块（她可改）。四来源固定顺序：百度热搜、X、微博热搜、
// 新闻社热点（news-radar clusters）；其他平台一律过滤。服务端 30 分钟缓存，
// stale 如实标注；X热门主源 FxTwitter 第三方公开 API、备源 getdaytrends 美国区。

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

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rank = (try? c.decode(Int.self, forKey: .rank)) ?? 0
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        url = try? c.decode(String.self, forKey: .url)
        urlFallback = try? c.decode(Bool.self, forKey: .urlFallback)
        hot = try? c.decode(String.self, forKey: .hot)
        whyMatters = try? c.decode(String.self, forKey: .whyMatters)
        country = try? c.decode(String.self, forKey: .country)
        severity = try? c.decode(Int.self, forKey: .severity)
        sourceCount = try? c.decode(Int.self, forKey: .sourceCount)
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
    let itemsKnown: Bool
    var id: String { platform }
    enum CodingKeys: String, CodingKey {
        case platform, label, ok, stale, error, items
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        platform = try c.decode(String.self, forKey: .platform)
        let decodedItems = try c.decodeIfPresent([TrendingItem].self, forKey: .items)
        items = decodedItems ?? []
        itemsKnown = decodedItems != nil
        let decodedLabel = try c.decodeIfPresent(String.self, forKey: .label)
        let trimmedLabel = decodedLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        label = trimmedLabel.isEmpty ? platform : trimmedLabel
        let decodedError = try c.decodeIfPresent(String.self, forKey: .error)
        error = decodedError
        let trimmedError = decodedError?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        ok = (try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false) && trimmedError.isEmpty
        stale = try c.decodeIfPresent(Bool.self, forKey: .stale)
        updatedAt = try c.decodeIfPresent(Double.self, forKey: .updatedAt)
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

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try c.decodeIfPresent(Double.self, forKey: .generatedAt)
        sourceNote = try c.decodeIfPresent(String.self, forKey: .sourceNote)
        sections = try c.decode([TrendingSection].self, forKey: .sections)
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
        defer { isLoading = false }
        do {
            let r: (data: TrendingPayload, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.lifeosTrending,
                                  query: [URLQueryItem(name: "limit", value: "10")])
            payload = r.data
            error = nil
            hasLoadedOnce = true
        } catch let e as SuperAppAPIError {
            if Task.isCancelled { return }
            let message = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            error = message.isEmpty ? "读取热榜失败" : message
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            self.error = "读取热榜失败"
        }
    }
}

struct TrendingPanel: View {
    @StateObject private var store = TrendingStore.shared
    @SceneStorage("perf3.trending.selected") private var selected = "baidu"
    @State private var expanded = false
    @Environment(\.openURL) private var openURL

    private var sections: [TrendingSection] {
        let order = ["baidu", "x", "weibo", "intl"]
        let raw = store.payload?.sections ?? []
        return order.compactMap { (platform: String) -> TrendingSection? in
            raw.first { $0.platform == platform }
        }
    }
    private var current: TrendingSection? {
        sections.first { $0.platform == selected } ?? sections.first
    }

    private func link(for item: TrendingItem) -> URL? {
        guard let raw = item.url, let url = URL(string: raw),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }

    private func timeText(_ timestamp: Double) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: timestamp))
    }

    private var loadingRows: some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { index in
                HStack(spacing: Space.sm) {
                    RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                        .fill(Palette.dim.opacity(0.14))
                        .frame(width: 18, height: 14)
                    RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                        .fill(Palette.dim.opacity(0.14))
                        .frame(height: 16)
                        .frame(maxWidth: index == 2 ? 180 : .infinity)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Space.md)
                .frame(minHeight: 44)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载热榜")
    }

    private func compactRetryRow(message: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(message)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.xs)
            Button {
                Task { await store.load() }
            } label: {
                Text("重试")
                    .font(Typo.ui(13, .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .frame(minHeight: 44)
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "热榜", symbol: "flame")
                if sections.isEmpty && (store.isLoading || (!store.hasLoadedOnce && store.error == nil)) {
                    loadingRows
                } else if store.error != nil, sections.isEmpty {
                    compactRetryRow(message: "暂时无法加载热榜")
                } else if !sections.isEmpty {
                    if store.error != nil {
                        HStack(spacing: Space.xs) {
                            ATStatusDot(color: Palette.warn, text: "更新失败，显示上次内容")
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
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Space.xs) {
                                ForEach(sections) { s in
                                    let isSelected = s.platform == current?.platform
                                    let displayLabel = s.platform == "intl" ? "新闻社热点" : s.label
                                    Button {
                                        selected = s.platform
                                        expanded = false
                                    } label: {
                                        Text(s.ok ? (s.stale == true && (!s.itemsKnown || !s.items.isEmpty) ? "\(displayLabel) · 缓存" : (s.itemsKnown ? displayLabel : "\(displayLabel) · 未知")) : (s.items.isEmpty ? "\(displayLabel) · 不可用" : "\(displayLabel) · 缓存"))
                                            .font(Typo.ui(13, isSelected ? .semibold : .regular))
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, Space.md)
                                            .padding(.vertical, Space.xs)
                                            .background(isSelected ? Palette.accent.opacity(0.14) : Palette.dim.opacity(0.10))
                                            .clipShape(Capsule())
                                            .foregroundStyle(!s.ok ? Palette.warn : (isSelected ? Palette.accent : Palette.text))
                                            .frame(minHeight: 44)
                                    }
                                    .buttonStyle(.plain)
                                    .id(s.platform)
                                    .contentShape(Capsule())
                                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                                }
                            }
                        }
                        .onAppear {
                            if let id = current?.platform {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                        .onChange(of: selected) { newValue in
                            expanded = false
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo(newValue, anchor: .center)
                            }
                        }
                    }
                    if let s = current {
                        HStack(spacing: Space.xs) {
                            if let updatedAt = s.updatedAt, updatedAt > 0 {
                                Text("\(s.platform == "intl" ? "新闻社热点" : s.label) · 更新于 \(timeText(updatedAt))")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            }
                            Spacer(minLength: Space.xs)
                            if store.isLoading {
                                ProgressView()
                                    .controlSize(.small)
                                    .accessibilityLabel("正在刷新热榜")
                            } else {
                                Button {
                                    Task { await store.load() }
                                } label: {
                                    Text("刷新")
                                        .font(Typo.ui(12, .semibold))
                                        .foregroundStyle(Palette.accent)
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("刷新热榜")
                            }
                        }
                        if s.items.isEmpty {
                            if store.isLoading && s.ok {
                                loadingRows
                            } else if !s.ok {
                                compactRetryRow(message: "暂时无法加载该来源热榜")
                            } else if s.stale == true {
                                compactRetryRow(message: s.itemsKnown ? "数据较旧，暂无缓存内容" : "数据较旧，明细暂未获取")
                            } else if !s.itemsKnown {
                                compactRetryRow(message: "该来源热榜明细暂未获取")
                            } else {
                                compactRetryRow(message: "该来源暂时没有热榜内容")
                            }
                        } else {
                            if !s.ok {
                                ATStatusDot(color: Palette.warn, text: "该平台暂不可用，以下为其缓存内容")
                            }
                            let visibleItems = Array(s.items.prefix(expanded ? s.items.count : 5))
                            VStack(spacing: 0) {
                                ForEach(Array(visibleItems.enumerated()), id: \.offset) { index, item in
                                    let itemURL = link(for: item)
                                    Button {
                                        if let url = itemURL { openURL(url) }
                                    } label: {
                                        HStack(alignment: .top, spacing: Space.sm) {
                                            Text(item.rank > 0 ? "\(item.rank)" : "—")
                                                .font(Typo.mono(13, .regular))
                                                .monospacedDigit()
                                                .foregroundStyle(Palette.dim)
                                                .frame(minWidth: 24, alignment: .trailing)
                                            VStack(alignment: .leading, spacing: Space.xxs) {
                                                Text(item.title)
                                                    .font(Typo.ui(15, .medium))
                                                    .foregroundStyle(Palette.text)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                if item.urlFallback == true {
                                                    Text("通过搜索打开")
                                                        .font(Typo.auxText)
                                                        .foregroundStyle(Palette.dim)
                                                }
                                                if let hot = item.hot, !hot.isEmpty {
                                                    Text("热度 \(hot)")
                                                        .font(Typo.mono(12, .regular))
                                                        .foregroundStyle(Palette.dim)
                                                        .lineLimit(1)
                                                }
                                            }
                                            Spacer(minLength: Space.xs)
                                            if itemURL != nil {
                                                Image(systemName: "arrow.up.right.square")
                                                    .font(Typo.ui(14, .regular))
                                                    .foregroundStyle(Palette.dim)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        .padding(.vertical, Space.sm)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(itemURL == nil)
                                    .accessibilityLabel((item.rank > 0 ? "第 \(item.rank) 名，" : "") + "\(item.title)\((item.hot ?? "").isEmpty ? "" : "，热度 \(item.hot ?? "")")")
                                    .accessibilityHint(itemURL != nil ? "轻点打开链接" : "无可用链接")
                                    if index < visibleItems.count - 1 {
                                        Divider().padding(.leading, 24 + Space.sm)
                                    }
                                }
                            }
                            if s.items.count > 5 {
                                Button {
                                    expanded.toggle()
                                } label: {
                                    Text(expanded ? "收起" : "查看全部")
                                        .font(Typo.ui(13, .semibold))
                                        .foregroundStyle(Palette.accent)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if s.ok, s.stale == true, !s.items.isEmpty {
                            ATStatusDot(color: Palette.warn, text: "数据较旧，显示缓存内容")
                        }
                    }
                } else if store.payload != nil {
                    compactRetryRow(message: "暂时没有可用热榜来源")
                } else {
                    compactRetryRow(message: "热榜数据未知")
                }
            }
        }
        .padding(.bottom, Space.lg)
        .task {
            if !store.hasLoadedOnce {
                await store.load()
            }
        }
        .onAppear {
            if !sections.isEmpty, !sections.contains(where: { $0.platform == selected }) {
                selected = sections.first?.platform ?? "baidu"
                expanded = false
            }
        }
        .onChange(of: sections.map(\.platform)) { platforms in
            if !platforms.contains(selected), let first = platforms.first {
                selected = first
                expanded = false
            }
        }
    }
}
