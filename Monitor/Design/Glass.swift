import SwiftUI
import UIKit

/// 卡片材质。
///
/// - iOS 26+（编译器 6.2+，即 Xcode 26 SDK）：使用系统 Liquid Glass `glassEffect`。
/// - 更低版本 / 更老 SDK：退化为 ultraThinMaterial + 细描边，视觉一致但无液态折射。
///
/// 用 `#if compiler(>=6.2)` 而不是只看 `#available`，是为了让工程在
/// 没有 iOS 26 SDK 的 Xcode（例如 GitHub macos-latest 上的 Xcode 16）也能编译。
/// 轻量 Liquid Glass 背景：单层系统材质 + 极淡 tint + 顶部高光描边。
/// 不使用 shadow、多层 blur 或持续动画，深色与浅色模式均由系统材质自适应。
struct LiquidGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = Radius.lg
    var tint: Color? = nil

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    var body: some View {
        shape
            .fill(.thinMaterial)
            .overlay {
                if let tint {
                    shape.fill(tint.opacity(0.06))
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.08), Color.white.opacity(0.03)]
                            : [Color.white.opacity(0.42), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            .overlay {
                shape.strokeBorder(tint?.opacity(0.12) ?? Palette.stroke.opacity(0.7), lineWidth: 0.5)
            }
            .allowsHitTesting(false)
    }
}

struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = Radius.md
    var tint: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(LiquidGlassBackground(cornerRadius: cornerRadius, tint: tint))
    }
}

/// 带内边距的玻璃面板，页面里所有区块的外壳。
struct GlassPanel<Content: View>: View {
    var cornerRadius: CGFloat = Radius.md
    var tint: Color? = nil
    var padding: CGFloat = Space.md
    var content: Content

    init(
        cornerRadius: CGFloat = Radius.md,
        tint: Color? = nil,
        padding: CGFloat = Space.md,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(GlassSurface(cornerRadius: cornerRadius, tint: tint))
    }
}

/// 华丽玻璃底：iOS 26+ 使用 Liquid Glass，低版本退化为多层材质 + 渐变描边。
private struct LuxuryGlassBackground: View {
    var cornerRadius: CGFloat
    var tint: Color?

    var body: some View {
        LiquidGlassBackground(cornerRadius: cornerRadius, tint: tint)
    }
}

/// 细腻渐变描边：聚焦时切换主渐变，平时保持低对比高光。
private struct LuxuryGradientStroke: View {
    var cornerRadius: CGFloat
    var active: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(active ? Palette.accent : Palette.fieldBorder, lineWidth: 1)
    }
}

/// 玻璃输入框：聚焦时主渐变描边 + 辉光 + 轻微放大。
struct LuxuryTextField: View {
    private let placeholder: String
    @Binding private var text: String
    private let icon: String?
    private let keyboard: UIKeyboardType
    @FocusState private var isFocused: Bool

    init(_ placeholder: String, text: Binding<String>, icon: String? = nil, keyboard: UIKeyboardType = .default) {
        self.placeholder = placeholder
        self._text = text
        self.icon = icon
        self.keyboard = keyboard
    }

    var body: some View {
        HStack(spacing: Space.sm) {
            if let icon {
                Image(systemName: icon)
                    .font(Typo.ui(15, .semibold))
                    .foregroundStyle(isFocused ? Palette.accent : Palette.dim)
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }

            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.dim.opacity(0.85))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                TextField("", text: $text)
                    .accessibilityLabel(placeholder)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .keyboardType(keyboard)
                    .focused($isFocused)
                    .tint(Palette.accent)
            }

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(Typo.ui(16, .semibold))
                        .foregroundStyle(Palette.dim.opacity(0.75))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除输入内容")
            }
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: 52)
        .background(
            LuxuryGlassBackground(cornerRadius: Radius.lg, tint: isFocused ? Palette.accent : nil)
        )
        .overlay(
            LuxuryGradientStroke(cornerRadius: Radius.lg, active: isFocused)
                .allowsHitTesting(false)
        )
    }
}

/// 玻璃多行输入：空时显示占位符，聚焦时描边与辉光联动。
struct LuxuryTextEditor: View {
    private let placeholder: String
    @Binding private var text: String
    private let minHeight: CGFloat
    @FocusState private var isFocused: Bool

    init(_ placeholder: String, text: Binding<String>, minHeight: CGFloat = 88) {
        self.placeholder = placeholder
        self._text = text
        self.minHeight = minHeight
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.dim.opacity(0.85))
                    .padding(.top, Space.xs)
                    .padding(.leading, Space.xxs)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            TextEditor(text: $text)
                .accessibilityLabel(placeholder)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .focused($isFocused)
                .tint(Palette.accent)
                .frame(minHeight: minHeight)
        }
        .padding(Space.sm)
        .background(
            LuxuryGlassBackground(cornerRadius: Radius.lg, tint: isFocused ? Palette.accent : nil)
        )
        .overlay(
            LuxuryGradientStroke(cornerRadius: Radius.lg, active: isFocused)
                .allowsHitTesting(false)
        )
    }
}

