import SwiftUI

struct ServerControlCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.superAppTabActive) private var tabActive
    @SceneStorage("perf3.server.expanded") private var expanded = false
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
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: Space.xs) {
                        Image(systemName: "server.rack")
                            .foregroundStyle(isRebooting ? Palette.warn : Palette.dim)
                            .accessibilityHidden(true)
                        Text("服务器操作")
                            .font(Typo.moduleTitle)
                            .foregroundStyle(Palette.text)
                        Spacer()
                        if isRebooting {
                            ATStatusDot(color: Palette.warn, text: sawOffline ? "重启中" : "等待确认")
                        }
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .accessibilityHidden(true)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.dim)
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityLabel("服务器操作")
                .accessibilityHint(expanded ? "收起服务器操作" : "展开服务器操作")
                .accessibilityValue(isRebooting ? (sawOffline ? "重启中，" : "已提交，等待确认，") + (expanded ? "已展开" : "已收起") : (expanded ? "已展开" : "已收起"))

                if expanded {
                    Divider().overlay(Palette.stroke)
                    if isRebooting {
                        ATLoadingRow(text: sawOffline ? (tabActive ? reconnectText : "重启中…") : "已提交，等待确认执行…")
                    } else {
                        Button {
                            confirmText = ""
                            showConfirm = true
                        } label: {
                            Label(isSubmitting ? "提交中…" : "重启服务器", systemImage: "power")
                                .font(Typo.ui(13, .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, Space.xs)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.danger)
                        .disabled(isSubmitting)
                        .accessibilityHint("打开重启确认弹窗")
                    }

                    if let note {
                        Text(note)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let errorText {
                        V22WriteError(text: errorText)
                    }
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
        .task(id: isRebooting && tabActive) {
            guard isRebooting && tabActive else { return }
            while !Task.isCancelled && isRebooting && tabActive {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                await store.refreshAll(force: true)
                if store.summary.error != nil { sawOffline = true }
                let gotFreshSummary: Bool
                if store.summary.error == nil,
                   let baseline = rebootBaselineTs,
                   let freshTs = store.summary.value?.generatedTs,
                   freshTs > baseline {
                    gotFreshSummary = true
                } else {
                    gotFreshSummary = false
                }
                guard let startedAt = rebootStartedAt else {
                    isRebooting = false
                    note = "重启结果未知：尚未确认执行及恢复结果，请手动刷新核实服务器状态。"
                    break
                }
                let elapsed = Date().timeIntervalSince(startedAt)
                if gotFreshSummary && (sawOffline || elapsed > 12) {
                    isRebooting = false
                    if sawOffline {
                        note = "已重新连上服务器；收到重启后的新摘要。"
                    } else {
                        note = "重启结果未知：已收到新摘要，但未确认服务器曾重启，请手动刷新核实服务器状态。"
                    }
                    break
                }
                if elapsed > 300 {
                    isRebooting = false
                    note = "重启结果未知：尚未确认执行及恢复结果，请手动刷新核实服务器状态。"
                    break
                }
            }
        }
    }

    private var reconnectText: String {
        guard let startedAt = rebootStartedAt else { return "重启中…" }
        let elapsed = Int(Date().timeIntervalSince(startedAt))
        return "重启中（\(elapsed)s）…"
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
                if result.rebootEnabled == false {
                    note = "服务器未开启重启功能，未执行。"
                } else {
                    let rawNote = result.note ?? ""
                    let trimmedNote = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)
                    note = trimmedNote.isEmpty ? "未执行重启" : rawNote
                }
                await store.refreshAll(force: true)
                return
            }
            guard result.rebooted == true else {
                isRebooting = false
                note = "重启结果未知：服务器未确认是否执行，请手动刷新核实服务器状态。"
                await store.refreshAll(force: true)
                return
            }
            if let baseline = store.summary.value?.generatedTs, baseline > 0 {
                rebootBaselineTs = baseline
            } else {
                rebootBaselineTs = nil
            }
            rebootStartedAt = Date()
            sawOffline = false
            isRebooting = true
            note = nil
        } catch {
            let message = AppStore.apiError(error).message
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = trimmed.isEmpty ? "稍后重试" : message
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
            ScrollView {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("重启整台服务器？")
                            .font(Typo.moduleTitle)
                            .foregroundStyle(Palette.text)
                        Text("所有服务会短暂中断，5 秒后执行。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("手动输入“重启”确认")
                                .font(Typo.bodyText)
                                .foregroundStyle(Palette.text)
                            LuxuryTextField(rebootConfirmPhrase, text: $confirmText, icon: "exclamationmark.triangle")
                                .accessibilityLabel("确认文字，请输入重启")
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                }

                Spacer(minLength: 0)

                Button {
                    onConfirm()
                } label: {
                    HStack(spacing: Space.xs) {
                        Text("确认并重启")
                            .font(Typo.ui(15, .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.sm)
                    .frame(minHeight: 44)
                }
                .buttonStyle(LuxuryButtonStyle())
                .tint(Palette.danger)
                .disabled(!confirmed)
                .accessibilityHint(confirmed ? "确认后立即重启服务器" : "请输入指定确认文字后才能重启")

                Button("取消") { onCancel() }
                    .buttonStyle(.plain)
                    .font(Typo.ui(14, .medium))
                    .foregroundStyle(Palette.dim)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .padding(Space.pageMargin)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("二次确认")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
