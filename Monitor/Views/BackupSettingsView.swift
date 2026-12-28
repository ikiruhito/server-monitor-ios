import SwiftUI
import UIKit

// MARK: - AllTime 第7步：手机本地备份定时同步（设置栏）
//
// 只收集显式白名单键（与后端定版一致，白名单外整单 400 拒绝，绝不多带）：
//   精确：lifeos.todos、appearanceMode
//   日期：lifeos.water/diet/sleep.YYYY-MM-DD
//   alltime. 仅：settings/preferences/language/locale/theme/appearance/
//                display/backup.enabled/backup.auto/notifications.enabled
// 键名含敏感词（token/password/secret 等）一律不收集。Token 在 Keychain，绝不备份。
// 日记草稿未持久化且不在白名单内，暂不备份。
// 自动备份默认开：不承诺后台定时，打开设置/本页时检查，每日最多一次。

// MARK: 契约模型
// GET  backup/status  -> {latest, versions, server_time}
// POST backup/upload  {device_name, created_at, payload:{entries:{key:{type,value/data_base64}}}}
//                     -> {stored, is_latest, conflict, revision, deduped}
// GET  backup/latest  -> latest 完整 payload；无备份 404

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
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try? c.decode(String.self, forKey: .type)
        value = try? c.decode(LocalBackupValue.self, forKey: .value)
        dataBase64 = try? c.decode(String.self, forKey: .dataBase64)
    }
}

struct LocalBackupPayload: Decodable {
    let entries: [String: LocalBackupEntry]?
}

struct LocalBackupVersionInfo: Decodable {
    let id: Flex?
    let revision: Flex?
    let deviceName: String?
    let createdAt: String?
    let entryCount: Int?
    enum CodingKeys: String, CodingKey {
        case id, revision
        case deviceName = "device_name"
        case createdAt = "created_at"
        case entryCount = "key_count"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decodeIfPresent(Flex.self, forKey: .id)
        revision = try? c.decodeIfPresent(Flex.self, forKey: .revision)
        deviceName = try? c.decodeIfPresent(String.self, forKey: .deviceName)
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        if let raw = try? c.decodeIfPresent(Flex.self, forKey: .entryCount) {
            entryCount = raw.isUnknown ? nil : raw.int
        } else {
            entryCount = nil
        }
        if (id == nil || id?.isUnknown == true || id?.display.isEmpty == true),
           (revision == nil || revision?.isUnknown == true || revision?.display.isEmpty == true),
           (deviceName == nil || deviceName?.isEmpty == true),
           (createdAt == nil || createdAt?.isEmpty == true),
           entryCount == nil {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "备份版本信息为空")
        }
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
        latest = try c.decodeIfPresent(LocalBackupVersionInfo.self, forKey: .latest)
        if let list = try? c.decodeIfPresent([LocalBackupVersionInfo].self, forKey: .versions) {
            versions = list
            versionCount = list.count
        } else if let raw = try? c.decodeIfPresent(Flex.self, forKey: .versions),
                  !raw.isUnknown,
                  let count = raw.int {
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
    let revision: Flex?
    let deduped: Bool?
    let message: String?
    enum CodingKeys: String, CodingKey {
        case stored, conflict, revision, deduped, message
        case isLatest = "is_latest"
    }
}

struct LocalBackupLatest: Decodable {
    let deviceName: String?
    let createdAt: String?
    let revision: Flex?
    let payload: LocalBackupPayload?
    let entries: [String: LocalBackupEntry]?
    enum CodingKeys: String, CodingKey {
        case payload, entries, revision
        case deviceName = "device_name"
        case createdAt = "created_at"
    }
    var resolvedEntries: [String: LocalBackupEntry]? {
        payload?.entries ?? entries
    }
}

/// 恢复前本地快照（存 UserDefaults alltime.backup.preRestore，不在上传白名单内）。
struct LocalBackupSnapshot: Decodable {
    let createdAt: String?
    let entries: [String: LocalBackupEntry]?
    enum CodingKeys: String, CodingKey {
        case entries
        case createdAt = "created_at"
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
    @Published private(set) var lastNoticeIsWarning = false
    @Published private(set) var conflictWarning: String? = UserDefaults.standard.string(forKey: "alltime.backup.conflict") {
        didSet {
            let defaults = UserDefaults.standard
            if let value = conflictWarning, !value.isEmpty {
                defaults.set(value, forKey: "alltime.backup.conflict")
            } else {
                defaults.removeObject(forKey: "alltime.backup.conflict")
            }
        }
    }
    /// 已拉取、待二次确认的恢复预览（键数/版本时间先展示，确认后才写）。
    @Published private(set) var pendingRestore: LocalBackupLatest?
    /// 二次确认期间占用 isBusy 的归属标记，取消时必须释放，避免永久卡死。
    private var restoreConfirmArmed = false
    @Published private(set) var isStatusRefreshing = false
    private var statusRefreshQueued = false
    private var statusGeneration = 0
    private var isAutoBackupRunning = false

    /// 缓存已解码的恢复前快照，避免 body 每次求值都做 JSON 解码。
    private var cachedPreRestore: LocalBackupSnapshot?
    private var didLoadPreRestore = false

    // 本地元数据：均不在上传白名单内，只本地用，绝不上传。
    private let lastAtKey = "alltime.backup.lastAt"
    private let lastErrorKey = "alltime.backup.lastError"
    private let lastErrorAtKey = "alltime.backup.lastErrorAt"
    private let autoFailureAtKey = "alltime.backup.autoFailureAt"
    private let preRestoreKey = "alltime.backup.preRestore"
    /// 自动开关存 alltime.backup.auto，在白名单内，随备份同步。
    private let autoKey = "alltime.backup.auto"
    static let autoInterval: TimeInterval = 24 * 3600

