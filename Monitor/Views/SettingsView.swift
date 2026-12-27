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
            TokenSection()
            NotificationsSection(notifications: store.notifications)
            QuietHoursSection()
            AlertPolicySection()
            LiveActivitySection()
            DataAndAskSection()
            AboutSection()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await store.notifications.refreshPermission() }
        }
    }
}

// MARK: 外观（跟随系统 / 白天 / 夜间）

struct AppearanceSection: View {
    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme

    private var currentMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var previewIsDark: Bool {
        switch currentMode {
        case .system: return systemColorScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.groupGap) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("外观模式")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    ForEach(AppearanceMode.allCases) { mode in
                        Button {
                            appearanceRaw = mode.rawValue
                        } label: {
                            HStack(spacing: Space.sm) {
                                Image(systemName: symbol(for: mode))
                                    .font(Typo.ui(15, .regular))
                                    .foregroundStyle(Palette.accent)
                                    .frame(width: 28, height: 28)
                                    .background(Palette.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                                    .accessibilityHidden(true)
                                Text(mode.label)
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                if currentMode == mode {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Palette.accent)
                                        .accessibilityLabel("已选择")
                                } else {
                                    Image(systemName: "circle")
                                        .foregroundStyle(Palette.dim.opacity(0.55))
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("预览")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack {
                            Text("设置列表")
                                .font(Typo.bodyText)
                            Spacer()
                            Text(currentMode.label)
                                .font(Typo.auxText)
                                .foregroundStyle(previewIsDark ? Color(white: 0.65) : Palette.dim)
                        }
                        Divider()
                        HStack {
                            Text("正文与辅助说明")
                                .font(Typo.bodyText)
                            Spacer()
                            Text("已选择")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.accent)
                        }
                        Text("这里只展示界面字色、卡片和分隔线，切换模式时同步变化。")
                            .font(Typo.auxText)
                            .foregroundStyle(previewIsDark ? Color(white: 0.65) : Palette.dim)
                    }
                    .foregroundStyle(previewIsDark ? Color.white : Color(white: 0.13))
                    .padding(Space.md)
                    .background(previewIsDark ? Color(white: 0.14) : Color.white, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 1))

                    Text(currentMode == .system ? "随 iOS 的浅色与深色外观自动切换。" : "仅影响 AllTime，不改变系统外观。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear {
            if AppearanceMode(rawValue: appearanceRaw) == nil {
                appearanceRaw = AppearanceMode.system.rawValue
            }
        }
    }

    private func symbol(for mode: AppearanceMode) -> String {
        switch mode {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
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
    @State private var validatedURL: String? = nil
    @State private var didLoad = false
    @State private var editingAddress = false
    @State private var confirmResetAddress = false
    @FocusState private var focus: Field?

    enum Field: Hashable { case url, token }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(title: "连接与令牌", trailing: store.isConfigured ? "已保存配置" : "未配置",
                              trailingColor: Palette.dim,
                              symbol: "network")
                HStack(spacing: Space.xs) {
                    ATStatusDot(color: connectionStatusColor, text: connectionStatusText)
                    Spacer()
                }
                Text("配置已保存不代表连接已验证，校验通过后才显示连接正常。")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.sm) {
                        Text("服务器地址")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.text)
                        Spacer()
                        if !editingAddress {
                            Text(urlText == ServerConfig.defaultBaseURL ? "默认服务器" : "自定义地址")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button(editingAddress ? "完成" : "修改") {
                            editingAddress.toggle()
                            if !editingAddress { focus = nil }
                        }
                        .font(Typo.ui(14, .medium))
                        .foregroundStyle(Palette.accent)
                        .fixedSize()
                        .frame(minWidth: 44, minHeight: 44)
                        .layoutPriority(1)
                        .disabled(isTesting)
                    }
                    if editingAddress {
                        LuxuryTextField("https://…", text: $urlText, icon: "link", keyboard: .URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .url)
                            .accessibilityLabel("服务器地址")
                            .disabled(isTesting)
                    }
                    Text("默认服务器仅在专用网络内可达；修改地址后需重新保存并校验。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        Text("访问令牌")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                        Spacer()
                        if !tokenText.isEmpty {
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
                            .accessibilityLabel(revealToken ? "隐藏令牌输入" : "显示令牌输入")
                            .accessibilityHint("切换令牌输入内容的可见性")
                        }
                    }
                    HStack(spacing: Space.xs) {
                        if revealToken {
                            LuxuryTextField(store.config.token.isEmpty ? "输入访问令牌" : "已保存，输入新令牌可替换", text: $tokenText, icon: "eye")
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($focus, equals: .token)
                                .accessibilityLabel("访问令牌")
                        } else {
                            SecureField(store.config.token.isEmpty ? "输入访问令牌" : "已保存，输入新令牌可替换", text: $tokenText)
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
                                .accessibilityLabel("访问令牌")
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
                    .disabled(isTesting)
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
                        .foregroundStyle(Palette.bg)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isTesting ? "正在校验服务器连接" : "保存并校验服务器连接")
                    .accessibilityHint("保存服务器地址与 Token，并立即测试连接")
                    .disabled(isTesting || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)

                    Button {
                        confirmResetAddress = true
                    } label: {
                        HStack(spacing: Space.xxs) {
                            Image(systemName: "arrow.counterclockwise")
                            Text("恢复默认地址")
                                .font(Typo.ui(12, .medium))
                        }
                        .padding(.vertical, Space.xs)
                        .padding(.horizontal, Space.sm)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(Palette.stroke.opacity(0.5), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                            .foregroundStyle(Palette.text)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("恢复默认服务器地址")
                    .disabled(isTesting)
                }

                if let result {
                    switch result {
                    case .success(let msg):
                        ResultBanner(symbol: "checkmark.seal.fill", color: Palette.ok, title: "连通性校验通过", detail: msg)
                    case .failure(let err):
                        let message = err.message.trimmingCharacters(in: .whitespacesAndNewlines)
                        ResultBanner(symbol: err.symbol, color: Palette.danger,
                                     title: message.isEmpty ? "连接失败" : err.message,
                                     detail: err.hint)
                    }
                }

            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            urlText = store.config.baseURLString.isEmpty ? ServerConfig.defaultBaseURL : store.config.baseURLString
            tokenText = ""
            editingAddress = !store.isConfigured
        }
        .onChange(of: store.config.token) { _, newValue in
            if newValue.isEmpty {
                tokenText = ""
                revealToken = false
                result = nil
            } else if tokenText != newValue {
                result = nil
            }
        }
        .onChange(of: store.config.baseURLString) { oldValue, newValue in
            let previousURL = oldValue.isEmpty ? ServerConfig.defaultBaseURL : oldValue
            let nextURL = newValue.isEmpty ? ServerConfig.defaultBaseURL : newValue
            if urlText == previousURL, nextURL != urlText {
                urlText = nextURL
            }
            if newValue != validatedURL { result = nil }
        }
        .onChange(of: urlText) { _, _ in
            if result != nil { result = nil }
        }
        .onChange(of: tokenText) { _, _ in
            if result != nil { result = nil }
        }
        .confirmationDialog("恢复默认服务器地址？", isPresented: $confirmResetAddress, titleVisibility: .visible) {
            Button("恢复默认地址") {
                urlText = ServerConfig.defaultBaseURL
                editingAddress = true
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅替换当前地址输入，不影响访问令牌；仍需保存并校验后生效。")
        }
    }

    private var connectionStatusText: String {
        if isTesting { return "正在校验连接…" }
        if let result {
            switch result {
            case .success: return "连接正常"
            case .failure: return "连接失败"
            }
        }
        if !store.isConfigured { return "尚未配置连接" }
        let urlChanged = urlText != (store.config.baseURLString.isEmpty ? ServerConfig.defaultBaseURL : store.config.baseURLString)
        let tokenChanged = !tokenText.isEmpty && tokenText != store.config.token
        if urlChanged || tokenChanged { return "有未保存更改，尚未验证" }
        return "已保存配置，尚未验证连接"
    }

    private var connectionStatusColor: Color {
        if isTesting { return Palette.accent }
        if let result {
            switch result {
            case .success: return Palette.ok
            case .failure: return Palette.danger
            }
        }
        if !store.isConfigured { return Palette.dim }
        let urlChanged = urlText != (store.config.baseURLString.isEmpty ? ServerConfig.defaultBaseURL : store.config.baseURLString)
        let tokenChanged = !tokenText.isEmpty && tokenText != store.config.token
        if urlChanged || tokenChanged { return Palette.warn }
        return Palette.accent
    }

    private func saveAndTest() async {
        guard !isTesting else { return }
        let originalBaseURL = store.config.baseURLString
        let originalToken = store.config.token
        focus = nil
        isTesting = true
        result = nil
        defer { isTesting = false }

        guard let url = ServerConfig.normalize(urlText) else {
            result = .failure(.invalidServerURL(urlText))
            editingAddress = true
            focus = .url
            return
        }
        let cleanedInput = tokenText.components(separatedBy: .whitespacesAndNewlines).joined()
        if !cleanedInput.isEmpty, tokenText != cleanedInput { tokenText = cleanedInput }
        let token = cleanedInput.isEmpty ? store.config.token : cleanedInput
        guard !token.isEmpty else {
            result = .failure(.notConfigured)
            focus = .token
            return
        }

        do {
            let v = try await store.client.validate(baseURL: url, token: token)
            guard !Task.isCancelled,
                  store.config.baseURLString == originalBaseURL,
                  store.config.token == originalToken else { return }
            let configChanged = url.absoluteString != originalBaseURL || token != originalToken
            validatedURL = url.absoluteString
            try store.saveConfig(baseURLString: url.absoluteString, token: token)
            if configChanged { LocalBackupManager.shared.resetForLogout() }
            if urlText != url.absoluteString { urlText = url.absoluteString }
            let versionText = (v.version.map { "\($0)" } ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let version = versionText.isEmpty ? "版本未知" : "v\(versionText)"
            let statusText = (v.status.map { StatusPalette.label(for: $0) } ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let status = statusText.isEmpty ? "未知" : statusText
            await store.refreshAll(force: true)
            let currentInputToken = tokenText.components(separatedBy: .whitespacesAndNewlines).joined()
            guard !Task.isCancelled,
                  store.config.baseURLString == url.absoluteString,
                  store.config.token == token,
                  urlText == url.absoluteString,
                  currentInputToken == cleanedInput else { return }
            let latencyText: String
            if !v.latencyMs.isUnknown, let ms = v.latencyMs.int {
                latencyText = "\(ms)ms"
            } else {
                latencyText = "延迟未知"
            }
            result = .success("\(version) · 整体状态 \(status) · \(latencyText)")
        } catch {
            guard !Task.isCancelled,
                  store.config.baseURLString == originalBaseURL,
                  store.config.token == originalToken,
                  ServerConfig.normalize(urlText) == url,
                  tokenText.components(separatedBy: .whitespacesAndNewlines).joined() == cleanedInput else { return }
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

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "令牌安全", symbol: "key")
                    MetricRow(label: "存储位置", value: "本机钥匙串")
                    MetricRow(label: "可访问性", value: "仅本机，屏幕解锁时可访问")
                    MetricRow(label: "客户端", value: "iOS 客户端，与网页版独立")
                    MetricRow(label: "保存状态", value: store.config.token.isEmpty ? "未保存令牌" : "已保存在本机")
                }
            }

            if !store.config.token.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ATSectionHeader(title: "危险操作", symbol: "exclamationmark.triangle")
                        Divider().overlay(Palette.stroke.opacity(0.6))
                        Button(role: .destructive) {
                            confirmClear = true
                        } label: {
                            Text("清除已保存令牌")
                                .font(Typo.bodyText)
                                .foregroundStyle(Palette.danger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .confirmationDialog("清除已保存令牌？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除令牌", role: .destructive) { store.clearToken(); LocalBackupManager.shared.resetForLogout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清除后，本机需要重新输入令牌才能访问服务器；服务器地址会保留。")
        }
    }
}

// MARK: 通知

struct NotificationsSection: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var notifications: NotificationManager
    @State private var isRequestingPermission = false
    @State private var isRetryingPermission = false

    init(notifications: NotificationManager) {
        self.notifications = notifications
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    Text("系统通知权限")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Text(permissionText)
                        .font(Typo.auxText)
                        .foregroundStyle(permissionColor)
                }
                .frame(minHeight: 44)

                switch notifications.permission {
                case .authorized, .provisional:
                    EmptyView()
                case .denied:
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Text("前往系统设置")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                case .notDetermined:
                    Button {
                        guard !isRequestingPermission else { return }
                        isRequestingPermission = true
                        Task {
                            await notifications.requestAuthorization()
                            isRequestingPermission = false
                        }
                    } label: {
                        Text(isRequestingPermission ? "正在请求权限…" : "开启通知")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isRequestingPermission)
                case .unknown:
                    Button {
                        guard !isRetryingPermission else { return }
                        isRetryingPermission = true
                        Task {
                            await notifications.refreshPermission()
                            isRetryingPermission = false
                        }
                    } label: {
                        Text(isRetryingPermission ? "正在读取…" : "重试读取权限状态")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isRetryingPermission)
                }
            }
        }
    }

    private var permissionText: String {
        switch notifications.permission {
        case .authorized, .provisional: return "已授权"
        case .denied: return "已在系统中关闭"
        case .notDetermined: return "未开启"
        case .unknown: return "暂时无法读取权限状态"
        }
    }

    private var permissionColor: Color {
        switch notifications.permission {
        case .authorized, .provisional: return Palette.ok
        case .denied, .unknown: return Palette.warn
        case .notDetermined: return Palette.dim
        }
    }
}

// MARK: 夜间静默

struct QuietHoursSection: View {
    @EnvironmentObject private var store: AppStore
    @State private var isRefreshingRules = false

