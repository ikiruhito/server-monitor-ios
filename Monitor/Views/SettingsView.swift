import SwiftUI

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScreenScaffold(title: "设置") {
            await store.notifications.refreshPermission()
        } content: {
            ConnectionSection()
            TokenSection()
            NotificationsSection()
            QuietHoursSection()
            AlertPolicySection()
            AboutSection()
        }
        .task { await store.notifications.refreshPermission() }
    }
}

// MARK: 服务器 + token 录入

struct ConnectionSection: View {
    @EnvironmentObject private var store: AppStore

    @State private var urlText: String = ""
    @State private var tokenText: String = ""
    @State private var revealToken = false
    @State private var isTesting = false
    @State private var result: Result<String, APIError>? = nil
    @State private var didLoad = false
    @FocusState private var focus: Field?

    enum Field: Hashable { case url, token }

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "服务器", trailing: store.isConfigured ? "已连接" : "未配置",
                              trailingColor: store.isConfigured ? Palette.green : Palette.amber,
                              symbol: "network")

                VStack(alignment: .leading, spacing: 5) {
                    Text("地址")
                        .font(Typo.mono(10))
                        .foregroundStyle(Palette.dim)
                    TextField("https://…", text: $urlText)
                        .font(Typo.mono(12))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($focus, equals: .url)
                        .padding(9)
                        .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Palette.stroke, lineWidth: 0.8)
                        )
                    Text("默认：\(ServerConfig.defaultBaseURL)（仅 tailnet 可达）")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim.opacity(0.85))
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Token")
                            .font(Typo.mono(10))
                            .foregroundStyle(Palette.dim)
                        Spacer()
                        Button {
                            revealToken.toggle()
                        } label: {
                            Label(revealToken ? "隐藏" : "显示", systemImage: revealToken ? "eye.slash" : "eye")
                                .font(Typo.mono(9.5))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.dim)
                    }
                    HStack(spacing: 6) {
                        Group {
                            if revealToken {
                                TextField("粘贴 ios 客户端 token", text: $tokenText)
                            } else {
                                SecureField("粘贴 ios 客户端 token", text: $tokenText)
                            }
                        }
                        .font(Typo.mono(12))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .token)
                        .padding(9)
                        .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Palette.stroke, lineWidth: 0.8)
                        )

                        if !tokenText.isEmpty {
                            Button {
                                tokenText = ""
                                focus = .token
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Palette.dim)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "key.fill").font(.system(size: 8))
                        Text("仅存 Keychain（WhenUnlockedThisDeviceOnly），不写 UserDefaults，不进日志")
                            .font(Typo.mono(9))
                    }
                    .foregroundStyle(Palette.dim.opacity(0.85))
                }

                HStack(spacing: 8) {
                    Button {
                        Task { await saveAndTest() }
                    } label: {
                        HStack(spacing: 6) {
                            if isTesting {
                                ProgressView().controlSize(.small).tint(Palette.bg)
                            } else {
                                Image(systemName: "bolt.horizontal.circle.fill")
                            }
                            Text(isTesting ? "校验中…" : "保存并校验")
                                .font(Typo.ui(12.5, .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Palette.cyan.opacity(isTesting ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(Palette.bg)
                    }
                    .buttonStyle(.plain)
                    .disabled(isTesting || urlText.trimmingCharacters(in: .whitespaces).isEmpty)

                    Button {
                        urlText = ServerConfig.defaultBaseURL
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.vertical, 9)
                            .padding(.horizontal, 12)
                            .background(Palette.stroke.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(Palette.text)
                    }
                    .buttonStyle(.plain)
                }

                if let result {
                    switch result {
                    case .success(let msg):
                        ResultBanner(symbol: "checkmark.seal.fill", color: Palette.green, title: "连通性校验通过", detail: msg)
                    case .failure(let err):
                        ResultBanner(symbol: err.symbol, color: Palette.red, title: err.message, detail: err.hint)
                    }
                }

            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            urlText = store.config.baseURLString
            tokenText = store.config.token
        }
    }

    private func saveAndTest() async {
        focus = nil
        isTesting = true
        result = nil
        defer { isTesting = false }

        guard let url = ServerConfig.normalize(urlText) else {
            result = .failure(.invalidServerURL(urlText))
            return
        }
        let token = tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            result = .failure(.notConfigured)
            return
        }

        do {
            let v = try await store.client.validate(baseURL: url, token: token)
            try store.saveConfig(baseURLString: url.absoluteString, token: token)
            let version = v.version.map { "v\($0)" } ?? "版本未知"
            let status = v.status.map { StatusPalette.label(for: $0) } ?? "未知"
            result = .success("\(version) · 整体状态 \(status) · \(v.latencyMs)ms")
            await store.refreshAll(force: true)
        } catch {
            result = .failure(AppStore.apiError(error))
        }
    }
}