    private init() {}

    /// 自动备份默认开（合理默认）：从未设置过即为开。
    var autoEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: autoKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: autoKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: autoKey)
            objectWillChange.send()
        }
    }

    var lastBackupDate: Date? {
        let ts = UserDefaults.standard.double(forKey: lastAtKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    var lastFailure: (date: Date, reason: String)? {
        let ts = UserDefaults.standard.double(forKey: lastErrorAtKey)
        guard ts > 0, let reason = UserDefaults.standard.string(forKey: lastErrorKey),
              !reason.isEmpty else { return nil }
        return (Date(timeIntervalSince1970: ts), reason)
    }

    var preRestoreSnapshot: LocalBackupSnapshot? {
        if didLoadPreRestore { return cachedPreRestore }
        didLoadPreRestore = true
        guard let data = UserDefaults.standard.data(forKey: preRestoreKey) else {
            cachedPreRestore = nil
            return nil
        }
        if let decoded = try? JSONDecoder().decode(LocalBackupSnapshot.self, from: data) {
            cachedPreRestore = decoded
        } else {
            cachedPreRestore = LocalBackupSnapshot(createdAt: nil, entries: nil)
        }
        return cachedPreRestore
    }

    /// 清除 Token / 重置全部时调用：清理旧服务器的内存态与本地备份元数据，避免残留。
    func resetForLogout() {
        statusGeneration &+= 1
        statusRefreshQueued = false
        status = nil
        lastError = nil
        lastNotice = nil
        lastNoticeIsWarning = false
        conflictWarning = nil
        pendingRestore = nil
        if restoreConfirmArmed {
            restoreConfirmArmed = false
            isBusy = false
        }
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: lastAtKey)
        defaults.removeObject(forKey: lastErrorKey)
        defaults.removeObject(forKey: lastErrorAtKey)
        defaults.removeObject(forKey: autoFailureAtKey)
        defaults.removeObject(forKey: preRestoreKey)
        didLoadPreRestore = false
        cachedPreRestore = nil
    }

    var isConfigured: Bool { SuperAppAPI(config: AppStore.shared.config) != nil }

    // MARK: 白名单（与后端定版逐字对齐）

    private static let exactKeys: Set<String> = [
        "lifeos.todos",
        AppearanceMode.storageKey, // appearanceMode
        "alltime.settings",
        "alltime.preferences",
        "alltime.language",
        "alltime.locale",
        "alltime.theme",
        "alltime.appearance",
        "alltime.display",
        "alltime.backup.enabled",
        "alltime.backup.auto",
        "alltime.notifications.enabled",
    ]

    private static let sensitiveWords = [
        "token", "password", "passwd", "secret", "credential",
        "apikey", "api_key", "auth", "private", "keychain",
    ]

    static func isWhitelisted(_ key: String) -> Bool {
        let lower = key.lowercased()
        if sensitiveWords.contains(where: { lower.contains($0) }) { return false }
        if exactKeys.contains(key) { return true }
        // 日期模式 lifeos.water/diet/sleep.YYYY-MM-DD（严格校验格式）
        for prefix in ["lifeos.water.", "lifeos.diet.", "lifeos.sleep."] where key.hasPrefix(prefix) {
            return isDateSuffix(String(key.dropFirst(prefix.count)))
        }
        return false
    }

    private static func isDateSuffix(_ s: String) -> Bool {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) })
        else { return false }
        let f = Self.dayFormatter
        guard let date = f.date(from: s) else { return false }
        // 严格回写校验，拒绝 2024-02-31 之类不存在的日历日期
        return f.string(from: date) == s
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

    /// 是否含业务数据（待办、按天的喝水/饮食/睡眠）。外观/语言等设置键不算业务数据，
    /// 避免本地无业务数据却上传一份只有设置的备份。
    private func hasBusinessData(_ entries: [String: [String: Any]]) -> Bool {
        for (key, encoded) in entries {
            let isBusinessKey = key == "lifeos.todos"
                || ["lifeos.water.", "lifeos.diet.", "lifeos.sleep."].contains { key.hasPrefix($0) }
            guard isBusinessKey, Self.isNonEmptyEncoded(encoded) else { continue }
            return true
        }
        return false
    }

    private static func isNonEmptyEncoded(_ encoded: [String: Any]) -> Bool {
        guard let type = encoded["type"] as? String else { return false }
        switch type {
        case "string":
            guard let s = encoded["value"] as? String else { return false }
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return false }
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                if let arr = obj as? [Any] { return !arr.isEmpty }
                if let dict = obj as? [String: Any] { return !dict.isEmpty }
                if let str = obj as? String { return !str.isEmpty }
            }
            return true
        case "data":
            guard let b64 = encoded["data_base64"] as? String,
                  let data = Data(base64Encoded: b64) else { return false }
            guard !data.isEmpty else { return false }
            if let obj = try? JSONSerialization.jsonObject(with: data) {
                if let arr = obj as? [Any] { return !arr.isEmpty }
                if let dict = obj as? [String: Any] { return !dict.isEmpty }
                if let str = obj as? String { return !str.isEmpty }
            }
            return true
        case "json":
            guard let b64 = encoded["data_base64"] as? String,
                  let data = Data(base64Encoded: b64),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { return false }
            if let arr = obj as? [Any] { return !arr.isEmpty }
            if let dict = obj as? [String: Any] { return !dict.isEmpty }
            if let s = obj as? String { return !s.isEmpty }
            return true
        case "date":
            guard let s = encoded["value"] as? String else { return false }
            return !s.isEmpty
        case "bool":
            return (encoded["value"] as? Bool) != nil
        case "int":
            return (encoded["value"] as? Int) != nil
        case "double":
            return (encoded["value"] as? Double) != nil
        default:
            return false
        }
    }

    private static func encode(_ raw: Any) -> [String: Any]? {
        if let s = raw as? String { return ["type": "string", "value": s] }
        if let data = raw as? Data {
            return ["type": "data", "data_base64": data.base64EncodedString()]
        }
        if let date = raw as? Date {
            return ["type": "date", "value": Self.isoPlain.string(from: date)]
        }
        if let num = raw as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return ["type": "bool", "value": num.boolValue]
            }
            let objCType = String(cString: num.objCType)
            if objCType == "f" || objCType == "d" {
                return ["type": "double", "value": num.doubleValue]
            }
            return ["type": "int", "value": Int(num.int64Value)]
        }
        if JSONSerialization.isValidJSONObject(raw),
           let data = try? JSONSerialization.data(withJSONObject: raw) {
            return ["type": "json", "data_base64": data.base64EncodedString()]
        }
        return nil
    }

    // MARK: 状态

    func refreshStatus() async {
        statusGeneration &+= 1
        if isStatusRefreshing {
            statusRefreshQueued = true
            while isStatusRefreshing {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            return
        }
        isStatusRefreshing = true
        defer { isStatusRefreshing = false }
        repeat {
            statusRefreshQueued = false
            let generation = statusGeneration
            await performStatusRefresh(generation: generation)
        } while statusRefreshQueued
    }

    private func performStatusRefresh(generation: Int) async {
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            if generation == statusGeneration {
                status = nil
                lastError = "还没配置服务器，读不了备份状态"
            }
            return
        }
        do {
            let r: (data: LocalBackupStatus, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.backupStatus)
            guard generation == statusGeneration else { return }
            status = r.data
            let statusRelatedFailure = lastError?.hasPrefix("读取备份状态失败") == true
                || lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true
                || lastError == "服务器上还没有备份"
                || lastError?.hasPrefix("本机没什么可备份的，服务器上已有备份") == true
                || lastError?.hasPrefix("本机没什么可备份的，服务器备份状态暂未确认") == true
            if statusRelatedFailure {
                lastError = nil
            }
        } catch let e as SuperAppAPIError {
            if Self.isCancellation(e) || generation != statusGeneration { return }
            lastError = status != nil
                ? "读取备份状态失败，显示上次备份状态：服务器响应异常，请稍后重试"
                : "读取备份状态失败：服务器响应异常，请稍后重试"
        } catch {
            if Self.isCancellation(error) || generation != statusGeneration { return }
            lastError = status != nil
                ? "读取备份状态失败，显示上次备份状态：未能连接服务器，请稍后重试"
                : "读取备份状态失败：未能连接服务器，请稍后重试"
        }
    }

    // MARK: 备份

    func backupNow() async {
        guard !isBusy else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            recordFailure("还没配置服务器，没法备份")
            return
        }
        lastNotice = nil
        lastNoticeIsWarning = false
        if conflictWarning != nil { conflictWarning = nil }
        isBusy = true
        defer { isBusy = false }

        let (entries, skipped) = collectEntries()
        if !hasBusinessData(entries) {
            await refreshStatus()
            guard !Task.isCancelled else { return }
            if lastError?.hasPrefix("读取备份状态失败") == true
                || lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true { return }
            if status?.latest != nil {
                recordFailure("本机没什么可备份的，服务器上已有备份，不会上传空数据。请先点「恢复最新」把数据恢复到本机。")
            } else if status?.versionCount != 0 {
                recordFailure("本机没什么可备份的，服务器备份状态暂未确认，未上传空数据")
            } else {
                recordFailure("本机没什么可备份的")
            }
            return
        }

        if let sizeData = try? JSONSerialization.data(withJSONObject: entries),
           sizeData.count > 2 * 1024 * 1024 {
            recordFailure("备份数据过大（\(sizeData.count / 1024) KB），已中止上传，请清理大体积数据")
            return
        }

        let body: [String: Any] = [
            "device_name": UIDevice.current.model,
            "created_at": Self.isoPlain.string(from: Date()),
            "payload": ["entries": entries],
        ]

        do {
            let r: (data: LocalBackupUploadResult, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.backupUpload, body: body, timeout: 60)
            let result = r.data

            if result.conflict == true || result.isLatest == false {
                conflictWarning = "服务器上已有更新的备份，这次上传的不是最新版"
                    + (result.revision.flatMap { (flex: Flex) -> String? in flex.isUnknown ? nil : flex.display }.map { (value: String) -> String in "（版本 \(value)）" } ?? "")
                    + "。建议先恢复最新版确认数据，再决定是否重新备份。"
                clearFailure()
                await refreshStatus()
                lastNotice = nil
                return
            }

            if result.deduped == true {
                conflictWarning = nil
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastAtKey)
                objectWillChange.send()
                clearFailure()
                UserDefaults.standard.removeObject(forKey: autoFailureAtKey)
                var notice = "内容和服务器上的一样，不用重复备份"
                if let revision = result.revision, !revision.isUnknown { notice += " · 版本 \(revision.display)" }
                if skipped > 0 { notice += "，有 \(skipped) 项不支持，已跳过" }
                await refreshStatus()
                let statusUnknown = lastError?.hasPrefix("读取备份状态失败") == true
                    || lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true
                lastNotice = notice
                lastNoticeIsWarning = statusUnknown
                return
            }

            guard result.stored == true else {
                lastNotice = nil
                lastNoticeIsWarning = false
                recordFailure("服务器未确认保存，本次备份未完成，请稍后重试")
                return
            }

            conflictWarning = nil
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastAtKey)
            objectWillChange.send()
            clearFailure()
            UserDefaults.standard.removeObject(forKey: autoFailureAtKey)
            var notice = "备份成功：\(entries.count) 项"
            if let revision = result.revision, !revision.isUnknown { notice += " · 版本 \(revision.display)" }
            if skipped > 0 { notice += "，有 \(skipped) 项不支持，已跳过" }
            await refreshStatus()
            guard !Task.isCancelled else { return }
            let statusUnknown = lastError?.hasPrefix("读取备份状态失败") == true
                || lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true
            if statusUnknown {
                lastNotice = "备份已上传，但服务器备份状态暂未确认，请稍后重新读取"
                lastNoticeIsWarning = true
            } else {
                lastNotice = notice
                lastNoticeIsWarning = false
            }
        } catch let e as SuperAppAPIError {
            if Self.isCancellation(e) { return }
            recordFailure("备份失败：服务器响应异常，请稍后重试")
        } catch {
            if Self.isCancellation(error) { return }
            recordFailure("备份失败：未能完成上传，请稍后重试")
        }
    }

    /// 自动备份检查：打开设置/本页时调用（不做后台定时）。
    /// 距上次成功超过 24 小时（或从未成功）且开关开、已配置时备份一次，每日最多一次。
    /// 本地为空且服务器有备份时禁止自动上传空数据，提示恢复。
    func autoBackupIfNeeded() async {
        guard autoEnabled, !isBusy, isConfigured, conflictWarning == nil else { return }
        if let last = lastBackupDate, Date().timeIntervalSince(last) < Self.autoInterval {
            return
        }
        let autoFailureAt = UserDefaults.standard.double(forKey: autoFailureAtKey)
        if autoFailureAt > 0, Date().timeIntervalSince1970 - autoFailureAt < 3600 {
            return
        }
        let (entries, _) = collectEntries()
        if !hasBusinessData(entries) {
            await refreshStatus()
            guard !Task.isCancelled, !isBusy else { return }
            let refreshFailed = lastError?.hasPrefix("读取备份状态失败") == true
                || lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true
            if !refreshFailed, status?.latest != nil {
                clearFailure()
                lastNotice = "本机没什么可备份的，服务器上已有备份，已跳过自动备份，免得空数据覆盖。请到「本地备份」点「恢复最新」。"
                lastNoticeIsWarning = true
                objectWillChange.send()
            }
            return
        }
        if let last = lastBackupDate, Date().timeIntervalSince(last) < Self.autoInterval {
            return
        }
        isAutoBackupRunning = true
        await backupNow()
        isAutoBackupRunning = false
    }

    // MARK: 恢复（先预览，二次确认后才写；写前本地快照可回退）

    func prepareRestore() async {
        guard !isBusy else { return }
        pendingRestore = nil
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            recordFailure("还没配置服务器，没法恢复")
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let r: (data: LocalBackupLatest, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.backupLatest)
            let payloadEntries = r.data.payload?.entries
            let topEntries = r.data.entries
            guard payloadEntries != nil || topEntries != nil else {
                recordFailure("读取最新备份失败：服务器响应异常，请稍后重试")
                return
            }
            if let payloadEntries, let topEntries,
               payloadEntries.isEmpty && !topEntries.isEmpty {
                recordFailure("读取最新备份失败：服务器响应异常，请稍后重试")
                return
            }
            guard let resolvedEntries = r.data.resolvedEntries else {
                recordFailure("读取最新备份失败：服务器响应异常，请稍后重试")
                return
            }
            guard !resolvedEntries.isEmpty else {
                recordFailure("服务器上的最新备份是空的，没有恢复任何数据")
                return
            }
            let writableEntries = resolvedEntries.filter { Self.canApply($0.value, to: $0.key) }
            guard !writableEntries.isEmpty else {
                recordFailure("服务器最新备份里没有能恢复的数据（\(resolvedEntries.count) 项不支持），没有恢复任何数据")
                return
            }
            pendingRestore = r.data
            lastNotice = nil
            lastNoticeIsWarning = false
            clearFailure()
        } catch let e as SuperAppAPIError {
            if Self.isCancellation(e) { return }
            if Self.isNotFound(e) {
                status = nil
                lastError = nil
                recordFailure("服务器上还没有备份")
            } else {
                recordFailure("读取最新备份失败：服务器响应异常，请稍后重试")
            }
        } catch {
            if Self.isCancellation(error) { return }
            recordFailure("读取最新备份失败：未能获取备份内容，请稍后重试")
        }
    }

    func cancelPendingRestore() {
        pendingRestore = nil
        if restoreConfirmArmed {
            restoreConfirmArmed = false
            isBusy = false
        }
    }

    func beginConfirmRestore() -> LocalBackupLatest? {
        guard let pending = pendingRestore else { return nil }
        guard !isBusy else {
            pendingRestore = nil
            recordFailure("有备份任务正在进行，先等它完成再恢复")
            return nil
        }
        isBusy = true
        restoreConfirmArmed = true
        pendingRestore = nil
        return pending
    }

    func confirmRestore(_ pending: LocalBackupLatest) async {
        restoreConfirmArmed = false
        guard isBusy else { return }
        defer { isBusy = false }

        guard let resolvedEntries = pending.resolvedEntries else {
            conflictWarning = nil
            lastNotice = nil
            lastNoticeIsWarning = false
            recordFailure("恢复失败：备份内容未知，数据没有改动")
            return
        }
        let writableCount = resolvedEntries.filter { Self.canApply($0.value, to: $0.key) }.count
        guard writableCount > 0 else {
            conflictWarning = nil
            lastNotice = nil
            lastNoticeIsWarning = false
            let total = resolvedEntries.count
            let detail = total == 0 ? "备份里没有可恢复的内容" : "\(total) 项无法恢复"
            recordFailure("恢复失败：\(detail)，数据没有改动")
            return
        }

        guard savePreRestoreSnapshot() else {
            recordFailure("恢复前快照保存失败，已取消恢复")
            return
        }
        let (restored, skipped) = applyEntries(resolvedEntries)

        if restored == 0 {
            conflictWarning = nil
            lastNotice = nil
            lastNoticeIsWarning = false
            let detail = skipped > 0 ? "\(skipped) 项无法恢复" : "备份里没有可恢复的内容"
            recordFailure("恢复失败：\(detail)，数据没有改动")
            return
        }

        conflictWarning = nil
        clearFailure()
        var notice = "恢复完成：写入 \(restored) 项"
        if skipped > 0 { notice += "，跳过 \(skipped) 项" }
        notice += "。恢复前的数据已存本地快照，可在本页回退。待办/健康等数据可能需要重启 App 后生效"
        lastNotice = notice
        lastNoticeIsWarning = skipped > 0
        objectWillChange.send()
    }

    func rollbackToPreRestore() {
        guard !isBusy else { return }
        guard let snapshot = preRestoreSnapshot else {
            recordFailure("没有可回退的快照")
            return
        }
        guard let entries = snapshot.entries else {
            recordFailure("恢复前快照不完整，没有回退")
            return
        }
        if !entries.isEmpty {
            let writable = entries.filter { Self.canApply($0.value, to: $0.key) }
            guard !writable.isEmpty else {
                recordFailure("恢复前快照里没有可恢复的内容，没有回退")
                return
            }
        }
        let (currentEntries, _) = collectEntries()
        let defaults = UserDefaults.standard
        var removed = 0
        for key in currentEntries.keys {
            defaults.removeObject(forKey: key)
            removed += 1
        }
        let (restored, skipped) = applyEntries(entries)
        clearFailure()
        var notice = "已回退到恢复前快照：清理 \(removed) 项当前备份范围内的数据，写回 \(restored) 项"
        if skipped > 0 { notice += "，跳过 \(skipped) 项（快照中该项损坏或类型不支持，已不保留恢复后的值）" }
        notice += "。待办/健康等数据可能需要重启 App 后生效"
        lastNotice = notice
        lastNoticeIsWarning = skipped > 0
        objectWillChange.send()
    }

    private func savePreRestoreSnapshot() -> Bool {
        let (entries, _) = collectEntries()
        let snapshot: [String: Any] = [
            "created_at": Self.isoPlain.string(from: Date()),
            "entries": entries,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: snapshot) else { return false }
        UserDefaults.standard.set(data, forKey: preRestoreKey)
        didLoadPreRestore = false
        cachedPreRestore = nil
        return true
    }

    private func applyEntries(_ entries: [String: LocalBackupEntry]) -> (restored: Int, skipped: Int) {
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
        return (restored, skipped)
    }

    static func canApply(_ entry: LocalBackupEntry, to key: String) -> Bool {
        guard isWhitelisted(key) else { return false }
        switch entry.type {
        case "string":
            guard case .string? = entry.value else { return false }
        case "bool":
            guard case .bool? = entry.value else { return false }
        case "int":
            switch entry.value {
            case .int?:
                break
            case .double(let d)?:
                guard Int(exactly: d) != nil else { return false }
            default:
                return false
            }
        case "double":
            switch entry.value {
            case .double?:
                break
            case .int?:
                break
            default:
                return false
            }
        case "date":
            guard case .string(let s)? = entry.value,
                  Self.isoPlain.date(from: s) != nil else { return false }
        case "data":
            guard let b64 = entry.dataBase64, Data(base64Encoded: b64) != nil else { return false }
        case "json":
            guard let b64 = entry.dataBase64,
                  let data = Data(base64Encoded: b64),
                  let obj = try? JSONSerialization.jsonObject(with: data),
                  let cleaned = Self.strippingNulls(obj),
                  PropertyListSerialization.propertyList(cleaned, isValidFor: .binary) else { return false }
        default:
            return false
        }
        return true
    }

    private static func strippingNulls(_ value: Any) -> Any? {
        if value is NSNull { return nil }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (key, item) in dict {
                if let cleaned = strippingNulls(item) { out[key] = cleaned }
            }
            return out
        }
        if let arr = value as? [Any] {
            var out: [Any] = []
            out.reserveCapacity(arr.count)
            for item in arr {
                guard let cleaned = strippingNulls(item) else { return nil }
                out.append(cleaned)
            }
            return out
        }
        return value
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
            case .int(let i)?:
                defaults.set(i, forKey: key)
            case .double(let d)?:
                guard let i = Int(exactly: d) else { return false }
                defaults.set(i, forKey: key)
            default:
                return false
            }
        case "double":
            switch entry.value {
            case .double(let d)?:
                defaults.set(d, forKey: key)
            case .int(let i)?:
                defaults.set(Double(i), forKey: key)
            default:
                return false
            }
        case "date":
            guard case .string(let s)? = entry.value,
                  let date = Self.isoPlain.date(from: s) else { return false }
            defaults.set(date, forKey: key)
        case "data":
            guard let b64 = entry.dataBase64, let data = Data(base64Encoded: b64) else { return false }
            defaults.set(data, forKey: key)
        case "json":
            guard let b64 = entry.dataBase64, let data = Data(base64Encoded: b64),
                  let obj = try? JSONSerialization.jsonObject(with: data),
                  let cleaned = Self.strippingNulls(obj),
                  PropertyListSerialization.propertyList(cleaned, isValidFor: .binary) else { return false }
            defaults.set(cleaned, forKey: key)
        default:
            return false
        }
        return true
    }

    private static func isNotFound(_ e: SuperAppAPIError) -> Bool {
        if case .http(let code) = e { return code == 404 }
        let code = (e.code ?? "").uppercased()
        return code.contains("404") || code.contains("NOT_FOUND") || code.contains("NO_BACKUP")
    }

    private func clearFailure() {
        let keepStatusError = lastError?.hasPrefix("读取备份状态失败") == true
            || lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true
        if !keepStatusError {
            lastError = nil
        }
        UserDefaults.standard.removeObject(forKey: lastErrorKey)
        UserDefaults.standard.removeObject(forKey: lastErrorAtKey)
        objectWillChange.send()
    }

    private func recordFailure(_ reason: String) {
        let keepStatusError = lastError?.hasPrefix("读取备份状态失败") == true
            || lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true
        if keepStatusError {
            lastNotice = reason
            lastNoticeIsWarning = true
        } else {
            lastError = reason
            lastNotice = nil
            lastNoticeIsWarning = false
        }
        UserDefaults.standard.set(reason, forKey: lastErrorKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastErrorAtKey)
        if isAutoBackupRunning {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: autoFailureAtKey)
        }
        objectWillChange.send()
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let u = error as? URLError, u.code == .cancelled { return true }
        return Task.isCancelled
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        ISO8601DateFormatter()
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = TimeZone.current
        f.dateFormat = "HH:mm"
        return f
    }()

    static func displayTime(_ iso: String?) -> String {
        guard let iso, !iso.isEmpty else { return "—" }
        guard let date = Self.isoFractional.date(from: iso) ?? Self.isoPlain.date(from: iso),
              date.timeIntervalSince1970 > 0 else { return "—" }
        return displayDate(date)
    }

    static func displayDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        guard date.timeIntervalSince1970 > 0 else { return "—" }
        if Calendar.current.isDateInToday(date) {
            return "今天 " + Self.timeFormatter.string(from: date)
        }
        return Self.dateTimeFormatter.string(from: date)
    }
}

