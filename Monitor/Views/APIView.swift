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

                SectionHeader(title: "平台额度", trailing: res == nil ? "—" : (resError != nil ? "\(providers.count) 个 · 上次" : "\(providers.count) 个"), symbol: "cpu.fill")
                    .padding(.top, Space.xxs)
                    .accessibilityAddTraits(.isHeader)

                if let e = resError, res != nil {
                    ATCard {
                        HStack(alignment: .top, spacing: Space.xs) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(Typo.ui(13))
                                .foregroundStyle(Palette.warn)
                                .accessibilityHidden(true)
                            Text("刷新失败，下面还是上一次的数据：\(e)")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if res == nil && (loading || resError == nil) {
                    ATCard { ATLoadingRow(text: "正在读取平台额度…") }
                } else if let e = resError, res == nil {
                    ATCard {
                        ATEmptyState(symbol: "server.rack", message: "额度读取失败：\(e)", actionTitle: "重试", action: { Task { await load() } })
                    }
                } else if providers.isEmpty && resError == nil {
                    ATCard {
                        ATEmptyState(symbol: "server.rack", message: "没有平台数据", actionTitle: nil, action: nil)
                    }
                } else {
                    ForEach(providers) { p in ProviderQuotaCard(p: p) }
                }

                SectionHeader(title: "New API 渠道", trailing: res == nil ? "—" : (resError != nil ? "\(channels.count) 个 · 上次" : "\(channels.count) 个"), symbol: "point.3.connected.trianglepath.dotted")
                    .padding(.top, Space.sm)
                    .accessibilityAddTraits(.isHeader)
                if res == nil {
                    if loading || resError == nil {
                        ATCard { ATLoadingRow(text: "正在读取渠道数据…") }
                    } else if let e = resError {
                        ATCard {
                            ATEmptyState(symbol: "server.rack", message: "渠道读取失败：\(e)", actionTitle: "重试", action: { Task { await load() } })
                        }
                    }
                } else if channels.isEmpty && resError == nil {
                    ATCard {
                        ATEmptyState(symbol: "link.badge.plus", message: "还没有渠道数据", actionTitle: nil, action: nil)
                    }
                } else {
                    ForEach(channels) { c in ChannelQuotaCard(c: c) }
                }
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
        do {
            res = try await store.client.v3Resources(config: store.config)
            resError = nil
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            let message = AppStore.apiError(error).message
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            resError = trimmed.isEmpty ? "稍后重试" : message
        }
    }
}

struct APIManagementCard: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ATCard {
            DisclosureGroup {
              VStack(alignment: .leading, spacing: Space.itemGap) {
                NavigationLink { ServicesView() } label: { row("服务注册表", "server.rack") }
                NavigationLink { InterfacesView() } label: { row("接口 / Bark", "point.3.connected.trianglepath.dotted") }
                NavigationLink { TimersView() } label: { row("定时任务", "timer") }
                NavigationLink { KeyManagementView() } label: { row("Key 管理", "key.fill") }
              }
            } label: {
                Text("管理入口").font(Typo.moduleTitle).foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .tint(Palette.accent)
        }
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .font(Typo.ui(13, .medium))
                .foregroundStyle(Palette.accent)
                .frame(width: 20)
            Text(title).font(Typo.bodyText).foregroundStyle(Palette.text)
            Spacer()
            Image(systemName: "chevron.right")
                .font(Typo.ui(12, .semibold))
                .foregroundStyle(Palette.dim)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.xxs)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct StatCell: View {
    let title: String
    let value: String
    var accent: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
            Text(value)
                .font(Typo.coreNumber)
                .monospacedDigit()
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

