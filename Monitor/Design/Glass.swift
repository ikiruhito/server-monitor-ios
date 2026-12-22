import SwiftUI
import UIKit

/// 卡片材质。
///
/// - iOS 26+（编译器 6.2+，即 Xcode 26 SDK）：使用系统 Liquid Glass `glassEffect`。
/// - 更低版本 / 更老 SDK：退化为 ultraThinMaterial + 细描边，视觉一致但无液态折射。
///
/// 用 `#if compiler(>=6.2)` 而不是只看 `#available`，是为了让工程在
/// 没有 iOS 26 SDK 的 Xcode（例如 GitHub macos-latest 上的 Xcode 16）也能编译。
struct GlassSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 18
    var tint: Color? = nil

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tint {
                content
                    .glassEffect(
                        Glass.regular.tint(tint.opacity(0.16)),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
                    .overlay(
                        LuxuryGradientStroke(cornerRadius: cornerRadius, active: false)
                            .allowsHitTesting(false)
                    )
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.08), radius: 18, x: 0, y: 10)
                    .shadow(color: Palette.cyan.opacity(colorScheme == .dark ? 0.08 : 0.05), radius: 16, x: 0, y: 0)
            } else {
                content
                    .glassEffect(
                        .regular,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
                    .overlay(
                        LuxuryGradientStroke(cornerRadius: cornerRadius, active: false)
                            .allowsHitTesting(false)
                    )
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.08), radius: 18, x: 0, y: 10)
                    .shadow(color: Palette.cyan.opacity(colorScheme == .dark ? 0.08 : 0.05), radius: 16, x: 0, y: 0)
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder
    private func fallback<C: View>(_ content: C) -> some View {
        content
            .background(
                tint?.opacity(0.16) ?? Color.clear,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .background(
                Palette.panel.opacity(colorScheme == .dark ? 0.58 : 0.72),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                LuxuryGradientStroke(cornerRadius: cornerRadius, active: false)
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.06), Color.clear, Color.white.opacity(0.02)]
                                : [Color.white.opacity(0.55), Color.clear, Palette.stroke.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.5
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.10), radius: 18, x: 0, y: 10)
            .shadow(color: Palette.cyan.opacity(colorScheme == .dark ? 0.08 : 0.05), radius: 14, x: 0, y: 0)
    }
}

/// 带内边距的玻璃面板，页面里所有区块的外壳。
struct GlassPanel<Content: View>: View {
    var cornerRadius: CGFloat = 18
    var tint: Color? = nil
    var padding: CGFloat = 14
    var content: Content

    init(
        cornerRadius: CGFloat = 18,
        tint: Color? = nil,
        padding: CGFloat = 14,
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let tint {
                Color.clear
                    .glassEffect(
                        Glass.regular.tint(tint.opacity(0.18)),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
            } else {
                Color.clear
                    .glassEffect(
                        .regular,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
            }
        } else {
            fallback
        }
        #else
        fallback
        #endif
    }

    private var fallback: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Palette.panel.opacity(colorScheme == .dark ? 0.52 : 0.68))
            if let tint {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.opacity(0.14))
            }
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.10), radius: 16, x: 0, y: 8)
        .shadow(color: Palette.cyan.opacity(colorScheme == .dark ? 0.07 : 0.04), radius: 12, x: 0, y: 0)
    }
}

/// 细腻渐变描边：聚焦时切换主渐变，平时保持低对比高光。
private struct LuxuryGradientStroke: View {
    var cornerRadius: CGFloat
    var active: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: active
                        ? [Palette.cyan.opacity(0.95), Palette.teal.opacity(0.85), Palette.cyan.opacity(0.55)]
                        : (colorScheme == .dark
                            ? [Color.white.opacity(0.18), Color.white.opacity(0.05), Color.white.opacity(0.02)]
                            : [Palette.stroke.opacity(0.95), Palette.stroke.opacity(0.45), Color.white.opacity(0.55)]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: active ? 1.5 : 1
            )
    }
}

/// 玻璃输入框：聚焦时主渐变描边 + 辉光 + 轻微放大。
struct LuxuryTextField: View {
    private let placeholder: String
    @Binding private var text: String
    private let icon: String?
    private let keyboard: UIKeyboardType
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ placeholder: String, text: Binding<String>, icon: String? = nil, keyboard: UIKeyboardType = .default) {
        self.placeholder = placeholder
        self._text = text
        self.icon = icon
        self.keyboard = keyboard
    }

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isFocused ? Palette.cyan : Palette.dim)
                    .frame(width: 18)
                    .shadow(color: isFocused ? Palette.cyan.opacity(0.55) : .clear, radius: 6, x: 0, y: 0)
                    .animation(.spring(response: 0.34, dampingFraction: 0.78), value: isFocused)
            }

            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Palette.dim.opacity(0.85))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }

                TextField("", text: $text)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .keyboardType(keyboard)
                    .focused($isFocused)
                    .tint(Palette.cyan)
            }

            if !text.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                        text = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.dim.opacity(0.75))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除")
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
        .background(
            LuxuryGlassBackground(cornerRadius: 16, tint: isFocused ? Palette.cyan : nil)
        )
        .overlay(
            LuxuryGradientStroke(cornerRadius: 16, active: isFocused)
                .allowsHitTesting(false)
        )
        .shadow(
            color: Palette.cyan.opacity(isFocused ? 0.34 : 0),
            radius: isFocused ? 16 : 0,
            x: 0,
            y: 0
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.32 : 0.10),
            radius: 14,
            x: 0,
            y: 8
        )
        .scaleEffect(isFocused && !reduceMotion ? 1.012 : 1)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: isFocused)
        .animation(.spring(response: 0.30, dampingFraction: 0.80), value: text.isEmpty)
    }
}