    private var quiet: QuietHours? { store.summary.value?.quietHours }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(
                    title: "夜间静默规则",
                    trailing: statusText,
                    trailingColor: statusColor,
                    symbol: "moon.zzz.fill"
                )

                if let q = quiet {
                    MetricRow(label: "静默时段", value: {
                        let range = q.start.flatMap { start in q.end.map { end in "\(Self.paddedHour(start))–\(Self.paddedHour(end))" } }
                        if let range { return store.summary.error != nil ? "上次：\(range)" : range }
                        return store.summary.error != nil ? "上次：暂未获取" : "暂未获取"
                    }()).monospacedDigit()
                    MetricRow(label: "当前状态",
                              value: store.summary.error != nil
                                ? (q.inQuiet == true ? "上次：正在静默" : (q.inQuiet == false ? "上次：未静默" : "上次：状态未知"))
                                : (q.inQuiet == true ? "正在静默" : (q.inQuiet == false ? "当前未静默" : "状态未知")),
                              valueColor: store.summary.error != nil ? Palette.warn : (q.inQuiet == true ? Palette.accent : Palette.dim))
                    MetricRow(label: "维护窗口", value: store.summary.error != nil
                        ? (q.inMaintenance == true ? "上次：处于维护时段" : (q.inMaintenance == false ? "上次：不在维护时段" : "上次：状态未知"))
                        : (q.inMaintenance == true ? "当前处于维护时段" : (q.inMaintenance == false ? "当前不在维护时段" : "状态未知")))
                    if q.inMaintenance == true,
                       let rawWindow = store.summary.value?.policy?.maintenanceWindow,
                       !rawWindow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        MetricRow(label: "维护时段", value: (store.summary.error != nil ? "上次：" : "") + rawWindow.trimmingCharacters(in: .whitespacesAndNewlines))
                    }

