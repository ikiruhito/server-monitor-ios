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
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .tint(Palette.blue)
                    .font(Typo.ui(12, .medium))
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
    }
}

/// 只读标记：写操作在二期开放。
struct ReadOnlyBadge: View {
    var text: String = "只读"

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "lock.fill").font(.system(size: 8, weight: .bold))
            Text(text).font(Typo.mono(9.5, .medium))
        }
        .foregroundStyle(Palette.dim)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Palette.stroke.opacity(0.5), in: Capsule())
    }
}

/// 二期功能占位：可见但禁用，并注明原因（I6 的要求）。
struct PhaseTwoNotice: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 12))
                .foregroundStyle(Palette.amber)
            VStack(alignment: .leading, spacing: 3) {
                Text("写操作二期开放")
                    .font(Typo.ui(12, .semibold))
                    .foregroundStyle(Palette.text)
                Text("新增/轮换 Key、启停渠道等写接口尚未提供。一期只读；二期要求：仅私有网络可用、独立管理 token、二次确认、15 分钟会话、全量审计。")
                    .font(Typo.ui(11))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.amber.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.amber.opacity(0.22), lineWidth: 0.8)
        )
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
                Text("到「设置」填入服务器地址与 ios 客户端 token。token 只保存在 Keychain，不会写入 UserDefaults。")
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
