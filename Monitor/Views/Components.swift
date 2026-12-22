import SwiftUI

// MARK: - 小组件

/// 区块标题：等宽小字 + 可选右侧状态。
struct SectionHeader: View {
    let title: String
    var trailing: String? = nil
    var trailingColor: Color = Palette.dim
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.dim)
            }
            Text(title)
                .font(Typo.mono(11, .semibold))
                .tracking(1.4)
                .foregroundStyle(Palette.dim)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(Typo.mono(11))
                    .foregroundStyle(trailingColor)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 2)
    }
}

/// 状态点 + 文案。
struct StatusDot: View {
    let status: String?
    var size: CGFloat = 9
    var pulse: Bool = false

    @State private var animate = false

    var body: some View {
        Circle()
            .fill(StatusPalette.color(for: status))
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .stroke(StatusPalette.color(for: status).opacity(0.45), lineWidth: 1)
                    .scaleEffect(animate && pulse ? 2.4 : 1)
                    .opacity(animate && pulse ? 0 : 1)
            )
            .shadow(color: StatusPalette.color(for: status).opacity(0.8), radius: 4)
            .onAppear {
                guard pulse else { return }
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                    animate = true
                }
            }
            .onDisappear { withAnimation(nil) { animate = false } }
            .onChange(of: pulse) { _, newValue in
                if newValue {
                    withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                        animate = true
                    }
                } else {
                    withAnimation(nil) { animate = false }
                }
            }
    }
}

/// 通用状态徽章。
struct StatusPill: View {
    let raw: String?
    var text: String? = nil
    var compact: Bool = false

    var body: some View {
        let color = StatusPalette.color(for: raw)
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text ?? StatusPalette.label(for: raw))
                .font(Typo.mono(compact ? 10 : 11, .medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 2 : 3)
        .background(color.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.25), lineWidth: 0.8))
    }
}

/// 键值行。
struct MetricRow: View {
    let label: String
    let value: String
    var valueColor: Color = Palette.text
    var mono: Bool = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(Typo.ui(12.5))
                .foregroundStyle(Palette.dim)
            Spacer(minLength: 8)
            Text(value)
                .font(mono ? Typo.mono(12.5, .medium) : Typo.ui(12.5, .medium))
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
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.85), color],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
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
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(Typo.mono(10.5))
                .tracking(1.1)
                .foregroundStyle(Palette.dim)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(Typo.mono(21, .semibold))
                    .foregroundStyle(color)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if let unit {
                    Text(unit)
                        .font(Typo.mono(10.5))
                        .foregroundStyle(Palette.dim)
                }
            }
            if let fraction {
                MeterBar(fraction: fraction, color: meterColor, height: 4, showTicks: false)
                    .padding(.top, 1)
            }
            if let caption {
                Text(caption)
                    .font(Typo.mono(10))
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
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Palette.dim)
            Text(title)
                .font(Typo.ui(14, .medium))
                .foregroundStyle(Palette.text)
            if let detail {
                Text(detail)
                    .font(Typo.ui(12))
                    .foregroundStyle(Palette.dim)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(Typo.ui(12, .medium))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .tint(Palette.blue)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 16)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: error.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.red)
                Text(error.message)
                    .font(Typo.ui(13, .semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !compact {
                Text(error.hint)
                    .font(Typo.ui(12))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let retry {
                Button {
                    retry()
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                        .font(Typo.ui(12, .medium))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .tint(Palette.blue)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 加载骨架。
struct LoadingRow: View {
    var text: String = "读取中…"
    @State private var dim = false

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).tint(Palette.dim)
            Text(text)
                .font(Typo.mono(11.5))
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(dim ? 0.45 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                dim = true
            }
        }
        .onDisappear { withAnimation(nil) { dim = false } }
    }
}

/// 配置缺失提示（未填服务器/ token）。
struct NotConfiguredView: View {
    var body: some View {
        GlassPanel(tint: Palette.amber) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .foregroundStyle(Palette.amber)
                    Text("尚未连接服务器")
                        .font(Typo.ui(14, .semibold))
                        .foregroundStyle(Palette.text)
                }
                Text("到「设置」填入服务器地址与 Token。")
                    .font(Typo.ui(12))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ServerConfig.defaultBaseURL)
                    .font(Typo.mono(11))
                    .foregroundStyle(Palette.cyan)
                    .textSelection(.enabled)
            }
        }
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
        HStack(spacing: 8) {
            if kind == .loading {
                ProgressView().controlSize(.small).tint(Palette.dim)
            } else {
                Image(systemName: kind.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(kind.color)
            }
            Text(text)
                .font(Typo.ui(12))
                .foregroundStyle(Palette.text.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let retry {
                Button(action: retry) {
                    Text("重试")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.cyan)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// 更新时间一行：重要数值旁统一带「更新 HH:mm:ss · x分钟前」，过期变琥珀。
struct UpdatedStamp: View {
    let ts: Int64?
    var staleAfter: Int64 = 300
    @State private var now = Date()
    private var isStale: Bool {
        guard let ts, ts > 0 else { return false }
        return Int64(now.timeIntervalSince1970) - ts > staleAfter
    }
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isStale ? "clock.badge.exclamationmark" : "clock")
                .font(.system(size: 9))
            Text((ts ?? 0) <= 0 ? "更新时间未知" : "更新 \(Fmt.clock(ts)) · \(Fmt.ago(ts))\(isStale ? " · 已过期" : "")")
                .font(Typo.mono(9.5))
        }
        .foregroundStyle(isStale || (ts ?? 0) <= 0 ? Palette.amber : Palette.dim)
        .task(id: ts) {
            guard ts != nil else { return }
            now = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = Date()
            }
        }
    }
}
