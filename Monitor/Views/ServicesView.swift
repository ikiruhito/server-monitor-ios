import SwiftUI

private func serviceDisplayName(_ item: ServiceItem, fallback: String = "服务") -> String {
    for candidate in [item.label, item.serviceId, item.unit] {
        if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return value
        }
    }
    return fallback
}

private func servicePolicyId(_ item: ServiceItem) -> String {
    for candidate in [item.serviceId, item.unit] {
        if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return value
        }
    }
    return ""
}

// MARK: - 服务注册表（/api/v1/services 动态驱动）

struct ServicesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var request: ServiceActionRequest?
    @State private var lastRefreshTs: Int64?
    @State private var filter = "all"
    @State private var searchText = ""
    @State private var expanded = false

    private var response: ServicesResponse? { store.services.value }
    private var items: [ServiceItem] { response?.items ?? [] }
    private var itemsKnown: Bool { response?.items != nil }
    private var writeEnabled: Bool { store.services.error == nil && response?.registry?.policy?.writeGatewayEnabled == true }
    private var policy: ServiceRegistryPolicy? { response?.registry?.policy }

    private var filterOptions: [(key: String, title: String)] {
        let fixed: [(String, String)] = [("all", "全部"), ("normal", "正常"), ("stopped", "已停"), ("disabled", "已停用")]
        let extras: [(String, String)] = [("abnormal", "异常"), ("degraded", "部分异常"), ("other", "其它")].filter { key, _ in
            key == filter || items.contains { servicePrimaryStatus($0) == key }
        }
        return (fixed + extras).map { (key: $0.0, title: $0.1) }
    }

    private var filteredItems: [ServiceItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            let matchesFilter = filter == "all" || servicePrimaryStatus(item) == filter
            let name = serviceDisplayName(item)
            let matchesSearch = query.isEmpty || name.localizedCaseInsensitiveContains(query) || (item.purpose?.localizedCaseInsensitiveContains(query) ?? false)
            return matchesFilter && matchesSearch
        }
        .sorted { lhs, rhs in
            let l = serviceSortRank(lhs)
            let r = serviceSortRank(rhs)
            if l != r { return l < r }
            return serviceDisplayName(lhs, fallback: "").localizedCompare(serviceDisplayName(rhs, fallback: "")) == .orderedAscending
        }
    }

    private var visibleItems: [ServiceItem] {
        expanded ? filteredItems : Array(filteredItems.prefix(7))
    }

    var body: some View {
        V22Page(title: "基础设施", subtitle: "") {
            if store.services.error != nil {
                ATCard {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Palette.warn)
                        Text(response == nil
                            ? "服务列表暂时读不到"
                            : (response?.items == nil
                                ? "刷新失败，上次成功读取时服务列表未下发，状态未知。"
                                : (items.isEmpty
                                    ? "刷新失败，上次成功读取时没有已登记的服务。"
                                    : "刷新失败，以下为上次成功读取的数据。")))
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 2)
                        Button("重试") { Task { await store.loadServices() } }
                            .font(Typo.ui(12, .semibold))
                            .foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .disabled(store.services.isLoading)
                            .opacity(store.services.isLoading ? 0.5 : 1)
                    }
                }
            }

            if let lastRefreshTs {
                if store.services.error != nil {
                    HStack(spacing: Space.xs) {
                        Text("上次成功")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        UpdatedStamp(ts: lastRefreshTs)
                    }
                } else {
                    UpdatedStamp(ts: lastRefreshTs)
                }
            }

            if !writeEnabled, response != nil, store.services.error == nil {
                V22WriteError(text: policy?.writeGatewayEnabled == false
                    ? "后端未开启写操作，按钮暂不可用"
                    : "没拿到写操作状态，按钮暂不可用")
            }

            if items.isEmpty && store.services.error == nil && store.services.isLoading {
                ATCard { ATLoadingRow(text: "读取服务列表…") }
            } else if !itemsKnown && store.services.error == nil {
                ATCard {
                    ATEemptyInline(message: "服务列表未下发，状态未知")
                }
            } else if itemsKnown && items.isEmpty && store.services.error == nil {
                ATCard {
                    ATEemptyInline(message: "还没有已登记的服务")
                }
            } else if !items.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack(spacing: Space.sm) {
                            ATSectionHeader(title: "服务", symbol: "server.rack")
                            Spacer()
                            Text("\(items.count) 个")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                        }

                        LuxuryTextField("搜索服务", text: $searchText)
                            .accessibilityLabel("搜索服务")

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Space.xs) {
                                ForEach(filterOptions, id: \.key) { option in
                                    let count = option.key == "all" ? items.count : items.filter { servicePrimaryStatus($0) == option.key }.count
                                    let selected = filter == option.key
                                    Button {
                                        filter = option.key
                                        expanded = false
                                    } label: {
                                        HStack(spacing: Space.xxs) {
                                            Text(option.title)
                                            Text("\(count)")
                                                .monospacedDigit()
                                                .foregroundStyle(option.key == "abnormal" && count > 0 ? Palette.danger : (selected ? Palette.accent : Palette.dim))
                                        }
                                        .font(Typo.ui(12, .medium))
                                        .foregroundStyle(selected ? Palette.accent : Palette.text)
                                        .padding(.horizontal, Space.sm)
                                        .frame(minHeight: 44)
                                        .background(selected ? Palette.accent.opacity(0.12) : Palette.bg, in: Capsule())
                                        .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        }

                        Text("每个服务只计入一个主状态；搜索与筛选均针对全部 \(items.count) 个服务")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)

                        if filteredItems.isEmpty {
                            Text(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "这个筛选下没有服务" : "没有找到匹配的服务")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .center)
                        } else {
                            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    Divider().overlay(Palette.stroke.opacity(0.6))
                                }
                                ServiceCard(item: item, writeEnabled: writeEnabled, policy: policy, request: $request)
                            }
                            if filteredItems.count > 7 {
                                Button {
                                    withAnimation(.easeOut(duration: 0.18)) { expanded.toggle() }
                                } label: {
                                    Text(expanded ? "收起" : "展开全部 \(filteredItems.count) 个")
                                        .font(Typo.ui(13, .semibold))
                                        .foregroundStyle(Palette.accent)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if let extras = response?.unregistered, !extras.isEmpty {
                HStack(spacing: Space.sm) {
                    ATSectionHeader(title: store.services.error != nil ? "未登记单元（上次）" : "未登记单元", symbol: "questionmark.folder")
                    Spacer()
                    Text("\(extras.count) 项只读")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                }
                ForEach(Array(extras.enumerated()), id: \.offset) { index, extra in
                    ATCard {
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                let identifier = extra.unit ?? extra.id
                                if !identifier.isEmpty {
                                    Text(identifier)
                                        .font(Typo.mono(12, .regular))
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Text(extra.note ?? "未登记，不可操作。")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.top, Space.xs)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            HStack(spacing: Space.sm) {
                                Text("未登记服务单元 \(index + 1)")
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                    .lineLimit(1)
                                Spacer()
                                V22ReadonlyBadge(text: "只读")
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }

            if let problems = response?.registry?.problems, !problems.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ATSectionHeader(title: store.services.error != nil ? "注册表问题（上次）" : "注册表问题", symbol: "exclamationmark.triangle")
                        DisclosureGroup {
                            ForEach(Array(problems.enumerated()), id: \.offset) { _, p in
                                Text(p)
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } label: {
                            Text("查看技术详情")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .frame(minHeight: 44, alignment: .leading)
                        }
                    }
                }
            }
        }
        .task { await store.loadServices() }
        .onChange(of: store.services.isLoading) { old, new in
            if old && !new && store.services.error == nil {
                lastRefreshTs = Int64(Date().timeIntervalSince1970)
            }
        }
        .sheet(item: $request) { req in
            ServiceActionSheet(request: req)
                .environmentObject(store)
        }
    }
}

