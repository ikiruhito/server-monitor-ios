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
    static let amber = dyn(light: 0x946012, dark: 0xF5B84C)
    static let red = dyn(light: 0xD92D20, dark: 0xFF5D5D)
    static let cyan = dyn(light: 0x0E7C86, dark: 0x4FD1C5)
    /// 与 cyan 背景搭配的前景色：浅色模式白字，深色模式深色字，保证对比度。
    static let onCyan = dyn(light: 0xFFFFFF, dark: 0x061416)
    static let teal = dyn(light: 0x0F766E, dark: 0x2DD4BF)
    static let blue = dyn(light: 0x1D6FDB, dark: 0x5AA9FF)
    static let purple = dyn(light: 0x7C4DDB, dark: 0xB98BFF)

    // MARK: 语义别名
    static let accent = cyan
    static let ok = teal
    static let warn = amber
    static let danger = red
    static let inactive = dim

    // MARK: 华丽层（Liquid Glass / 深邃青蓝）
    /// 主渐变工厂：cyan → blue → purple。
    static func primaryGradient(opacity: Double = 1.0, start: UnitPoint = .topLeading, end: UnitPoint = .bottomTrailing) -> LinearGradient {
        LinearGradient(
            colors: [cyan.opacity(opacity), blue.opacity(opacity), purple.opacity(opacity)],
            startPoint: start,
            endPoint: end
        )
    }

    /// 辉光色（使用时叠加低透明度与 blur）。
    static let glowCyan = dyn(light: 0x2CB8C7, dark: 0x7FF3E8)
    static let glowBlue = dyn(light: 0x4C8DF6, dark: 0x8CC4FF)
    static let glowPurple = dyn(light: 0x9B6CF0, dark: 0xD0B0FF)

    /// 玻璃高光/描边色。
    static let glassHighlight = dyn(light: 0xFFFFFF, dark: 0xE6F4FF)
    static let glassHighlightSoft = dyn(light: 0xFFFFFF, dark: 0x9FC4E8)
    static let glassFill = dyn(light: 0xFFFFFF, dark: 0x101822)
    static let glassStroke = dyn(light: 0xFFFFFF, dark: 0x2A3A4A)

    /// 输入框背景/边框/聚焦边框（深浅双模式）。
    static let fieldBackground = dyn(light: 0xFFFFFF, dark: 0x0A0F15)
    static let fieldBorder = dyn(light: 0xC9D4E0, dark: 0x22303D)
    static let fieldFocusBorder = dyn(light: 0x0E7C86, dark: 0x5AE6DA)
    static let fieldFocusGlow = dyn(light: 0x2CB8C7, dark: 0x7FF3E8)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - 间距与圆角 Token

enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32

    // MARK: 语义间距
    static let pageMargin: CGFloat = 16
    static let groupGap: CGFloat = 16
    static let itemGap: CGFloat = 8
}

enum Radius {
    static let xs: CGFloat = 6
    static let sm: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 18
    static let xl: CGFloat = 24
    static let pill: CGFloat = 999
}

// MARK: - 字体

enum Typo {
    /// 字号 -> 语义文本样式，供 relativeTo 动态字体缩放使用（默认字号下视觉不变）。
    private static func textStyle(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: return .caption2
        case ..<12.5: return .caption
        case ..<14: return .footnote
        case ..<15.5: return .subheadline
        case ..<16.5: return .callout
        case ..<18.5: return .body
        case ..<21: return .title3
        case ..<25: return .title2
        case ..<31: return .title
        default: return .largeTitle
        }
    }

    /// 系统字体，等宽数字。数据面板统一走这里。
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(textStyle(for: size), design: .monospaced, weight: weight)
    }

    /// 系统字体，正文/标题。
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(textStyle(for: size), design: .default, weight: weight)
    }

    /// 展示级标题（Hero 数字/大标题）。
    static func display(_ size: CGFloat = 34, _ weight: Font.Weight = .bold) -> Font {
        .system(textStyle(for: size), design: .default, weight: weight)
    }

    /// 展示级等宽数字。
    static func displayMono(_ size: CGFloat = 34, _ weight: Font.Weight = .bold) -> Font {
        .system(textStyle(for: size), design: .monospaced, weight: weight)
    }

    // MARK: 语义字阶
    static let pageTitle = ui(28, .semibold)
    static let moduleTitle = ui(20, .semibold)
    static let coreNumber = mono(32, .bold)
    static let bodyText = ui(16, .regular)
    static let auxText = ui(13, .regular)
}

// MARK: - 状态语义

enum StatusPalette {
    static func color(for raw: String?) -> Color {
        switch (raw ?? "").lowercased() {
        case "green", "ok", "active", "enabled", "working", "authorized", "success":
            return Palette.ok
        case "yellow", "degraded", "warning", "stale", "unknown", "provisional":
            return Palette.warn
        case "idle":
            return Palette.inactive
        case "red", "down", "critical", "failed", "error", "disabled", "denied":
            return Palette.danger
        case "maintenance":
            return Palette.purple
        case "info", "completed":
            return Palette.blue
        case "recent":
            // 任务刚结束的过渡态（V11-02）：用青色区分「空闲」和「已完成」
            return Palette.cyan
        default:
            return Palette.inactive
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
        case "working": return Palette.ok
        case "resting", "idle", "completed", "recent": return Palette.inactive
        case "waiting": return Palette.warn
        case "error": return Palette.danger
        case "unknown", "": return Palette.warn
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
