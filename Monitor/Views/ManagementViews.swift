import SwiftUI

// MARK: - 统一接口 / Bark

struct InterfacesView: View {
    @EnvironmentObject private var store: AppStore

    private var data: InterfacesResponse? { store.interfaces.value }

    var body: some View {
        V22Page(title: "统一接口", subtitle: "服务入口、鉴权、负责人与 Bark 调用方；只读展示，密钥值永不返回 app。") {
            if let err = store.interfaces.error, data == nil {
                GlassPanel { ErrorStateView(error: err) { Task { await store.loadInterfaces() } } }
            } else if let err = store.interfaces.error {
                V22WriteError(text: err.localizedDescription)
            }

            if let counts = data?.counts {
                GlassPanel {
                    HStack(spacing: 0) {
                        StatCell(title: "入口", value: counts.total.display, accent: Palette.cyan)
                        StatCell(title: "无鉴权", value: counts.noAuth.display, accent: counts.noAuth.int == 0 ? Palette.green : Palette.amber)
                        StatCell(title: "鉴权未知", value: counts.unknownAuth.display, accent: Palette.amber)
                    }
                }
            }

            SectionHeader(title: "服务入口", trailing: "\(data?.interfaces.count ?? 0) 项", symbol: "point.3.connected.trianglepath.dotted")
            if let items = data?.interfaces, !items.isEmpty {
                ForEach(items) { item in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(item.service ?? item.serviceId ?? "服务")
                                    .font(Typo.ui(12.5, .semibold))
                                    .foregroundStyle(Palette.text)
                                if item.core == true { TagChip(text: "CORE", color: Palette.cyan) }
                                if (item.danger ?? "").lowercased() == "high" { TagChip(text: "危险", color: Palette.red) }
                                Spacer(minLength: 2)
                                V22ReadonlyBadge(text: "只读")
                            }
                            if let pub = item.publicEntry, !pub.isEmpty { line("入口", pub, Palette.cyan) }
                            if let up = item.upstream, !up.isEmpty { line("上游", up) }
                            line("鉴权", item.auth ?? "未知", item.auth == "无鉴权" ? Palette.amber : Palette.dim)
                            if let note = item.note, !note.isEmpty { line("说明", note) }
                        }
                    }
                }
            } else if store.interfaces.isLoading {
                GlassPanel { LoadingRow(text: "读取接口清单…") }
            } else if data != nil {
                V22Empty(symbol: "point.3.connected.trianglepath.dotted", title: "没有接口数据")
            }

            if let bark = data?.bark {
                SectionHeader(title: "Bark", symbol: "bell.badge.fill")
                GlassPanel {
                    VStack(alignment: .leading, spacing: 7) {
                        if let entry = bark.sendEntry {
                            line("发送入口", entry.path ?? "未下发")
                            line("可用", entry.connectable == true ? "可连接" : "不可连接", entry.connectable == true ? Palette.green : Palette.amber)
                            line("鉴权", entry.auth ?? "未下发")
                            line("测试推送", entry.testPushEndpoint ?? "未下发")
                            line("限流", entry.testPushLimit ?? "未下发")
                        }
                        Text("Bark key 只在服务端 root 进程内，接口和 app 都不显示明文。")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let summary = bark.ledgerSummary {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 7) {
                            SectionHeader(title: "推送台账", trailing: summary.window, symbol: "list.bullet.rectangle")
                            HStack(spacing: 0) {
                                StatCell(title: "成功", value: summary.ok.display, accent: Palette.green)
                                StatCell(title: "跳过", value: summary.skip.display, accent: Palette.dim)
                                StatCell(title: "失败", value: summary.fail.display, accent: summary.fail.int == 0 ? Palette.green : Palette.red)
                            }
                            if !bark.failures.isEmpty {
                                ForEach(bark.failures.prefix(5)) { f in
                                    line("失败 \(Fmt.clock(f.ts))", f.detail ?? f.source ?? "—", Palette.red)
                                }
                            }
                        }
                    }
                }

                if !bark.callers.isEmpty {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "调用方", trailing: "\(bark.callers.count) 个", symbol: "person.2.wave.2")
                            ForEach(bark.callers) { c in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.label ?? c.caller ?? "调用方")
                                        .font(Typo.ui(11.5, .medium))
                                        .foregroundStyle(Palette.text)
                                    Text([c.via, c.endpoint, c.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(Typo.mono(9))
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
            }

            if let problems = data?.problems, !problems.isEmpty {
                V22WriteError(text: problems.joined(separator: "；"))
            }
        }
        .task { await store.loadInterfaces() }
    }

    private func line(_ key: String, _ value: String, _ color: Color = Palette.text) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Text(key).font(Typo.mono(9)).foregroundStyle(Palette.dim).frame(width: 50, alignment: .leading)
            Text(value).font(Typo.mono(9.5)).foregroundStyle(color.opacity(0.92)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 定时任务

struct TimersView: View {
    @EnvironmentObject private var store: AppStore

    private var data: TimersResponse? { store.timers.value }

    var body: some View {
        V22Page(title: "定时任务", subtitle: "systemd timer 与 cron 只读清单；控制意图不等于已开放写操作。") {
            if let err = store.timers.error, data == nil {
                GlassPanel { ErrorStateView(error: err) { Task { await store.loadTimers() } } }
            } else if let err = store.timers.error {
                V22WriteError(text: err.localizedDescription)
            }

            if let counts = data?.counts {
                GlassPanel {
                    HStack(spacing: 0) {
                        StatCell(title: "Timer", value: counts.timers.display, accent: Palette.cyan)
                        StatCell(title: "只读", value: counts.readOnly.display, accent: Palette.dim)
                        StatCell(title: "Cron", value: counts.cron.display, accent: Palette.blue)
                    }
                }
            }

            if let data = data, data.writeEnabled != true {
                V22WriteError(text: data.note ?? "后端未开放定时任务写操作；本页只展示状态与下次运行时间。")
            }

            SectionHeader(title: "Systemd Timer", trailing: "\(data?.timers.count ?? 0) 项", symbol: "timer")
            if let timers = data?.timers, !timers.isEmpty {
                ForEach(timers) { timer in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(timer.unit ?? "—")
                                    .font(Typo.mono(10.5, .medium))
                                    .foregroundStyle(Palette.text)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                V22ReadonlyBadge(text: timer.control == "safe" ? "可控制（未开放）" : "只读", color: timer.control == "safe" ? Palette.amber : Palette.dim)
                            }
                            if let activates = timer.activates, !activates.isEmpty {
                                Text("触发 \(activates)").font(Typo.mono(9)).foregroundStyle(Palette.dim)
                            }
                            HStack(spacing: 8) {
                                Text("下次 \(timer.nextTs.int.map { Fmt.dayTime(Int64($0)) } ?? timer.nextAt ?? "—")")
                                Text("上次 \(timer.lastTs.int != nil ? Fmt.ago(timer.lastTs) : (timer.lastAt ?? "—"))")
                            }
                            .font(Typo.mono(9))
                            .foregroundStyle(Palette.dim)
                            if let note = timer.note, !note.isEmpty {
                                Text(note).font(Typo.mono(9)).foregroundStyle(Palette.dim.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            } else if store.timers.isLoading {
                GlassPanel { LoadingRow(text: "读取定时任务…") }
            }

            SectionHeader(title: "Cron", trailing: "\(data?.cron.count ?? 0) 项", symbol: "calendar.badge.clock")
            if let cron = data?.cron, !cron.isEmpty {
                ForEach(cron) { c in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(c.source ?? "cron").font(Typo.mono(9.5, .medium)).foregroundStyle(Palette.text)
                                Spacer()
                                V22ReadonlyBadge(text: "只读")
                            }
                            Text(c.line ?? "—")
                                .font(Typo.mono(8.8))
                                .foregroundStyle(Palette.dim)
                                .lineLimit(3)
                                .textSelection(.enabled)
                            if let note = c.note, !note.isEmpty {
                                Text(note).font(Typo.mono(9)).foregroundStyle(Palette.dim.opacity(0.8))
                            }
                        }
                    }
                }
            }

            if let external = data?.external, !external.isEmpty {
                SectionHeader(title: "外部任务", symbol: "arrow.up.forward.app")
                ForEach(external) { e in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.source ?? "外部").font(Typo.ui(11.5, .medium)).foregroundStyle(Palette.text)
                            Text(e.available == true ? "可用" : "不可用 / 未提供清单")
                                .font(Typo.mono(9)).foregroundStyle(e.available == true ? Palette.green : Palette.amber)
                            if let note = e.note, !note.isEmpty {
                                Text(note).font(Typo.mono(9)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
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
    @State private var newName = ""
    @State private var newScope = "write"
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
        V22Page(title: "Key 管理", subtitle: "仅管理 AllTime 客户端 Token；外部服务 Key 只读。列表只显示掩码尾号。") {
            if let err = store.keys.error, data == nil {
                GlassPanel { ErrorStateView(error: err) { Task { await store.loadKeys() } } }
            } else if let err = store.keys.error {
                V22WriteError(text: err.localizedDescription)
            }

            GlassPanel(tint: Palette.amber) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("审计提示", systemImage: "doc.badge.clock")
                        .font(Typo.ui(12.5, .semibold))
                        .foregroundStyle(Palette.amber)
                    Text("新增、停用、软删除都会记录操作者、动作与结果，并要求 Face ID。完整 Key 仅新增时返回一次，之后只显示尾号。")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let key = newKeyOnce {
                GlassPanel(tint: Palette.green) {
                    VStack(alignment: .leading, spacing: 7) {
                        SectionHeader(title: "新 Key（只显示一次）", symbol: "key.fill")
                        Text(key)
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.text)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("我已保存，隐藏") { newKeyOnce = nil }
                            .font(Typo.ui(11, .medium))
                            .foregroundStyle(Palette.cyan)
                    }
                }
                .appearAnimation(delay: 0.08)
            }

            if let errorText { V22WriteError(text: errorText) }

            GlassPanel {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "新增 Key", symbol: "plus.circle.fill")
                    LuxuryTextField("名称，例如 nekomoni-ios", text: $newName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Scope", selection: $newScope) {
                        Text("write").tag("write")
                        Text("read").tag("read")
                        Text("admin").tag("admin")
                    }
                    .pickerStyle(.segmented)
                    Text("默认 write；admin 可执行 Key 管理与服务器重启，只在确有需要时选择。")
                        .font(Typo.mono(8.8))
                        .foregroundStyle(Palette.dim)
                    Button {
                        showCreateConfirm = true
                    } label: {
                        Label(working ? "处理中…" : "新增 Key", systemImage: "faceid")
                            .font(Typo.ui(12, .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(LuxuryButtonStyle())
                    .disabled(working || newKeyOnce != nil || newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .appearAnimation(delay: 0.16)

            SectionHeader(title: "AllTime 客户端 Token", trailing: "\(tokens.count) 个", symbol: "iphone.gen3.radiowaves.left.and.right")
            if !tokens.isEmpty {
                ForEach(tokens) { token in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Text(token.name ?? "未命名")
                                    .font(Typo.ui(12.5, .semibold))
                                    .foregroundStyle(Palette.text)
                                TagChip(text: token.tailDisplay, color: Palette.cyan)
                                TagChip(text: token.scope ?? "scope 未知", color: Palette.dim)
                                Spacer(minLength: 2)
                                TagChip(text: statusText(token), color: token.disabled == true || token.deleted == true ? Palette.dim : Palette.green)
                            }
                            if token.managed != true {
                                Text("内置客户端 Token，不可经 API 停用或删除（防自锁）。")
                                    .font(Typo.mono(9))
                                    .foregroundStyle(Palette.dim)
                            }
                            if token.managed == true {
                                HStack(spacing: 7) {
                                    Button("停用") { pendingDisable = token }
                                        .buttonStyle(.bordered)
                                        .tint(Palette.amber)
                                        .disabled(working || token.disabled == true || token.deleted == true)
                                    Button("软删除") { pendingDelete = token }
                                        .buttonStyle(.bordered)
                                        .tint(Palette.red)
                                        .disabled(working || token.deleted == true)
                                }
                                .font(Typo.ui(11, .medium))
                            }
                        }
                    }
                }
            } else if store.keys.isLoading {
                GlassPanel { LoadingRow(text: "读取 Key 列表…") }
            } else if data != nil {
                V22Empty(symbol: "key.slash", title: "没有客户端 Token", detail: "后端未返回 AllTime 客户端 Token。")
            }

            SectionHeader(title: "外部服务 Key（只读）", trailing: "\(externalRows.count) 个", symbol: "key.horizontal.fill")
            if !externalRows.isEmpty {
                ForEach(externalRows) { row in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Text(row.name ?? "未命名")
                                    .font(Typo.ui(12.5, .semibold))
                                    .foregroundStyle(Palette.text)
                                TagChip(text: row.tailDisplay, color: Palette.cyan)
                                Spacer(minLength: 2)
                                V22ReadonlyBadge(text: "只读")
                                TagChip(text: row.disabled == true ? "已停用" : "启用中", color: row.disabled == true ? Palette.dim : Palette.green)
                            }
                            HStack(spacing: 0) {
                                StatCell(title: "剩余", value: row.remainQuota.display, accent: Palette.amber)
                                StatCell(title: "已用", value: row.usedQuota.display, accent: Palette.text)
                                StatCell(title: "过期", value: row.expiredTime.int == -1 ? "永不过期" : (row.expiredTime.int.map { Fmt.dayTime(Int64($0)) } ?? row.expiredTime.display), accent: Palette.dim)
                            }
                        }
                    }
                }
            } else if let externalError = data?.externalErrorText {
                V22WriteError(text: externalError)
            } else if store.keys.isLoading {
                GlassPanel { LoadingRow(text: "读取外部 Key…") }
            } else if data != nil {
                Text("后端未返回外部 Key；外部服务 Key 一律只读，不提供新增、停用或删除。")
                    .font(Typo.mono(9))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let note = data?.note, !note.isEmpty {
                Text(note)
                    .font(Typo.mono(9))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
            Text("目标：\(row.name ?? "未命名")（尾号 \(row.tailDisplay)，scope \(row.scope ?? "未知")）。只标记删除，不物理清空数据库；操作写入审计。")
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
        return "启用中"
    }
}
