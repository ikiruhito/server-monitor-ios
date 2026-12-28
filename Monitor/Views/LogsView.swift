import SwiftUI

private struct LogDetailCopyButton: View {
    let onCopy: () -> Void
    @State private var copied = false
    @State private var copyToken = 0

    var body: some View {
        Button {
            onCopy()
            copied = true
            copyToken += 1
        } label: {
            Label(copied ? "已复制" : "复制详情", systemImage: "doc.on.doc")
                .font(Typo.ui(12.5, .semibold))
                .foregroundStyle(Palette.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "已复制日志详情" : "复制日志详情")
        .accessibilityHint("将标题、详情和输出内容复制到剪贴板")
        .task(id: copyToken) {
            guard copied else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled {
                copied = false
            }
        }
    }
}
import UIKit

// MARK: - 日志筛选

enum LogFilter: String, CaseIterable, Identifiable {
    case all
    case anomaly
    case operation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .anomaly: return "异常"
        case .operation: return "操作"
        }
    }
}

// MARK: - 日志 / 告警时间线

struct LogsView: View {
    @EnvironmentObject private var store: AppStore
    @SceneStorage("perf3.logs.filter") private var filterRaw: String = LogFilter.all.rawValue

    private var filter: LogFilter { LogFilter(rawValue: filterRaw) ?? .all }

    private var allItems: [LogItem]? { store.logs.value?.items }

    private var items: [LogItem]? {
        guard let allItems = allItems else { return nil }
        let base: [LogItem]
        switch filter {
        case .all: base = allItems
        case .anomaly: base = allItems.filter { $0.isAnomaly }
        case .operation: base = allItems.filter { $0.isOperation || $0.isCompany || $0.isCleanup }
        }
        return base.sorted { lhs, rhs in
            if let l = lhs.ts, let r = rhs.ts { return l > r }
            if lhs.ts != nil { return true }
            if rhs.ts != nil { return false }
            return false
        }
    }

    private var errorMessage: String {
        let message = store.logs.error?.message.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return message.isEmpty ? "读取日志失败" : message
    }

    var body: some View {
        ScreenScaffold(title: "日志") {
            await store.loadLogs()
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                Picker("筛选", selection: $filterRaw) {
                    ForEach(LogFilter.allCases) { f in
                        Text(f.title).tag(f.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel("日志筛选")

                ATCard {
                    let visible = items
                    if store.logs.error != nil, store.logs.value != nil {
                        Text("刷新失败，下面还是上一次的数据：\(errorMessage)")
                            .font(Typo.auxText)
                            .monospacedDigit()
                            .foregroundStyle(Palette.warn)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if store.logs.error != nil, store.logs.value == nil {
                        ATEmptyState(
                            symbol: "exclamationmark.triangle",
                            message: errorMessage,
                            actionTitle: "重试",
                            action: { Task { await store.loadLogs() } }
                        )
                    } else if store.logs.value == nil {
                        if store.logs.isLoading || !store.logs.hasLoadedOnce {
                            ATLoadingRow(text: "读取时间线…")
                        } else {
                            ATEmptyState(
                                symbol: "text.line.last.and.arrowtriangle.forward",
                                message: "日志数据未知",
                                actionTitle: "重试",
                                action: { Task { await store.loadLogs() } }
                            )
                        }
                    } else if allItems?.isEmpty == true {
                        if store.logs.isLoading || (!store.logs.hasLoadedOnce && store.logs.error == nil) {
                            ATLoadingRow(text: "读取时间线…")
                        } else if store.logs.error == nil {
                            ATEmptyState(
                                symbol: "text.line.last.and.arrowtriangle.forward",
                                message: "暂无日志",
                                actionTitle: nil,
                                action: nil
                            )
                        }
                    } else if visible?.isEmpty == true {
                        ATEmptyState(
                            symbol: "line.3.horizontal.decrease",
                            message: "当前筛选下暂无记录",
                            actionTitle: nil,
                            action: nil
                        )
                    } else if let visible = visible {
                        TimelineList(items: visible)
                    } else {
                        ATEmptyState(
                            symbol: "text.line.last.and.arrowtriangle.forward",
                            message: "日志数据未知",
                            actionTitle: "重试",
                            action: { Task { await store.loadLogs() } }
                        )
                    }
                }
            }
        }
        .onAppear { store.markLogsRead() }
        .onChange(of: store.logs.value?.items.map(\.id)) { _, _ in
            guard store.logs.value != nil else { return }
            store.markLogsRead()
        }
    }
}

// MARK: - 时间线

struct TimelineList: View {
    let items: [LogItem]

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { entry in
                TimelineEntry(item: entry.element, isLast: entry.offset == items.count - 1)
            }
        }
    }
}

struct TimelineEntry: View {
    let item: LogItem
    let isLast: Bool
    @State private var expanded = false

