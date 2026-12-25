import Foundation

// MARK: - 数值格式化
//
// 全部走系统 locale 无关的固定格式，避免中文/英文设备上宽度跳动。

enum Fmt {
    static func pct(_ flex: Flex) -> String {
        guard let v = flex.double, v.isFinite else { return "—" }
        let s = String(format: "%.1f", v)
        return (s == "-0.0" ? "0.0" : s) + "%"
    }

    static func pct(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let s = String(format: "%.1f", value)
        return (s == "-0.0" ? "0.0" : s) + "%"
    }

    static func number(_ flex: Flex, decimals: Int = 0) -> String {
        guard let v = flex.double else { return flex.display }
        guard v.isFinite else { return "—" }
        let s = String(format: "%.\(decimals)f", v)
        if s.hasPrefix("-"), s.dropFirst().allSatisfy({ $0 == "0" || $0 == "." }) {
            return String(s.dropFirst())
        }
        return s
    }

    static func mb(_ flex: Flex) -> String {
        guard let v = flex.double, v.isFinite else { return "—" }
        if v >= 1023.5 { return String(format: "%.1f GB", v / 1024) }
        let s = String(format: "%.0f", v)
        return (s == "-0" ? "0" : s) + " MB"
    }

    static func gb(_ flex: Flex) -> String {
        guard let v = flex.double, v.isFinite else { return "—" }
        let s = String(format: "%.1f", v)
        return (s == "-0.0" ? "0.0" : s) + " GB"
    }

    static func rate(_ flex: Flex) -> String {
        guard let v = flex.double else { return "—" }
        return rate(v)
    }

    static func rate(_ bps: Double) -> String {
        guard bps.isFinite else { return "—" }
        if bps >= 1023.95 * 1024 { return String(format: "%.2f MB/s", bps / (1024 * 1024)) }
        if bps >= 1023.5 { return String(format: "%.1f KB/s", bps / 1024) }
        let s = String(format: "%.0f", bps)
        return (s == "-0" ? "0" : s) + " B/s"
    }

    static func tokens(_ flex: Flex) -> String {
        guard let v = flex.double else { return flex.display }
        guard v.isFinite else { return "—" }
        if v >= 999_950 { return String(format: "%.2fM", v / 1_000_000) }
        if v >= 999.5 { return String(format: "%.1fK", v / 1_000) }
        let s = String(format: "%.0f", v)
        return s == "-0" ? "0" : s
    }

    static func uptime(_ seconds: Flex) -> String {
        guard let s = seconds.double, s.isFinite, s >= 0 else { return "—" }
        let total = s >= Double(Int.max) ? Int.max : Int(s)
        let d = total / 86400
        let h = (total % 86400) / 3600
        let m = (total % 3600) / 60
        if d > 0 { return "\(d)天\(h)时" }
        if h > 0 { return "\(h)时\(m)分" }
        return "\(m)分"
    }

    /// 连续工作时长：X小时Y分钟；不足 1 小时只显示 Y分钟。起点缺失显示「—」。
    static func workDuration(since startTs: Int64?, now: Date = Date()) -> String {
        guard let startTs, startTs > 0 else { return "—" }
        let nowTs = Int64(now.timeIntervalSince1970)
        guard startTs <= nowTs else { return "—" }
        let seconds = Int(nowTs - startTs)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 { return "\(hours)小时\(minutes)分钟" }
        return "\(minutes)分钟"
    }

    static func ago(_ ts: Int64?) -> String {
        guard let ts, ts > 0 else { return "—" }
        let delta = Date().timeIntervalSince1970 - Double(ts)
        if delta < 0 { return "—" }
        if delta < 5 { return "刚刚" }
        if delta < 60 { return "\(Int(delta)) 秒前" }
        if delta < 3600 { return "\(Int(delta / 60)) 分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600)) 小时前" }
        return "\(Int(delta / 86400)) 天前"
    }

    static func ago(_ flex: Flex) -> String {
        guard let v = flex.double, v.isFinite else { return "—" }
        let ts: Int64 = v >= Double(Int64.max) ? Int64.max
            : (v <= Double(Int64.min) ? Int64.min : Int64(v))
        return ago(ts)
    }

    static func clock(_ ts: Int64?) -> String {
        guard let ts, ts > 0 else { return "—" }
        return Self.clockFormatter.string(from: Date(timeIntervalSince1970: Double(ts)))
    }

    static func dayTime(_ ts: Int64?) -> String {
        guard let ts, ts > 0 else { return "—" }
        return Self.dayTimeFormatter.string(from: Date(timeIntervalSince1970: Double(ts)))
    }

    static func bytes(_ count: Int64?) -> String {
        guard let count, count >= 0 else { return "—" }
        if count >= 1024 * 1024 - 51 { return String(format: "%.1f MB", Double(count) / (1024 * 1024)) }
        if count >= 1024 { return String(format: "%.1f KB", Double(count) / 1024) }
        return "\(count) B"
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()
}

// MARK: - App 版本（单一来源：Info.plist，不硬编码）

enum AppVersion {
    /// CFBundleShortVersionString，例如 "1.1.0"。
    static var marketing: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            ?? "unknown"
    }

    /// CFBundleVersion，例如 "2"。
    static var build: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "unknown"
    }

    /// 对外展示：去掉末位的 .0，1.1.0 -> 1.1，1.0.0 -> 1.0。
    static var display: String {
        var parts = marketing.split(separator: ".").map(String.init)
        while parts.count > 2, parts.last == "0" { parts.removeLast() }
        return parts.isEmpty ? marketing : parts.joined(separator: ".")
    }

    static var full: String { "\(display) (\(build))" }
}
