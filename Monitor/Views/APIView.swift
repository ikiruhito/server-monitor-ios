import SwiftUI

// MARK: - API 栏（额度 / 渠道 / Key 管理入口，全部只读）

struct APIView: View {
    @EnvironmentObject private var store: AppStore

    private var providers: [ApiProvider] {
        store.providers.value?.providers ?? []
    }

    private var fallbackProviders: [ApiProvider] {
        providers.filter { !$0.isChannel }
    }

    private var channels: [ApiProvider] {
        providers.filter { $0.isChannel }
    }

    var body: some View {
        ScreenScaffold(title: "API") {
            await store.loadProviders()
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                LLMQuotaCard()
                KeyManagementView()

                SectionHeader(title: "平台额度", trailing: "\(fallbackProviders.count) 个", symbol: "cpu.fill")
                    .padding(.top, 2)
                if let err = store.providers.error, providers.isEmpty {
                    GlassPanel { ErrorStateView(error: err) { Task { await store.loadProviders() } } }
                } else if fallbackProviders.isEmpty {
                    GlassPanel {
                        if store.providers.isLoading || !store.providers.hasLoadedOnce {
                            LoadingRow()
                        } else {
                            EmptyStateView(symbol: "server.rack", title: "没有平台数据")
                        }
                    }
                } else {
                    ForEach(fallbackProviders) { p in
                        ProviderCard(provider: p)
                    }
                }

                SectionHeader(title: "New API 渠道", trailing: "\(channels.count) 个", symbol: "point.3.connected.trianglepath.dotted")
                    .padding(.top, 6)
                if channels.isEmpty {
                    GlassPanel {
                        EmptyStateView(
                            symbol: "link.badge.plus",
                            title: "渠道不可读",
                            detail: store.providers.value?.newAPIReadable == false
                                ? "后端读不到 New API 数据库，渠道状态标记为 unknown。"
                                : "后端未返回渠道数据。"
                        )
                    }
                } else {
                    ForEach(channels) { c in
                        ChannelCard(channel: c)
                    }
                }

                SourcesNote()
            }
        }
    }
}

// MARK: 额度概览

struct LLMQuotaCard: View {
    @EnvironmentObject private var store: AppStore

    private var llm: LLMResponse? { store.llm.value }

    /// 统计文件非今日时，标题直接说明日期，避免把过期值当成今日。
    private var staleSubtitle: String? {
        guard let llm else { return nil }
        if llm.stale.bool == true {
            return "统计日期 \(llm.statsDate ?? "unknown")（非今日）"
        }
        return llm.statsDate
    }

    var body: some View {
        GlassPanel(tint: Palette.blue) {
            VStack(alignment: .leading, spacing: 11) {
                SectionHeader(
                    title: "额度统计",
                    trailing: staleSubtitle,
                    trailingColor: llm?.stale.bool == true ? Palette.amber : Palette.dim,
                    symbol: "gauge.with.dots.needle.50percent"
                )

                if let err = store.llm.error, llm == nil {
                    ErrorStateView(error: err, compact: true) { Task { await store.loadProviders() } }
                } else if let llm {
                    if llm.providers.isEmpty {
                        Text("后端未读到 fallback 统计文件，额度未知。不推测。")
                            .font(Typo.ui(12))
                            .foregroundStyle(Palette.dim)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(llm.providers) { p in
                                QuotaLine(provider: p)
                            }
                        }
                    }
                    ForEach(llm.notes, id: \.self) { note in
                        Text(note)
                            .font(Typo.mono(10))
                            .foregroundStyle(Palette.amber.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    LoadingRow()
                }
            }
        }
    }
}

struct QuotaLine: View {
    let provider: LLMProvider

