import SwiftUI

// MARK: - 灵动岛（实时活动）

struct LiveActivitySection: View {
    @ObservedObject private var manager = LiveActivityManager.shared

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "灵动岛", symbol: "capsule.portrait")

                HStack(spacing: 8) {
                    Image(systemName: manager.isActive ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(manager.isActive ? Color.green : Color.secondary)
                    Text(manager.isActive ? "灵动岛进行中" : "灵动岛未开启")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                }

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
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
                    actionButton(title: "结束灵动岛", symbol: "stop.circle", role: .destructive) {
                        await LiveActivityManager.shared.endAll()
                    }
                }

                if let lastError = manager.lastError, !lastError.isEmpty {
                    Label(lastError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("本地启动更新，App 关闭后倒计时由系统走字，状态不会自动刷新。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
        .buttonStyle(.bordered)
    }
}
