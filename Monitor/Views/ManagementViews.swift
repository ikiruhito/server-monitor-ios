import SwiftUI

// MARK: - 统一接口 / Bark

struct InterfacesView: View {
    @EnvironmentObject private var store: AppStore

    private var data: InterfacesResponse? { store.interfaces.value }

    var body: some View {
        V22Page(title: "统一接口", subtitle: "") {
            errorSection

            countsCard

            HStack(alignment: .firstTextBaseline) {
                ATSectionHeader(title: "服务入口", symbol: "point.3.connected.trianglepath.dotted")
                Spacer(minLength: Space.xs)
                Text(data?.interfaces == nil || (data?.interfaces.isEmpty == true && (data?.counts?.total.int ?? 1) != 0) ? "—" : "\(data?.interfaces.count ?? 0) 项").font(Typo.auxText).foregroundStyle(Palette.dim)
            }
            if let items = data?.interfaces, !items.isEmpty {
                ForEach(items) { item in
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            HStack(spacing: Space.xs) {
                                Text(item.service?.isEmpty == false ? (item.service ?? "服务") : (item.serviceId?.isEmpty == false ? (item.serviceId ?? "服务") : "服务"))
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                if item.core == true { TagChip(text: "CORE", color: Palette.accent) }
                                if (item.danger ?? "").lowercased() == "high" { TagChip(text: "危险", color: Palette.danger) }
                                Spacer(minLength: Space.xxs)
                                V22ReadonlyBadge(text: "只读")
                            }
                            if let pub = item.publicEntry, !pub.isEmpty { line("入口", pub, Palette.accent) }
                            if let up = item.upstream, !up.isEmpty { line("上游", up) }
                            line("鉴权", item.auth ?? "未知", item.auth == "无鉴权" ? Palette.warn : Palette.dim)
                            if let note = item.note, !note.isEmpty { line("说明", note) }
                        }
                    }
                }
            } else if store.interfaces.isLoading {
                ATCard { ATLoadingRow(text: "读取接口清单…") }
            } else if store.interfaces.error == nil, data?.interfaces == nil {
                ATEmptyState(symbol: "point.3.connected.trianglepath.dotted", message: "服务入口列表未下发，状态未知", actionTitle: nil, action: nil)
            } else if let items = data?.interfaces, items.isEmpty, store.interfaces.error == nil {
                if let total = data?.counts?.total.int, total > 0 {
                    ATEmptyState(symbol: "point.3.connected.trianglepath.dotted", message: "有 \(total) 个服务入口，但没拿到列表", actionTitle: nil, action: nil)
                } else if data?.counts?.total.int == nil {
                    ATEmptyState(symbol: "point.3.connected.trianglepath.dotted", message: "服务入口列表为空，总数暂未获取", actionTitle: nil, action: nil)
                } else {
                    ATEmptyState(symbol: "point.3.connected.trianglepath.dotted", message: "暂无服务入口", actionTitle: nil, action: nil)
                }
            }

            if let bark = data?.bark {
                ATSectionHeader(title: "Bark", symbol: "bell.badge.fill")
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        if let entry = bark.sendEntry {
                            line("发送入口", entry.path ?? "未下发")
                            line("可用", entry.connectable == true ? "可连接" : (entry.connectable == false ? "不可连接" : "未知"), entry.connectable == true ? Palette.ok : (entry.connectable == false ? Palette.warn : Palette.dim))
                            line("鉴权", entry.auth ?? "未下发")
                            line("测试推送", entry.testPushEndpoint ?? "未下发")
                            line("限流", entry.testPushLimit ?? "未下发")
                        } else {
                            Text("发送入口未下发")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }

                if let summary = bark.ledgerSummary {
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            HStack(alignment: .firstTextBaseline) {
                                ATSectionHeader(title: "推送台账", symbol: "list.bullet.rectangle")
                                Spacer(minLength: Space.xs)
                                Text(summary.window ?? "—").font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                            HStack(spacing: 0) {
                                StatCell(title: "成功", value: summary.ok.display, accent: summary.ok.int == nil ? Palette.dim : Palette.ok)
                                StatCell(title: "跳过", value: summary.skip.display, accent: Palette.dim)
                                StatCell(title: "失败", value: summary.fail.display, accent: summary.fail.int == nil ? Palette.dim : (summary.fail.int == 0 ? Palette.ok : Palette.danger))
                            }
                            if !bark.failures.isEmpty {
                                ForEach(bark.failures.prefix(5)) { f in
                                    line("失败 \(Fmt.clock(f.ts))", f.detail ?? f.source ?? "—", Palette.danger)
                                }
                            }
                        }
                    }
                }