    private var fraction: Double? {
        guard let limit = provider.limitReq.double, limit > 0 else { return nil }
        let remain = provider.remainReq.double ?? limit
        return min(max((limit - remain) / limit, 0), 1)
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 7) {
                StatusDot(status: provider.status, size: 6)
                Text(provider.label ?? provider.provider ?? "—")
                    .font(Typo.ui(12.5, .medium))
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 4)
                if provider.callsToday.isUnknown {
                    Text("— calls")
                        .font(Typo.mono(11, .medium))
                        .foregroundStyle(Palette.dim)
                    Text("· 文件内 \(provider.callsInFile.display) calls（\(provider.statsDate ?? "unknown")）")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim.opacity(0.85))
                } else {
                    Text("\(provider.callsToday.display) calls")
                        .font(Typo.mono(11, .medium))
                        .foregroundStyle(Palette.cyan)
                    Text("· \(Fmt.tokens(provider.tokensToday)) tok")
                        .font(Typo.mono(10))
                        .foregroundStyle(Palette.dim)
                }
            }
            if let fraction {
                HStack(spacing: 6) {
                    MeterBar(
                        fraction: fraction,
                        color: fraction > 0.85 ? Palette.red : (fraction > 0.6 ? Palette.amber : Palette.green),
                        height: 4,
                        showTicks: false
                    )
                    Text("剩 \(provider.remainReq.display)/\(provider.limitReq.display)")
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim)
                        .frame(width: 96, alignment: .trailing)
                }
            }
        }
    }
}

// MARK: 平台卡

struct ProviderCard: View {
    let provider: ApiProvider

    private var accent: Color {
        switch (provider.idKey ?? "") {
        case "workbuddy": return Palette.purple
        case "gemini": return Palette.blue
        case "groq": return Palette.cyan
        case "siliconflow": return Palette.green
        case "zhipu": return Palette.amber
        default: return Palette.blue
        }
    }

    var body: some View {
        GlassPanel(tint: accent, padding: 13) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(accent.opacity(0.14))
                            .frame(width: 26, height: 26)
                        Text(initial)
                            .font(Typo.mono(12, .bold))
                            .foregroundStyle(accent)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(provider.label ?? "—")
                            .font(Typo.ui(13.5, .semibold))
                            .foregroundStyle(Palette.text)
                        Text(provider.idKey ?? "")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                    }
                    Spacer()
                    StatusPill(raw: provider.status, compact: true)
                }

                HStack(spacing: 0) {
                    StatCell(title: provider.callsToday.isUnknown ? "今日调用（未知）" : "今日调用",
                             value: provider.callsToday.display, accent: accent)
                    StatCell(title: "今日 token", value: provider.tokensToday.isUnknown ? "—" : Fmt.tokens(provider.tokensToday), accent: accent)
                    StatCell(title: "剩余请求", value: provider.remainReq.display, accent: accent)
                    StatCell(title: "错误率", value: provider.errorRate.isUnknown ? "—" : provider.errorRate.display, accent: accent)
                }

                if let note = provider.note, !note.isEmpty {
                    Text(note)
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var initial: String {
        String((provider.label ?? provider.idKey ?? "?").prefix(1)).uppercased()
    }
}

struct StatCell: View {
    let title: String
    let value: String
    var accent: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Typo.mono(9))
                .foregroundStyle(Palette.dim)
            Text(value)
                .font(Typo.mono(12.5, .semibold))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 渠道卡（含打码 Key 占位）

struct ChannelCard: View {
    let channel: ApiProvider

