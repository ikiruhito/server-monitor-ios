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
    private static func dyn(light: UInt32, dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { trait in
            let isDark = trait.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: isDark ? darkAlpha : 1
            )
        })
    }

    static let bg = dyn(light: 0xF5F6F3, dark: 0x111513)
    static let bgRaised = dyn(light: 0xEDEFEA, dark: 0x222B26)
    static let panel = dyn(light: 0xFFFFFF, dark: 0x191F1C)
    static let stroke = dyn(light: 0xE1E4DE, dark: 0x2B3530)
    static let text = dyn(light: 0x202522, dark: 0xECEFEB)
    static let dim = dyn(light: 0x69716B, dark: 0x9BA59E)

    static let green = dyn(light: 0x4B9973, dark: 0x69B58E)
    static let amber = dyn(light: 0xA8741F, dark: 0xE3B766)
    static let red = dyn(light: 0xD36B68, dark: 0xE58380)
    static let cyan = dyn(light: 0x648A78, dark: 0x82AC97)
    /// 主色底上的前景色：深浅模式均用深墨字，确保在品牌浅绿底上对比达标。
    static let onCyan = dyn(light: 0x111513, dark: 0x111513)
    static let teal = dyn(light: 0x4B9973, dark: 0x69B58E)
    static let blue = dyn(light: 0x1D6FDB, dark: 0x5AA9FF)
    static let purple = dyn(light: 0x7C4DDB, dark: 0xB98BFF)

    // MARK: 语义别名
    static let accent = cyan
    static let ok = teal
    static let warn = amber
    static let danger = red
    static let inactive = dim

    // MARK: 兼容层（渐变与玻璃 token 保留，不新增使用）
    /// 主渐变工厂：cyan → blue → purple。
    static func primaryGradient(opacity: Double = 1.0, start: UnitPoint = .topLeading, end: UnitPoint = .bottomTrailing) -> LinearGradient {
        LinearGradient(
            colors: [cyan.opacity(opacity), blue.opacity(opacity), purple.opacity(opacity)],
            startPoint: start,
            endPoint: end
        )
    }

    /// 辉光色（保留 token，仅做轻微色相统一）。
    static let glowCyan = dyn(light: 0x7FA392, dark: 0xA8C7B6)
    static let glowBlue = dyn(light: 0x4C8DF6, dark: 0x8CC4FF)
    static let glowPurple = dyn(light: 0x9B6CF0, dark: 0xD0B0FF)

    /// 高光/玻璃环：深色用极淡白环 white 0.08，结构描边仍走 Palette.stroke。
    static let glassHighlight = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.08)
    static let glassHighlightSoft = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.08)
    static let glassFill = dyn(light: 0xFFFFFF, dark: 0x191F1C)
    static let glassStroke = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.08)

    // MARK: 轻量 Liquid Glass（配合系统 material，不叠加 blur）
    /// 顶部一道高光；底部淡描边可直接用 glassHighlightSoft.opacity(0.45)。
    static let glassHighlightTop = glassHighlight
    /// 细边缘描边：浅色清晰但克制，深色用极淡白环 white 0.08。
    static let glassEdge = dyn(light: 0xE3E7E1, dark: 0xFFFFFF, darkAlpha: 0.08)
    /// 背景淡光晕：品牌绿主光与微冷辅光，建议再以 .opacity(0.5...0.8) 使用。
    static let ambientGlowA = dyn(light: 0xDFECE4, dark: 0x1D2C24)
    static let ambientGlowB = dyn(light: 0xE3ECE9, dark: 0x192628)

    /// 输入框背景/边框/聚焦边框（深浅双模式）。
    static let fieldBackground = dyn(light: 0xFFFFFF, dark: 0x222B26)
    static let fieldBorder = dyn(light: 0x858D86, dark: 0x6F7871)
    static let fieldFocusBorder = cyan
    static let fieldFocusGlow = glowCyan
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
    static let pageMargin: CGFloat = lg
    static let groupGap: CGFloat = lg
    static let itemGap: CGFloat = sm
}

enum Radius {
    static let xs: CGFloat = 6
    static let sm: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let pill: CGFloat = 999
}

// MARK: - 字体

enum Typo {
    /// 字号 -> 语义文本样式，供 relativeTo 动态字体缩放使用（默认字号下视觉不变）。
    private static func textStyle(for size: CGFloat) -> UIFont.TextStyle {
        switch size {
        case ..<11.5: return .caption2
        case ..<12.5: return .caption1
        case ..<14: return .footnote
        case ..<15.5: return .subheadline
        case ..<16.5: return .callout
        case ..<18.5: return .body
        case ..<21: return .title3
        case ..<25: return .title2
        case ..<31: return .title1
        default: return .largeTitle
        }
    }

    private static func scaledFont(_ size: CGFloat, _ weight: Font.Weight, _ design: Font.Design) -> Font {
        let uiWeight: UIFont.Weight
        switch weight {
        case .ultraLight: uiWeight = .ultraLight
        case .thin: uiWeight = .thin
        case .light: uiWeight = .light
        case .regular: uiWeight = .regular
        case .medium: uiWeight = .medium
        case .semibold: uiWeight = .semibold
        case .bold: uiWeight = .bold
        case .heavy: uiWeight = .heavy
        case .black: uiWeight = .black
        default: uiWeight = .regular
        }
        let base: UIFont
        if design == .monospaced {
            base = UIFont.monospacedSystemFont(ofSize: size, weight: uiWeight)
        } else {
            base = UIFont.systemFont(ofSize: size, weight: uiWeight)
        }
        return Font(UIFontMetrics(forTextStyle: textStyle(for: size)).scaledFont(for: base))
    }

    /// 系统字体，等宽数字。数据面板统一走这里。
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        scaledFont(size, weight, .monospaced)
    }

    /// 系统字体，正文/标题。
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        scaledFont(size, weight, .default)
    }

    /// 展示级标题（Hero 数字/大标题）。
    static func display(_ size: CGFloat = 34, _ weight: Font.Weight = .bold) -> Font {
        scaledFont(size, weight, .default)
    }

    /// 展示级等宽数字。
    static func displayMono(_ size: CGFloat = 34, _ weight: Font.Weight = .bold) -> Font {
        scaledFont(size, weight, .monospaced)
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
        case "idle", "disabled":
            return Palette.inactive
        case "red", "down", "critical", "failed", "error", "denied":
            return Palette.danger
        case "maintenance":
            return Palette.purple
        case "info", "completed":
            return Palette.accent
        case "recent":
            return Palette.accent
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
        case "authorized": return "已授权"
        case "success": return "正常"
        case "failed": return "失败"
        case "denied": return "已拒绝"
        case "maintenance": return "维护中"
        case "provisional": return "临时状态"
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
        default: return "未知"
        }
    }

    static func symbol(for raw: String?) -> String {
        switch (raw ?? "").lowercased() {
        case "green", "ok", "active", "enabled", "working", "authorized", "success": return "checkmark.circle.fill"
        case "yellow", "degraded", "warning", "stale", "unknown", "provisional": return "exclamationmark.triangle.fill"
        case "idle": return "moon.zzz.fill"
        case "maintenance": return "wrench.and.screwdriver.fill"
        case "info", "completed": return "checkmark.seal.fill"
        case "red", "down", "critical", "failed", "error", "denied": return "xmark.octagon.fill"
        case "disabled": return "pause.circle.fill"
        case "recent": return "clock.fill"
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
