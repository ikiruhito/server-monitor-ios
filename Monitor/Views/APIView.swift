import SwiftUI

// MARK: - API 栏（额度 / 渠道，全部只读）
// 3.0.10：与资源页共用同一 v3/resources 数据与同一卡组件
// （ProviderQuotaCard / ChannelQuotaCard），不再各读一份互相打架。

struct APIView: View {
    @EnvironmentObject private var store: AppStore
    @State private var res: V3Resources?
    @State private var resError: String?
    @State private var loading = false

    private var providers: [V3Provider] { res?.providers ?? [] }
    private var channels: [V3Channel] { res?.channels ?? [] }

    var body: some View {
        ScreenScaffold(title: "API") {
            await load()
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                APIManagementCard()

                SectionHeader(title: "平台额度", trailing: "\(providers.count) 个", symbol: "cpu.fill")
                    .padding(.top, 2)
                Text(res?.dataQuality?.caliber ?? "口径: 精确=官方快照 · 本地=本地统计 · 估算=推算 · 未知=无法确认+原因。真实 0 与未知严格区分。")
                    .font(.caption2).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if loading && res == nil {
                    GlassPanel { LoadingRow() }
                } else if let e = resError, res == nil {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("额度读取失败：\(e)").font(.caption).foregroundStyle(Palette.amber)
                            Button("重试") { Task { await load() } }.font(.caption.bold())
                        }
                    }
                } else if providers.isEmpty {
                    GlassPanel {
                        EmptyStateView(symbol: "server.rack", title: "没有平台数据",
                                       detail: "后端 v3/resources 未返回 Provider，不推测。")
                    }
                } else {
                    ForEach(providers) { p in ProviderQuotaCard(p: p) }
                }

                SectionHeader(title: "New API 渠道", trailing: "\(channels.count) 个", symbol: "point.3.connected.trianglepath.dotted")
                    .padding(.top, 6)
                if channels.isEmpty {
                    GlassPanel {
                        EmptyStateView(symbol: "link.badge.plus", title: "渠道不可读",
                                       detail: "后端未返回渠道数据。")
                    }
                } else {
                    ForEach(channels) { c in ChannelQuotaCard(c: c) }
                }

                SourcesNote()
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        do {
            res = try await store.client.v3Resources(config: store.config)
            resError = nil
        } catch {
            resError = (error as? APIError)?.message ?? "资源接口加载失败"
        }
    }
}

struct APIManagementCard: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        GlassPanel(tint: Palette.cyan) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "统一管理面", symbol: "square.grid.2x2.fill")
                NavigationLink { ServicesView() } label: { row("服务注册表", "动态服务与启停", "server.rack") }
                NavigationLink { InterfacesView() } label: { row("接口 / Bark", "入口、鉴权、调用方与台账", "point.3.connected.trianglepath.dotted") }
                NavigationLink { TimersView() } label: { row("定时任务", "timer / cron 状态与下次运行", "timer") }
                NavigationLink { KeyManagementView() } label: { row("Key 管理", "尾号、新增、停用、软删除", "key.fill") }
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(Palette.cyan)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Typo.ui(12, .semibold)).foregroundStyle(Palette.text)
                Text(detail).font(Typo.mono(8.8)).foregroundStyle(Palette.dim)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Palette.dim)
        }
        .padding(.vertical, 4)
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

// MARK: 数据来源

struct SourcesNote: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("数据来源")
                .font(Typo.mono(9.5, .semibold))
                .foregroundStyle(Palette.dim)
            bullet("与资源页同一接口 v3/resources、同一卡组件，数值不打架")
            bullet("WorkBuddy 剩余为积分官方快照；Gemini/Groq 为每模型上限")
            bullet("New API 渠道额度（只读，不含密钥）")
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
