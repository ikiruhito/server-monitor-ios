import SwiftUI

/// 二级页统一骨架（不嵌套 NavigationStack）。
struct V22Page<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var content: Content

    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Typo.mono(10))
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 92)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background { Palette.bg.ignoresSafeArea() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Palette.bg, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

struct V22ReadonlyBadge: View {
    var text: String = "只读"
    var color: Color = Palette.dim

    var body: some View {
        Text(text)
            .font(Typo.mono(8.5, .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.10), in: Capsule())
    }
}

struct V22WriteError: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Palette.amber)
            Text(text)
                .font(Typo.ui(11.5))
                .foregroundStyle(Palette.text.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(Palette.amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct V22Empty: View {
    let symbol: String
    let title: String
    var detail: String? = nil

    var body: some View {
        GlassPanel {
            EmptyStateView(symbol: symbol, title: title, detail: detail)
        }
    }
}
