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
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.cyan)
            }
            Text(title)
                .font(Typo.ui(20, .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.8)
            Spacer(minLength: Space.sm)
            if let trailing {
                Text(trailing)
                    .font(Typo.mono(12))
                    .foregroundStyle(trailingColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// 状态点 + 文案。
struct StatusDot: View {
    let status: String?
    var size: CGFloat = 9
    var pulse: Bool = false

    var body: some View {
        let color = StatusPalette.color(for: status)
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .stroke(color.opacity(0.45), lineWidth: 1)
            )
    }
}

/// 通用状态徽章。
struct StatusPill: View, Equatable {
    let raw: String?
    var text: String? = nil
    var compact: Bool = false

    var body: some View {
        let color = StatusPalette.color(for: raw)
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text ?? StatusPalette.label(for: raw))
                .font(Typo.mono(compact ? 11 : 12, .medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 6 : 8)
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
                .font(Typo.ui(13))
                .foregroundStyle(Palette.dim)
            Spacer(minLength: Space.sm)
            Text(value)
                .font(mono ? Typo.mono(13, .medium) : Typo.ui(13, .medium))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }
}

/// 进度条（内存/磁盘/swap）。
struct MeterBar: View {
    let fraction: Double
    var color: Color = Palette.green
    var height: CGFloat = 5
    var showTicks: Bool = true

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.stroke.opacity(0.7))
                Capsule()
                    .fill(color)
                    .frame(width: max(2, geo.size.width * min(max(fraction, 0), 1)))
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
    var meterColor: Color = Palette.green

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(title)
                .font(Typo.ui(12, .medium))
                .foregroundStyle(Palette.dim)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(Typo.mono(22, .bold))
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
                    .padding(.top, 1)
            }
            if let caption {
                Text(caption)
                    .font(Typo.mono(12))
                    .foregroundStyle(Palette.dim)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        VStack(spacing: Space.md) {
            ZStack {
                Circle()
                    .fill(Palette.cyan.opacity(0.12))
                    .frame(width: 58, height: 58)
                    .overlay(
                        Circle()
                            .strokeBorder(Palette.cyan.opacity(0.35), lineWidth: 1)
                    )
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(Palette.cyan)
            }
            Text(title)
                .font(Typo.ui(20, .semibold))
                .foregroundStyle(Palette.text)
            if let detail {
                Text(detail)
                    .font(Typo.ui(13))
                    .foregroundStyle(Palette.dim)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(Typo.ui(13, .semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(LuxuryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xxl)
        .padding(.horizontal, Space.lg)
    }
}

/// 错误块：标题 + 人话 + 下一步 + 重试。
struct ErrorStateView: View {
    let error: APIError
    var compact: Bool = false
    var retry: (() -> Void)? = nil

    init(error: APIError, compact: Bool = false, retry: (() -> Void)? = nil) {
        self.error = error
        self.compact = compact
        self.retry = retry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Image(systemName: error.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.red)
                Text(error.message)
                    .font(Typo.ui(16, .semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !compact {
                Text(error.hint)
                    .font(Typo.ui(13))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }
            if let retry {
                Button {
                    retry()
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                        .font(Typo.ui(13, .semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(LuxuryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 加载骨架。
struct LoadingRow: View {
    var text: String = "读取中…"

    var body: some View {
        HStack(spacing: Space.sm) {
            ProgressView().controlSize(.small).tint(Palette.dim)
            Text(text)
                .font(Typo.ui(13))
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 配置缺失提示（未填服务器/ token）。
struct NotConfiguredView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.amber)
                Text("尚未连接服务器")
                    .font(Typo.ui(20, .semibold))
                    .foregroundStyle(Palette.text)
            }
            Text("到「设置」填入服务器地址与 Token。")
                .font(Typo.ui(13))
                .foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
            Text(ServerConfig.defaultBaseURL)
                .font(Typo.mono(12.5, .medium))
                .foregroundStyle(Palette.cyan)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.sm)
    }
}

// MARK: - 统一数据状态（加载 / 断网 / 过期 / 未知 / 空）
// 全站一种长相：图标 + 一句结论 + 可选重试。未知不冒充正常，过期明说保留旧数据。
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
        case .offline: return Palette.red
        case .stale, .unknown: return Palette.amber
        }
    }
}

struct DataStateView: View {
    let kind: DataStateKind
    let text: String
    var retry: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: Space.sm) {
            if kind == .loading {
                ProgressView().controlSize(.small).tint(Palette.dim)
            } else {
                Image(systemName: kind.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(kind.color)
            }
            Text(text)
                .font(Typo.ui(13))
                .foregroundStyle(Palette.text.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.sm)
            if let retry {
                Button(action: retry) {
                    Text("重试")
                        .font(Typo.ui(13, .semibold))
                        .foregroundStyle(Palette.cyan)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(LuxuryButtonStyle())
            }
        }
        .padding(.vertical, Space.sm)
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
                .font(.system(size: 11))
            Text(displayText)
                .font(Typo.mono(12))
        }
        .foregroundStyle(isStale || (ts ?? 0) <= 0 ? Palette.amber : Palette.dim)
        .task(id: ts) {
            guard ts != nil else { return }
            refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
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