// MARK: 面板

struct BackupSettingsView: View {
    @ObservedObject private var manager = LocalBackupManager.shared
    @State private var confirmRollback = false
    @State private var showRestoreConfirm = false

    var body: some View {
        ScreenScaffold(title: "本地备份") {
            await manager.refreshStatus()
        } content: {
            statusPanel
            actionPanel
        }
        .task {
            await manager.refreshStatus()
            await manager.autoBackupIfNeeded()
        }
        .confirmationDialog(
            "恢复服务器最新备份？",
            isPresented: $showRestoreConfirm,
            titleVisibility: .visible
        ) {
            Button("确认恢复", role: .destructive) {
                guard let pending = manager.beginConfirmRestore() else { return }
                Task { await manager.confirmRestore(pending) }
            }
            Button("取消", role: .cancel) { manager.cancelPendingRestore() }
        } message: {
            Text(restorePreviewText)
        }
        .onChange(of: manager.pendingRestore != nil) { hasPending in
            showRestoreConfirm = hasPending
        }
        .onChange(of: showRestoreConfirm) { shown in
            if !shown {
                DispatchQueue.main.async {
                    if manager.pendingRestore != nil { manager.cancelPendingRestore() }
                }
            }
        }
        .confirmationDialog("回退到恢复前快照？", isPresented: $confirmRollback, titleVisibility: .visible) {
            Button("确认回退", role: .destructive) { manager.rollbackToPreRestore() }
                .disabled(manager.preRestoreSnapshot?.entries == nil)
            Button("取消", role: .cancel) {}
        } message: {
            Text(rollbackPreviewText)
        }
    }