                    Divider().overlay(Palette.stroke.opacity(0.6))
                    Text(store.summary.error != nil ? "上次：夜间仍会通知" : "夜间仍会通知")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                    if q.neverSilenced.isEmpty {
                        Text(store.summary.error != nil ? "上次数据中没有标记为夜间仍会推送的告警类型" : "当前没有标记为夜间仍会推送的告警类型")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(Array(neverSilenced.enumerated()), id: \.offset) { _, item in
                            Text("· \(item)")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(q.neverSilenced.contains("mem_low")
                            ? "以上类型按服务器返回的名单在夜间仍会推送，实际策略以服务器为准。"
                            : "以上严重情况在夜间仍会推送。内存告警夜间不推送，但仍会保留记录并持续更新状态。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if store.summary.error != nil {
                        HStack(spacing: Space.sm) {
                            Text("更新失败，显示上次数据")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                            Spacer(minLength: Space.xs)
                            Button(isRefreshingRules ? "重试中…" : "重试") { Task { await retryRefresh() } }
                                .font(Typo.ui(14, .medium))
                                .foregroundStyle(Palette.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                                .disabled(isRefreshingRules)
                        }
                    }
                } else if store.summary.error == nil && (store.summary.isLoading || !store.summary.hasLoadedOnce) {
                    Text("正在读取夜间静默规则…")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                } else {
                    Text(store.summary.error == nil ? "暂未获取夜间静默规则" : "夜间规则读取失败，请稍后重试")
                        .font(Typo.auxText)
                        .foregroundStyle(store.summary.error == nil ? Palette.dim : Palette.warn)
                    if store.summary.error != nil {
                        Button(isRefreshingRules ? "重试中…" : "重试") { Task { await retryRefresh() } }
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .disabled(isRefreshingRules)
                    }
                }
            }
        }
    }