struct ResultBanner: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typo.ui(12, .semibold))
                    .foregroundStyle(Palette.text)
                Text(detail)
                    .font(Typo.ui(11))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color.opacity(0.25), lineWidth: 0.8)
        )
    }
}

// MARK: Token 管理

struct TokenSection: View {
    @EnvironmentObject private var store: AppStore

    @State private var confirmClear = false
    @State private var confirmReset = false

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Token 管理", trailing: maskedToken, symbol: "key.fill")

                MetricRow(label: "存储位置", value: "Keychain · GenericPassword")
                MetricRow(label: "可访问性", value: "WhenUnlockedThisDeviceOnly")
                MetricRow(label: "客户端", value: "ios（与 web 分离）")
                MetricRow(label: "读写权限", value: "只读（一期无写接口）", valueColor: Palette.dim)

                Text("轮换：在服务器更新 tokens.json 的 ios 条目后，回到这里重新保存即可，无需重装。")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button(role: .destructive) {
                        confirmClear = true
                    } label: {
                        Text("清除 Token")
                            .font(Typo.ui(12, .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Palette.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(Palette.red)
                    }
                    .buttonStyle(.plain)

                    Button {
                        confirmReset = true
                    } label: {
                        Text("重置全部")
                            .font(Typo.ui(12, .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Palette.stroke.opacity(0.45), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(Palette.text)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .confirmationDialog("清除已保存的 token？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) { store.clearToken() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("服务器地址会保留，下次需要重新粘贴 token。")
        }
        .confirmationDialog("重置服务器地址与 token？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("重置全部", role: .destructive) { store.resetAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清空 Keychain 中的地址、token 与已读位置，恢复到默认地址。")
        }
    }

    private var maskedToken: String {
        let t = store.config.token
        guard !t.isEmpty else { return "未设置" }
        return "••••\(t.suffix(4))"
    }
}

// MARK: 通知

struct NotificationsSection: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: "本地通知",
                    trailing: store.notifications.permission.label,
                    trailingColor: store.notifications.permission.isUsable ? Palette.green : Palette.amber,
                    symbol: "bell.badge.fill"
                )

                switch store.notifications.permission {
                case .authorized, .provisional:
                    Text("新的严重告警会在 app 刷新时以本地通知提醒。后端 Bark 推送仍独立工作，两者互不替代。")
                        .font(Typo.ui(11.5))
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                case .denied:
                    ResultBanner(
                        symbol: "bell.slash.fill",
                        color: Palette.amber,
                        title: "通知权限已拒绝",
                        detail: "app 内所有状态与日志仍正常刷新，只是不会主动弹通知。到 系统设置 → 通知 → Monitor 打开即可。"
                    )
                case .notDetermined, .unknown:
                    Button {
                        Task { await store.notifications.requestAuthorization() }
                    } label: {
                        Label("允许通知", systemImage: "bell.fill")
                            .font(Typo.ui(12, .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Palette.blue.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(Palette.blue)
                    }
                    .buttonStyle(.plain)
                    Text("拒绝也不会影响主流程；通知只用于新告警提醒。")
                        .font(Typo.mono(9.5))
                        .foregroundStyle(Palette.dim)
                }

                Divider().overlay(Palette.stroke.opacity(0.6))
                MetricRow(label: "后台刷新", value: "15 分钟一次（系统调度）")
                MetricRow(label: "远程推送", value: "由后端 Bark 负责", valueColor: Palette.dim)
            }
        }
    }
}

// MARK: 夜间静默

struct QuietHoursSection: View {
    @EnvironmentObject private var store: AppStore

    private var quiet: QuietHours? { store.summary.value?.quietHours }

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(
                    title: "夜间静默",
                    trailing: statusText,
                    trailingColor: statusColor,
                    symbol: "moon.zzz.fill"
                )

