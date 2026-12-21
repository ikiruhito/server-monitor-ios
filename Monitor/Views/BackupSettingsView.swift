import SwiftUI
import UIKit

// MARK: - AllTime 第7步：手机本地备份定时同步（设置栏）
//
// 只备份 UserDefaults 白名单 key，Token 在 Keychain，绝不进入备份。
// 日记草稿目前只是 @State 未持久化（SuperAppRootView 并行改动中，本步不碰），
// 白名单预留 alltime. 前缀，日记落盘到该前缀后自动纳入。
// 自动备份默认开、每日一次：iOS 后台定时不可靠，改为进设置/进本面板时
// 检查距上次成功备份是否超过 24 小时，超过则自动备份（合理默认，可关）。

// MARK: 契约模型（后端并行按此实现，字段全部可选、解码宽容）
// GET  backup/status  -> {latest, versions, server_time}
// POST backup/upload  {device_name, created_at, payload:{entries:{key:{type,value/data_base64}}}}
//                     -> {stored, is_latest, conflict}
// GET  backup/latest  -> latest 完整 payload

struct LocalBackupFlexString: Decodable {
    let value: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(d) }
        else { value = nil }
    }
}

enum LocalBackupValue: Decodable {
    case string(String)
    case bool(Bool)
    case int(Int)
    case double(Double)

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .string(s) }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let i = try? c.decode(Int.self) { self = .int(i) }
        else if let d = try? c.decode(Double.self) { self = .double(d) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "不支持的备份值类型") }
    }
}

struct LocalBackupEntry: Decodable {
    let type: String?
    let value: LocalBackupValue?
    let dataBase64: String?
    enum CodingKeys: String, CodingKey {
        case type, value
        case dataBase64 = "data_base64"
    }
}

struct LocalBackupPayload: Decodable {
    let entries: [String: LocalBackupEntry]?
}

struct LocalBackupVersionInfo: Decodable {
    let id: LocalBackupFlexString?
    let deviceName: String?
    let createdAt: String?
    enum CodingKeys: String, CodingKey {
        case id
        case deviceName = "device_name"
        case createdAt = "created_at"
    }
}

struct LocalBackupStatus: Decodable {
    let latest: LocalBackupVersionInfo?
    let versions: [LocalBackupVersionInfo]?
    let versionCount: Int?
    let serverTime: String?
    enum CodingKeys: String, CodingKey {
        case latest, versions
        case serverTime = "server_time"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        latest = try? c.decodeIfPresent(LocalBackupVersionInfo.self, forKey: .latest)
        if let list = try? c.decodeIfPresent([LocalBackupVersionInfo].self, forKey: .versions) {
            versions = list
            versionCount = list?.count
        } else if let count = try? c.decodeIfPresent(Int.self, forKey: .versions) {
            versions = nil
            versionCount = count
        } else {
            versions = nil
            versionCount = nil
        }
        serverTime = try? c.decodeIfPresent(String.self, forKey: .serverTime)
    }
}

struct LocalBackupUploadResult: Decodable {
    let stored: Bool?
    let isLatest: Bool?
    let conflict: Bool?
    let message: String?
    enum CodingKeys: String, CodingKey {
        case stored, conflict, message
        case isLatest = "is_latest"
    }
}

struct LocalBackupLatest: Decodable {
    let deviceName: String?
    let createdAt: String?
    let payload: LocalBackupPayload?
    let entries: [String: LocalBackupEntry]?
    enum CodingKeys: String, CodingKey {
        case payload, entries
        case deviceName = "device_name"
        case createdAt = "created_at"
    }
    var resolvedEntries: [String: LocalBackupEntry] {
        payload?.entries ?? entries ?? [:]
    }
}

// MARK: 备份管理器

@MainActor
final class LocalBackupManager: ObservableObject {
    static let shared = LocalBackupManager()

    @Published private(set) var status: LocalBackupStatus?
    @Published private(set) var isBusy = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastNotice: String?

    /// 本机元数据 key 故意不用 alltime. 前缀，避免备份/恢复到自己。
    private let lastBackupKey = "localbackup.lastBackupAt"
    private let autoEnabledKey = "localbackup.autoEnabled"
    static let autoInterval: TimeInterval = 24 * 3600