    private var accent: Color {
        if item.isRecovered { return Palette.ok }
        if item.isCleanup { return Palette.warn }
        if item.isAlert { return StatusPalette.color(for: item.severity) }
        return Palette.accent
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(Palette.bgRaised)
                        .frame(width: 20, height: 20)
                    Circle()
                        .strokeBorder(accent.opacity(0.4), lineWidth: 1)
                        .frame(width: 20, height: 20)
                    Image(systemName: item.symbol)
                        .font(Typo.ui(9, .semibold))
                        .foregroundStyle(accent)
                }
                if !isLast {
                    Rectangle()
                        .fill(Palette.stroke.opacity(0.7))
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 20)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.xs) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
                } label: {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(item.humanTitle)
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.text)
                            .multilineTextAlignment(.leading)
                            .lineLimit(expanded ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: Space.xs) {
                            Text(Fmt.dayTime(item.ts))
                            Text("·")
                            Text(item.whoLabel)
                            if item.isRecovered {
                                Text("·")
                                Text("已恢复")
                                    .foregroundStyle(Palette.ok)
                            } else if item.isCleanup {
                                Text("·")
                                Text("清理")
                                    .foregroundStyle(Palette.warn)
                            }
                            if item.isAnomaly && !item.isRecovered {
                                Text("·")
                                Text("异常")
                                    .foregroundStyle(Palette.danger)
                            }
                            Spacer(minLength: Space.xxs)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(Typo.ui(11, .semibold))
                        }
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.humanTitle)，\(Fmt.dayTime(item.ts))，\(item.whoLabel)，\(item.isRecovered ? "已恢复" : item.isAnomaly ? "异常" : item.isCleanup ? "清理" : categoryLabel)")
                .accessibilityHint(expanded ? "收起日志详情" : "展开日志详情")
                .accessibilityValue(expanded ? "已展开" : "已折叠")

                if expanded {
                    detailBlock
                }
            }
            .padding(.bottom, Space.md)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var copyText: String {
        var lines: [String] = [item.humanTitle]
        if let detail = item.detail, !detail.isEmpty { lines.append(detail) }
        if !item.outputs.isEmpty { lines.append(contentsOf: item.outputs.map { "· \($0)" }) }
        if !item.evidence.isEmpty { lines.append(contentsOf: item.evidence.map { "· \($0)" }) }
        return lines.joined(separator: "\n")
    }

    private var detailBlock: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let detail = item.detail, !detail.isEmpty {
                Text(detail)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: Space.sm) {
                Text(categoryLabel)
                if let status = item.status?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty {
                    Text(StatusPalette.label(for: status))
                }
            }
            .font(Typo.auxText)
            .monospacedDigit()
            .foregroundStyle(Palette.text)

            if !item.outputs.isEmpty {
                ForEach(Array(item.outputs.enumerated()), id: \.offset) { entry in
                    Text("· \(entry.element)")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !item.evidence.isEmpty {
                ForEach(Array(item.evidence.enumerated()), id: \.offset) { entry in
                    Text("· \(entry.element)")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            LogDetailCopyButton(
                onCopy: {
                    UIPasteboard.general.string = copyText
                    UIAccessibility.post(notification: .announcement, argument: "已复制日志详情")
                }
            )
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .contextMenu {
            Button {
                UIPasteboard.general.string = copyText
                UIAccessibility.post(notification: .announcement, argument: "已复制日志详情")
            } label: {
                Label("复制详情", systemImage: "doc.on.doc")
            }
        }
    }

    private var categoryLabel: String {
        if item.isAnomaly { return "异常" }
        if item.isCompany || item.isCleanup { return "团队操作" }
        return "系统操作"
    }
}
