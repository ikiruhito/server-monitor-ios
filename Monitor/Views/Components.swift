import SwiftUI

// MARK: - 小组件

/// 区块标题：等宽小字 + 可选右侧状态。
struct SectionHeader: View, Equatable {
    let title: String
    var trailing: String? = nil
    var trailingColor: Color = Palette.dim
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: Space.sm) {
            if let symbol {
                Image(systemName: symbol)
                    .font(Typo.ui(17, .semibold))
                    .foregroundStyle(Palette.accent)
            }
            Text(title)
                .font(Typo.moduleTitle)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.8)
            Spacer(minLength: Space.sm)
            if let trailing {
                Text(trailing)
                    .font(Typo.mono(12))
                    .monospacedDigit()
                    .foregroundStyle(trailingColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 状态点 + 文案。
struct StatusDot: View {
    let status: String?
    var size: CGFloat = 9
    var pulse: Bool = false

    var body: some View {
        Circle()
            .fill(StatusPalette.color(for: status))
            .frame(width: size, height: size)
            .accessibilityLabel(StatusPalette.label(for: status))
    }
}

/// 通用状态徽章。
struct StatusPill: View, Equatable {
    let raw: String?
    var text: String? = nil
    var compact: Bool = false

    var body: some View {
        let color = StatusPalette.color(for: raw)
        HStack(spacing: Space.xxs) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text ?? StatusPalette.label(for: raw))
                .font(Typo.mono(compact ? 11 : 12, .medium))
                .monospacedDigit()
                .foregroundStyle(Palette.text)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
        .padding(.horizontal, compact ? Space.xs : Space.sm)
        .padding(.vertical, compact ? 2 : 3)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.35), lineWidth: 1)
        )
    }
}

/// 键值行。
struct MetricRow: View, Equatable {
    let label: String
    let value: String
    var valueColor: Color = Palette.text
    var mono: Bool = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
            Spacer(minLength: Space.sm)
            Text(value)
                .font(mono ? Typo.mono(13, .medium) : Typo.bodyText)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .padding(.vertical, Space.xxs)
        .frame(minHeight: 44, alignment: .center)
        .accessibilityElement(children: .combine)
    }
}

/// 进度条（内存/磁盘/swap）。
struct MeterBar: View {
    let fraction: Double?
    var color: Color = Palette.ok
    var height: CGFloat = 5
    var showTicks: Bool = true

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.stroke.opacity(0.7))
                if let fraction {
                    Capsule()
                        .fill(color)
                        .frame(width: geo.size.width * min(max(fraction, 0), 1))
                }
                if showTicks {
                    HStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { _ in
                            Spacer()
                            Rectangle()
                                .fill(Palette.bg.opacity(0.55))
                                .frame(width: 1)
                        }
                        Spacer()
                    }
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityLabel("占用比例")
        .accessibilityValue(accessibilityText)
    }
    private var accessibilityText: String {
        guard let fractionValue = fraction else { return "未知" }
        return "\(Int((min(max(fractionValue, 0), 1) * 100).rounded()))%"
    }
}