/// 玻璃多行输入：空时显示占位符，聚焦时描边与辉光联动。
struct LuxuryTextEditor: View {
    private let placeholder: String
    @Binding private var text: String
    private let minHeight: CGFloat
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ placeholder: String, text: Binding<String>, minHeight: CGFloat = 88) {
        self.placeholder = placeholder
        self._text = text
        self.minHeight = minHeight
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Palette.dim.opacity(0.85))
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }

            TextEditor(text: $text)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.text)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .focused($isFocused)
                .tint(Palette.cyan)
                .frame(minHeight: minHeight)
        }
        .padding(12)
        .background(
            LuxuryGlassBackground(cornerRadius: 16, tint: isFocused ? Palette.cyan : nil)
        )
        .overlay(
            LuxuryGradientStroke(cornerRadius: 16, active: isFocused)
                .allowsHitTesting(false)
        )
        .shadow(
            color: Palette.cyan.opacity(isFocused ? 0.30 : 0),
            radius: isFocused ? 16 : 0,
            x: 0,
            y: 0
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.32 : 0.10),
            radius: 14,
            x: 0,
            y: 8
        )
        .scaleEffect(isFocused && !reduceMotion ? 1.008 : 1)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: isFocused)
    }
}

/// 主操作按钮样式：主渐变 + 辉光 + 按下回弹。
struct LuxuryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(
                LinearGradient(
                    colors: [Palette.cyan, Palette.teal],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(
                color: Palette.cyan.opacity(configuration.isPressed ? 0.22 : 0.38),
                radius: configuration.isPressed ? 8 : 18,
                x: 0,
                y: configuration.isPressed ? 4 : 10
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12),
                radius: 10,
                x: 0,
                y: 6
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

private struct LuxuryCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .modifier(GlassSurface(cornerRadius: cornerRadius, tint: tint))
            .shadow(color: Palette.cyan.opacity(0.08), radius: 18, x: 0, y: 0)
    }
}

private struct AppearAnimationModifier: ViewModifier {
    var delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 12)
            .onAppear {
                guard !appeared else { return }
                if reduceMotion {
                    withAnimation(.easeOut(duration: 0.18)) { appeared = true }
                } else {
                    withAnimation(
                        .spring(response: 0.55, dampingFraction: 0.84).delay(max(0, delay))
                    ) { appeared = true }
                }
            }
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
                VStack(alignment: .leading, spacing: 14) {
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 92)  // 底部导航不遮挡末尾内容
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .background { Palette.bg.ignoresSafeArea() }
            .refreshable {
                await refreshAction()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 14)
            .onAppear {
                guard !appeared else { return }
                if reduceMotion {
                    withAnimation(.easeOut(duration: 0.2)) { appeared = true }
                } else {
                    let delay = min(Double(max(index, 0)) * 0.05, 0.4)
                    withAnimation(
                        .spring(response: 0.5, dampingFraction: 0.86).delay(delay)
                    ) { appeared = true }
                }
            }
    }
}

extension View {
    /// 错峰入场：`.glassEntrance(index: 2)`。同屏卡片按 0、1、2… 编号即可。
    func glassEntrance(index: Int = 0) -> some View {
        modifier(GlassEntranceModifier(index: index))
    }

    /// 华丽卡片外壳：玻璃材质 + 渐变描边 + 柔和辉光。
    func luxuryCard(cornerRadius: CGFloat = 20, tint: Color? = nil) -> some View {
        modifier(LuxuryCardModifier(cornerRadius: cornerRadius, tint: tint))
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    @State private var entered = false

    var body: some View {
        Group {
            if let value, value.isFinite {
                Text(formatted(shown))
                    .font(font)
                    .foregroundStyle(color)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .onAppear {
                        guard !entered else { shown = value; return }
                        entered = true
                        if reduceMotion {
                            shown = value
                        } else {
                            shown = 0
                            withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) {
                                shown = value
                            }
                        }
                    }
                    .onChange(of: value) { _, newValue in
                        if reduceMotion {
                            shown = newValue
                        } else {
                            withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) {
                                shown = newValue
                            }
                        }
                    }
                    .onChange(of: reduceMotion) { _, reduce in
                        if reduce { shown = value }
                    }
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