    var body: some View {
        GlassPanel(padding: 13) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.cyan)
                    Text(channel.label ?? "—")
                        .font(Typo.ui(13, .semibold))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    StatusPill(raw: channel.status, compact: true)
                }

                if let base = channel.baseURL, !base.isEmpty {
                    Text(base)
                        .font(Typo.mono(10))
                        .foregroundStyle(Palette.dim)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack(spacing: 0) {
                    StatCell(title: "已用额度", value: channel.usedQuota.display, accent: Palette.amber)
                    StatCell(title: "余额", value: channel.balance.display, accent: Palette.green)
                    StatCell(
                        title: "最近测试",
                        value: channel.lastTestTs.double == nil ? "—" : Fmt.ago(Int64(channel.lastTestTs.double ?? 0)),
                        accent: Palette.text
                    )
                }

                // Key 打码展示：一期只读，不展示也不请求任何密钥。
                HStack(spacing: 7) {
                    Text("KEY")
                        .font(Typo.mono(9, .semibold))
                        .foregroundStyle(Palette.dim)
                    Text("••••••••••••••••")
                        .font(Typo.mono(11))
                        .foregroundStyle(Palette.dim.opacity(0.8))
                    Spacer()
                    ReadOnlyBadge(text: "不可查看")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Palette.bgRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text("一期接口不返回密钥；二期查看全文需二次确认、30s 或切后台自动回打码、复制后 15s 清空剪贴板。")
                    .font(Typo.mono(9))
                    .foregroundStyle(Palette.dim.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Key 管理 v2.2
struct KeyManagementView: View {
    @EnvironmentObject private var store: AppStore
    @State private var name = ""
    @State private var provider = "WorkBuddy"
    @State private var result = ""
    @State private var confirmAction = ""
    @State private var confirmTarget = ""
    private var channels: [ApiProvider] { store.providers.value?.providers ?? [] }
    var body: some View {
        GlassPanel(padding: 13) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "key.horizontal.fill").foregroundStyle(Palette.cyan)
                    Text("Key 管理").font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                    Spacer(); Text("Face ID 确认 · 审计").font(Typo.mono(9)).foregroundStyle(Palette.dim)
                }
                HStack(spacing: 8) {
                    TextField("新 Key 名称", text: $name).textFieldStyle(.roundedBorder)
                    Picker("平台", selection: $provider) {
                        ForEach(["WorkBuddy","DeepSeek","GLM","Gemini","混元","星辰","OpenCode","智谱"], id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.menu)
                }
                Button { confirmAction = "create"; confirmTarget = name } label: {
                    Label("新增 Key", systemImage: "plus.circle.fill")
                }.buttonStyle(.borderedProminent).disabled(name.isEmpty)
                ForEach(channels) { c in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.label ?? c.id).font(Typo.ui(12, .medium)).foregroundStyle(Palette.text)
                            Text(c.status ?? "unknown").font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                        }
                        Spacer()
                        Button("停用") { confirmAction = "disable"; confirmTarget = c.id }.font(Typo.mono(10.5))
                        Button("删除", role: .destructive) { confirmAction = "delete"; confirmTarget = c.id }.font(Typo.mono(10.5))
                    }
                }
                if !result.isEmpty { Text(result).font(Typo.mono(10)).foregroundStyle(Palette.dim) }
                Text("明文只在创建时显示一次，之后只留尾号；删除为软删除。")
                    .font(Typo.mono(9)).foregroundStyle(Palette.dim)
            }
        }
        .alert("确认 \(confirmAction)？", isPresented: Binding(get: { !confirmAction.isEmpty }, set: { if !$0 { confirmAction = "" } })) {
            Button("取消", role: .cancel) { confirmAction = "" }
            Button("确认", role: .destructive) { Task { await run() } }
        } message: { Text("\(confirmTarget) · 此操作记入审计日志。") }
    }
    private func run() async {
        let a = confirmAction; confirmAction = ""
        do {
            result = try await store.client.postAction(config: store.config, path: "/api/v1/keys",
                body: ["action": a, "name": confirmTarget, "provider": provider])
            name = ""; await store.loadProviders()
        } catch { result = (error as? APIError)?.message ?? error.localizedDescription }
    }
}

// MARK: 数据来源

struct SourcesNote: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("数据来源")
                .font(Typo.mono(9.5, .semibold))
                .foregroundStyle(Palette.dim)
            bullet("llm-fallback 统计文件（只读）")
            bullet("New API 渠道表（只读，不含 key 列）")
            if store.providers.value?.newAPIReadable == false {
                bullet("New API 数据库当前不可读 → 渠道状态标 unknown")
            }
            bullet("接口不写回、不预测额度耗尽")
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text("·").font(Typo.mono(10)).foregroundStyle(Palette.dim)
            Text(text)
                .font(Typo.mono(9.5))
                .foregroundStyle(Palette.dim.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