/// 大字数据块（体征卡用）。
struct BigStat: View {
    let title: String
    let value: String
    var unit: String? = nil
    var caption: String? = nil
    var color: Color = Palette.text
    var fraction: Double? = nil
    var meterColor: Color = Palette.ok

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(title)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(value)
                    .font(Typo.coreNumber)
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if let unit {
                    Text(unit)
                        .font(Typo.mono(12))
                        .foregroundStyle(Palette.dim)
                }
            }
            if let fraction {
                MeterBar(fraction: fraction, color: meterColor, height: 4, showTicks: false)
                    .padding(.top, Space.xxs)
            }
            if let caption {
                Text(caption)
                    .font(Typo.mono(12))
                    .monospacedDigit()
                    .foregroundStyle(Palette.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 空态。
struct EmptyStateView: View {
    let symbol: String
    let title: String
    var detail: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        ATEmptyState(
            symbol: symbol,
            message: detail.map { "\(title)：\($0)" } ?? title,
            actionTitle: actionTitle,
            action: action
        )
    }
}

/// 错误块：标题 + 人话 + 下一步 + 重试。
struct ErrorStateView: View {
    let error: APIError
    var compact: Bool = false
    var retry: (() -> Void)? = nil
    @State private var isRetrying = false

    init(error: APIError, compact: Bool = false, retry: (() -> Void)? = nil) {
        self.error = error
        self.compact = compact
        self.retry = retry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Image(systemName: error.symbol)
                    .font(Typo.ui(14, .semibold))
                    .foregroundStyle(Palette.danger)
                Text(error.message)
                    .font(Typo.bodyText.weight(.semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !compact {
                Text(error.hint)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(Space.xxs)
            }
            if let retry {
                Button {
                    guard !isRetrying else { return }
                    isRetrying = true
                    retry()
                    Task {
                        try? await Task.sleep(for: .seconds(1))
                        isRetrying = false
                    }
                } label: {
                    Label(isRetrying ? "正在重试" : "重试", systemImage: "arrow.clockwise")
                        .font(Typo.ui(13, .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(LuxuryButtonStyle())
                .disabled(isRetrying)
                .opacity(isRetrying ? 0.65 : 1)
                .accessibilityLabel(isRetrying ? "正在重试" : "重试")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// 加载骨架。
struct LoadingRow: View {
    var text: String = "读取中…"

    var body: some View {
        ATLoadingRow(text: text)
    }
}

/// 配置缺失提示（未填服务器/ token）。
struct NotConfiguredView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(Typo.ui(15, .semibold))
                    .foregroundStyle(Palette.warn)
                Text("尚未连接服务器")
                    .font(Typo.moduleTitle)
                    .foregroundStyle(Palette.text)
            }
            Text("到「设置」填写服务器地址和访问令牌，完成后即可连接。")
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.sm)
    }
}

// MARK: - 统一数据状态（加载 / 断网 / 过期 / 未知 / 空）
enum DataStateKind {
    case loading, offline, stale, unknown, empty
    var symbol: String {
        switch self {
        case .loading: return "arrow.triangle.2.circlepath"
        case .offline: return "wifi.slash"
        case .stale: return "clock.badge.exclamationmark"
        case .unknown: return "questionmark.circle"
        case .empty: return "tray"
        }
    }
    var color: Color {
        switch self {
        case .loading, .empty: return Palette.dim
        case .offline: return Palette.danger
        case .stale, .unknown: return Palette.warn
        }
    }
}

struct DataStateView: View {
    let kind: DataStateKind
    let text: String
    var retry: (() -> Void)? = nil
    var body: some View {
        if kind == .loading {
            ATLoadingRow(text: text)
        } else {
            ATEmptyState(
                symbol: kind.symbol,
                message: text,
                actionTitle: retry == nil ? nil : "重试",
                action: retry
            )
            .padding(.horizontal, Space.sm)
            .background(kind.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(kind.color.opacity(0.3), lineWidth: 0.5)
            )
        }
    }
}

/// 更新时间一行：重要数值旁统一带「更新 HH:mm:ss · x分钟前」，过期变琥珀。
struct UpdatedStamp: View {
    let ts: Int64?
    var staleAfter: Int64 = 300
    @State private var now = Date()
    @State private var cachedTs: Int64? = nil
    @State private var cachedText: String? = nil
    private var isStale: Bool {
        guard let ts, ts > 0 else { return false }
        return Int64(now.timeIntervalSince1970) - ts > staleAfter
    }
    private var displayText: String {
        if let ts, ts > 0, cachedTs == ts, let cachedText { return cachedText }
        return Self.makeText(ts: ts, stale: isStale)
    }
    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: isStale ? "clock.badge.exclamationmark" : "clock")
                .font(Typo.ui(11))
            Text(displayText)
                .font(Typo.mono(12))
                .monospacedDigit()
        }
        .foregroundStyle(isStale || (ts ?? 0) <= 0 ? Palette.warn : Palette.dim)
        .accessibilityElement(children: .combine)
        .task(id: ts) {
            guard let ts, ts > 0 else { return }
            refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                refresh()
            }
        }
    }
    private func refresh() {
        let current = Date()
        var stale = false
        if let ts, ts > 0 {
            stale = Int64(current.timeIntervalSince1970) - ts > staleAfter
        }
        now = current
        cachedTs = ts
        cachedText = Self.makeText(ts: ts, stale: stale)
    }
    private static func makeText(ts: Int64?, stale: Bool) -> String {
        (ts ?? 0) <= 0 ? "更新时间未知" : "更新 \(Fmt.clock(ts)) · \(Fmt.ago(ts))\(stale ? " · 已过期" : "")"
    }
}

// MARK: - 统一组件

/// 二级卡片：轻量系统材质、连续大圆角与一道顶部高光描边。
struct ATCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let content: Content
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content
            .padding(Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            colorScheme == .dark ? Color.white.opacity(0.08) : Palette.glassHighlight,
                            Palette.glassStroke
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.5
                )
            )
    }
}

/// 区块标题：标题加可选图标，统一模块字阶。
struct ATSectionHeader: View {
    let title: String
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: Space.sm) {
            if let symbol {
                Image(systemName: symbol)
                    .font(Typo.ui(16, .semibold))
                    .foregroundStyle(Palette.accent)
            }
            Text(title)
                .font(Typo.moduleTitle)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 空状态：图标、一句现状、可选操作。
struct ATEmptyState: View {
    let symbol: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    @State private var isActing = false
    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol)
                .font(Typo.ui(15))
                .foregroundStyle(Palette.dim)
                .accessibilityHidden(true)
            Text(message)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.xs)
            if let actionTitle, let action {
                Button {
                    guard !isActing else { return }
                    isActing = true
                    action()
                    Task {
                        try? await Task.sleep(for: .seconds(1))
                        isActing = false
                    }
                } label: {
                    Text(isActing ? "处理中…" : actionTitle)
                        .font(Typo.ui(13, .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Palette.accent)
                .buttonStyle(LuxuryButtonStyle())
                .disabled(isActing)
                .opacity(isActing ? 0.65 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .contain)
    }
}

/// 加载一行：小号转圈加文字。
struct ATLoadingRow: View {
    var text: String = "正在加载"
    var body: some View {
        HStack(spacing: Space.sm) {
            ProgressView()
                .controlSize(.small)
                .tint(Palette.accent)
            Text(text)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Space.xs)
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 状态：语义色圆点加文字，状态不只靠颜色表达。
struct ATStatusDot: View {
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: Space.sm) {
            Circle()
                .fill(color)
                .frame(width: Space.sm, height: Space.sm)
            Text(text)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 指标：短标签、等宽主数值与可选口径副文案；未知值由调用方传「—」，不与零混用。
struct ATMetric: View {
    let label: String
    let value: String
    var caption: String? = nil
    var valueColor: Color = Palette.text
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .lineLimit(2)
            Text(value)
                .font(Typo.coreNumber.monospacedDigit())
                .foregroundStyle((value == "0" || value == "—") && valueColor == Palette.text ? Palette.dim : valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(Typo.ui(12))
                    .foregroundStyle(Palette.dim)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
