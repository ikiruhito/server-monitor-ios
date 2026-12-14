import SwiftUI

struct ServerControlCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var expanded = false
    @State private var showConfirm = false
    @State private var isRebooting = false
    @State private var rebootStartedAt: Date?
    @State private var rebootBaselineTs: Int64?
    @State private var note: String?
    @State private var errorText: String?

    var body: some View {
        GlassPanel(tint: isRebooting ? Palette.amber : nil) {
            VStack(alignment: .leading, spacing: 9) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "server.rack")
                            .foregroundStyle(isRebooting ? Palette.amber : Palette.dim)
                        Text("服务器操作")
                            .font(Typo.ui(12.5, .semibold))
                            .foregroundStyle(Palette.text)
                        Spacer()
                        if isRebooting {
                            Text("重启中")
                                .font(Typo.mono(9.5, .medium))
                                .foregroundStyle(Palette.amber)
                        }
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.dim)
                    }
                }
                .buttonStyle(.plain)

                if expanded {
                    Divider().overlay(Palette.stroke)
                    if isRebooting {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.small).tint(Palette.amber)
                            Text(reconnectText)
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.amber)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text("整台服务器重启：5 秒后执行。app 会显示重启中并自动重连；未确认成功前不会显示已恢复。")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            showConfirm = true
                        } label: {
                            Label("重启服务器", systemImage: "power")
                                .font(Typo.ui(12, .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.red)
                    }

                    if let note { Text(note).font(Typo.mono(9)).foregroundStyle(Palette.dim) }
                    if let errorText { V22WriteError(text: errorText) }
                }
            }
        }
        .alert("重启整台服务器？", isPresented: $showConfirm) {
            Button("取消", role: .cancel) {}
            Button("继续并 Face ID", role: .destructive) { Task { await reboot() } }
        } message: {
            Text("所有服务会短暂中断。该动作需要 Face ID，并写入审计；请确认你确实要重启服务器。")
        }
        .task(id: isRebooting) {
            guard isRebooting else { return }
            while !Task.isCancelled && isRebooting {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                await store.refreshAll(force: true)
                let freshTs = store.summary.value?.generatedTs ?? 0
                let gotFreshSummary = store.summary.value != nil &&
                    (rebootBaselineTs == nil || freshTs > (rebootBaselineTs ?? 0))
                if gotFreshSummary, Date().timeIntervalSince(rebootStartedAt ?? Date()) > 12 {
                    isRebooting = false
                    note = "已重新连上服务器；收到重启后的新摘要。"
                    break
                }
            }
        }
    }

    private var reconnectText: String {
        let elapsed = Int(Date().timeIntervalSince(rebootStartedAt ?? Date()))
        return "重启中，等待服务器回来并自动重连（\(elapsed)s）…"
    }

    private func reboot() async {
        errorText = nil
        do {
            let result = try await store.rebootServer()
            if result.simulated == true || result.rebooted == false {
                isRebooting = false
                note = result.note ?? "演练模式：后端未真重启，状态机已走完。"
                await store.refreshAll(force: true)
                return
            }
            rebootBaselineTs = store.summary.value?.generatedTs
            rebootStartedAt = Date()
            isRebooting = true
            note = result.rebootEnabled == false ? "后端声明重启未启用；仍等待真实状态确认。" : "已提交重启；等待服务恢复。"
        } catch {
            errorText = AppStore.apiError(error).message
        }
    }
}
