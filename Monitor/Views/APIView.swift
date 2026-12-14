import SwiftUI

// MARK: - API 栏（额度 / 渠道，全部只读）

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
                    ErrorStateView(error: err, compact: true) { Task { await store.refreshAll(force: true) } }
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
                    Text("标注「估算」的来自统计文件；读不到的量显示未知，不补 0。")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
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
        guard let limit = provider.limitReq.double, limit > 0,
              let remain = provider.remainReq.double else { return nil }
        return min(max((limit - remain) / limit, 0), 1)
    }

    private var isEstimated: Bool {
        provider.estimate == true ||
            (provider.callsToday.isUnknown && !provider.callsInFile.isUnknown)
    }

    private var callsText: String {
        if !provider.callsToday.isUnknown { return "\(provider.callsToday.display) 次" }
        if !provider.callsInFile.isUnknown {
            return "估算 \(provider.callsInFile.display) 次"
        }
        return "未知"
    }

    private var tokensText: String {
        if !provider.tokensToday.isUnknown { return "\(Fmt.tokens(provider.tokensToday)) tok" }
        if !provider.tokensInFile.isUnknown {
            return "估算 \(Fmt.tokens(provider.tokensInFile)) tok"
        }
        return "未知"
    }

    private var quotaText: String {
        if provider.perModel == true { return "额度 分模型（见下行）" }
        guard !provider.remainReq.isUnknown, !provider.limitReq.isUnknown else { return "额度 未知" }
        return "剩 \(provider.remainReq.display)/\(provider.limitReq.display)"
    }

    private var inOutText: String? {
        guard !provider.tokensInToday.isUnknown || !provider.tokensOutToday.isUnknown else { return nil }
        return "入 \(Fmt.tokens(provider.tokensInToday)) · 出 \(Fmt.tokens(provider.tokensOutToday))"
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 7) {
                StatusDot(status: provider.status, size: 6)
                Text(provider.label ?? provider.provider ?? "—")
                    .font(Typo.ui(12.5, .medium))
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 4)
                if isEstimated {
                    TagChip(text: "估算", color: Palette.amber)
                }
                Text(callsText)
                    .font(Typo.mono(11, .medium))
                    .foregroundStyle(provider.callsToday.isUnknown ? Palette.amber : Palette.cyan)
                Text("· \(tokensText)")
                    .font(Typo.mono(10))
                    .foregroundStyle(Palette.dim)
            }
            if let fraction {
                HStack(spacing: 6) {
                    MeterBar(
                        fraction: fraction,
                        color: fraction > 0.85 ? Palette.red : (fraction > 0.6 ? Palette.amber : Palette.green),
                        height: 4,
                        showTicks: false
                    )
                    Text(quotaText)
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim)
                        .frame(width: 96, alignment: .trailing)
                }
            } else {
                HStack {
                    Text(quotaText)
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim)
                    Spacer()
                    if let date = provider.statsDate, !date.isEmpty {
                        Text("统计 \(date)")
                            .font(Typo.mono(8.5))
                            .foregroundStyle(Palette.dim.opacity(0.75))
                    }
                }
            }
            if let inOutText {
                HStack {
                    Text(inOutText)
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim)
                    Spacer()
                }
                .padding(.leading, 13)
            }
            if !provider.modelRows.isEmpty {
                ModelRowsView(rows: provider.modelRows)
            }
        }
    }
}

// MARK: 分模型行

struct ModelRowsView: View {
    let rows: [QuotaModelRow]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(rows.prefix(6)) { r in
                HStack(spacing: 5) {
                    Text(r.model)
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if r.estimate == true {
                        TagChip(text: "估算", color: Palette.amber)
                    }
                    Text("\(r.calls.display) 次")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.text)
                    if !r.tokensIn.isUnknown || !r.tokensOut.isUnknown {
                        Text("入 \(Fmt.tokens(r.tokensIn)) 出 \(Fmt.tokens(r.tokensOut))")
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim)
                    } else if !r.tokens.isUnknown {
                        Text("\(Fmt.tokens(r.tokens)) tok")
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim)
                    }
                    if !r.remainReq.isUnknown && !r.limitReq.isUnknown {
                        Text("剩 \(r.remainReq.display)/\(r.limitReq.display)")
                            .font(Typo.mono(9.5, .medium))
                            .foregroundStyle(Palette.cyan)
                    }
                }
            }
        }
        .padding(.leading, 13)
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
                    StatCell(title: "今日调用",
                             value: provider.callsToday.isUnknown ? "未知" : provider.callsToday.display,
                             accent: provider.callsToday.isUnknown ? Palette.amber : accent)
                    StatCell(title: "今日 token",
                             value: provider.tokensToday.isUnknown ? "未知" : Fmt.tokens(provider.tokensToday),
                             accent: provider.tokensToday.isUnknown ? Palette.amber : accent)
                    StatCell(title: "剩余请求",
                             value: provider.remainReq.isUnknown ? "未知" : provider.remainReq.display,
                             accent: provider.remainReq.isUnknown ? Palette.amber : accent)
                    StatCell(title: "错误率",
                             value: provider.errorRate.isUnknown ? "未知" : provider.errorRate.display,
                             accent: provider.errorRate.isUnknown ? Palette.amber : accent)
                }

                HStack(spacing: 6) {
                    Text(quotaText)
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                    if estimated {
                        TagChip(text: "估算", color: Palette.amber)
                    }
                    Spacer(minLength: 2)
                }

                if !provider.tokensInToday.isUnknown || !provider.tokensOutToday.isUnknown {
                    Text("输入 \(Fmt.tokens(provider.tokensInToday)) · 输出 \(Fmt.tokens(provider.tokensOutToday))")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                }
                if !provider.modelRows.isEmpty {
                    ModelRowsView(rows: provider.modelRows)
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

    private var estimated: Bool {
        provider.estimate == true ||
            (provider.callsToday.isUnknown && !provider.tokensToday.isUnknown)
    }

    private var quotaText: String {
        if provider.perModel == true { return "额度 分模型（见下行）" }
        if let limit = provider.limitReq.double, limit > 0,
           let remain = provider.remainReq.double {
            return "额度 剩 \(String(format: "%.0f", remain))/\(String(format: "%.0f", limit))"
        }
        if let limit = provider.limitReq.double, limit > 0 {
            return "额度 上限 \(String(format: "%.0f", limit)) · 余量未知"
        }
        return "额度 未知"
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
                    StatCell(title: "已用额度",
                             value: channel.usedQuota.isUnknown ? "未知" : channel.usedQuota.display,
                             accent: Palette.amber)
                    StatCell(title: "余额",
                             value: channel.balance.isUnknown ? "未知" : channel.balance.display,
                             accent: channel.balance.isUnknown ? Palette.amber : Palette.green)
                    StatCell(
                        title: "最近测试",
                        value: channel.lastTestTs.double == nil ? "未知" : Fmt.ago(Int64(channel.lastTestTs.double ?? 0)),
                        accent: channel.lastTestTs.double == nil ? Palette.amber : Palette.text
                    )
                }
            }
        }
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
            bullet("全入口统计：wb2api 日志 / llm-fallback / DeepTutor usage / OpenCode 本地库")
            bullet("New API 渠道额度（只读，不含密钥）")
            if store.providers.value?.newAPIReadable == false {
                bullet("New API 数据库当前不可读 → 渠道状态标为未知")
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
