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

                SectionHeader(title: "平台额度", trailing: res == nil ? "—" : "\(providers.count) 个", symbol: "cpu.fill")
                    .padding(.top, 2)

                if let e = resError, res != nil {
                    Text("刷新失败：\(e)").font(.caption).foregroundStyle(Palette.amber)
                }
                if res == nil && (loading || resError == nil) {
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
                                       detail: "")
                    }
                } else {
                    ForEach(providers) { p in ProviderQuotaCard(p: p) }
                }

                SectionHeader(title: "New API 渠道", trailing: res == nil ? "—" : "\(channels.count) 个", symbol: "point.3.connected.trianglepath.dotted")
                    .padding(.top, 6)
                if res == nil {
                    if loading || resError == nil {
                        GlassPanel { LoadingRow() }
                    } else if let e = resError {
                        GlassPanel {
                            Text("渠道读取失败：\(e)").font(.caption).foregroundStyle(Palette.amber)
                        }
                    }
                } else if channels.isEmpty {
                    GlassPanel {
                        EmptyStateView(symbol: "link.badge.plus", title: "还没有渠道数据",
                                       detail: "")
                    }
                } else {
                    ForEach(channels) { c in ChannelQuotaCard(c: c) }
                }
                SourcesNote()
            }
        }
        .task(id: store.isConfigured) { await load() }
    }

    private func load() async {
        guard store.isConfigured else {
            res = nil
            resError = nil
            return
        }
        guard !loading else { return }
        loading = true; defer { loading = false }
        resError = nil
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
            DisclosureGroup {
              VStack(alignment: .leading, spacing: 2) {
                NavigationLink { ServicesView() } label: { row("服务注册表", "server.rack") }
                NavigationLink { InterfacesView() } label: { row("接口 / Bark", "point.3.connected.trianglepath.dotted") }
                NavigationLink { TimersView() } label: { row("定时任务", "timer") }
                NavigationLink { KeyManagementView() } label: { row("Key 管理", "key.fill") }
              }
            } label: {
                Text("管理入口").font(.caption.bold()).foregroundStyle(Palette.cyan)
            }
        }
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(Palette.cyan)
                .frame(width: 20)
            Text(title).font(Typo.ui(12, .semibold)).foregroundStyle(Palette.text)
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

        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text("·").font(Typo.mono(10)).foregroundStyle(Palette.dim)
            Text(text)
                .font(Typo.mono(9.5))
                .foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