    private var restorePreviewText: String {
        guard let pending = manager.pendingRestore else { return "没有待确认的恢复内容" }
        guard let entries = pending.resolvedEntries else { return "备份内容未知，无法恢复" }
        let writable = entries.filter { LocalBackupManager.canApply($0.value, to: $0.key) }.count
        var text = "将恢复 \(writable) 项数据（共 \(entries.count) 项，不支持的内容会跳过）"
        text += "，备份时间 \(LocalBackupManager.displayTime(pending.createdAt))"
        if let device = pending.deviceName, !device.isEmpty { text += "，来自 \(device)" }
        text += "。将覆盖本机对应的待办、喝水、饮食、睡眠，以及外观、语言、主题、通知和自动备份设置；其他本机数据不受影响。恢复前会自动保存当前数据快照，可在本页回退。不会修改访问令牌。"
        return text
    }

    private var rollbackPreviewText: String {
        guard let snapshot = manager.preRestoreSnapshot else { return "没有快照" }
        guard let entries = snapshot.entries else { return "快照格式不完整，无法回退" }
        if entries.isEmpty {
            return "快照时间 \(LocalBackupManager.displayTime(snapshot.createdAt))，共 0 项。将清空当前所有可备份的待办、健康记录和相关设置。"
        }
        return "快照时间 \(LocalBackupManager.displayTime(snapshot.createdAt))，共 \(entries.count) 项。会覆盖当前对应的待办、健康记录和相关设置，并移除快照中不存在的同类当前数据。访问令牌不受影响。"
    }