struct ServiceActionRequest: Identifiable {
    let item: ServiceItem
    let action: String
    var id: String { "\(item.id)-\(action)" }
}

private struct ATEemptyInline: View {
    let message: String

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "server.rack").foregroundStyle(Palette.dim)
            Text(message).font(Typo.auxText).foregroundStyle(Palette.dim)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 52)
    }
}

private func servicePrimaryStatus(_ item: ServiceItem) -> String {
    let candidates = [item.status, item.activeState]
        .compactMap { (value: String?) -> String? in value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
    let raw = candidates.first ?? ""
    let activeLike = raw == "ok" || raw == "active" || raw == "running"
    if activeLike, candidates.contains(where: { $0 == "down" || $0 == "failed" }) { return "abnormal" }
    if raw.contains("standby") || raw.contains("passive") { return "other" }
    if activeLike, candidates.contains(where: { $0.contains("standby") || $0.contains("passive") }) { return "other" }
    switch raw {
    case "ok", "active", "running": return "normal"
    case "inactive", "stopped": return "stopped"
    case "disabled": return "disabled"
    case "down", "failed": return "abnormal"
    case "degraded": return "degraded"
    default: return "other"
    }
}

private func serviceSortRank(_ item: ServiceItem) -> Int {
    switch servicePrimaryStatus(item) {
    case "abnormal": return 0
    case "degraded": return 1
    case "normal": return item.core == true ? 2 : 3
    case "stopped": return 4
    case "disabled": return 6
    default: return 5
    }
}

struct ServiceCard: View {
    let item: ServiceItem
    let writeEnabled: Bool
    let policy: ServiceRegistryPolicy?
    @Binding var request: ServiceActionRequest?

    private var statusText: String { serviceStatusText(item) }

    private var statusColor: Color {
        if servicePrimaryStatus(item) == "degraded" {
            return Palette.warn
        }
        switch servicePrimaryStatus(item) {
        case "normal": return Palette.ok
        case "abnormal": return Palette.danger
        case "stopped": return Palette.inactive
        default: return Palette.inactive
        }
    }

    var body: some View {
        NavigationLink {
            ServiceDetailView(item: item)
        } label: {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack(spacing: Space.xs) {
                        Text(serviceDisplayName(item))
                            .font(Typo.ui(16, .medium))
                            .foregroundStyle(Palette.text)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if item.core == true {
                            Text("核心")
                                .font(Typo.ui(10, .medium))
                                .foregroundStyle(Palette.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Palette.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.xs, style: .continuous))
                        }
                    }
                    if !item.memoryMb.isUnknown {
                        Text(Fmt.mb(item.memoryMb))
                            .font(Typo.auxText)
                            .monospacedDigit()
                            .foregroundStyle(Palette.dim)
                    }
                }
                Spacer(minLength: Space.xs)
                ATStatusDot(color: statusColor, text: statusText)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Palette.dim)
            }
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开服务详情")
    }
}

