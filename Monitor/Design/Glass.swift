import SwiftUI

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
                content.glassEffect(
                    Glass.regular.tint(tint.opacity(0.16)),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
            } else {
                content.glassEffect(
                    .regular,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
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
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(
                Palette.panel.opacity(0.62),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark ? [Color.white.opacity(0.10), Color.white.opacity(0.02)] : [Palette.stroke.opacity(0.9), Palette.stroke.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.08), radius: 14, x: 0, y: 8)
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
        NavigationStack {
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
}
