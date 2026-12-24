import SwiftUI

// MARK: - 灵动岛（实时活动）

struct LiveActivitySection: View {
    @ObservedObject private var manager = LiveActivityManager.shared

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "灵动岛", symbol: "capsule.portrait")

                HStack(spacing: Space.sm) {
                    ATStatusDot(color: manager.isActive ? Palette.ok : Palette.inactive, text: manager.isActive ? "灵动岛进行中" : "灵动岛未开启")
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

                VStack(spacing: Space.sm) {
                    HStack(spacing: Space.sm) {
                        actionButton(title: "学习计时 25 分钟", symbol: "book.fill") {
                            await LiveActivityManager.shared.startStudy(minutes: 25)
                        }
                        actionButton(title: "学习计时 45 分钟", symbol: "book.fill") {
                            await LiveActivityManager.shared.startStudy(minutes: 45)
                        }
                    }
                    actionButton(title: "计划进行中（正计时）", symbol: "checklist") {
                        await LiveActivityManager.shared.startPlan(title: "计划进行中", subtitle: "正计时中")
                    }
                    actionButton(title: "服务器状态上岛", symbol: "server.rack") {
                        await LiveActivityManager.shared.startServerStatus(statusText: "状态以 App 内为准")
                    }
                    Divider().overlay(Palette.stroke.opacity(0.6))
                    actionButton(title: "结束灵动岛", symbol: "stop.circle", role: .destructive) {
                        await LiveActivityManager.shared.endAll()
                    }
                }

                if let lastError = manager.lastError, !lastError.isEmpty {
                    ResultBanner(symbol: "exclamationmark.triangle.fill", color: Palette.danger, title: "灵动岛操作未完成", detail: lastError)
                }

            }
        }
    }

    @ViewBuilder
    private func actionButton(title: String,
                              symbol: String,
                              role: ButtonRole? = nil,
                              action: @escaping () async -> Void) -> some View {
        Button(role: role) {
            Task { await action() }
        } label: {
            Label(title, systemImage: symbol)
                .font(Typo.ui(14, .semibold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .padding(.horizontal, Space.sm)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background((role == .destructive ? Palette.danger : Palette.accent).opacity(role == .destructive ? 0.08 : 0.14), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .foregroundStyle(role == .destructive ? Palette.danger : Palette.accent)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