struct ServiceActionRow: View {
    let item: ServiceItem
    let writeEnabled: Bool
    let policy: ServiceRegistryPolicy?
    @Binding var request: ServiceActionRequest?

    private let actions: [ServiceActionDef] = [
        ServiceActionDef(id: "restart", title: "重启", symbol: "arrow.clockwise"),
        ServiceActionDef(id: "stop", title: "停止", symbol: "stop.fill"),
        ServiceActionDef(id: "start", title: "启动", symbol: "play.fill")
    ]

    var body: some View {
        VStack(spacing: Space.xs) {
            ForEach(actions) { action in
                let supported = serviceActionAllowed(item: item, action: action.id, writeEnabled: writeEnabled, policy: policy)
                Button {
                    request = ServiceActionRequest(item: item, action: action.id)
                } label: {
                    HStack(spacing: Space.xs) {
                        Image(systemName: action.symbol)
                        Text(action.title)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(Palette.dim)
                    }
                    .font(Typo.ui(14, .medium))
                    .foregroundStyle(action.id == "start" ? Palette.accent : Palette.danger)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, Space.sm)
                    .background(Palette.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .opacity(supported ? 1 : 0.45)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(action.title)\(serviceDisplayName(item))")
                .accessibilityHint(supported ? "打开二次确认弹窗" : "当前服务或写操作策略不允许此操作")
                .disabled(!supported)
            }
        }
    }
}

private func serviceActionAllowed(
    item: ServiceItem,
    action: String,
    writeEnabled: Bool,
    policy: ServiceRegistryPolicy?
) -> Bool {
    guard writeEnabled, item.registered == true, item.orphan == false, item.ops.contains(action) else {
        return false
    }
    if item.core == true, policy?.coreOpsBlocked == true {
        let sid = servicePolicyId(item)
        if !(policy?.coreOpsAllow.contains(sid) ?? false) { return false }
    }
    return true
}

private func serviceStatusText(_ item: ServiceItem) -> String {
    let candidates = [item.status, item.activeState]
        .compactMap { (value: String?) -> String? in value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
    let raw = candidates.first ?? "unknown"
    let activeLike = raw == "ok" || raw == "active" || raw == "running"
    if activeLike, candidates.contains(where: { $0 == "down" || $0 == "failed" }) { return "异常" }
    if raw.contains("standby") || raw.contains("passive") { return "待命" }
    if activeLike, candidates.contains(where: { $0.contains("standby") || $0.contains("passive") }) { return "待命" }
    switch raw {
    case "ok", "active", "running": return "正常"
    case "down", "failed": return "异常"
    case "inactive", "stopped": return "已停"
    case "disabled": return "已停用"
    case "degraded": return "部分功能异常"
    case "restarting": return "重启中"
    case "activating", "starting": return "启动中"
    default: return "未知"
    }
}

struct ServiceActionDef: Identifiable {
    let id: String
    let title: String
    let symbol: String
}

struct ServiceDetailView: View {
    let item: ServiceItem
    @EnvironmentObject private var store: AppStore
    @State private var request: ServiceActionRequest?

    private var policy: ServiceRegistryPolicy? { store.services.value?.registry?.policy }
    private var itemInLatestList: Bool { store.services.value?.items?.contains(where: { $0.id == item.id }) == true }
    private var writeEnabled: Bool { itemInLatestList && store.services.error == nil && policy?.writeGatewayEnabled == true }

    private func statusColor(for item: ServiceItem) -> Color {
        if servicePrimaryStatus(item) == "degraded" {
            return Palette.warn
        }
        switch servicePrimaryStatus(item) {
        case "normal": return Palette.ok
        case "abnormal": return Palette.danger
        case "stopped": return Palette.inactive
        default: return Palette.inactive
        }
    }

    var body: some View {
        let item = store.services.value?.items?.first(where: { $0.id == self.item.id }) ?? self.item
        V22Page(title: serviceDisplayName(item, fallback: "服务详情"), subtitle: item.purpose) {
            if item.isDangerous || (policy?.dangerExtraWarning.contains(servicePolicyId(item)) == true) {
                ATCard {
                    HStack(alignment: .top, spacing: Space.sm) {
                        Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(Palette.danger)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("危险服务")
                                .font(Typo.moduleTitle)
                                .foregroundStyle(Palette.text)
                            Text("重启或停止可能影响监控、入口或依赖链。")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "状态", symbol: "waveform.path.ecg")
                    if store.services.error != nil {
                        Text("刷新失败，以下状态来自上次成功读取")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if !itemInLatestList {
                        Text(store.services.value?.items == nil
                             ? "服务列表状态暂未获取，以下为上次读取信息"
                             : "该服务已不在最新列表，以下为上次读取信息")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: Space.sm) {
                        Text("状态")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .frame(width: 64, alignment: .leading)
                        ATStatusDot(color: statusColor(for: item), text: serviceStatusText(item))
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44, alignment: .center)
                    .accessibilityElement(children: .combine)
                    detailLine("内存", item.memoryMb.isUnknown ? "未知" : Fmt.mb(item.memoryMb))
                    detailLine("运行时长", item.uptimeS.isUnknown ? "未知" : Fmt.uptime(item.uptimeS))
                    detailLine("重启次数", item.restarts.isUnknown ? "未知" : item.restarts.display)
                    if let note = item.note, !note.isEmpty { detailLine("说明", note) }
                    if let opsNote = item.opsNote, !opsNote.isEmpty { detailLine("操作说明", opsNote) }
                    if item.unit != nil || item.serviceId != nil {
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                if let sid = item.serviceId { detailLine("服务标识", sid) }
                                if let unit = item.unit { detailLine("服务单元", unit) }
                            }
                            .padding(.top, Space.xs)
                        } label: {
                            Text("技术信息")
                                .font(Typo.ui(14, .medium))
                                .foregroundStyle(Palette.dim)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }

            if !item.probes.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ATSectionHeader(title: "探活", symbol: "antenna.radiowaves.left.and.right")
                        ForEach(item.probes) { probe in
                            HStack(spacing: Space.xs) {
                                Text(probe.label ?? probe.name ?? "探针")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                ATStatusDot(
                                    color: probe.ok == true ? Palette.ok : (probe.ok == false ? Palette.danger : Palette.warn),
                                    text: probe.ok == true ? "正常" : (probe.ok == false ? "异常" : "未知")
                                )
                            }
                            .frame(minHeight: 44, alignment: .center)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }

            if !item.ports.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ATSectionHeader(title: "端口", symbol: "network")
                        ForEach(item.ports) { p in
                            detailLine("\(p.bind ?? "—"):\(p.port.isUnknown ? "未知" : p.port.display)", p.role ?? "")
                        }
                    }
                }
            }

            if !item.deps.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ATSectionHeader(title: "依赖", symbol: "link")
                        Text(item.deps.joined(separator: " · "))
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        ATSectionHeader(title: "管理", symbol: "slider.horizontal.3")
                        if item.core == true {
                            Text("这是核心服务，停止或重启可能影响其承载的功能。")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !writeEnabled {
                            Text(store.services.error != nil ? "状态刷新失败，暂不可操作" : (!itemInLatestList ? (store.services.value?.items == nil ? "服务列表状态暂未获取，暂不可操作" : "该服务已不在最新列表中，暂不可操作") : (policy?.writeGatewayEnabled == false ? "后端只读" : "写网关未知")))
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                        }
                    }
                    ServiceActionRow(item: item, writeEnabled: writeEnabled, policy: policy, request: $request)
                    if item.core == true, policy?.coreOpsBlocked == true,
                       !(policy?.coreOpsAllow.contains(servicePolicyId(item)) ?? false) {
                        Text("核心服务暂不允许启停。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                }
            }
        }
        .sheet(item: $request) { req in
            ServiceActionSheet(request: req)
                .environmentObject(store)
        }
    }

    private func detailLine(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Text(key).font(Typo.auxText).foregroundStyle(Palette.dim).frame(width: 64, alignment: .leading)
            Text(value).font(Typo.bodyText).monospacedDigit().foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44, alignment: .top)
        .accessibilityElement(children: .combine)
    }
}

struct ServiceActionSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: ServiceActionRequest