/// 主操作按钮样式：主渐变 + 辉光 + 按下回弹。
struct LuxuryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typo.ui(16, .semibold))
            .foregroundStyle(Palette.onCyan)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(minWidth: 44, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .fill(Palette.accent)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(Palette.panel.opacity(0.35), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.86 : 1)
    }
}

private struct LuxuryCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .modifier(GlassSurface(cornerRadius: cornerRadius, tint: tint))
    }
}

private struct AppearAnimationModifier: ViewModifier {
    var delay: Double

    func body(content: Content) -> some View {
        content
    }
}

/// 页面骨架：NavigationStack + 滚动 + 下拉刷新 + 深色背景。
struct ScreenScaffold<Content: View>: View {
    let title: String
    var onRefresh: (() async -> Void)? = nil
    var content: Content

    init(
        title: String,
        onRefresh: (() async -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.onRefresh = onRefresh
        self.content = content()
    }

    /// 抽成方法：refreshable 的闭包是 @Sendable，经 MainActor 方法转一手，
    /// 避免在 @Sendable 上下文里直接读 self 的非 Sendable 属性。
    private func refreshAction() async {
        guard let onRefresh else { return }
        await onRefresh()
    }

    var body: some View {
        ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.groupGap) {
                    content
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.top, Space.sm)
                .padding(.bottom, 104)  // 悬浮栏顶距屏幕底 86pt，预留末尾内容完整可见间距
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .background { Palette.bg.ignoresSafeArea() }
            .refreshable {
                await refreshAction()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

// MARK: - Phase 3 入场动画

/// 卡片入场：错峰淡入 + 轻微上浮，spring 收尾。
/// Reduce Motion 时只做短淡入，不位移、不错峰。
/// 只播放一次（onAppear 触发）；index 越大延迟越久，克制在 0.05s 步进、上限 0.4s。
struct GlassEntranceModifier: ViewModifier {
    var index: Int = 0

    func body(content: Content) -> some View {
        content
    }
}

extension View {
    /// 轻量液态玻璃卡面：单层材质、极淡染色与连续圆角高光描边。
    func liquidGlass(cornerRadius: CGFloat = Radius.lg, tint: Color? = nil) -> some View {
        background(LiquidGlassBackground(cornerRadius: cornerRadius, tint: tint))
    }

    /// 错峰入场：`.glassEntrance(index: 2)`。同屏卡片按 0、1、2… 编号即可。
    func glassEntrance(index: Int = 0) -> some View {
        modifier(GlassEntranceModifier(index: index))
    }

    /// 华丽卡片外壳：玻璃材质 + 渐变描边 + 柔和辉光。
    func luxuryCard(cornerRadius: CGFloat = Radius.xl, tint: Color? = nil) -> some View {
        modifier(LuxuryCardModifier(cornerRadius: cornerRadius, tint: tint))
    }

    /// 一级层级：无卡片大标题/重点数字，不加背景。
    func cardTier1() -> some View {
        self
    }

    /// 二级层级：现有卡片（功能模块）。
    func cardTier2(cornerRadius: CGFloat = Radius.xl, tint: Color? = nil) -> some View {
        luxuryCard(cornerRadius: cornerRadius, tint: tint)
    }

    /// 三级层级：无背景分组（列表/详细数据），只留间距与分隔线。
    func groupTier3() -> some View {
        self
            .padding(.vertical, Space.itemGap)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Palette.stroke)
                    .frame(height: 1)
            }
    }

    /// 入场动画：淡入 + 轻微上浮，spring 收尾。
    func appearAnimation(delay: Double = 0) -> some View {
        modifier(AppearAnimationModifier(delay: delay))
    }
}

// MARK: - 数字滚动

/// 数字滚动文本：值变化时用 numericText 逐位滚动，首次出现从 0 滚到目标。
/// value 为 nil 时显示「—」，绝不把未知滚动成 0。Reduce Motion 时直接落终值。
struct RollingNumber: View {
    var value: Double?
    var decimals: Int = 0
    var suffix: String = ""
    var font: Font = Typo.mono(20, .semibold)
    var color: Color = Palette.text

    var body: some View {
        Group {
            if let value, value.isFinite {
                Text(formatted(value))
                    .font(font)
                    .foregroundStyle(color)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Text("—")
                    .font(font)
                    .foregroundStyle(Palette.dim)
            }
        }
    }

    private func formatted(_ v: Double) -> String {
        String(format: "%.\(decimals)f", v) + suffix
    }
}
