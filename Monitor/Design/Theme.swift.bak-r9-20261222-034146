import SwiftUI
import UIKit

// MARK: - 外观模式（跟随系统 / 白天 / 夜间，默认跟随系统）

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "白天"
        case .dark: return "夜间"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
    static let storageKey = "appearanceMode"
}

// MARK: - 调色板（深/浅双模式，UIColor 动态色随外观切换）

enum Palette {
    private static func dyn(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { trait in
            let hex = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }

    static let bg = dyn(light: 0xF2F4F7, dark: 0x07090C)
    static let bgRaised = dyn(light: 0xE9EDF2, dark: 0x0B1016)
    static let panel = dyn(light: 0xFFFFFF, dark: 0x0E131A)
    static let stroke = dyn(light: 0xD6DEE7, dark: 0x1E2731)
    static let text = dyn(light: 0x14202B, dark: 0xDCE6EF)
    static let dim = dyn(light: 0x3F5468, dark: 0xA8BCD0)  // 3.0.4 对比度提升（卡片次级文字）

    static let green = dyn(light: 0x0E9F6E, dark: 0x3DDC97)
    static let amber = dyn(light: 0xB7791F, dark: 0xF5B84C)
    static let red = dyn(light: 0xD92D20, dark: 0xFF5D5D)
    static let cyan = dyn(light: 0x0E7C86, dark: 0x4FD1C5)
    static let blue = dyn(light: 0x1D6FDB, dark: 0x5AA9FF)
    static let purple = dyn(light: 0x7C4DDB, dark: 0xB98BFF)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - 字体

enum Typo {
    /// 字号 -> 语义文本样式，供 relativeTo 动态字体缩放使用（默认字号下视觉不变）。
    private static func textStyle(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: return .caption2
        case ..<12.5: return .caption
        case ..<13.5: return .footnote
        case ..<15.5: return .subheadline
        case ..<16.5: return .callout
        case ..<17.5: return .body
        case ..<20.5: return .title3
        case ..<24.5: return .title2
        case ..<30.5: return .title
        default: return .largeTitle
        }
    }

    /// 系统字体，等宽数字。数据面板统一走这里。
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced, relativeTo: textStyle(for: size))
    }

    /// 系统字体，正文/标题。
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default, relativeTo: textStyle(for: size))
    }
}

// MARK: - 状态语义

enum StatusPalette {
    static func color(for raw: String?) -> Color {
        switch (raw ?? "").lowercased() {
        case "green", "ok", "active", "enabled", "working", "authorized", "success":
            return Palette.green
        case "yellow", "degraded", "warning", "stale", "unknown", "provisional":
            return Palette.amber
        case "idle":
            return Palette.dim
        case "red", "down", "critical", "failed", "error", "disabled", "denied":
            return Palette.red
        case "maintenance":
            return Palette.purple
        case "info", "completed":
            return Palette.blue
        case "recent":
            // 任务刚结束的过渡态（V11-02）：用青色区分「空闲」和「已完成」
            return Palette.cyan
        default:
            return Palette.dim
        }
    }

    static func label(for raw: String?) -> String {
        switch (raw ?? "").lowercased() {
        case "green": return "正常"
        case "yellow": return "需要关注"
        case "red": return "故障"
        case "ok": return "正常"
        case "active": return "运行中"
        case "enabled": return "启用"
        case "disabled": return "停用"
        case "degraded": return "降级"
        case "down": return "中断"
        case "unknown": return "未知"
        case "stale": return "数据过期"
        case "warning": return "警告"
        case "critical": return "严重"
        case "info": return "信息"
        case "working": return "工作中"
        case "idle": return "空闲"
        // V11-02：后端状态机新增的过渡态，之前会直接漏出英文 "recent"
        case "recent": return "刚结束"
        case "completed": return "已完成"
        case "error": return "错误"
        case "": return "未知"
        default: return raw ?? "未知"
        }
    }

    static func symbol(for raw: String?) -> String {
        switch (raw ?? "").lowercased() {
        case "green", "ok", "active", "enabled", "working": return "checkmark.circle.fill"
        case "yellow", "degraded", "warning", "stale", "unknown": return "exclamationmark.triangle.fill"
        case "idle": return "moon.zzz.fill"
        case "red", "down", "critical", "failed", "error", "disabled", "denied": return "xmark.octagon.fill"
        case "recent": return "clock.fill"
        case "completed": return "checkmark.seal.fill"
        default: return "questionmark.circle.fill"
        }
    }

    // MARK: 团队页状态（休息与工作中分开，unknown 不冒充休息）

    static func isTeamResting(_ raw: String?) -> Bool {
        ["resting", "idle", "completed", "recent"].contains((raw ?? "").lowercased())
    }

    static func teamColor(for raw: String?) -> Color {
        switch (raw ?? "").lowercased() {
        case "working": return Palette.green
        case "resting", "idle", "completed", "recent": return Palette.dim
        case "waiting": return Palette.amber
        case "error": return Palette.red
        case "unknown", "": return Palette.amber
        default: return color(for: raw)
        }
    }

    static func teamLabel(for raw: String?) -> String {
        switch (raw ?? "").lowercased() {
        case "working": return "工作中"
        case "resting", "idle", "completed", "recent": return "空闲"
        case "waiting": return "等待"
        case "error": return "异常"
        case "unknown", "": return "未知"
        default: return label(for: raw)
        }
    }

    static func teamSymbol(for raw: String?) -> String {
        switch (raw ?? "").lowercased() {
        case "working": return "checkmark.circle.fill"
        case "resting", "idle", "completed", "recent": return "moon.zzz.fill"
        case "waiting": return "hourglass"
        case "error": return "xmark.octagon.fill"
        case "unknown", "": return "questionmark.circle.fill"
        default: return symbol(for: raw)
        }
    }
}