    private init() {}

    /// 自动备份默认开（合理默认）：从未设置过即为开。
    var autoEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: autoEnabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: autoEnabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: autoEnabledKey)
            objectWillChange.send()
        }
    }

    var lastBackupDate: Date? {
        let ts = UserDefaults.standard.double(forKey: lastBackupKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    var isConfigured: Bool { SuperAppAPI(config: AppStore.shared.config) != nil }

    /// 白名单：待办 / 喝水 / 饮食 / 睡眠（按天）/ 外观 / alltime. 预留前缀。
    /// Token 在 Keychain，不在 UserDefaults，天然不在白名单内。
    static func isWhitelisted(_ key: String) -> Bool {
        key == "lifeos.todos"
            || key.hasPrefix("lifeos.water.")
            || key.hasPrefix("lifeos.diet.")
            || key.hasPrefix("lifeos.sleep.")
            || key == AppearanceMode.storageKey
            || key.hasPrefix("alltime.")
    }

    // MARK: 收集本地数据

    func collectEntries() -> (entries: [String: [String: Any]], skipped: Int) {
        let all = UserDefaults.standard.dictionaryRepresentation()
        var entries: [String: [String: Any]] = [:]
        var skipped = 0
        for (key, raw) in all where Self.isWhitelisted(key) {
            if let encoded = Self.encode(raw) {
                entries[key] = encoded
            } else {
                skipped += 1
            }
        }
        return (entries, skipped)
    }

    private static func encode(_ raw: Any) -> [String: Any]? {
        if let s = raw as? String { return ["type": "string", "value": s] }
        if let data = raw as? Data {
            return ["type": "data", "data_base64": data.base64EncodedString()]
        }
        if let date = raw as? Date {
            return ["type": "date", "value": ISO8601DateFormatter().string(from: date)]
        }
        if let num = raw as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return ["type": "bool", "value": num.boolValue]
            }
            let objCType = String(cString: num.objCType)
            if objCType == "f" || objCType == "d" {
                return ["type": "double", "value": num.doubleValue]
            }
            return ["type": "int", "value": num.intValue]
        }
        if JSONSerialization.isValidJSONObject(raw),
           let data = try? JSONSerialization.data(withJSONObject: raw) {
            return ["type": "json", "data_base64": data.base64EncodedString()]
        }
        return nil
    }

    // MARK: 状态 / 备份 / 恢复

    func refreshStatus() async {
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            lastError = "尚未配置服务器，无法读取备份状态"
            return
        }
        do {
            let r: (data: LocalBackupStatus, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.backupStatus)
            status = r.data
            if lastError != nil { lastError = nil }
        } catch let e as SuperAppAPIError {
            lastError = "读取备份状态失败：\(e.message)"
        } catch {
            lastError = "读取备份状态失败：\((error as NSError).localizedDescription)"
        }
    }

    func backupNow() async {
        guard !isBusy else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            lastError = "尚未配置服务器，备份未执行"
            return
        }
        isBusy = true
        defer { isBusy = false }
        let (entries, skipped) = collectEntries()
        let body: [String: Any] = [
            "device_name": UIDevice.current.name,
            "created_at": ISO8601DateFormatter().string(from: Date()),
            "payload": ["entries": entries],
        ]
        do {
            let r: (data: LocalBackupUploadResult, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.backupUpload, body: body, timeout: 60)
            let result = r.data
            guard result.stored == true else {
                lastError = "服务器未确认保存（stored=\(result.stored.map(String.init(describing:)) ?? "缺失")）"
                    + (result.message.map { "：\($0)" } ?? "")
                return
            }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastBackupKey)
            objectWillChange.send()
            lastError = nil
            var notice = "备份成功：\(entries.count) 项"
            if skipped > 0 { notice += "，\(skipped) 项类型不支持已跳过" }
            if result.conflict == true {
                notice += "。注意：服务器报告冲突（conflict），这份可能不是最新版本"
            } else if result.isLatest == false {
                notice += "。注意：服务器上已有更新的版本，这份不是最新"
            }
            lastNotice = notice
            await refreshStatus()
        } catch let e as SuperAppAPIError {
            lastError = "备份失败：\(e.message)"
        } catch {
            lastError = "备份失败：\((error as NSError).localizedDescription)"
        }
    }

    func restoreLatest() async {
        guard !isBusy else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            lastError = "尚未配置服务器，恢复未执行"
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let r: (data: LocalBackupLatest, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.backupLatest)
            let entries = r.data.resolvedEntries
            guard !entries.isEmpty else {
                lastError = "服务器最新备份为空（entries 为空），未恢复任何数据"
                return
            }
            var restored = 0
            var skipped = 0
            let defaults = UserDefaults.standard
            for (key, entry) in entries {
                guard Self.isWhitelisted(key), Self.apply(entry, to: key, defaults: defaults) else {
                    skipped += 1
                    continue
                }
                restored += 1
            }
            lastError = nil
            var notice = "恢复完成：写入 \(restored) 项"
            if skipped > 0 { notice += "，跳过 \(skipped) 项（非白名单或类型不支持）" }
            if let created = r.data.createdAt {
                notice += "。备份时间 \(Self.displayTime(created))"
            }
            notice += "。待办/健康等数据可能需要重启 App 后生效"
            lastNotice = notice
        } catch let e as SuperAppAPIError {
            lastError = "恢复失败：\(e.message)"
        } catch {
            lastError = "恢复失败：\((error as NSError).localizedDescription)"
        }
    }

    private static func apply(_ entry: LocalBackupEntry, to key: String, defaults: UserDefaults) -> Bool {
        switch entry.type {
        case "string":
            guard case .string(let s)? = entry.value else { return false }
            defaults.set(s, forKey: key)
        case "bool":
            guard case .bool(let b)? = entry.value else { return false }
            defaults.set(b, forKey: key)
        case "int":
            switch entry.value {
            case .int(let i)?: defaults.set(i, forKey: key)
            case .double(let d)?: defaults.set(Int(d), forKey: key)
            default: return false
            }
        case "double":
            switch entry.value {
            case .double(let d)?: defaults.set(d, forKey: key)
            case .int(let i)?: defaults.set(Double(i), forKey: key)
            default: return false
            }
        case "date":
            guard case .string(let s)? = entry.value,
                  let date = ISO8601DateFormatter().date(from: s) else { return false }
            defaults.set(date, forKey: key)
        case "data":
            guard let b64 = entry.dataBase64, let data = Data(base64Encoded: b64) else { return false }
            defaults.set(data, forKey: key)
        case "json":
            guard let b64 = entry.dataBase64, let data = Data(base64Encoded: b64),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { return false }
            defaults.set(obj, forKey: key)
        default:
            // 类型缺失时按 value 实际类型兜底，仍只写白名单 key。
            switch entry.value {
            case .string(let s)?: defaults.set(s, forKey: key)
            case .bool(let b)?: defaults.set(b, forKey: key)
            case .int(let i)?: defaults.set(i, forKey: key)
            case .double(let d)?: defaults.set(d, forKey: key)
            case nil:
                guard let b64 = entry.dataBase64, let data = Data(base64Encoded: b64) else { return false }
                defaults.set(data, forKey: key)
            }
        }
        return true
    }

    /// 自动备份检查：进设置/进本面板时调用。距上次成功备份超过 24 小时
    /// （或从未备份）且开关开着、服务器已配置时自动备份一次。
    func autoBackupIfNeeded() async {
        guard autoEnabled, !isBusy, isConfigured else { return }
        if let last = lastBackupDate, Date().timeIntervalSince(last) < Self.autoInterval {
            return
        }
        await backupNow()
    }

    static func displayTime(_ iso: String?) -> String {
        guard let iso, !iso.isEmpty else { return "—" }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let date = withFraction.date(from: iso) ?? plain.date(from: iso) else { return iso }
        return displayDate(date)
    }

    static func displayDate(_ date: Date?) -> String {
        guard let date else { return "从未" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}

// MARK: 面板

struct BackupSettingsView: View {
    @ObservedObject private var manager = LocalBackupManager.shared
    @State private var confirmRestore = false

    var body: some View {
        ScreenScaffold(title: "本地备份") {
            await manager.refreshStatus()
        } content: {
            statusPanel
            actionPanel
            contentPanel
        }
        .task {
            await manager.refreshStatus()
            await manager.autoBackupIfNeeded()
        }
        .confirmationDialog("从服务器最新备份恢复？", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("确认恢复", role: .destructive) {
                Task { await manager.restoreLatest() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会用服务器最新一份备份覆盖本机的待办、喝水、饮食、睡眠与外观设置。只写白名单数据，不碰 Token。")
        }
    }

    private var statusPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "备份状态", symbol: "clock.arrow.circlepath")
                MetricRow(label: "上次备份（本机记录）",
                          value: LocalBackupManager.displayDate(manager.lastBackupDate))
                if let latest = manager.status?.latest {
                    MetricRow(label: "服务器最新版本",
                              value: LocalBackupManager.displayTime(latest.createdAt))
                    if let device = latest.deviceName, !device.isEmpty {
                        MetricRow(label: "备份设备", value: device)
                    }
                } else if manager.status != nil {
                    MetricRow(label: "服务器最新版本", value: "暂无备份", valueColor: Palette.amber)
                } else {
                    MetricRow(label: "服务器最新版本", value: "读取中…", valueColor: Palette.dim)
                }
                if let count = manager.status?.versionCount {
                    MetricRow(label: "服务器版本数", value: "\(count)")
                }
                if let serverTime = manager.status?.serverTime {
                    MetricRow(label: "服务器时间", value: LocalBackupManager.displayTime(serverTime))
                }
                if let notice = manager.lastNotice {
                    ResultBanner(symbol: "checkmark.seal.fill", color: Palette.green,
                                 title: "完成", detail: notice)
                }
                if let error = manager.lastError {
                    ResultBanner(symbol: "exclamationmark.triangle.fill", color: Palette.red,
                                 title: "出错", detail: error)
                }
            }
        }
    }

    private var actionPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "操作", symbol: "arrow.triangle.2.circlepath")
                HStack(spacing: 8) {
                    Button {
                        Task { await manager.backupNow() }
                    } label: {
                        HStack(spacing: 6) {
                            if manager.isBusy {
                                ProgressView().controlSize(.small).tint(Palette.bg)
                            } else {
                                Image(systemName: "arrow.up.circle.fill")
                            }
                            Text(manager.isBusy ? "处理中…" : "手动备份")
                                .font(Typo.ui(12.5, .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Palette.cyan.opacity(manager.isBusy ? 0.4 : 1),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(Palette.bg)
                    }
                    .buttonStyle(.plain)
                    .disabled(manager.isBusy)

                    Button {
                        confirmRestore = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("恢复最新")
                                .font(Typo.ui(12.5, .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Palette.amber.opacity(manager.isBusy ? 0.08 : 0.16),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(Palette.amber)
                    }
                    .buttonStyle(.plain)
                    .disabled(manager.isBusy)
                }

                Toggle(isOn: Binding(
                    get: { manager.autoEnabled },
                    set: { manager.autoEnabled = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动备份（每日一次）")
                            .font(Typo.ui(12.5, .medium))
                            .foregroundStyle(Palette.text)
                        Text("默认开。iOS 后台定时不可靠，所以在打开设置或本页时检查：距上次成功备份超过 24 小时就自动备份一次。")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Palette.cyan)
            }
        }
    }

    private var contentPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "备份内容", symbol: "list.bullet.clipboard")
                Text("包含：待办、喝水、饮食、睡眠（按天记录）、外观设置，以及 alltime. 前缀的本地数据（预留）。")
                    .font(Typo.ui(11.5))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                Text("不包含：Token 与服务器地址（在 Keychain 里，绝不备份）；日记草稿目前未持久化，暂不在备份内，落盘后自动纳入。")
                    .font(Typo.ui(11.5))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                Text("恢复时只写回上述白名单数据，服务器返回的其它 key 一律跳过。")
                    .font(Typo.mono(9.5))
                    .foregroundStyle(Palette.dim.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
