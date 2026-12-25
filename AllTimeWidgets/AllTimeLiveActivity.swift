import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

struct AllTimeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AllTimeActivityAttributes.self) { context in
            AllTimeLockScreenView(state: context.state)
                .activityBackgroundTint(Color(red: 0.06, green: 0.07, blue: 0.10))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        Image(systemName: AllTimeActivityStyle.iconName(for: context.state.kind))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AllTimeActivityStyle.accentColor(for: context.state.kind))
                        Text(context.state.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    AllTimeTimerText(state: context.state, fontSize: 15)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !context.state.subtitle.isEmpty {
                            Text(context.state.subtitle)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                        }
                        if !context.state.statusText.isEmpty {
                            Text(context.state.statusText)
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: AllTimeActivityStyle.iconName(for: context.state.kind))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AllTimeActivityStyle.accentColor(for: context.state.kind))
            } compactTrailing: {
                AllTimeCompactTrailingView(state: context.state)
            } minimal: {
                Image(systemName: AllTimeActivityStyle.iconName(for: context.state.kind))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AllTimeActivityStyle.accentColor(for: context.state.kind))
            }
            .keylineTint(AllTimeActivityStyle.accentColor(for: context.state.kind))
        }
    }
}

// MARK: - 图标与配色

enum AllTimeActivityStyle {
    static func iconName(for kind: String) -> String {
        switch kind {
        case "study":
            return "book.fill"
        case "plan":
            return "checklist"
        case "server":
            return "server.rack"
        default:
            return "book.fill"
        }
    }

    static func accentColor(for kind: String) -> Color {
        switch kind {
        case "study":
            return Color(red: 0.30, green: 0.87, blue: 0.52)
        case "plan":
            return Color(red: 0.38, green: 0.66, blue: 1.00)
        case "server":
            return Color(red: 1.00, green: 0.62, blue: 0.24)
        default:
            return Color(red: 0.38, green: 0.66, blue: 1.00)
        }
    }
}

// MARK: - 锁屏视图

private struct AllTimeLockScreenView: View {
    let state: AllTimeActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AllTimeActivityStyle.accentColor(for: state.kind).opacity(0.20))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(AllTimeActivityStyle.accentColor(for: state.kind).opacity(0.35), lineWidth: 1)
                        )
                    Image(systemName: AllTimeActivityStyle.iconName(for: state.kind))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AllTimeActivityStyle.accentColor(for: state.kind))
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if !state.subtitle.isEmpty {
                        Text(state.subtitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                AllTimeTimerText(state: state, fontSize: 17)
            }

            if !state.statusText.isEmpty {
                Text(state.statusText)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 计时 / 状态文本

private struct AllTimeTimerText: View {
    let state: AllTimeActivityAttributes.ContentState
    let fontSize: CGFloat

    private var serverStatusText: String {
        let text = state.statusText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        let sub = state.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if sub.contains("未知") || sub.contains("过期") || sub.contains("旧数据") || sub.contains("上次") || sub.contains("历史") { return "未知" }
        if sub.contains("待命") || sub.contains("空闲") { return "待命中" }
        return "未知"
    }

    var body: some View {
        Group {
            if state.kind == "server" {
                Text(serverStatusText)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(AllTimeActivityStyle.accentColor(for: state.kind))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else if let end = state.endDate, end > state.startDate {
                Text(timerInterval: state.startDate...end, countsDown: true)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Text(state.startDate, style: .timer)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
    }
}

// MARK: - 灵动岛紧凑尾区

private struct AllTimeCompactTrailingView: View {
    let state: AllTimeActivityAttributes.ContentState

    var body: some View {
        Group {
            if state.kind == "server" {
                Text(shortServerText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AllTimeActivityStyle.accentColor(for: state.kind))
                    .lineLimit(1)
                    .accessibilityLabel(serverAccessibilityText)
            } else if let end = state.endDate, end > state.startDate {
                Text(timerInterval: state.startDate...end, countsDown: true)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
            } else {
                Text(state.startDate, style: .timer)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
            }
        }
    }

    private var serverAccessibilityText: String {
        let text = state.statusText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        let sub = state.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if sub.contains("未知") || sub.contains("过期") || sub.contains("旧数据") || sub.contains("上次") || sub.contains("历史") { return "未知" }
        if sub.contains("待命") || sub.contains("空闲") { return "待命" }
        return "未知"
    }

    private var shortServerText: String {
        let text = serverAccessibilityText
        if text.contains("未知") || text.contains("过期") || text.contains("旧数据") || text.contains("上次") || text.contains("历史") { return "未知" }
        if text.contains("待命") || text.contains("空闲") || text.contains("停止") { return "待命" }
        if text.contains("离线") || text.contains("断开") || text.contains("掉线") { return "离线" }
        if text.contains("告警") || text.contains("严重") { return "告警" }
        if text.contains("故障") || text.contains("异常") || text.contains("失败") || text.contains("错误") { return "异常" }
        if text.contains("同步") || text.contains("加载") { return "同步" }
        if text == "正常" || text == "运行" || text == "运行中" || text == "服务正常" || text == "正常运行" { return "运行" }
        return "状态"
    }
}