    private func retryRefresh() async {
        guard !isRefreshingRules else { return }
        isRefreshingRules = true
        defer { isRefreshingRules = false }
        await store.refreshAll(force: true)
    }

    private static func paddedHour<T>(_ value: T) -> String {
        let text = String(describing: value)
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        let hour = parts.first ?? text
        let minute = parts.count > 1 ? parts[1] : "00"
        let paddedHour = hour.count == 1 ? "0\(hour)" : hour
        let paddedMinute = minute.count == 1 ? "0\(minute)" : minute
        return "\(paddedHour):\(paddedMinute)"
    }

    private var neverSilenced: [String] {
        guard let q = quiet, !q.neverSilenced.isEmpty else { return [] }
        var seen = Set<String>()
        return q.neverSilenced.compactMap { kind -> String? in
            guard seen.insert(kind).inserted else { return nil }
            return Self.kindLabels[kind] ?? "其他重要告警"
        }
    }

    private static let kindLabels: [String: String] = [
        "service_down": "核心服务停止运行",
        "probe_fail": "学习服务无响应或响应超过 5 秒",
        "disk_high": "系统盘已用超过 90%",
        "mem_low": "内存可用空间低于 10%",
        "service_degraded": "非核心服务运行异常",
    ]

    private var statusText: String? {
        guard let quiet else { return nil }
        if quiet.start == nil || quiet.end == nil { return store.summary.error != nil ? "上次：状态未知" : "状态未知" }
        return store.summary.error != nil ? "上次：已开启" : "已开启"
    }