                if let q = quiet {
                    MetricRow(label: "静默时段", value: "\(q.start ?? 23):00 – \(q.end ?? 6):00")
                    MetricRow(label: "当前状态",
                              value: q.inQuiet == true ? "静默中" : "未静默",
                              valueColor: q.inQuiet == true ? Palette.purple : Palette.green)
                    MetricRow(label: "维护窗口", value: q.inMaintenance == true ? "进行中（03:45–04:15）" : "不在窗口内")
                } else {
                    MetricRow(label: "静默时段", value: "23:00 – 06:00")
                }

                Divider().overlay(Palette.stroke.opacity(0.6))

                VStack(alignment: .leading, spacing: 5) {
                    Text("静默期间仍然推送（不可静默）")
                        .font(Typo.mono(10, .semibold))
                        .foregroundStyle(Palette.amber)
                    ForEach(Self.neverSilenced, id: \.self) { item in
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(Palette.red.opacity(0.85))
                                .padding(.top, 2)
                            Text(item)
                                .font(Typo.mono(10))
                                .foregroundStyle(Palette.text.opacity(0.85))
                        }
                    }
                }

                Text("其余告警静默但照常落库并标 silenced；维护窗口内的异常标 maintenance，窗口结束仍异常再升级推送。")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                Text("静默时段由服务器 config.json 控制，改完需重启 server-monitor。")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.7))
            }
        }
    }

    private static let neverSilenced = [
        "核心服务 down（deeptutor / llm-fallback / wb2api / nginx）",
        "DeepTutor 前后端探活失败或超 5s",
        "根分区已用 > 90%",
        "可用内存 < 10%（连续 3 次采样）"
    ]

    private var statusText: String? {
        guard let q = quiet else { return nil }
        if q.inMaintenance == true { return "维护窗口" }
        if q.inQuiet == true { return "静默中" }
        return "生效中"
    }

    private var statusColor: Color {
        guard let q = quiet else { return Palette.dim }
        if q.inMaintenance == true { return Palette.purple }
        if q.inQuiet == true { return Palette.purple }
        return Palette.green
    }
}

// MARK: 告警说明

struct AlertPolicySection: View {
    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "告警说明", symbol: "exclamationmark.triangle.fill")

                ForEach(AlertPolicySection.rules, id: \.title) { rule in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(rule.title)
                                .font(Typo.ui(12.5, .medium))
                                .foregroundStyle(Palette.text)
                            StatusPill(raw: rule.severity, compact: true)
                        }
                        Text(rule.detail)
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider().overlay(Palette.stroke.opacity(0.6))

                MetricRow(label: "去重窗口", value: "同一告警 30 分钟内只推一次")
                MetricRow(label: "恢复通知", value: "仅对确实推送过的触发发一条")
                MetricRow(label: "推送失败", value: "只记日志，不重试轰炸")
                MetricRow(label: "非核心服务", value: "只黄灯，默认不推送")
                MetricRow(label: "App 角色", value: "只读展示，不参与告警决策", valueColor: Palette.dim)
            }
        }
    }

    struct Rule {
        let title: String
        let severity: String
        let detail: String
    }

    static let rules: [Rule] = [
        Rule(title: "内存告急", severity: "critical", detail: "available < 10%，连续 3 次采样"),
        Rule(title: "磁盘将满", severity: "critical", detail: "根分区 > 90%"),
        Rule(title: "核心服务异常", severity: "critical", detail: "deeptutor / llm-fallback / wb2api / nginx 非 active"),
        Rule(title: "DeepTutor 探活", severity: "critical", detail: "前端或后端失败、或响应 > 5s，连续 2 次"),
        Rule(title: "非核心服务", severity: "warning", detail: "仅面板降级黄灯，是否推送由后端配置")
    ]
}

// MARK: 关于

struct AboutSection: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeader(title: "关于", symbol: "info.circle")
                MetricRow(label: "App", value: "Monitor 1.0.0")
                MetricRow(label: "Bundle ID", value: "fun.purefeed.monitor")
                MetricRow(label: "构建", value: "SwiftUI 原生 · iOS 17+")
                MetricRow(label: "后端版本", value: store.summary.value?.selfInfo?.version ?? "—")
                MetricRow(label: "传输", value: "TLS 1.2+ · 仅 tailnet")
                MetricRow(label: "写操作", value: "二期开放（当前全只读）", valueColor: Palette.dim)

                Text("界面使用系统字体、SF Symbols、Swift Charts；iOS 26+ 在可用时使用 Liquid Glass 材质。无 WebView、无跨平台框架。")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