                if !bark.callers.isEmpty {
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            HStack(alignment: .firstTextBaseline) {
                                ATSectionHeader(title: "调用方", symbol: "person.2.wave.2")
                                Spacer(minLength: Space.xs)
                                Text("\(bark.callers.count) 个").font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                            ForEach(bark.callers) { c in
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(c.label ?? c.caller ?? "调用方")
                                        .font(Typo.bodyText)
                                        .foregroundStyle(Palette.text)
                                    Text([c.via, c.endpoint, c.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
            }

            problemsSection
        }
        .task { await store.loadInterfaces() }
    }

    @ViewBuilder
    private var errorSection: some View {
        if let err = store.interfaces.error, data == nil {
            ATCard { ErrorStateView(error: err) { Task { await store.loadInterfaces() } } }
        } else if let err = store.interfaces.error {
            V22WriteError(text: "刷新失败，当前显示上次读取的数据：\(err.localizedDescription)")
        }
    }

    @ViewBuilder
    private var countsCard: some View {
        if let counts = data?.counts {
            ATCard {
                HStack(spacing: 0) {
                    StatCell(title: "入口", value: counts.total.display, accent: Palette.accent)
                    StatCell(title: "无鉴权", value: counts.noAuth.display, accent: counts.noAuth.int == 0 ? Palette.ok : Palette.warn)
                    StatCell(title: "鉴权未知", value: counts.unknownAuth.display, accent: Palette.warn)
                }
                .monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private var problemsSection: some View {
        if let data = data {
            if data.problemsDecoded {
                if !data.problems.isEmpty {
                    V22WriteError(text: data.problems.joined(separator: "；"))
                }
            } else {
                ATCard {
                    Label("问题列表未下发，状态未知", systemImage: "questionmark.circle")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func line(_ key: String, _ value: String, _ color: Color = Palette.text) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Text(key).font(Typo.auxText).foregroundStyle(Palette.dim).frame(width: 64, alignment: .leading)
            Text(value).font(Typo.bodyText).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 定时任务

struct TimersView: View {
    @EnvironmentObject private var store: AppStore

    private var data: TimersResponse? { store.timers.value }

    var body: some View {
        V22Page(title: "定时任务", subtitle: "") {
            if let err = store.timers.error, data == nil {
                ATCard { ErrorStateView(error: err) { Task { await store.loadTimers() } } }
            } else if let err = store.timers.error {
                V22WriteError(text: "刷新失败，当前显示上次读取的数据：\(err.localizedDescription)")
            }

            if let counts = data?.counts {
                ATCard {
                    HStack(spacing: 0) {
                        StatCell(title: "Timer", value: counts.timers.display, accent: Palette.accent)
                        StatCell(title: "只读", value: counts.readOnly.display, accent: Palette.dim)
                        StatCell(title: "Cron", value: counts.cron.display, accent: Palette.blue)
                    }
                    .monospacedDigit()
                }
            }

            if let data = data, data.writeEnabled == false {
                ATCard {
                    Label(data.note ?? "定时任务目前只能查看，不能修改。", systemImage: "info.circle")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                ATSectionHeader(title: "Systemd Timer", symbol: "timer")
                Spacer(minLength: Space.xs)
                Text(data?.timers == nil || (data?.timers.isEmpty == true && (data?.counts?.timers.int ?? 1) != 0) ? "—" : "\(data?.timers.count ?? 0) 项").font(Typo.auxText).foregroundStyle(Palette.dim)
            }
            if let timers = data?.timers, !timers.isEmpty {
                ForEach(timers) { timer in
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            HStack(spacing: Space.xs) {
                                Text(timer.unit ?? "—")
                                    .font(Typo.mono(12, .semibold))
                                    .foregroundStyle(Palette.text)
                                    .lineLimit(1)
                                Spacer(minLength: Space.xxs)
                                V22ReadonlyBadge(text: timer.control == "safe" ? "可控制（未开放）" : "只读")
                            }
                            if let activates = timer.activates, !activates.isEmpty {
                                Text("触发 \(activates)").font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                if let ts = timer.nextTs.int, ts > 0 {
                                    Text("下次 \(Fmt.dayTime(Int64(ts)))")
                                } else {
                                    Text("下次 \(timer.nextAt ?? "—")")
                                }
                                if let ts = timer.lastTs.int, ts > 0 {
                                    Text("上次 \(Fmt.ago(Int64(ts)))")
                                } else {
                                    Text("上次 \(timer.lastAt ?? "—")")
                                }
                            }
                            .font(Typo.mono(11))
                            .monospacedDigit()
                            .foregroundStyle(Palette.dim)
                            .accessibilityElement(children: .combine)
                            if let note = timer.note, !note.isEmpty {
                                Text(note).font(Typo.auxText).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            } else if store.timers.isLoading {
                ATCard { ATLoadingRow(text: "读取定时任务…") }
            } else if store.timers.error == nil, data?.timers == nil {
                ATEmptyState(symbol: "timer", message: "Timer 列表未下发，状态未知", actionTitle: nil, action: nil)
            } else if let timers = data?.timers, timers.isEmpty, store.timers.error == nil {
                if let total = data?.counts?.timers.int, total > 0 {
                    ATEmptyState(symbol: "timer", message: "有 \(total) 个 Timer，但没拿到列表", actionTitle: nil, action: nil)
                } else if data?.counts?.timers.int == nil {
                    ATEmptyState(symbol: "timer", message: "Timer 列表为空，总数暂未获取", actionTitle: nil, action: nil)
                } else {
                    ATEmptyState(symbol: "timer", message: "暂无 Systemd Timer", actionTitle: nil, action: nil)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                ATSectionHeader(title: "Cron", symbol: "calendar.badge.clock")
                Spacer(minLength: Space.xs)
                Text(data?.cron == nil || (data?.cron.isEmpty == true && (data?.counts?.cron.int ?? 1) != 0) ? "—" : "\(data?.cron.count ?? 0) 项").font(Typo.auxText).foregroundStyle(Palette.dim)
            }
            if let cron = data?.cron, !cron.isEmpty {
                ForEach(cron) { c in
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            HStack {
                                Text(c.source ?? "cron").font(Typo.mono(13, .medium)).foregroundStyle(Palette.text)
                                Spacer()
                                V22ReadonlyBadge(text: "只读")
                            }
                            Text(c.line ?? "—")
                                .font(Typo.mono(11))
                                .foregroundStyle(Palette.dim)
                                .lineLimit(3)
                                .textSelection(.enabled)
                            if let note = c.note, !note.isEmpty {
                                Text(note).font(Typo.auxText).foregroundStyle(Palette.dim)
                            }
                        }
                    }
                }
            } else if store.timers.isLoading {
                ATCard { ATLoadingRow(text: "读取 Cron 任务…") }
            } else if store.timers.error == nil, data?.cron == nil {
                ATEmptyState(symbol: "calendar.badge.clock", message: "Cron 列表未下发，状态未知", actionTitle: nil, action: nil)
            } else if let cron = data?.cron, cron.isEmpty, store.timers.error == nil {
                if let total = data?.counts?.cron.int, total > 0 {
                    ATEmptyState(symbol: "calendar.badge.clock", message: "有 \(total) 个 Cron 任务，但没拿到列表", actionTitle: nil, action: nil)
                } else if data?.counts?.cron.int == nil {
                    ATEmptyState(symbol: "calendar.badge.clock", message: "Cron 列表为空，总数暂未获取", actionTitle: nil, action: nil)
                } else {
                    ATEmptyState(symbol: "calendar.badge.clock", message: "暂无 Cron 任务", actionTitle: nil, action: nil)
                }
            }

            if let external = data?.external, !external.isEmpty {
                ATSectionHeader(title: "外部任务", symbol: "arrow.up.forward.app")
                ForEach(external) { e in
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(e.source ?? "外部").font(Typo.bodyText).foregroundStyle(Palette.text)
                            ATStatusDot(
                                color: e.available == true ? Palette.ok : (e.available == false ? Palette.warn : Palette.dim),
                                text: e.available == true ? "可用" : (e.available == false ? "不可用" : "未提供清单")
                            )
                            if let note = e.note, !note.isEmpty {
                                Text(note).font(Typo.auxText).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        .task { await store.loadTimers() }
    }
}

// MARK: - Key 管理

struct KeyManagementView: View {
    @EnvironmentObject private var store: AppStore
    @SceneStorage("perf3.management.newName") private var newName = ""
    @SceneStorage("perf3.management.newScope") private var newScope = "write"
    @State private var pendingDisable: MonitorTokenRow?
    @State private var pendingDelete: MonitorTokenRow?
    @State private var showCreateConfirm = false
    @State private var working = false
    @State private var errorText: String?
    @State private var newKeyOnce: String?

    private var data: KeysResponse? { store.keys.value }
    private var tokens: [MonitorTokenRow] { data?.monitorTokens ?? [] }
    private var externalRows: [NewAPIKeyRow] { data?.externalRows ?? [] }

    var body: some View {
        V22Page(title: "Key 管理", subtitle: "") {
            headerSection
            newKeySection
            tokenSection
            externalKeySection
            noteSection
        }
        .task { await store.loadKeys() }
        .alert("新增 Key？", isPresented: $showCreateConfirm) {
            Button("取消", role: .cancel) {}
            Button("继续") { Task { await create() } }
        } message: {
            Text("目标：\(newName.trimmingCharacters(in: .whitespacesAndNewlines))（scope: \(newScope)）。将写入审计，并要求 Face ID 确认。")
        }
        .alert("停用 Key？", isPresented: Binding(get: { pendingDisable != nil }, set: { if !$0 { pendingDisable = nil } }), presenting: pendingDisable) { row in
            Button("取消", role: .cancel) { pendingDisable = nil }
            Button("停用", role: .destructive) { Task { await disable(row) } }
        } message: { row in
            Text("目标：\(row.name ?? "未命名")（尾号 \(row.tailDisplay)，scope \(row.scope ?? "未知")）。停用后该 Key 不能继续调用；操作写入审计。")
        }
        .alert("软删除 Key？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { row in
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("软删除", role: .destructive) { Task { await delete(row) } }
        } message: { row in
            Text("目标：\(row.name ?? "未命名")（尾号 \(row.tailDisplay)，scope \(row.scope ?? "未知")）。")
        }
    }

    @ViewBuilder private var headerSection: some View {
            if let err = store.keys.error, data == nil {
                ATCard { ErrorStateView(error: err) { Task { await store.loadKeys() } } }
            } else if let err = store.keys.error {
                V22WriteError(text: "刷新失败，当前显示上次读取的数据：\(err.localizedDescription)")
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label("审计提示", systemImage: "doc.badge.clock")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.warn)
                    Text("操作需 Face ID；完整 Key 仅显示一次，之后只显示尾号。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let key = newKeyOnce {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ATSectionHeader(title: "新 Key（只显示一次）", symbol: "key.fill")
                        Text(key)
                            .font(Typo.mono(13))
                            .foregroundStyle(Palette.text)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("我已保存，隐藏") { newKeyOnce = nil }
                            .font(Typo.ui(13, .medium))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
            }

            if let errorText {
                V22WriteError(text: errorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "操作失败，请稍后重试" : errorText.trimmingCharacters(in: .whitespacesAndNewlines))
            }

    }

    @ViewBuilder private var newKeySection: some View {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "新增 Key", symbol: "plus.circle.fill")
                    LuxuryTextField("名称，例如 nekomoni-ios", text: $newName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Scope", selection: $newScope) {
                        Text("write").tag("write")
                        Text("read").tag("read")
                        Text("admin").tag("admin")
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    .accessibilityLabel("权限范围")
                    Text("admin 可管理 Key 并重启服务器")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    Button {
                        showCreateConfirm = true
                    } label: {
                        Label(working ? "处理中…" : "新增 Key", systemImage: "faceid")
                            .font(Typo.ui(14, .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(LuxuryButtonStyle())
                    .disabled(working || newKeyOnce != nil || newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

    }

    @ViewBuilder private var tokenSection: some View {
            HStack(alignment: .firstTextBaseline) {
                ATSectionHeader(title: "AllTime 客户端 Token", symbol: "iphone.gen3.radiowaves.left.and.right")
                Spacer(minLength: Space.xs)
                Text(data?.monitorTokens == nil ? "—" : "\(tokens.count) 个").font(Typo.auxText).foregroundStyle(Palette.dim)
            }
            if !tokens.isEmpty {
                ForEach(tokens) { token in
                    let tokenName: String = token.name ?? "未命名"
                    let tokenScope: String = token.scope ?? "scope 未知"
                    let tokenActive: Bool = token.deleted == false && token.disabled == false
                    let tokenStatusColor: Color = tokenActive ? Palette.ok : Palette.dim
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                HStack(spacing: Space.xs) {
                                    Text(tokenName)
                                        .font(Typo.bodyText)
                                        .foregroundStyle(Palette.text)
                                        .lineLimit(1)
                                    Spacer(minLength: Space.xs)
                                    TagChip(text: statusText(token), color: tokenStatusColor)
                                }
                                HStack(spacing: Space.xs) {
                                    TagChip(text: token.tailDisplay, color: Palette.accent)
                                    TagChip(text: tokenScope, color: Palette.dim)
                                    Spacer(minLength: 0)
                                }
                            }
                            if token.managed == false {
                                Text("内置客户端 Token，不可经 API 停用或删除（防自锁）。")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            } else if token.managed == nil {
                                Text("该 Token 是否可管理暂未获取，暂不提供停用或删除。")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.dim)
                            }
                            if token.managed == true {
                                HStack(spacing: Space.xs) {
                                    Button("停用") { pendingDisable = token }
                                        .accessibilityLabel("停用 \(tokenName)")
                                        .buttonStyle(.bordered)
                                        .tint(Palette.warn)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .disabled(working || token.disabled == true || token.deleted == true)
                                    Button("软删除") { pendingDelete = token }
                                        .accessibilityLabel("软删除 \(tokenName)")
                                        .buttonStyle(.bordered)
                                        .tint(Palette.danger)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .disabled(working || token.deleted == true)
                                }
                                .font(Typo.ui(13, .semibold))
                            }
                        }
                    }
                }
            } else if store.keys.isLoading {
                ATCard { ATLoadingRow(text: "读取 Key 列表…") }
            } else if store.keys.error == nil, data?.monitorTokens == nil {
                ATEmptyState(symbol: "key.slash", message: "客户端 Token 列表未下发，状态未知", actionTitle: nil, action: nil)
            } else if let rows = data?.monitorTokens, rows.isEmpty, store.keys.error == nil {
                ATEmptyState(symbol: "key.slash", message: "现在还没有可用的客户端 Token。", actionTitle: nil, action: nil)
            }

    }

    @ViewBuilder private var externalKeySection: some View {
            HStack(alignment: .firstTextBaseline) {
                ATSectionHeader(title: "外部服务 Key（只读）", symbol: "key.horizontal.fill")
                Spacer(minLength: Space.xs)
                Text(data?.externalRows == nil || data?.externalErrorText != nil || (externalRows.isEmpty && (data?.quotaReportPresent != true || data?.quotaReportKnown != true)) ? "—" : "\(externalRows.count) 个").font(Typo.auxText).foregroundStyle(Palette.dim)
            }
            if let data = data, data.quotaReportPresent != true {
                ATCard {
                    Label("外部服务配额报表未下发，状态未知", systemImage: "questionmark.circle")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let data = data, data.quotaReportKnown != true {
                ATCard {
                    Label("外部服务配额报表形状未知，状态未知", systemImage: "questionmark.circle")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !externalRows.isEmpty {
                if let externalError = data?.externalErrorText {
                    V22WriteError(text: (externalError.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "外部服务 Key 读取失败" : externalError.trimmingCharacters(in: .whitespacesAndNewlines)) + "；以下为上次读取的数据")
                }
                ForEach(externalRows) { row in
                    ATCard {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                HStack(spacing: Space.xs) {
                                    Text(row.name ?? "未命名")
                                        .font(Typo.bodyText)
                                        .foregroundStyle(Palette.text)
                                        .lineLimit(1)
                                    Spacer(minLength: Space.xs)
                                    V22ReadonlyBadge(text: "只读")
                                }
                                HStack(spacing: Space.xs) {
                                    TagChip(text: row.tailDisplay, color: Palette.accent)
                                    TagChip(text: row.disabled == true ? "已停用" : (row.disabled == false ? "启用中" : "状态未知"), color: row.disabled == false ? Palette.ok : Palette.dim)
                                    Spacer(minLength: 0)
                                }
                            }
                            if data?.quotaReportPresent == true && data?.quotaReportKnown == true {
                                HStack(spacing: 0) {
                                    StatCell(title: "剩余", value: row.remainQuota.display, accent: Palette.warn)
                                    StatCell(title: "已用", value: row.usedQuota.display, accent: Palette.text)
                                    StatCell(title: "过期", value: row.expiredTime.int == -1 ? "永不过期" : (row.expiredTime.int.map { Fmt.dayTime(Int64($0)) } ?? row.expiredTime.display), accent: Palette.dim)
                                }
                                .monospacedDigit()
                            }
                        }
                    }
                }
            } else if let externalError = data?.externalErrorText {
                V22WriteError(text: externalError.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "外部服务 Key 读取失败" : externalError.trimmingCharacters(in: .whitespacesAndNewlines))
            } else if store.keys.isLoading {
                ATCard { ATLoadingRow(text: "读取外部 Key…") }
            } else if store.keys.error == nil, data?.externalRows == nil {
                ATEmptyState(symbol: "key.horizontal.fill", message: "外部服务 Key 列表未下发，状态未知", actionTitle: nil, action: nil)
            } else if let rows = data?.externalRows, rows.isEmpty, store.keys.error == nil, data?.quotaReportPresent == true, data?.quotaReportKnown == true {
                ATEmptyState(symbol: "key.horizontal.fill", message: "这里还没有外部服务的 Key。", actionTitle: nil, action: nil)
            }

    }

    @ViewBuilder private var noteSection: some View {
            if let note = data?.note, !note.isEmpty {
                Text(note)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }



    }

    private func create() async {
        guard !working, newKeyOnce == nil else { return }
        working = true; errorText = nil
        defer { working = false }
        do {
            let result = try await store.createKey(name: newName.trimmingCharacters(in: .whitespacesAndNewlines), scope: newScope)
            newKeyOnce = result.keyOnce
            newName = ""
            newScope = "write"
        } catch { errorText = AppStore.apiError(error).message }
    }

    private func disable(_ row: MonitorTokenRow) async {
        guard !working else { return }
        working = true; errorText = nil
        defer { working = false; pendingDisable = nil }
        do { _ = try await store.disableKey(row) }
        catch { errorText = AppStore.apiError(error).message }
    }

    private func delete(_ row: MonitorTokenRow) async {
        guard !working else { return }
        working = true; errorText = nil
        defer { working = false; pendingDelete = nil }
        do { _ = try await store.softDeleteKey(row) }
        catch { errorText = AppStore.apiError(error).message }
    }

    private func statusText(_ token: MonitorTokenRow) -> String {
        if token.deleted == true { return "已软删除" }
        if token.disabled == true { return "已停用" }
        if token.deleted == false && token.disabled == false { return "启用中" }
        return "状态未知"
    }
}
