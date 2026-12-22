import SwiftUI

// MARK: - 服务注册表（/api/v1/services 动态驱动）

struct ServicesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var request: ServiceActionRequest?
    @State private var lastRefreshTs: Int64?

    private var response: ServicesResponse? { store.services.value }
    private var items: [ServiceItem] { response?.items ?? [] }
    private var writeEnabled: Bool { store.services.error == nil && response?.registry?.policy?.writeGatewayEnabled == true }
    private var policy: ServiceRegistryPolicy? { response?.registry?.policy }

    var body: some View {
        V22Page(title: "服务注册表", subtitle: "列表完全来自后端注册表；新服务登记后自动出现，不在 app 内写死。") {
            if let err = store.services.error {
                if items.isEmpty {
                    GlassPanel { ErrorStateView(error: err) { Task { await store.loadServices() } } }
                } else {
                    GlassPanel {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Palette.amber)
                            Text("刷新失败，以下为上次成功读取的数据。")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 2)
                            Button("重试") { Task { await store.loadServices() } }
                                .font(Typo.mono(9.5, .medium))
                                .foregroundStyle(Palette.cyan)
                        }
                    }
                }
            }

            if let lastRefreshTs {
                UpdatedStamp(ts: lastRefreshTs)
            }

            if writeEnabled {
                HStack(spacing: 6) {
                    Image(systemName: "lock.open.fill").foregroundStyle(Palette.green)
                    Text("写网关已启用：敏感操作需 Face ID + 二次确认，并写入审计。")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                }
                .padding(.horizontal, 4)
            } else if response != nil {
                V22WriteError(text: policy?.writeGatewayEnabled == false
                    ? ((policy?.note?.isEmpty ?? true) ? "后端写网关未启用，启停按钮保持禁用；不伪造可操作状态。" : policy?.note ?? "")
                    : "写网关状态未知，启停按钮保持禁用；不伪造可操作状态。")
            }

            SectionHeader(title: "已登记服务", trailing: (items.isEmpty && store.services.error != nil) ? "未知" : "\(items.count) 项", symbol: "server.rack")

            if items.isEmpty && store.services.isLoading {
                GlassPanel { LoadingRow(text: "读取服务注册表…") }
            } else if items.isEmpty && store.services.error == nil {
                V22Empty(symbol: "server.rack", title: "没有服务", detail: "后端未返回注册表项目。")
            } else {
                ForEach(items) { item in
                    ServiceCard(item: item, writeEnabled: writeEnabled, policy: policy, request: $request)
                }
            }

            if let extras = response?.unregistered, !extras.isEmpty {
                SectionHeader(title: "未登记单元", trailing: "\(extras.count) 项只读", symbol: "questionmark.folder")
                ForEach(extras) { extra in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(extra.unit ?? extra.id ?? "未知单元")
                                    .font(Typo.mono(11, .medium))
                                    .foregroundStyle(Palette.text)
                                    .lineLimit(1)
                                Spacer()
                                V22ReadonlyBadge(text: "未登记 · 只读")
                            }
                            Text(extra.note ?? "未在注册表登记，AllTime 不允许操作。")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if let problems = response?.registry?.problems, !problems.isEmpty {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 5) {
                        SectionHeader(title: "注册表问题", symbol: "exclamationmark.triangle")
                        ForEach(problems, id: \.self) { p in
                            Text("· \(p)").font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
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

struct ServiceCard: View {
    let item: ServiceItem
    let writeEnabled: Bool
    let policy: ServiceRegistryPolicy?
    @Binding var request: ServiceActionRequest?

    private var statusText: String {
        serviceStatusText(item)
    }

    private var statusColor: Color {
        switch (item.status ?? item.activeState ?? "").lowercased() {
        case "ok", "active", "running": return Palette.green
        case "down", "failed": return Palette.red
        case "inactive", "disabled": return Palette.dim
        default: return Palette.amber
        }
    }

    var body: some View {
        GlassPanel(tint: item.isDangerous ? Palette.red : nil, padding: 13) {
            VStack(alignment: .leading, spacing: 10) {
                NavigationLink {
                    ServiceDetailView(item: item)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(item.label ?? item.serviceId ?? item.unit ?? "服务")
                                .font(Typo.ui(13.5, .semibold))
                                .foregroundStyle(Palette.text)
                                .lineLimit(1)
                            if item.core == true { TagChip(text: "CORE", color: Palette.cyan) }
                            if item.isDangerous { TagChip(text: "危险", color: Palette.red) }
                            Spacer(minLength: 2)
                            Text(statusText)
                                .font(Typo.mono(10, .medium))
                                .foregroundStyle(statusColor)
                        }
                        if let purpose = item.purpose, !purpose.isEmpty {
                            Text(purpose)
                                .font(Typo.ui(11))
                                .foregroundStyle(Palette.dim)
                                .lineLimit(2)
                        }
                        HStack(spacing: 8) {
                            Text(item.unit ?? "unit 未下发")
                            if !item.memoryMb.isUnknown { Text("内存 \(Fmt.mb(item.memoryMb))") }
                            if let up = item.uptimeS.double, up > 0 { Text("运行 \(Fmt.uptime(item.uptimeS))") }
                        }
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim.opacity(0.9))
                        .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)

                ServiceActionRow(item: item, writeEnabled: writeEnabled, policy: policy, request: $request)
            }
        }
    }
}

struct ServiceActionRow: View {
    let item: ServiceItem
    let writeEnabled: Bool
    let policy: ServiceRegistryPolicy?
    @Binding var request: ServiceActionRequest?

    private let actions: [ServiceActionDef] = [
        ServiceActionDef(id: "start", title: "启动", symbol: "play.fill"),
        ServiceActionDef(id: "stop", title: "停止", symbol: "stop.fill"),
        ServiceActionDef(id: "restart", title: "重启", symbol: "arrow.clockwise")
    ]

    var body: some View {
        HStack(spacing: 7) {
            ForEach(actions) { action in
                let supported = serviceActionAllowed(item: item, action: action.id, writeEnabled: writeEnabled, policy: policy)
                Button {
                    request = ServiceActionRequest(item: item, action: action.id)
                } label: {
                    Label(action.title, systemImage: action.symbol)
                        .font(Typo.mono(9.5, .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(action.id == "stop" ? Palette.red : Palette.cyan)
                .disabled(!supported)
                .opacity(supported ? 1 : 0.45)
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
    guard writeEnabled, item.registered != false, item.orphan != true, item.ops.contains(action) else {
        return false
    }
    if item.core == true, policy?.coreOpsBlocked == true {
        let sid = item.serviceId ?? item.unit ?? ""
        if !(policy?.coreOpsAllow.contains(sid) ?? false) { return false }
    }
    return true
}

private func serviceStatusText(_ item: ServiceItem) -> String {
    switch (item.status ?? item.activeState ?? "unknown").lowercased() {
    case "ok", "active", "running": return "正常"
    case "down", "failed": return "异常"
    case "inactive": return "已停止"
    case "disabled": return "已停用"
    case "unknown": return "未知"
    default:
        let raw = item.status ?? item.activeState ?? ""
        return raw.isEmpty ? "未知" : raw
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
    private var writeEnabled: Bool { store.services.error == nil && policy?.writeGatewayEnabled == true }

    var body: some View {
        let item = store.services.value?.items.first { $0.id == self.item.id } ?? self.item
        V22Page(title: item.label ?? item.serviceId ?? item.unit ?? "服务详情", subtitle: item.purpose) {
            if item.isDangerous || (policy?.dangerExtraWarning.contains(item.serviceId ?? item.unit ?? "") == true) {
                GlassPanel(tint: Palette.red) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(Palette.red)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("危险服务")
                                .font(Typo.ui(12.5, .semibold))
                                .foregroundStyle(Palette.text)
                            Text("重启或停止可能影响监控、入口或依赖链；操作前会要求额外勾选确认。")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            GlassPanel {
                VStack(alignment: .leading, spacing: 7) {
                    SectionHeader(title: "状态", trailing: serviceStatusText(item), symbol: "waveform.path.ecg")
                    detailLine("Unit", item.unit ?? "—")
                    detailLine("状态", serviceStatusText(item))
                    detailLine("内存", item.memoryMb.isUnknown ? "未知" : Fmt.mb(item.memoryMb))
                    detailLine("运行时长", item.uptimeS.double == nil ? "未知" : Fmt.uptime(item.uptimeS))
                    detailLine("重启次数", item.restarts.display)
                    if let note = item.note, !note.isEmpty { detailLine("说明", note) }
                    if let opsNote = item.opsNote, !opsNote.isEmpty { detailLine("操作", opsNote) }
                }
            }

            if !item.probes.isEmpty {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "探活", symbol: "antenna.radiowaves.left.and.right")
                        ForEach(item.probes) { probe in
                            HStack(spacing: 6) {
                                Circle().fill(probe.ok == true ? Palette.green : (probe.ok == false ? Palette.red : Palette.amber))
                                    .frame(width: 7, height: 7)
                                Text(probe.label ?? probe.name ?? "探针")
                                    .font(Typo.mono(10))
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                Text(probe.ok == true ? "正常" : (probe.ok == false ? "异常" : "未知"))
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(probe.ok == true ? Palette.green : (probe.ok == false ? Palette.red : Palette.amber))
                            }
                        }
                    }
                }
            }

            if !item.ports.isEmpty {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 7) {
                        SectionHeader(title: "端口", symbol: "network")
                        ForEach(item.ports) { p in
                            detailLine("\(p.bind ?? "—"):\(p.port.display)", p.role ?? "")
                        }
                    }
                }
            }

            if !item.deps.isEmpty {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 7) {
                        SectionHeader(title: "依赖", symbol: "link")
                        Text(item.deps.joined(separator: " · "))
                            .font(Typo.mono(10))
                            .foregroundStyle(Palette.dim)
                    }
                }
            }

            GlassPanel {
                VStack(alignment: .leading, spacing: 9) {
                    SectionHeader(title: "操作", trailing: writeEnabled ? nil : (policy?.writeGatewayEnabled == false ? "后端只读" : "写网关未知"), symbol: "slider.horizontal.3")
                    ServiceActionRow(item: item, writeEnabled: writeEnabled, policy: policy, request: $request)
                    if item.core == true, policy?.coreOpsBlocked == true,
                       !(policy?.coreOpsAllow.contains(item.serviceId ?? item.unit ?? "") ?? false) {
                        Text("核心服务本阶段禁止启停；按钮只读，避免误停监控与 DeepTutor。")
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("启停/重启统一走 ops prepare + execute；Face ID、危险服务额外确认、审计均由后端记录。")
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .sheet(item: $request) { req in
            ServiceActionSheet(request: req)
        }
    }

    private func detailLine(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(key).font(Typo.mono(9.5)).foregroundStyle(Palette.dim).frame(width: 54, alignment: .leading)
            Text(value).font(Typo.mono(9.5)).foregroundStyle(Palette.text.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

struct ServiceActionSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: ServiceActionRequest

    @State private var dangerAcknowledged = false
    @State private var confirmText = ""
    @State private var working = false
    @State private var errorText: String?

    private var policy: ServiceRegistryPolicy? { store.services.value?.registry?.policy }

    private var currentItem: ServiceItem {
        store.services.value?.items.first { $0.id == request.item.id } ?? request.item
    }

    private var actionAllowed: Bool {
        serviceActionAllowed(item: currentItem, action: request.action, writeEnabled: store.services.error == nil && policy?.writeGatewayEnabled == true, policy: policy)
    }

    private var extraDanger: Bool {
        if currentItem.isDangerous { return true }
        let sid = currentItem.serviceId ?? currentItem.unit ?? ""
        return policy?.dangerExtraWarning.contains(sid) == true
    }

    private var expectedConfirmText: String? {
        if request.action == "stop" || request.action == "restart" { return confirmName }
        if request.action == "start", extraDanger { return confirmName }
        return nil
    }

    private var confirmName: String {
        let candidates = [currentItem.label, currentItem.serviceId, currentItem.unit]
        return candidates.compactMap { $0 }.first { !$0.isEmpty } ?? "服务"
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    GlassPanel(tint: extraDanger ? Palette.red : Palette.cyan) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(actionTitle) \(currentItem.label ?? currentItem.serviceId ?? currentItem.unit ?? "服务")")
                                .font(Typo.ui(22, .bold))
                                .foregroundStyle(Palette.text)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                                .shadow(color: Palette.cyan.opacity(0.22), radius: 8, x: 0, y: 2)
                            Text(currentItem.unit ?? "unit 未下发")
                                .font(Typo.mono(11))
                                .foregroundStyle(Palette.dim)
                                .padding(.bottom, 2)
                            if extraDanger {
                                Text("危险服务：可能影响监控自身、公网入口或依赖服务。")
                                    .font(Typo.ui(13))
                                    .foregroundStyle(Palette.red)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(10)
                                    .background(Palette.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Palette.red.opacity(0.18), lineWidth: 1))
                                Toggle("我理解风险，仍要执行", isOn: $dangerAcknowledged)
                                    .font(Typo.ui(12.5, .medium))
                                    .tint(Palette.red)
                                    .disabled(working)
                                    .padding(.top, 2)
                            }
                            if let expected = expectedConfirmText, !expected.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("输入服务名确认：\(expected)")
                                        .font(Typo.mono(10.5))
                                        .foregroundStyle(Palette.amber)
                                    LuxuryTextField(expected, text: $confirmText)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .disabled(working)
                                }
                            }
                            Text("下一步会弹出 Face ID；确认后后端生成一次性确认码并执行，结果写入审计日志。")
                                .font(Typo.mono(10))
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 2)
                        }
                    }
                    .appearAnimation(delay: 0.05)
                    .shadow(color: Palette.cyan.opacity(0.16), radius: 18, x: 0, y: 8)

                    if let errorText { V22WriteError(text: errorText).appearAnimation(delay: 0.08) }

                    Button {
                        Task { await execute() }
                    } label: {
                        HStack(spacing: 8) {
                            if working { ProgressView().controlSize(.small).tint(Palette.bg) }
                            else { Image(systemName: "faceid") }
                            Text(working ? "执行中…" : "Face ID 确认并\(actionTitle)")
                                .font(Typo.ui(14, .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .shadow(color: Palette.cyan.opacity(working ? 0.25 : 0.5), radius: 14, x: 0, y: 0)
                        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: working)
                        .appearAnimation(delay: 0.12)
                        .padding(.vertical, 11)
                        .background(Palette.cyan, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(Palette.bg)
                    }
                    .disabled(working || !actionAllowed || (extraDanger && !dangerAcknowledged) || !confirmTextSatisfied)

                    Button("取消") { dismiss() }
                        .font(Typo.ui(12, .medium))
                        .foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity)
                        .disabled(working)
                }
                .padding(16)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("二次确认")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundStyle(Palette.cyan).disabled(working)
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(working)
    }

    private func execute() async {
        guard !working else { return }
        working = true
        errorText = nil
        defer { working = false }
        do {
            let response = try await store.operateService(
                currentItem,
                action: request.action,
                dangerConfirmed: extraDanger ? dangerAcknowledged : true,
                confirmText: expectedConfirmText
            )
            if response.simulated == true || response.simulate == true {
                let detail = [response.note, response.result, response.detail]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " / ")
                errorText = detail.isEmpty ? "操作未真正执行（模拟模式）" : "操作未真正执行：\(detail)"
                return
            }
            await store.loadServices()
            if let err = store.services.error {
                errorText = "操作已提交，但状态回读失败：\(err)"
                return
            }
            dismiss()
        } catch {
            errorText = AppStore.apiError(error).message
        }
    }
}
