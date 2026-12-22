import SwiftUI

struct ServerControlCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var expanded = false
    @State private var showConfirm = false
    @State private var confirmText = ""
    @State private var isRebooting = false
    @State private var isSubmitting = false
    @State private var rebootStartedAt: Date?
    @State private var rebootBaselineTs: Int64?
    @State private var sawOffline = false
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
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                Text(reconnectText)
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(Palette.amber)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else {
                        Text("整台服务器重启：5 秒后执行。app 会显示重启中并自动重连；未确认成功前不会显示已恢复。")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            confirmText = ""
                            showConfirm = true
                        } label: {
                            Label(isSubmitting ? "提交中…" : "重启服务器", systemImage: "power")
                                .font(Typo.ui(12, .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.red)
                        .disabled(isSubmitting)
                    }

                    if let note { Text(note).font(Typo.mono(9)).foregroundStyle(Palette.dim) }
                    if let errorText { V22WriteError(text: errorText) }
                }
            }
        }
        .sheet(isPresented: $showConfirm, onDismiss: { confirmText = "" }) {
            RebootConfirmationSheet(confirmText: $confirmText) {
                let typed = confirmText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard typed == rebootConfirmPhrase else { return }
                showConfirm = false
                Task { await reboot(confirmText: typed) }
            } onCancel: {
                showConfirm = false
            }
        }
        .task(id: isRebooting) {
            guard isRebooting else { return }
            while !Task.isCancelled && isRebooting {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                await store.refreshAll(force: true)
                if store.summary.error != nil { sawOffline = true }
                let freshTs = store.summary.value?.generatedTs ?? 0
                let gotFreshSummary = store.summary.error == nil && store.summary.value != nil &&
                    (rebootBaselineTs == nil || freshTs > (rebootBaselineTs ?? 0))
                let elapsed = Date().timeIntervalSince(rebootStartedAt ?? Date())
                if gotFreshSummary, (sawOffline || elapsed > 60), elapsed > 12 {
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

    private func reboot(confirmText typed: String) async {
        guard !isSubmitting, !isRebooting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        errorText = nil
        note = nil
        let confirmation = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard confirmation == rebootConfirmPhrase else {
            errorText = "请输入“重启”后再继续。"
            return
        }
        do {
            let result = try await store.rebootServer(confirmText: confirmation)
            if result.simulated == true || result.rebooted == false || result.rebootEnabled == false {
                isRebooting = false
                note = result.rebootEnabled == false ? "后端未启用重启，未执行重启。" : (result.note ?? "未执行重启")
                await store.refreshAll(force: true)
                return
            }
            rebootBaselineTs = store.summary.value?.generatedTs
            rebootStartedAt = Date()
            sawOffline = false
            isRebooting = true
            note = "已提交重启；等待服务恢复。"
        } catch {
            errorText = AppStore.apiError(error).message
        }
    }
}

private let rebootConfirmPhrase = "重启"

private struct RebootConfirmationSheet: View {
    @Binding var confirmText: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private var confirmed: Bool {
        confirmText.trimmingCharacters(in: .whitespacesAndNewlines) == rebootConfirmPhrase
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                GlassPanel(tint: Palette.red) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("重启整台服务器？")
                            .font(Typo.ui(18, .semibold))
                            .foregroundStyle(Palette.text)
                        Text("所有服务会短暂中断，5 秒后执行。该动作会写入审计。")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("手动输入“重启”确认")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.amber)
                            TextField(rebootConfirmPhrase, text: $confirmText)
                                .font(Typo.mono(11))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(8)
                                .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                Spacer(minLength: 0)

                Button {
                    onConfirm()
                } label: {
                    HStack(spacing: 7) {
                        Text("确认并重启")
                            .font(Typo.ui(13, .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Palette.red, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(Palette.bg)
                }
                .disabled(!confirmed)

                Button("取消") { onCancel() }
                    .font(Typo.ui(12, .medium))
                    .foregroundStyle(Palette.dim)
                    .frame(maxWidth: .infinity)
            }
            .padding(16)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("二次确认")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { onCancel() }.foregroundStyle(Palette.cyan)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