    @State private var dangerAcknowledged = false
    @State private var confirmText = ""
    @State private var working = false
    @State private var outcomeUnconfirmed = false
    @State private var errorText: String?

    private var policy: ServiceRegistryPolicy? { store.services.value?.registry?.policy }

    private var currentItem: ServiceItem {
        store.services.value?.items?.first(where: { $0.id == request.item.id }) ?? request.item
    }

    private var actionAllowed: Bool {
        guard store.services.value?.items?.contains(where: { $0.id == currentItem.id }) == true else { return false }
        return serviceActionAllowed(item: currentItem, action: request.action, writeEnabled: store.services.error == nil && policy?.writeGatewayEnabled == true, policy: policy)
    }

    private var extraDanger: Bool {
        if currentItem.isDangerous { return true }
        let sid = servicePolicyId(currentItem)
        return policy?.dangerExtraWarning.contains(sid) == true
    }

    private var expectedConfirmText: String? {
        if request.action == "stop" || request.action == "restart" { return confirmName }
        if request.action == "start", extraDanger { return confirmName }
        return nil
    }

    private var confirmName: String {
        serviceDisplayName(currentItem)
    }

    private var confirmTextSatisfied: Bool {
        guard let expected = expectedConfirmText, !expected.isEmpty else { return true }
        return confirmText.trimmingCharacters(in: .whitespacesAndNewlines) == expected
    }

