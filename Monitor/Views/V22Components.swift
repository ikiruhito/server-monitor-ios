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
            LazyVStack(alignment: .leading, spacing: Space.groupGap) {
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .padding(.horizontal, Space.pageMargin)
            .padding(.top, Space.xs)
            .padding(.bottom, 104)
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
            .font(Typo.auxText.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, Space.xs)
            .padding(.vertical, Space.xxs)
            .background(color.opacity(0.10), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.24), lineWidth: 1))
    }
}

struct V22WriteError: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(Typo.ui(12, .semibold))
                .foregroundStyle(Palette.danger)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Space.sm)
        .background(Palette.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct V22Empty: View {
    let symbol: String
    let title: String
    var detail: String? = nil

    var body: some View {
        ATCard {
            ATEmptyState(
                symbol: symbol,
                message: detail.map { "\(title)：\($0)" } ?? title,
                actionTitle: nil,
                action: nil
            )
        }
    }
}