    private var statusPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "本机与服务器备份", symbol: "clock.arrow.circlepath")
                Text("本机数据可上传到服务器版本备份；恢复前快照仅保存在本机。备份内容不包含访问令牌。")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                MetricRow(label: "本机上次备份成功",
                          value: manager.lastBackupDate.map { LocalBackupManager.displayDate($0) }
                              ?? (UserDefaults.standard.object(forKey: "alltime.backup.lastAt") == nil ? "从未" : "—"))
                    .monospacedDigit()
                if let latest = manager.status?.latest,
                   manager.lastError != "服务器上还没有备份" {
                    let staleStatus = manager.isStatusRefreshing
                        || !manager.isConfigured
                        || (manager.lastError != nil
                            && manager.lastError != "服务器上还没有备份"
                            && manager.lastError != "本机没什么可备份的"
                            && manager.lastError?.hasPrefix("本机没什么可备份的，服务器上已有备份") != true)
                    MetricRow(label: staleStatus ? "服务器上次备份" : "服务器最新备份",
                              value: LocalBackupManager.displayTime(latest.createdAt))
                        .monospacedDigit()
                    if let device = latest.deviceName, !device.isEmpty {
                        MetricRow(label: staleStatus ? "上次备份设备" : "备份设备", value: device)
                    }
                    if let revision = latest.revision, !revision.isUnknown, !revision.display.isEmpty {
                        MetricRow(label: staleStatus ? "上次备份版本号" : "备份版本号", value: revision.display)
                            .monospacedDigit()
                    }
                    if let entryCount = latest.entryCount {
                        MetricRow(label: staleStatus ? "上次备份条目数" : "备份条目数", value: "\(entryCount)")
                            .monospacedDigit()
                    }
                } else if manager.status != nil,
                          manager.isConfigured,
                          !(manager.lastError?.hasPrefix("读取备份状态失败") == true)
                            && !(manager.lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true),
                          !manager.isStatusRefreshing,
                          manager.status?.latest == nil,
                          manager.status?.versionCount == 0,
                          (manager.lastError == nil
                            || manager.lastError == "服务器上还没有备份"
                            || manager.lastError?.hasPrefix("本机没什么可备份的") == true) {
                    ResultBanner(symbol: "clock.arrow.circlepath", color: Palette.warn, title: "还没有备份", detail: "先手动备份一次，服务器有版本后会显示在这里。")
                } else if manager.status != nil,
                          !(manager.lastError?.hasPrefix("读取备份状态失败") == true)
                            && !(manager.lastError?.hasPrefix("还没配置服务器，读不了备份状态") == true),
                          !manager.isStatusRefreshing,
                          (manager.status?.versionCount != 0 || !manager.isConfigured),
                          (manager.lastError == nil
                            || manager.lastError == "服务器上还没有备份"
                            || manager.lastError?.hasPrefix("本机没什么可备份的") == true) {
                    ResultBanner(symbol: "exclamationmark.triangle.fill", color: Palette.warn,
                                 title: "暂时无法确认服务器备份状态",
                                 detail: "服务器返回的备份状态不完整，不会把未知当作没有备份。")
                    Button("重新读取备份状态") {
                        Task { await manager.refreshStatus() }
                    }
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: 44)
                } else if manager.status == nil, let error = manager.lastError,
                          error.hasPrefix("读取备份状态失败") || error.hasPrefix("还没配置服务器，读不了备份状态") {
                    ResultBanner(symbol: "exclamationmark.triangle.fill", color: Palette.warn,
                                 title: "暂时无法获取服务器备份状态", detail: "未确认是否已有备份，不会把读取失败当作没有备份。")
                    Button("重新读取备份状态") {
                        Task { await manager.refreshStatus() }
                    }
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: 44)
                } else if manager.lastError == nil {
                    ATLoadingRow(text: "正在读取服务器备份状态…")
                } else if manager.lastError != "服务器上还没有备份",
                          manager.lastError?.hasPrefix("读取备份状态失败") != true,
                          manager.lastError?.hasPrefix("还没配置服务器，读不了备份状态") != true {
                    Button("重新读取备份状态") {
                        Task { await manager.refreshStatus() }
                    }
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: 44)
                }
                if let count = manager.status?.versionCount,
                   !manager.isStatusRefreshing,
                   ((count > 0 && manager.lastError != "服务器上还没有备份")
                    || (count == 0
                        && manager.isConfigured
                        && manager.status?.latest == nil
                        && manager.lastError?.hasPrefix("读取备份状态失败") != true
                        && manager.lastError?.hasPrefix("还没配置服务器，读不了备份状态") != true
                        && (manager.lastError == nil
                            || manager.lastError == "服务器上还没有备份"
                            || manager.lastError?.hasPrefix("本机没什么可备份的") == true))) {
                    MetricRow(label: (!manager.isConfigured
                        || (manager.lastError != nil
                            && manager.lastError != "服务器上还没有备份"
                            && manager.lastError != "本机没什么可备份的"
                            && manager.lastError?.hasPrefix("本机没什么可备份的，服务器上已有备份") != true)) ? "服务器上次版本数" : "服务器版本数",
                              value: "\(count)")
                        .monospacedDigit()
                }
                if manager.status != nil, let error = manager.lastError,
                   error.hasPrefix("读取备份状态失败")
                    || error.hasPrefix("还没配置服务器，读不了备份状态") {
                    ResultBanner(symbol: "exclamationmark.triangle.fill", color: Palette.warn,
                                 title: "服务器备份状态更新失败",
                                 detail: manager.status?.latest != nil
                                    ? "上面显示的是上次获取的数据，尚未确认服务器最新状态。"
                                    : (manager.status?.versionCount == 0
                                        ? "上次获取到服务器还没有备份，当前尚未确认最新状态。"
                                        : "上次获取到的状态不完整，当前尚未确认最新状态。"))
                    Button("重新读取备份状态") {
                        Task { await manager.refreshStatus() }
                    }
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: 44)
                }
                if let warning = manager.conflictWarning {
                    ResultBanner(symbol: "exclamationmark.triangle.fill", color: Palette.warn,
                                 title: "备份冲突", detail: warning)
                }
                if let failure = manager.lastFailure,
                   manager.lastError != failure.reason {
                    ResultBanner(symbol: "exclamationmark.triangle.fill", color: Palette.danger,
                                 title: "上次操作未完成",
                                 detail: "\(LocalBackupManager.displayDate(failure.date))：\(failure.reason)")
                }
                if let notice = manager.lastNotice {
                    ResultBanner(
                        symbol: manager.lastNoticeIsWarning ? "exclamationmark.triangle.fill" : "checkmark.seal.fill",
                        color: manager.lastNoticeIsWarning ? Palette.warn : Palette.ok,
                        title: manager.lastNoticeIsWarning ? "提示" : "完成",
                        detail: notice
                    )
                }
                if let error = manager.lastError,
                   !error.hasPrefix("读取备份状态失败"),
                   !error.hasPrefix("还没配置服务器，读不了备份状态"),
                   !(error == "服务器上还没有备份" && manager.status != nil) {
                    let isEmptyBackup = error == "服务器上还没有备份"
                    ResultBanner(symbol: isEmptyBackup ? "tray" : "exclamationmark.triangle.fill",
                                 color: isEmptyBackup ? Palette.warn : Palette.danger,
                                 title: isEmptyBackup ? "服务器还没有备份" : "操作未完成", detail: isEmptyBackup ? "可以先点「手动备份」，把本机数据保存到服务器。" : error)
                }
            }
        }
    }

    private var actionPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "备份与恢复", symbol: "arrow.triangle.2.circlepath")
                Text("手动备份会把本机数据保存为服务器版本；恢复会把服务器最新版本写回本机，确认前不会修改数据。")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                VStack(spacing: Space.sm) {
                    Button {
                        Task { await manager.backupNow() }
                    } label: {
                        HStack(spacing: Space.xs) {
                            if manager.isBusy {
                                ProgressView().controlSize(.small).tint(Palette.bg)
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: "arrow.up.circle.fill")
                            }
                            Text(manager.isBusy ? "处理中…" : "手动备份")
                                .font(Typo.bodyText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Space.sm)
                        .frame(minHeight: 44)
                        .background(Palette.accent.opacity(manager.isBusy ? 0.4 : 1),
                                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(manager.isBusy ? "正在处理备份" : "手动备份")
                    .accessibilityHint("立即将本机可备份数据上传到服务器")
                    .disabled(manager.isBusy)

                    Button {
                        Task { await manager.prepareRestore() }
                    } label: {
                        HStack(spacing: Space.xs) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("恢复最新")
                                .font(Typo.bodyText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Space.sm)
                        .frame(minHeight: 44)
                        .background(Palette.accent.opacity(manager.isBusy ? 0.08 : 0.14),
                                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .foregroundStyle(Palette.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("恢复最新备份")
                    .accessibilityHint("先预览服务器备份内容，确认后才会写入")
                    .disabled(manager.isBusy)
                    .opacity(manager.isBusy ? 0.45 : 1)
                }

                if let snapshot = manager.preRestoreSnapshot {
                    Button {
                        confirmRollback = true
                    } label: {
                        HStack(spacing: Space.xs) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                            Text("回退到恢复前快照（\(LocalBackupManager.displayTime(snapshot.createdAt))）")
                                .font(Typo.bodyText)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .padding(.vertical, Space.sm)
                        .background(Palette.stroke.opacity(0.45),
                                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .foregroundStyle(Palette.text)
                    }
                    .buttonStyle(.plain)
                    .disabled(manager.isBusy)
                    .opacity(manager.isBusy ? 0.45 : 1)
                    .accessibilityLabel("回退到恢复前快照，\(LocalBackupManager.displayTime(snapshot.createdAt))")
                    .accessibilityHint("需要再次确认，会将数据回退到恢复前状态")
                }

                Toggle(isOn: Binding(
                    get: { manager.autoEnabled },
                    set: { manager.autoEnabled = $0 }
                )) {
                    Text("自动备份（每日最多一次）")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                }
                .tint(Palette.accent)
                .frame(minHeight: 44)
                .accessibilityHint("每天最多自动备份一次，备份内容不包含访问令牌")
            }
        }
    }

}