    private var actionTitle: String {
        switch request.action {
        case "start": return "启动"
        case "stop": return "停止"
        default: return "重启"
        }
    }

    private var itemImpactText: String {
        if request.action == "start" { return "启动后将恢复该服务承载的功能。" }
        return currentItem.core == true ? "这是核心服务，操作会影响其承载的功能，确认后需通过 Face ID。" : "操作期间该服务承载的功能可能短暂不可用，确认后需通过 Face ID。"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            Text("\(actionTitle) \(serviceDisplayName(currentItem))")
                                .font(Typo.moduleTitle)
                                .foregroundStyle(Palette.text)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                            Text(itemImpactText)
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.bottom, Space.xxs)
                            if extraDanger {
                                Text("危险服务：可能影响监控自身、公网入口或依赖服务。")
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(Space.sm)
                                    .background(Palette.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Palette.danger.opacity(0.18), lineWidth: 1))
                                Toggle("我理解风险，仍要执行", isOn: $dangerAcknowledged)
                                    .font(Typo.bodyText)
                                    .tint(Palette.danger)
                                    .disabled(working)
                                    .padding(.top, Space.xxs)
                                    .frame(minHeight: 44)
                            }
                            if let expected = expectedConfirmText, !expected.isEmpty {
                                VStack(alignment: .leading, spacing: Space.sm) {
                                    Text("输入服务名确认：\(expected)")
                                        .font(Typo.bodyText)
                                        .foregroundStyle(Palette.text)
                                    LuxuryTextField(expected, text: $confirmText)
                                        .accessibilityLabel("输入服务名确认")
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .disabled(working)
                                }
                            }

                        }
                    }

                    if let errorText { V22WriteError(text: errorText) }
                    if !actionAllowed {
                        Text(store.services.error != nil ? "状态刷新失败，不能继续执行。请关闭后刷新核对。" : (store.services.value?.items == nil ? "服务列表状态暂未获取，不能继续执行。请关闭后刷新核对。" : (store.services.value?.items?.contains(where: { $0.id == currentItem.id }) == false ? "该服务已不在最新列表中，不能继续执行。" : (policy?.writeGatewayEnabled == true ? "当前服务状态或操作策略已变化，请关闭后刷新核对。" : (policy?.writeGatewayEnabled == false ? "后端未开启写操作，不能继续执行。" : "写网关状态未知，不能继续执行。")))))
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        Task { await execute() }
                    } label: {
                        HStack(spacing: Space.sm) {
                            if working { ProgressView().controlSize(.small) }
                            else { Image(systemName: "faceid") }
                            Text(working ? "执行中…" : "Face ID 确认并\(actionTitle)")
                                .font(Typo.ui(15, .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, Space.sm)
                    }
                    .buttonStyle(LuxuryButtonStyle())
                    .tint((working || outcomeUnconfirmed || !actionAllowed || (extraDanger && !dangerAcknowledged) || !confirmTextSatisfied) ? Palette.inactive : ((request.action == "stop" || extraDanger) ? Palette.danger : Palette.accent))
                    .disabled(working || outcomeUnconfirmed || !actionAllowed || (extraDanger && !dangerAcknowledged) || !confirmTextSatisfied)

                    Button("取消") { dismiss() }
                        .buttonStyle(.plain)
                        .font(Typo.ui(14, .medium))
                        .foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                        .disabled(working)
                }
                .padding(Space.pageMargin)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("二次确认")
            .navigationBarTitleDisplayMode(.inline)

        }
        .interactiveDismissDisabled(working)
    }

    private func execute() async {
        guard !working, actionAllowed else { return }
        working = true
        errorText = nil
        defer { working = false }
        do {
            let response = try await store.operateService(
                currentItem,
                action: request.action,
                dangerConfirmed: extraDanger ? dangerAcknowledged : true,
                confirmText: expectedConfirmText == nil ? nil : confirmText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            if response.simulated == true || response.simulate == true {
                errorText = "操作未真正执行，当前是模拟模式"
                return
            }
            await store.loadServices()
            dismiss()
        } catch {
            outcomeUnconfirmed = true
            errorText = "操作结果暂未确认。为避免重复执行，请关闭本窗口，刷新服务状态并核对后再操作"
        }
    }
}