    private var statusColor: Color {
        guard let quiet else { return Palette.dim }
        if store.summary.error != nil { return Palette.warn }
        if quiet.start == nil || quiet.end == nil { return Palette.warn }
        return Palette.accent
    }
}

// MARK: 告警说明

struct AlertPolicySection: View {
    @EnvironmentObject private var store: AppStore
    @State private var expanded = false

    private var policy: AlertPolicy? { store.summary.value?.policy }

    var body: some View {
        ATCard {
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: Space.sm) {
                    if store.summary.error != nil {
                        Text((policy != nil || store.summary.value?.quietHours != nil) ? "更新失败，显示上次规则" : "更新失败，规则暂未获取")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                    }
                    ForEach(AlertPolicySection.rules, id: \.title) { rule in
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            HStack {
                                Text(rule.title)
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                Spacer(minLength: Space.xs)
                                if rule.title == "内存告急" {
                                    if let q = store.summary.value?.quietHours {
                                        Text((store.summary.error != nil ? "上次：" : "") + (q.neverSilenced.contains("mem_low") ? "夜间仍会推送" : "夜间不推送"))
                                            .font(Typo.auxText)
                                            .foregroundStyle(Palette.dim)
                                    } else {
                                        Text((store.summary.error != nil && policy != nil) ? "上次：暂未获取" : "暂未获取")
                                            .font(Typo.auxText)
                                            .foregroundStyle(Palette.dim)
                                    }
                                } else {
                                    Text("规则说明")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                }
                            }
                            Text(rule.detail)
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, Space.xxs)
                    }

                    Divider().overlay(Palette.stroke.opacity(0.6))
                    MetricRow(label: "去重窗口", value: dedupeText).monospacedDigit()
                    MetricRow(label: "恢复通知", value: {
                        let prefix = (policy != nil && store.summary.error != nil) ? "上次：" : ""
                        if let raw = policy?.recoveryNotify {
                            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                            case "true", "1": return prefix + "告警恢复后通知一次"
                            case "false", "0": return prefix + "不发送恢复通知"
                            default: return prefix + "状态未知"
                            }
                        }
                        return prefix + "暂未获取"
                    }())
                    MetricRow(label: "非核心服务", value: {
                        let prefix = (policy != nil && store.summary.error != nil) ? "上次：" : ""
                        if let push = policy?.nonCorePush {
                            return prefix + (push ? "提醒并推送" : "仅显示提醒")
                        }
                        return prefix + "暂未获取"
                    }())
                    MetricRow(label: "维护窗口", value: {
                        let raw = policy?.maintenanceWindow ?? ""
                        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        let prefix = (policy != nil && store.summary.error != nil) ? "上次：" : ""
                        return prefix + (text.isEmpty ? "暂未获取" : text)
                    }()).monospacedDigit()
                }
                .padding(.top, Space.sm)
            } label: {
                HStack {
                    Image(systemName: "list.bullet.rectangle")
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                    Text("告警规则说明")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                    Spacer()
                }
                .frame(minHeight: 44)
            }
            .tint(Palette.dim)
        }
    }

    private var dedupeText: String {
        let prefix = (policy != nil && store.summary.error != nil) ? "上次：" : ""
        if policy?.dedupeMinutes.isUnknown == false, let m = policy?.dedupeMinutes.int {
            return "\(prefix)同一告警 \(m) 分钟内只推一次"
        }
        return prefix + "暂未获取"
    }

    struct Rule {
        let title: String
        let severity: String
        let detail: String
    }

    static let rules: [Rule] = [
        Rule(title: "内存告急", severity: "critical", detail: "内存可用空间低于 10%，连续 3 次采样触发"),
        Rule(title: "磁盘将满", severity: "critical", detail: "系统盘已用超过 90%"),
        Rule(title: "核心服务异常", severity: "critical", detail: "核心服务停止运行"),
        Rule(title: "学习服务连接检查", severity: "critical", detail: "无响应或响应超过 5 秒，连续出现 2 次"),
        Rule(title: "非核心服务", severity: "warning", detail: "仅显示提醒，是否推送以服务器实际配置为准")
    ]
}

