import SwiftUI
import UIKit

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScreenScaffold(title: "设置") {
            await store.notifications.refreshPermission()
            await store.refreshAll(force: true)
        } content: {
            AppearanceSection()
            ConnectionSection()
            DataAndAskSection()
            TokenSection()
            NotificationsSection(notifications: store.notifications)
            QuietHoursSection()
            AlertPolicySection()
            LiveActivitySection()
            AboutSection()
        }
        .task { await store.notifications.refreshPermission() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await store.notifications.refreshPermission() }
        }
    }
}

// MARK: 外观（跟随系统 / 白天 / 夜间）

struct AppearanceSection: View {
    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.system.rawValue

    private var currentMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "外观", symbol: "circle.lefthalf.filled")
                Picker("外观", selection: $appearanceRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel("外观模式")

                MetricRow(label: "当前模式", value: currentMode.label, valueColor: Palette.accent)

                HStack(spacing: Space.sm) {
                    previewSample(title: "白天", background: Color.white, foreground: Color.black, border: Color.gray.opacity(0.25))
                    previewSample(title: "夜间", background: Color(white: 0.12), foreground: Color.white, border: Color.white.opacity(0.2))
                }

                VStack(alignment: .leading, spacing: Space.sm) {
                    modeDescription(symbol: "circle.lefthalf.filled", title: "跟随系统", detail: "白天与夜间外观随系统设置自动切换。")
                    modeDescription(symbol: "sun.max.fill", title: "白天", detail: "始终使用明亮的浅色界面。")
                    modeDescription(symbol: "moon.stars.fill", title: "夜间", detail: "始终使用深色界面，适合暗光环境。")
                }
            }
        }
    }

    private func previewSample(title: String, background: Color, foreground: Color, border: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                .fill(foreground.opacity(0.75))
                .frame(width: 48, height: 5)
            RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                .fill(foreground.opacity(0.2))
                .frame(height: 4)
            Text(title)
                .font(Typo.auxText)
                .foregroundStyle(foreground)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(border, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func modeDescription(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(Typo.ui(15, .medium))
                .foregroundStyle(Palette.accent)
                .frame(width: 24, alignment: .center)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(Typo.bodyText).foregroundStyle(Palette.text)
                Text(detail).font(Typo.auxText).foregroundStyle(Palette.dim)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: 服务器 + token 录入

struct ConnectionSection: View {
    @EnvironmentObject private var store: AppStore

    @SceneStorage("perf3.settings.urlText") private var urlText: String = ""
    @State private var tokenText: String = ""
    @State private var revealToken = false
    @State private var isTesting = false
    @State private var result: Result<String, APIError>? = nil
    @State private var didLoad = false
    @FocusState private var focus: Field?

    enum Field: Hashable { case url, token }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(title: "基础设施", trailing: store.isConfigured ? "已配置" : "未配置",
                              trailingColor: store.isConfigured ? Palette.ok : Palette.warn,
                              symbol: "network")
                    

                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("地址")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    LuxuryTextField("https://…", text: $urlText, icon: "link", keyboard: .URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .url)
                        .accessibilityLabel("服务器地址")
                    if !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(urlText)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .textSelection(.enabled)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("地址可长按完整文本复制；默认地址可点下方恢复按钮填入。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        Text("Token")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        Spacer()
                        Button {
                            revealToken.toggle()
                        } label: {
                            Label(revealToken ? "隐藏" : "显示", systemImage: revealToken ? "eye.slash" : "eye")
                                .font(Typo.ui(12, .medium))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(revealToken ? Palette.accent : Palette.dim)
                        .accessibilityLabel(revealToken ? "隐藏 Token" : "显示 Token")
                        .accessibilityHint("切换 Token 输入内容的可见性")
                    }
                    HStack(spacing: Space.xs) {
                        if revealToken {
                            LuxuryTextField("粘贴访问令牌", text: $tokenText, icon: "eye")
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($focus, equals: .token)
                                .accessibilityLabel("Token")
                        } else {
                            SecureField("粘贴访问令牌", text: $tokenText)
                                .font(Typo.bodyText)
                                .foregroundStyle(Palette.text)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($focus, equals: .token)
                                .padding(.horizontal, Space.sm)
                                .frame(minHeight: 44)
                                .background(Palette.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                        .strokeBorder(Palette.fieldBorder, lineWidth: 1)
                                )
                                .accessibilityLabel("Token")
                        }

                        if !tokenText.isEmpty {
                            Button {
                                tokenText = ""
                                focus = .token
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Palette.dim)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除 Token 输入")
                        }
                    }
                }

                HStack(spacing: Space.sm) {
                    Button {
                        Task { await saveAndTest() }
                    } label: {
                        HStack(spacing: Space.xs) {
                            if isTesting {
                                ProgressView().controlSize(.small).tint(Palette.bg)
                            } else {
                                Image(systemName: "bolt.horizontal.circle.fill")
                            }
                            Text(isTesting ? "校验中…" : "保存并校验")
                                .font(Typo.bodyText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Space.xs)
                        .frame(minHeight: 44)
                        .background(Palette.accent.opacity(isTesting ? 0.4 : 1), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isTesting ? "正在校验服务器连接" : "保存并校验服务器连接")
                    .accessibilityHint("保存服务器地址与 Token，并立即测试连接")
                    .disabled(isTesting || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)

                    Button {
                        urlText = ServerConfig.defaultBaseURL
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(Typo.ui(13, .medium))
                            .padding(.vertical, Space.xs)
                            .padding(.horizontal, Space.sm)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(Palette.stroke.opacity(0.5), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                            .foregroundStyle(Palette.text)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("恢复默认服务器地址")
                }

                if let result {
                    switch result {
                    case .success(let msg):
                        ResultBanner(symbol: "checkmark.seal.fill", color: Palette.ok, title: "连通性校验通过", detail: msg)
                    case .failure(let err):
                        ResultBanner(symbol: err.symbol, color: Palette.danger, title: err.message, detail: err.hint)
                    }
                }

            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            urlText = store.config.baseURLString.isEmpty ? ServerConfig.defaultBaseURL : store.config.baseURLString
            tokenText = store.config.token
        }
        .onChange(of: store.config.token) { _, newValue in
            if newValue != tokenText {
                tokenText = newValue
                if result != nil { result = nil }
            } else if newValue.isEmpty, result != nil {
                result = nil
            }
        }
        .onChange(of: store.config.baseURLString) { _, newValue in
            if !newValue.isEmpty, newValue != urlText { urlText = newValue }
        }
        .onChange(of: urlText) { _, newValue in
            if newValue != store.config.baseURLString, result != nil { result = nil }
        }
        .onChange(of: tokenText) { _, newValue in
            if newValue != store.config.token, result != nil { result = nil }
        }
    }

    private func saveAndTest() async {
        guard !isTesting else { return }
        focus = nil
        isTesting = true
        result = nil
        defer { isTesting = false }

        guard let url = ServerConfig.normalize(urlText) else {
            result = .failure(.invalidServerURL(urlText))
            focus = .url
            return
        }
        let token = tokenText.components(separatedBy: .whitespacesAndNewlines).joined()
        if !token.isEmpty, tokenText != token { tokenText = token }
        guard !token.isEmpty else {
            result = .failure(.notConfigured)
            focus = .token
            return
        }

        do {
            let v = try await store.client.validate(baseURL: url, token: token)
            try store.saveConfig(baseURLString: url.absoluteString, token: token)
            if urlText != url.absoluteString { urlText = url.absoluteString }
            let version = v.version.map { "v\($0)" } ?? "版本未知"
            let status = v.status.map { StatusPalette.label(for: $0) } ?? "未知"
            await store.refreshAll(force: true)
            result = .success("\(version) · 整体状态 \(status) · \(v.latencyMs)ms")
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
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(Typo.ui(14, .semibold))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                Text(detail)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(color.opacity(0.25), lineWidth: 0.8)
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: Token 管理

struct TokenSection: View {
    @EnvironmentObject private var store: AppStore

    @State private var confirmClear = false
    @State private var confirmReset = false

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(title: "Token 管理", trailing: store.config.token.isEmpty ? "未设置" : "已设置",
                              trailingColor: store.config.token.isEmpty ? Palette.warn : Palette.ok,
                              symbol: "key.fill")

                MetricRow(label: "存储方式", value: "仅保存在本机安全存储中")
                MetricRow(label: "保护方式", value: "本机解锁后可读取")
                MetricRow(label: "适用范围", value: "当前手机上的 AllTime")

                HStack(spacing: Space.sm) {
                    Button(role: .destructive) {
                        confirmClear = true
                    } label: {
                        Text("清除 Token")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.danger)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .strokeBorder(Palette.stroke, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("需要再次确认，服务器地址会保留")

                    Button(role: .destructive) {
                        confirmReset = true
                    } label: {
                        Text("重置全部")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.danger)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .strokeBorder(Palette.stroke, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("需要再次确认，会恢复到默认服务器地址")
                }
            }
        }
        .confirmationDialog("清除已保存的 token？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) { store.clearToken(); LocalBackupManager.shared.resetForLogout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("服务器地址会保留，下次需要重新粘贴 token。")
        }
        .confirmationDialog("重置服务器地址与 token？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("重置全部", role: .destructive) { store.resetAll(); LocalBackupManager.shared.resetForLogout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清空本机保存的地址、访问令牌与已读位置，并恢复到默认地址。")
        }
    }

}

// MARK: 通知

struct NotificationsSection: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var notifications: NotificationManager

    init(notifications: NotificationManager) {
        self.notifications = notifications
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(
                    title: "本地通知",
                    trailing: notifications.permission.label,
                    trailingColor: notifications.permission.isUsable ? Palette.ok : Palette.warn,
                    symbol: "bell.badge.fill"
                )

                switch notifications.permission {
                case .authorized, .provisional:
                    EmptyView()
                case .denied:
                    ResultBanner(
                        symbol: "bell.slash.fill",
                        color: Palette.warn,
                        title: "通知权限已拒绝",
                        detail: "到 系统设置 → 通知 → AllTime 打开即可。"
                    )
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Label("打开系统设置", systemImage: "gearshape.fill")
                            .font(Typo.bodyText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Palette.warn.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                            .foregroundStyle(Palette.text)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("跳转到系统设置中的通知权限页面")
                case .notDetermined, .unknown:
                    Button {
                        Task { await notifications.requestAuthorization() }
                    } label: {
                        Label("允许通知", systemImage: "bell.fill")
                            .font(Typo.bodyText)
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, Space.sm)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Palette.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                            .foregroundStyle(Palette.accent)
                    }
                    .buttonStyle(.plain)

                }
            }
        }
    }
}

// MARK: 夜间静默

struct QuietHoursSection: View {
    @EnvironmentObject private var store: AppStore

    private var quiet: QuietHours? { store.summary.value?.quietHours }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(
                    title: "夜间静默",
                    trailing: statusText,
                    trailingColor: statusColor,
                    symbol: "moon.zzz.fill"
                )

                if let q = quiet {
                    MetricRow(label: "静默时段", value: q.start.flatMap { start in q.end.map { "\(start):00 – \($0):00" } } ?? "后端未返回").monospacedDigit()
                    MetricRow(label: "当前状态",
                              value: q.inQuiet == true ? "静默中" : (q.inQuiet == false ? "未静默" : "状态未知"),
                              valueColor: q.inQuiet == true ? Palette.accent : (q.inQuiet == false ? Palette.ok : Palette.dim))
                    MetricRow(label: "维护窗口", value: q.inMaintenance == true ? (store.summary.value?.policy?.maintenanceWindow.map { "进行中（\($0)）" } ?? "进行中") : (q.inMaintenance == false ? "不在窗口内" : "状态未知")).monospacedDigit()
                } else {
                    ATEmptyState(symbol: "moon.zzz.fill", message: "当前服务端版本不支持夜间静默")
                }

                if quiet != nil {
                    Divider().overlay(Palette.stroke.opacity(0.6))
                }

                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("静默期间仍会推送")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                    ForEach(neverSilenced, id: \.self) { item in
                        HStack(alignment: .top, spacing: Space.xs) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.warn)
                                .padding(.top, Space.xxs)
                                .accessibilityHidden(true)
                            Text(item)
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if !silencedKinds.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("静默但仍会记录")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        ForEach(silencedKinds, id: \.self) { item in
                            Text("· \(item)")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if quiet?.memLowNote?.isEmpty == false {
                    Text("内存告急在夜间会抑制推送，但仍会记录，并实时显示在面板中。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(policyFooter)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var neverSilenced: [String] {
        guard let q = quiet else { return ["服务器版本较旧，升级基础设施服务后才有夜间静默策略。"] }
        if !q.neverSilenced.isEmpty {
            let labels = Dictionary(q.silencedKinds.compactMap { k -> (String, String)? in
                guard let kind = k.kind, let label = k.label else { return nil }
                return (kind, label)
            }, uniquingKeysWith: { first, _ in first })
            var seen = Set<String>()
            return q.neverSilenced.compactMap { kind in
                guard seen.insert(kind).inserted else { return nil }
                return Self.kindLabels[kind] ?? labels[kind] ?? "其他重要告警"
            }
        }
        return ["服务器暂未提供永不静默名单。"]
    }

    private var silencedKinds: [String] {
        var seen = Set<String>()
        return (quiet?.silencedKinds ?? []).compactMap { k in
            guard let kind = k.kind, seen.insert(kind).inserted else { return nil }
            return Self.kindLabels[kind] ?? "其他一般告警"
        }
    }

    private static let kindLabels: [String: String] = [
        "service_down": "核心服务不可用",
        "probe_fail": "DeepTutor 连接检查失败或响应超过 5 秒",
        "disk_high": "系统磁盘占用超过 90%",
        "mem_low": "可用内存不足 10%（连续 3 次检测）",
        "service_degraded": "非核心服务运行异常",
    ]

    private var policyFooter: String {
        quiet == nil ? "静默时段由服务器统一配置。" : "静默策略随服务器配置实时更新。"
    }

    private var statusText: String? {
        guard let q = quiet else { return nil }
        if q.inMaintenance == true { return "维护窗口" }
        if q.inQuiet == true { return "静默中" }
        if q.inMaintenance == false && q.inQuiet == false { return "生效中" }
        return "状态未知"
    }

    private var statusColor: Color {
        guard let q = quiet else { return Palette.dim }
        if q.inMaintenance == true { return Palette.warn }
        if q.inQuiet == true { return Palette.accent }
        if q.inMaintenance == false && q.inQuiet == false { return Palette.ok }
        return Palette.dim
    }
}

// MARK: 告警说明

struct AlertPolicySection: View {
    @EnvironmentObject private var store: AppStore

    private var policy: AlertPolicy? { store.summary.value?.policy }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "告警说明", symbol: "exclamationmark.triangle.fill")

                ForEach(AlertPolicySection.rules, id: \.title) { rule in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            Text(rule.title)
                                .font(Typo.bodyText)
                                .foregroundStyle(Palette.text)
                            Spacer(minLength: Space.xs)
                            StatusPill(raw: rule.severity, compact: true)
                        }
                        Text(rule.detail)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, Space.xs)
                    .accessibilityElement(children: .combine)
                }

                Divider().overlay(Palette.stroke.opacity(0.6))

                MetricRow(label: "去重窗口", value: dedupeText).monospacedDigit()
                MetricRow(label: "恢复通知", value: policy?.recoveryNotify == nil ? "仅推送过的触发发一条" : "告警恢复后通知一次")
                MetricRow(label: "推送失败", value: "仅记录，不反复推送")
                MetricRow(label: "非核心服务", value: policy?.nonCorePush == true ? "黄灯并推送" : "只黄灯，默认不推送")
                MetricRow(label: "维护窗口", value: policy?.maintenanceWindow ?? "03:45–04:15").monospacedDigit()
                if policy == nil {
                    Text("服务器暂未返回告警配置，以上按默认规则说明展示。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var dedupeText: String {
        if let m = policy?.dedupeMinutes.int { return "同一告警 \(m) 分钟内只推一次" }
        return "同一告警 30 分钟内只推一次（默认说明）"
    }

    struct Rule {
        let title: String
        let severity: String
        let detail: String
    }

    static let rules: [Rule] = [
        Rule(title: "内存告急", severity: "critical", detail: "可用内存不足 10%，连续 3 次检测"),
        Rule(title: "磁盘将满", severity: "critical", detail: "系统磁盘占用超过 90%"),
        Rule(title: "核心服务异常", severity: "critical", detail: "关键服务停止运行或无法提供正常服务"),
        Rule(title: "DeepTutor 连接检查", severity: "critical", detail: "连接失败或响应超过 5 秒，连续出现 2 次"),
        Rule(title: "非核心服务", severity: "warning", detail: "仅在面板显示提醒，是否推送由服务器配置决定")
    ]
}

// MARK: 关于 + 版本检查（追加需求 A）

struct AboutSection: View {
    @EnvironmentObject private var store: AppStore

    @State private var isChecking = false
    @State private var downloadURL: URL? = nil
    @State private var checkResult: String? = nil

    private var version: VersionResponse? { store.version.value }
    private var latest: AppVersionInfo? { version?.latest }
    private var ipa: IPADownload? { latest?.ipa }

    private var currentDownloadURL: URL? {
        guard updateAvailable, ipa?.available == true, let path = ipa?.url else { return nil }
        return store.client.downloadURL(config: store.config, path: path)
    }

    private var updateAvailable: Bool { store.isConfigured && store.hasAppUpdate && store.version.error == nil }
    private var versionCheckConfigKey: String {
        "\(store.isConfigured)|\(store.config.baseURLString)|\(store.config.token)"
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(
                    title: "关于",
                    trailing: updateAvailable ? "有新版本" : nil,
                    trailingColor: Palette.accent,
                    symbol: "info.circle"
                )

                // 当前版本：从 Bundle 读，不硬编码
                HStack(spacing: Space.sm) {
                    Text("AllTime \(AppVersion.full)")
                        .font(Typo.mono(15, .semibold))
                        .foregroundStyle(Palette.text)
                        .accessibilityLabel("当前版本，\(AppVersion.full)")

                    Spacer()
                    Button {
                        Task { await checkUpdate(force: true) }
                    } label: {
                        HStack(spacing: Space.xxs) {
                            if isChecking {
                                ProgressView().controlSize(.small).tint(Palette.accent)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(Typo.ui(12, .medium))
                            }
                            Text(isChecking ? "检查中…" : "检查更新")
                                .font(Typo.bodyText)
                        }
                        .padding(.horizontal, Space.xs)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .foregroundStyle(Palette.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isChecking ? "正在检查更新" : "检查更新")
                    .disabled(isChecking)
                }

                Divider().overlay(Palette.stroke.opacity(0.6))

                updateBlock
            }
        }
        .task(id: versionCheckConfigKey) { await checkUpdate(force: true) }
    }

    @ViewBuilder
    private var updateBlock: some View {
        if updateAvailable {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    ATStatusDot(color: Palette.accent, text: "有新版本 \(latest?.latestVersion ?? "—")")
                        .monospacedDigit()
                    if let build = latest?.build.display {
                        Text("构建版本 \(build)")
                            .font(Typo.auxText)
                            .monospacedDigit()
                            .foregroundStyle(Palette.dim)
                    }
                    Spacer()
                }

                if let notes = latest?.notes, !notes.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        ForEach(notes.prefix(5), id: \.self) { n in
                            Text("· \(n)")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let url = currentDownloadURL {
                    Link(destination: url) {
                        HStack(spacing: Space.xs) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("下载安装包")
                                .font(Typo.bodyText)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    if let size = ipa?.sizeBytes, !size.isUnknown {
                        Text("安装包大小 \(Fmt.bytes(Int64(size.double ?? 0)))")
                            .font(Typo.auxText)
                            .monospacedDigit()
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("安装前请确认来源可靠。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let note = ipa?.notes, !(ipa?.available ?? false) {
                    Text("还不能下载：\(note)")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("这次没有可下载的安装包，稍后再检查一次。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                }
            }
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            if store.isConfigured && version == nil && store.version.error == nil && checkResult == nil {
                ATLoadingRow(text: "版本检查中…")
            } else {
                if let error = store.version.error {
                    ATEmptyState(symbol: error.symbol, message: "版本检查失败：\(error.message)")
                } else {
                    HStack(spacing: Space.xs) {
                        Image(systemName: (latest?.latestVersion != nil && version?.updateAvailable != nil) ? "checkmark.seal.fill" : "info.circle.fill")
                            .foregroundStyle((latest?.latestVersion != nil && version?.updateAvailable != nil) ? Palette.ok : Palette.dim)
                            .accessibilityHidden(true)
                        Text(checkText)
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var checkText: String {
        if !store.isConfigured { return "未配置服务器，无法检查更新" }
        if let err = store.version.error { return "版本检查失败：\(err.message)" }
        if let checkResult { return checkResult }
        if let v = version {
            guard let latestVersion = latest?.latestVersion else { return "后端未返回版本信息" }
            if v.updateAvailable == true { return "有新版本 \(latestVersion)" }
            if v.updateAvailable == false { return "已是最新版本" }
            return "后端未返回是否可更新"
        }
        return "版本检查中…"
    }

    private func checkUpdate(force: Bool) async {
        guard store.isConfigured else {
            checkResult = "未配置服务器，无法检查更新"
            downloadURL = nil
            return
        }
        if isChecking { return }
        if !force, store.version.error == nil, let v = store.version.value {
            checkResult = nil
            if v.updateAvailable == true,
               let path = v.latest?.ipa?.url,
               v.latest?.ipa?.available == true {
                downloadURL = store.client.downloadURL(config: store.config, path: path)
            } else {
                downloadURL = nil
            }
            return
        }
        if force { checkResult = nil }
        isChecking = true
        defer { isChecking = false }
        await store.loadVersion()

        guard store.version.error == nil, let v = store.version.value else {
            checkResult = "版本检查失败：\(store.version.error?.message ?? "稍后重试")"
            downloadURL = nil
            return
        }
        if v.updateAvailable == true {
            if let path = v.latest?.ipa?.url,
               v.latest?.ipa?.available == true {
                downloadURL = store.client.downloadURL(config: store.config, path: path)
            } else {
                downloadURL = nil
            }
            checkResult = nil
        } else {
            downloadURL = nil
            if v.updateAvailable == false {
                checkResult = v.latest?.latestVersion == nil ? "服务器未返回版本信息" : "已是最新版本"
            } else {
                checkResult = "后端未返回是否可更新"
            }
        }
    }
}

// MARK: 数据与问答入口（3.0.5：备份恢复 / AI 只读问答，不加新 tab）

struct DataAndAskSection: View {
    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "数据与问答", symbol: "externaldrive")
                entry(symbol: "clock.arrow.circlepath", title: "备份恢复",
                      subtitle: "服务器版本备份") { BackupRestoreView() }
                Divider().overlay(Palette.stroke.opacity(0.6))
                entry(symbol: "iphone.and.arrow.forward", title: "本地备份",
                      subtitle: "不含 Token") { BackupSettingsView() }
                    .task {
                        try? await Task.sleep(for: .milliseconds(350))
                        guard !Task.isCancelled else { return }
                        await LocalBackupManager.shared.autoBackupIfNeeded()
                    }
                Divider().overlay(Palette.stroke.opacity(0.6))
                entry(symbol: "sparkles", title: "AI 问答",
                      subtitle: "只读分析") { AIAskView() }
            }
        }
    }

    private func entry<Destination: View>(symbol: String, title: String, subtitle: String,
                                          @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: symbol)
                    .font(Typo.ui(17, .regular))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 32, height: 32)
                    .background(Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(Typo.bodyText).foregroundStyle(Palette.text)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(Typo.auxText).foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(Typo.ui(12, .semibold))
                    .accessibilityHidden(true)
                    .foregroundStyle(Palette.dim)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