// MARK: 关于 + 版本检查（追加需求 A）

struct AboutSection: View {
    @EnvironmentObject private var store: AppStore

    @State private var isChecking = false
    @State private var downloadURL: URL? = nil
    @State private var checkResult: String? = nil
    @State private var checkGeneration = 0

    private var version: VersionResponse? { store.version.value }
    private var latest: AppVersionInfo? { version?.latest }
    private var ipa: IPADownload? { latest?.ipa }

    private var currentDownloadURL: URL? {
        guard updateAvailable, ipa?.available == true,
              let path = ipa?.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else { return nil }
        return store.client.downloadURL(config: store.config, path: path)
    }

    private var updateAvailable: Bool { store.isConfigured && store.hasAppUpdate && store.version.error == nil }
    private var versionCheckConfigKey: String {
        "\(store.isConfigured)|\(store.config.baseURLString)|\(store.config.token)"
    }

    @State private var confirmReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.groupGap) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "关于", symbol: "info.circle")
                    HStack {
                        Text("版本").font(Typo.bodyText).foregroundStyle(Palette.text)
                        Spacer()
                        Text(AppVersion.full).font(Typo.bodyText).foregroundStyle(Palette.text)
                    }
                    .frame(minHeight: 44)

                    Divider().overlay(Palette.stroke.opacity(0.6))
                    HStack(spacing: Space.sm) {
                        Text(inlineStatus)
                            .font(Typo.auxText)
                            .foregroundStyle(inlineColor)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Space.xs)
                        Button {
                            Task { await checkUpdate(force: true) }
                        } label: {
                            HStack(spacing: Space.xxs) {
                                if isChecking {
                                    ProgressView().controlSize(.small).tint(Palette.accent)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(Typo.ui(13, .regular))
                                }
                                Text(isChecking ? "正在检查" : ((store.version.error != nil || checkResult?.contains("失败") == true) ? "重试" : "检查更新"))
                                    .font(Typo.ui(15, .medium))
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .foregroundStyle(Palette.accent)
                        }
                        .buttonStyle(.plain)
                        .disabled(isChecking)
                    }

                    if updateAvailable {
                        Divider().overlay(Palette.stroke.opacity(0.6))
                        updateBlock
                    }
                }
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Button(role: .destructive) { confirmReset = true } label: {
                        Text("重置全部…")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text("将清除本机保存的地址、访问令牌与已读位置，并恢复默认服务器地址。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .confirmationDialog("重置全部？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("确认重置", role: .destructive) { store.resetAll(); LocalBackupManager.shared.resetForLogout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清空本机保存的地址、访问令牌与已读位置，并恢复到默认地址。服务器上的数据不会被此操作删除。")
        }
        .task(id: versionCheckConfigKey) { await checkUpdate(force: true) }
    }

    private var inlineStatus: String {
        if store.isConfigured, isChecking { return "正在检查" }
        if updateAvailable {
            if let latestVersion = latest?.latestVersion,
               !latestVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "有新版本 \(latestVersion)"
            }
            return "有新版本，版本号暂未获取"
        }
        if store.isConfigured, let error = store.version.error {
            let trimmed = error.message.trimmingCharacters(in: .whitespacesAndNewlines)
            return "检查失败：\(trimmed.isEmpty ? "稍后重试" : error.message)"
        }
        if store.isConfigured, let checkResult {
            if checkResult.contains("已是最新") { return "已是最新" }
            return checkResult
        }
        if !store.isConfigured { return "配置连接后可检查更新" }
        if let version {
            if version.updateAvailable == false {
                let latestText = latest?.latestVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return latestText.isEmpty ? "服务器未返回版本信息" : "已是最新"
            }
            if version.updateAvailable == nil {
                return "服务器未返回更新状态"
            }
        }
        return "尚未检查"
    }

    private var inlineColor: Color {
        if !store.isConfigured { return Palette.dim }
        if store.version.error != nil || checkResult?.contains("失败") == true { return Palette.warn }
        if updateAvailable { return Palette.accent }
        return Palette.dim
    }

    @ViewBuilder
    private var updateBlock: some View {
        if updateAvailable {
            VStack(alignment: .leading, spacing: Space.sm) {
                if let build = latest?.build, !build.isUnknown {
                    Text("构建版本 \(build.display)")
                        .font(Typo.auxText)
                        .monospacedDigit()
                        .foregroundStyle(Palette.dim)
                }

                if let notes = latest?.notes, !notes.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        ForEach(Array(notes.prefix(5).enumerated()), id: \.offset) { _, n in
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
                        .foregroundStyle(Palette.bg)
                    }
                    if let size = ipa?.sizeBytes, !size.isUnknown, let d = size.double {
                        Text("安装包大小 \(Fmt.bytes(Int64(d)))")
                            .font(Typo.auxText)
                            .monospacedDigit()
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("安装前请确认来源可靠。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                } else if ipa?.available == nil {
                    Text("安装包状态未知，暂时无法确认是否可下载，请稍后再检查。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                } else if ipa?.available == true {
                    Text("安装包下载地址暂未获取，暂时无法下载，请稍后再检查。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let rawNote = ipa?.notes, ipa?.available == false,
                          !rawNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("还不能下载：\(rawNote.trimmingCharacters(in: .whitespacesAndNewlines))")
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
        } else if store.isConfigured && version == nil && checkResult == nil && store.version.error == nil {
            ATLoadingRow(text: "版本检查中…")
        }
    }

    private var checkText: String {
        if !store.isConfigured { return "未配置服务器，无法检查更新" }
        if let err = store.version.error {
            let trimmed = err.message.trimmingCharacters(in: .whitespacesAndNewlines)
            return "版本检查失败：\(trimmed.isEmpty ? "稍后重试" : err.message)"
        }
        if let checkResult { return checkResult }
        if let v = version {
            let latestText = latest?.latestVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if v.updateAvailable == true {
                return latestText.isEmpty ? "后端未返回版本信息" : "有新版本 \(latestText)"
            }
            if v.updateAvailable == false {
                return latestText.isEmpty ? "后端未返回版本信息" : "已是最新版本"
            }
            return "后端未返回是否可更新"
        }
        return "版本检查中…"
    }

    private func checkUpdate(force: Bool) async {
        checkGeneration += 1
        let generation = checkGeneration
        guard store.isConfigured else {
            isChecking = false
            checkResult = "未配置服务器，无法检查更新"
            downloadURL = nil
            return
        }
        if !force, store.version.error == nil, let v = store.version.value {
            isChecking = false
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
        defer {
            if checkGeneration == generation { isChecking = false }
        }
        await store.loadVersion()

        guard !Task.isCancelled, checkGeneration == generation else { return }
        guard store.version.error == nil, let v = store.version.value else {
            if let error = store.version.error {
                let message = error.message
                let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
                checkResult = "版本检查失败：\(trimmed.isEmpty ? "稍后重试" : message)"
            } else {
                checkResult = "服务器未返回版本信息"
            }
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
                let latestText = v.latest?.latestVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                checkResult = latestText.isEmpty ? "服务器未返回版本信息" : "已是最新版本"
            } else {
                checkResult = "服务器未返回更新状态"
            }
        }
    }
}

// MARK: 数据与问答入口（3.0.5：备份恢复 / AI 只读问答，不加新 tab）

struct DataAndAskSection: View {
    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "数据与备份", symbol: "externaldrive")
                entry(symbol: "clock.arrow.circlepath", title: "服务器备份",
                      subtitle: "查看服务器版本备份") { BackupRestoreView() }
                Divider().overlay(Palette.stroke.opacity(0.6))
                entry(symbol: "iphone.and.arrow.forward", title: "本地备份",
                      subtitle: "不包含访问令牌") { BackupSettingsView() }
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await LocalBackupManager.shared.autoBackupIfNeeded()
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
