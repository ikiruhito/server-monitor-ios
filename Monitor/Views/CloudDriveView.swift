import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import ImageIO

// MARK: - 容错解码工具

private func cdStr<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> String? {
    if let s = try? c.decode(String.self, forKey: k) { return s }
    if let i = try? c.decode(Int.self, forKey: k) { return String(i) }
    if let o = try? c.decode([String: String].self, forKey: k) {
        return o["message"] ?? o["error"] ?? o["code"] ?? o["detail"]
    }
    return nil
}

private func cdBool<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> Bool? {
    if let b = try? c.decode(Bool.self, forKey: k) { return b }
    if let i = try? c.decode(Int.self, forKey: k) { return i != 0 }
    if let s = try? c.decode(String.self, forKey: k) {
        switch s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "ok": return true
        case "false", "0", "no": return false
        default: return nil
        }
    }
    return nil
}

private func cdInt<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> Int? {
    if let i = try? c.decode(Int.self, forKey: k) { return i >= 0 ? i : nil }
    if let d = try? c.decode(Double.self, forKey: k) {
        guard d.isFinite, d >= 0 else { return nil }
        let t = d.rounded(.towardZero)
        return Int(exactly: t)
    }
    if let s = try? c.decode(String.self, forKey: k) {
        guard let value = Int(s), value >= 0 else { return nil }
        return value
    }
    return nil
}

private func cdInt64<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> Int64? {
    if let i = try? c.decode(Int64.self, forKey: k) { return i >= 0 ? i : nil }
    if let d = try? c.decode(Double.self, forKey: k) {
        guard d.isFinite, d >= 0 else { return nil }
        let t = d.rounded(.towardZero)
        return Int64(exactly: t)
    }
    if let s = try? c.decode(String.self, forKey: k) {
        guard let value = Int64(s), value >= 0 else { return nil }
        return value
    }
    return nil
}

private func cdDateText(_ raw: String?) -> String? {
    guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var date = parser.date(from: raw)
    if date == nil {
        parser.formatOptions = [.withInternetDateTime]
        date = parser.date(from: raw)
    }
    guard let date else { return nil }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.timeZone = .current
    let calendar = Calendar.current
    if calendar.isDateInToday(date) {
        formatter.dateFormat = "HH:mm"
    } else if calendar.component(.year, from: date) == calendar.component(.year, from: Date()) {
        formatter.dateFormat = "M月d日 HH:mm"
    } else {
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
    }
    return formatter.string(from: date)
}

private func cdCapacityText(_ bytes: Int64?) -> String? {
    guard let bytes else { return nil }
    let gbUnit = 1024.0 * 1024.0 * 1024.0
    let mbUnit = 1024.0 * 1024.0
    if Double(bytes) >= gbUnit {
        let gb = Double(bytes) / gbUnit
        if gb.rounded() == gb { return "\(Int(gb)) GB" }
        return "\(Int((Double(bytes) / mbUnit).rounded())) MB"
    }
    return Fmt.bytes(bytes)
}

private struct CDLossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

// MARK: - 模型

struct CDEmpty: Decodable {
    init() {}
}

struct CDCrumb: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let path: String?

    var id: String {
        if let p = path, !p.isEmpty { return p }
        return "root-\(name)"
    }

    enum CodingKeys: String, CodingKey { case name, path }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = cdStr(c, .name) ?? ""
        path = cdStr(c, .path)
    }
}

struct CDFileItem: Decodable, Identifiable, Hashable, Sendable {
    let itemId: String
    let name: String
    let kind: String
    let path: String?
    let sizeBytes: Int64?
    let mime: String?
    let ext: String?
    let modifiedAt: String?
    let previewable: Bool?
    let downloadable: Bool?
    let shareable: Bool?

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id", name, kind, path
        case sizeBytes = "size_bytes"
        case mime, ext, modifiedAt = "modified_at"
        case previewable, downloadable, shareable
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = cdStr(c, .itemId) ?? ""
        let rawName = cdStr(c, .name)
        name = rawName.flatMap { (raw: String) -> String? in
            raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : raw
        } ?? "未命名"
        kind = (cdStr(c, .kind) ?? "file").lowercased()
        path = cdStr(c, .path)
        sizeBytes = cdInt64(c, .sizeBytes)
        mime = cdStr(c, .mime)
        ext = cdStr(c, .ext)
        modifiedAt = cdStr(c, .modifiedAt)
        previewable = cdBool(c, .previewable)
        downloadable = cdBool(c, .downloadable)
        shareable = cdBool(c, .shareable)
    }

    var id: String { itemId.isEmpty ? (path ?? name) : itemId }
    var isDirectory: Bool { kind == "directory" || kind == "dir" || kind == "folder" }
    var canPreview: Bool { previewable ?? false }
    var canDownload: Bool { downloadable ?? true }
    var canShare: Bool { shareable ?? false }
    var extLower: String { (ext ?? "").lowercased() }
    var mimeLower: String { (mime ?? "").lowercased() }

    var displaySize: String {
        if isDirectory { return "文件夹" }
        guard let sizeBytes else { return "大小未知" }
        return Fmt.bytes(sizeBytes)
    }

    var isTextLike: Bool {
        if mimeLower.hasPrefix("text/") { return true }
        if mimeLower.contains("json") || mimeLower.contains("xml") || mimeLower.contains("javascript") { return true }
        return ["txt", "md", "markdown", "json", "csv", "log", "xml", "yml", "yaml", "ini",
                "conf", "swift", "js", "ts", "py", "html", "htm", "css", "sh", "sql", "plist"]
            .contains(extLower)
    }

    var isImageLike: Bool {
        if mimeLower.hasPrefix("image/") { return true }
        return ["png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "bmp", "tiff"].contains(extLower)
    }
}

struct CDFileListResponse: Decodable {
    let items: [CDFileItem]
    let path: String?
    let breadcrumb: [CDCrumb]?
    let quota: SuperAppCloudQuota?
    let source: String?

    enum CodingKeys: String, CodingKey { case items, path, breadcrumb, quota, source, ok, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let ok = cdBool(c, .ok)
        let message = cdStr(c, .error)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if ok != true || !message.isEmpty {
            if !message.isEmpty { throw CDError.message(message) }
            throw CDError.message(ok == false ? "文件列表加载失败" : "文件列表结果未确认，请稍后重试")
        }
        let hasItemsKey = c.contains(.items)
        let lossyItems = try? c.decode([CDLossy<CDFileItem>].self, forKey: .items)
        let itemsComplete = lossyItems.map { list in
            !list.contains { $0.value == nil }
        } ?? false
        let itemsValid = hasItemsKey && itemsComplete
        guard itemsValid, let lossy = lossyItems else {
            throw CDError.message("文件列表数据不完整，请稍后重试")
        }
        let decodedItems = lossy.compactMap(\.value)
        if decodedItems.isEmpty && ok != true {
            throw CDError.message("文件列表数据不完整，请稍后重试")
        }
        items = decodedItems
        path = cdStr(c, .path)
        if c.contains(.breadcrumb), (try? c.decodeNil(forKey: .breadcrumb)) != true {
            let lossyCrumbs = try? c.decode([CDLossy<CDCrumb>].self, forKey: .breadcrumb)
            let crumbsComplete = lossyCrumbs.map { list in
                !list.contains { $0.value == nil }
            } ?? false
            guard let crumbs = lossyCrumbs, crumbsComplete else {
                throw CDError.message("文件列表数据不完整，请稍后重试")
            }
            breadcrumb = crumbs.compactMap(\.value)
        } else {
            breadcrumb = nil
        }
        quota = try? c.decode(SuperAppCloudQuota.self, forKey: .quota)
        source = cdStr(c, .source)
    }
}

struct CDSourcesResponse: Decodable {
    let sources: [SuperAppCloudSource]?
    let ok: Bool?
    let error: String?

    enum CodingKeys: String, CodingKey { case sources, ok, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = cdBool(c, .ok)
        error = cdStr(c, .error)
        let errorText = error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !errorText.isEmpty {
            throw CDError.message(errorText)
        }
        guard ok == true else {
            throw CDError.message(ok == false ? "云盘来源加载失败" : "云盘来源结果未确认，请稍后重试")
        }
        let lossy = try? c.decodeIfPresent([CDLossy<SuperAppCloudSource>].self, forKey: .sources)
        let sourcesComplete = lossy.map { list in
            !list.contains { $0.value == nil }
        } ?? false
        guard let lossy, sourcesComplete else {
            throw CDError.message("云盘来源数据不完整，请稍后重试")
        }
        sources = lossy.compactMap(\.value)
    }
}

struct CDShareItem: Decodable, Identifiable, Sendable {
    let shareId: String
    let itemId: String?
    let fileName: String?
    let createdAt: String?
    let expiresAt: String?
    let revokedAt: String?
    let maxDownloads: Int?
    let downloadCount: Int?
    let active: Bool?

    enum CodingKeys: String, CodingKey {
        case shareId = "share_id", itemId = "item_id", fileName = "file_name"
        case createdAt = "created_at", expiresAt = "expires_at", revokedAt = "revoked_at"
        case maxDownloads = "max_downloads", downloadCount = "download_count", active
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shareId = cdStr(c, .shareId) ?? ""
        itemId = cdStr(c, .itemId)
        fileName = cdStr(c, .fileName)
        createdAt = cdStr(c, .createdAt)
        expiresAt = cdStr(c, .expiresAt)
        revokedAt = cdStr(c, .revokedAt)
        maxDownloads = cdInt(c, .maxDownloads)
        downloadCount = cdInt(c, .downloadCount)
        active = cdBool(c, .active)
    }

    // 避免后端 share_id 缺失导致 ForEach 重复 id
    var id: String {
        if !shareId.isEmpty { return shareId }
        let countPart = downloadCount.map { value in String(value) } ?? "unknown"
        return "\(itemId ?? "item")|\(createdAt ?? "")|\(countPart)"
    }

    var isRevoked: Bool {
        guard let raw = revokedAt?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !raw.isEmpty
    }
    var isExpired: Bool {
        guard let raw = expiresAt?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return false }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = parser.date(from: raw)
        if date == nil {
            parser.formatOptions = [.withInternetDateTime]
            date = parser.date(from: raw)
        }
        guard let date else { return false }
        return date <= Date()
    }
    var isActive: Bool { active == true && !isRevoked && !isExpired }
}

struct CDShareListResponse: Decodable {
    let items: [CDShareItem]
    let ok: Bool?
    let error: String?

    enum CodingKeys: String, CodingKey { case items, ok, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = cdBool(c, .ok)
        error = cdStr(c, .error)
        let errorText = error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !errorText.isEmpty {
            throw CDError.message(errorText)
        }
        guard ok == true else {
            throw CDError.message(ok == false ? "分享列表加载失败" : "分享列表结果未确认，请稍后重试")
        }
        let hasItemsKey = c.contains(.items)
        let lossyItems = try? c.decode([CDLossy<CDShareItem>].self, forKey: .items)
        let itemsComplete = lossyItems.map { list in
            !list.contains { $0.value == nil }
        } ?? false
        let itemsValid = hasItemsKey && itemsComplete
        guard itemsValid, let lossy = lossyItems else {
            throw CDError.message("分享列表数据不完整，请稍后重试")
        }
        items = lossy.compactMap(\.value)
    }
}

struct CDActionPlan: Decodable {
    let actionId: String
    let operation: String?
    let riskLevel: String?
    let summary: String?
    let requiresTypedText: Bool?
    let expiresAt: String?
    let confirmToken: String
    let status: String?

    enum CodingKeys: String, CodingKey {
        case actionId = "action_id", operation, riskLevel = "risk_level", summary
        case requiresTypedText = "requires_typed_text", expiresAt = "expires_at"
        case confirmToken = "confirm_token", status
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        actionId = cdStr(c, .actionId) ?? ""
        operation = cdStr(c, .operation)
        riskLevel = cdStr(c, .riskLevel)
        summary = cdStr(c, .summary)
        requiresTypedText = cdBool(c, .requiresTypedText)
        expiresAt = cdStr(c, .expiresAt)
        confirmToken = cdStr(c, .confirmToken) ?? ""
        status = cdStr(c, .status)
    }
}

struct CDShareResult: Decodable, Sendable {
    let url: String?
    let shareUrl: String?
    let token: String?
    let shareId: String?

    enum CodingKeys: String, CodingKey {
        case url, shareUrl = "share_url", token, shareId = "share_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = cdStr(c, .url)
        shareUrl = cdStr(c, .shareUrl)
        token = cdStr(c, .token)
        shareId = cdStr(c, .shareId)
    }

    var link: String? {
        if let shareUrl {
            let value = shareUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        if let url {
            let value = url.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }
}

struct CDActionExecute: Decodable {
    let actionId: String?
    let operation: String?
    let status: String?
    let result: CDShareResult?
    let ok: Bool?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case actionId = "action_id", operation, status, result, ok, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        actionId = cdStr(c, .actionId)
        operation = cdStr(c, .operation)
        status = cdStr(c, .status)
        result = try? c.decode(CDShareResult.self, forKey: .result)
        ok = cdBool(c, .ok)
        error = cdStr(c, .error)
    }
}

struct CDEnvelope<T: Decodable>: Decodable {
    let ok: Bool?
    let data: T?
    let error: String?

    enum CodingKeys: String, CodingKey { case ok, data, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = cdBool(c, .ok)
        data = try? c.decode(T.self, forKey: .data)
        error = cdStr(c, .error)
    }
}

enum CDError: LocalizedError {
    case notConfigured
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "尚未配置服务器地址或登录信息"
        case .message(let m): return m
        }
    }
}

// MARK: - Store

@MainActor
final class CloudDriveStore: ObservableObject {

    @Published var section: SuperAppCloudSection?
    @Published var sources: [SuperAppCloudSource] = []
    @Published var source: String = "server"
    @Published var path: String = ""
    @Published var items: [CDFileItem] = []
    @Published var breadcrumb: [CDCrumb] = []
    @Published var shares: [CDShareItem] = []
    @Published private(set) var activeShareCount: Int? = nil
    @Published var fileListQuota: SuperAppCloudQuota?
    @Published var loading: Bool = false
    @Published var sharesLoading: Bool = true
    @Published var errorText: String?
    @Published var sharesError: String?
    @Published var actionError: String?
    @Published var actionInfo: String?
    @Published var busyText: String?
    @Published private(set) var shareNeedsVerification = false
    @Published private(set) var shareNeedsVerificationItemId: String?

    private var api: SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }

    func describeError(_ error: Error) -> String {
        let raw: String
        if let e = error as? SuperAppAPIError {
            raw = e.message
        } else if let e = error as? CDError {
            raw = e.errorDescription ?? ""
        } else {
            raw = error.localizedDescription
        }
        let message = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "操作失败" : message
    }

    func acknowledgeShareVerification() {
        shareNeedsVerification = false
        shareNeedsVerificationItemId = nil
    }

    // MARK: 派生状态

    var pcSource: SuperAppCloudSource? {
        if let s = sources.first(where: { $0.id == "personal_pc" }) { return s }
        if sources.isEmpty, let list = section?.sources, let s = list.first(where: { $0.id == "personal_pc" }) { return s }
        return nil
    }

    var museSource: SuperAppCloudSource? {
        if let s = sources.first(where: { $0.id == "muse" }) { return s }
        if sources.isEmpty, let list = section?.sources, let s = list.first(where: { $0.id == "muse" }) { return s }
        return nil
    }

    var currentSource: SuperAppCloudSource? {
        if let s = sources.first(where: { $0.id == source }) { return s }
        if sources.isEmpty, let list = section?.sources, let s = list.first(where: { $0.id == source }) { return s }
        return nil
    }

    var sourceOffline: Bool {
        guard source == "personal_pc" || source == "muse" else { return false }
        guard let s = currentSource else { return false }
        if s.isReachable == false { return true }
        if s.capabilities?.browse == false { return true }
        return false
    }

    var pcOffline: Bool {
        guard source == "personal_pc" else { return false }
        if pcSource?.isReachable == false { return true }
        if pcSource?.capabilities?.browse == false { return true }
        return false
    }

    var canUpload: Bool {
        if source == "server" { return true }
        if sourceOffline { return false }
        guard source == "muse" || source == "personal_pc" else { return false }
        return currentSource?.capabilities?.upload == true
    }

    var canModify: Bool {
        if source == "server" { return true }
        if sourceOffline { return false }
        guard source == "muse" || source == "personal_pc" else { return false }
        return currentSource?.capabilities?.delete == true
    }

    var pcLastSeenText: String {
        guard let s = pcSource, let v = s.lastSeenAt, !v.isEmpty else { return "未知" }
        return cdDateText(v) ?? "未知"
    }

    var currentLastSeenText: String {
        guard let s = currentSource, let v = s.lastSeenAt, !v.isEmpty else { return "未知" }
        return cdDateText(v) ?? "未知"
    }

    func sourceLabel(for id: String, fallback: String) -> String {
        if let s = sources.first(where: { $0.id == id }), let l = s.label, !l.isEmpty { return l }
        if sources.isEmpty, let list = section?.sources,
           let s = list.first(where: { $0.id == id }), let l = s.label, !l.isEmpty { return l }
        return fallback
    }

    /// 从外部持久化状态恢复当前位置（切 tab 视图重建后不丢来源/路径）
    func applyPersistedLocation(source: String, path: String) {
        let nextSource = source.isEmpty ? self.source : source
        if nextSource != self.source || path != self.path {
            items = []
            breadcrumb = []
            fileListQuota = nil
            fileListErrorText = nil
            fileListLoadedSource = nil
            fileListLoadedPath = nil
            syncErrorText()
            loadGeneration += 1
        }
        self.source = nextSource
        self.path = path
    }

    // MARK: 加载

    func reload() async {
        guard !loading else { return }
        loading = true
        await loadOverview()
        await loadSources()
        if sourceOffline {
            let offlineText = "当前来源离线，无法加载文件列表"
            let sameLocation = fileListLoadedSource == source && fileListLoadedPath == path
            if sameLocation || !(items.isEmpty && breadcrumb.isEmpty && fileListQuota == nil) {
                fileListErrorText = "刷新失败，当前显示的是上次文件列表，可能已过期：\(offlineText)"
            } else {
                fileListErrorText = offlineText
            }
            syncErrorText()
        } else {
            await loadFiles()
        }
        await loadShares()
        if loadFilesActive == 0 {
            loading = false
        }
        loadingOwnedByReload = false
    }

    func loadOverview() async {
        guard let api = api else {
            if section == nil {
                overviewErrorText = "尚未配置服务器地址"
            } else {
                overviewErrorText = "刷新失败，当前显示的是上次云盘概览，可能已过期：尚未配置服务器地址"
            }
            syncErrorText()
            return
        }
        do {
            let res: (data: SuperAppCloudSection, meta: SuperAppMeta?) = try await api.get("cloud/overview")
            section = res.data
            if let list = res.data.sources {
                sourcesLoaded = true
                if sources.isEmpty {
                    sources = list
                    sourcesErrorText = nil
                }
            }
            overviewErrorText = nil
            syncErrorText()
        } catch {
            let detail = describeError(error)
            if section == nil {
                overviewErrorText = "云盘概览加载失败：\(detail)"
            } else {
                overviewErrorText = "刷新失败，当前显示的是上次云盘概览，可能已过期：\(detail)"
            }
            syncErrorText()
        }
    }

    func loadSources() async {
        guard let api = api else {
            if sources.isEmpty, let list = section?.sources, !list.isEmpty {
                sources = list
            }
            if sources.isEmpty && !sourcesLoaded && (section?.sources?.isEmpty ?? true) {
                sourcesErrorText = "尚未配置服务器地址"
            } else {
                sourcesErrorText = "刷新失败，当前显示的是上次来源列表，可能已过期：尚未配置服务器地址"
            }
            syncErrorText()
            return
        }
        do {
            let res: (data: CDSourcesResponse, meta: SuperAppMeta?) = try await api.get("cloud/sources")
            let sourceError = res.data.error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if res.data.ok != true {
                let base = sourceError.isEmpty
                    ? (res.data.ok == false ? "云盘来源加载失败" : "云盘来源结果未确认，请稍后重试")
                    : sourceError
                if sources.isEmpty, let list = section?.sources, !list.isEmpty {
                    sources = list
                }
                if sources.isEmpty && !sourcesLoaded && (section?.sources?.isEmpty ?? true) {
                    sourcesErrorText = base
                } else {
                    sourcesErrorText = "刷新失败，当前显示的是上次来源列表，可能已过期：\(base)"
                }
                syncErrorText()
                return
            }
            guard let list = res.data.sources else {
                if sources.isEmpty {
                    sourcesErrorText = "云盘来源数据不完整，请稍后重试"
                } else {
                    sourcesErrorText = "刷新失败，当前显示的是上次来源列表，可能已过期：云盘来源数据不完整，请稍后重试"
                }
                syncErrorText()
                return
            }
            sources = list
            if list.isEmpty {
                if section != nil {
                    overviewErrorText = nil
                }
                section = nil
            }
            sourcesLoaded = true
            sourcesErrorText = nil
            syncErrorText()
        } catch {
            let detail = describeError(error)
            if sources.isEmpty, let list = section?.sources, !list.isEmpty {
                sources = list
            }
            if sources.isEmpty && !sourcesLoaded && (section?.sources?.isEmpty ?? true) {
                if error is CDError {
                    sourcesErrorText = detail
                } else {
                    sourcesErrorText = "云盘来源加载失败：\(detail)"
                }
            } else {
                sourcesErrorText = "刷新失败，当前显示的是上次来源列表，可能已过期：\(detail)"
            }
            syncErrorText()
        }
    }

    private var loadGeneration = 0
    private var sharesGeneration = 0
    private var loadFilesActive = 0
    private var loadingOwnedByReload = false
    var fileListLoadedSource: String?
    var fileListLoadedPath: String?
    private var sourcesLoaded = false
    private var sharesLoaded = false
    private(set) var fileListErrorText: String?
    private var sourcesErrorText: String?
    private var overviewErrorText: String?

    private func syncErrorText() {
        var messages: [String] = []
        for value in [fileListErrorText, sourcesErrorText, overviewErrorText, sharesError] {
            if let text = value?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty,
               !messages.contains(text) {
                messages.append(text)
            }
        }
        errorText = messages.isEmpty ? nil : messages.joined(separator: "；")
    }

    @discardableResult
    func loadFiles() async -> Bool {
        loadGeneration += 1
        let gen = loadGeneration
        if items.isEmpty && breadcrumb.isEmpty && fileListQuota == nil {
            fileListErrorText = nil
            syncErrorText()
        }
        guard let api = api else {
            let sameLocation = fileListLoadedSource == source && fileListLoadedPath == path
            if sameLocation || !(items.isEmpty && breadcrumb.isEmpty && fileListQuota == nil) {
                fileListErrorText = "刷新失败，当前显示的是上次文件列表，可能已过期：尚未配置服务器地址"
            } else {
                fileListErrorText = "尚未配置服务器地址"
            }
            syncErrorText()
            return false
        }
        let reqSource = source
        let reqPath = path
        if !loading {
            loadingOwnedByReload = false
            loading = true
        } else if loadFilesActive == 0 && !loadingOwnedByReload {
            // 进入 loadFiles 前 loading 已为 true，说明由 reload() 持有 loading
            loadingOwnedByReload = true
        }
        loadFilesActive += 1
        defer {
            loadFilesActive -= 1
            if loadFilesActive == 0 && !loadingOwnedByReload {
                loading = false
            }
        }
        do {
            let query = [
                URLQueryItem(name: "source", value: reqSource),
                URLQueryItem(name: "path", value: reqPath),
                URLQueryItem(name: "limit", value: "50")
            ]
            let res: (data: CDFileListResponse, meta: SuperAppMeta?) =
                try await api.get("cloud/files", query: query)
            // 只接受最新一次请求的结果，避免旧目录/旧来源覆盖新数据
            guard gen == loadGeneration else { return false }
            items = res.data.items
            breadcrumb = res.data.breadcrumb ?? []
            fileListQuota = res.data.quota
            fileListLoadedSource = reqSource
            fileListLoadedPath = reqPath
            fileListErrorText = nil
            syncErrorText()
            return true
        } catch {
            guard gen == loadGeneration else { return false }
            // 刷新失败保留已有文件，配合上方内联错误与重试行；首次加载时 items 仍为空
            let detail = describeError(error)
            let sameLocation = fileListLoadedSource == reqSource && fileListLoadedPath == reqPath
            if sameLocation || !(items.isEmpty && breadcrumb.isEmpty && fileListQuota == nil) {
                fileListErrorText = "刷新失败，当前显示的是上次文件列表，可能已过期：\(detail)"
            } else if error is CDError {
                fileListErrorText = detail
            } else {
                fileListErrorText = "文件列表加载失败：\(detail)"
            }
            syncErrorText()
            return false
        }
    }

    @discardableResult
    func loadShares() async -> Bool {
        sharesGeneration += 1
        defer { syncErrorText() }
        guard let api = api else {
            sharesLoading = false
            if shares.isEmpty && !sharesLoaded {
                sharesError = "尚未配置服务器地址"
            } else {
                sharesError = "刷新失败，当前显示的是上次分享列表，可能已过期：尚未配置服务器地址"
            }
            activeShareCount = nil
            return false
        }
        let gen = sharesGeneration
        sharesLoading = true
        defer {
            if gen == sharesGeneration { sharesLoading = false }
        }
        do {
            let res: (data: CDShareListResponse, meta: SuperAppMeta?) =
                try await api.get("cloud/shares", query: [URLQueryItem(name: "limit", value: "50")])
            guard gen == sharesGeneration else { return false }
            if res.data.ok != true {
                let shareError = res.data.error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let base = shareError.isEmpty
                    ? (res.data.ok == false ? "分享列表加载失败" : "分享列表结果未确认，请稍后重试")
                    : shareError
                // 失败或 ok 缺失时保留已有列表，避免把未确认结果冒充成「暂无分享」
                if shares.isEmpty && !sharesLoaded {
                    sharesError = base
                } else {
                    sharesError = "刷新失败，当前显示的是上次分享列表，可能已过期：\(base)"
                }
                activeShareCount = nil
                return false
            }
            shares = res.data.items
            sharesLoaded = true
            let hasUnknownActive = res.data.items.contains { item in
                guard !item.isRevoked, !item.isExpired else { return false }
                if item.active == nil { return true }
                if item.active == true,
                   let raw = item.expiresAt?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !raw.isEmpty {
                    return cdDateText(raw) == nil
                }
                return false
            }
            if hasUnknownActive {
                activeShareCount = nil
            } else {
                activeShareCount = res.data.items.reduce(0) { $0 + ($1.isActive ? 1 : 0) }
            }
            sharesError = nil
            return true
        } catch {
            guard gen == sharesGeneration else { return false }
            // 分享列表失败不阻塞主流程，但要让用户可见
            let detail = describeError(error)
            if shares.isEmpty && !sharesLoaded {
                if error is CDError {
                    sharesError = detail
                } else {
                    sharesError = "分享列表加载失败：\(detail)"
                }
            } else {
                sharesError = "刷新失败，当前显示的是上次分享列表，可能已过期：\(detail)"
            }
            activeShareCount = nil
            return false
        }
    }

    // MARK: 导航

    func selectSource(_ id: String) {
        guard id != source, busyText == nil else { return }
        source = id
        path = ""
        items = []
        breadcrumb = []
        fileListQuota = nil
        fileListErrorText = nil
        fileListLoadedSource = nil
        fileListLoadedPath = nil
        syncErrorText()
        actionError = nil
        actionInfo = nil
        // 让在途的旧来源请求失效，避免其回写覆盖新来源
        loadGeneration += 1
        if sourceOffline {
            fileListErrorText = "当前来源离线，无法加载文件列表"
            syncErrorText()
            loading = false
            return
        }
        Task { await loadFiles() }
    }

    func openFolder(_ item: CDFileItem) async {
        guard item.isDirectory, busyText == nil else { return }
        if let p = item.path, !p.isEmpty {
            path = p
        } else if path.isEmpty {
            path = item.name
        } else {
            path = path + "/" + item.name
        }
        items = []
        breadcrumb = []
        fileListQuota = nil
        fileListLoadedSource = nil
        fileListLoadedPath = nil
        await loadFiles()
    }

    func openCrumb(_ crumb: CDCrumb) async {
        guard busyText == nil else { return }
        path = crumb.path ?? ""
        items = []
        breadcrumb = []
        fileListQuota = nil
        fileListLoadedSource = nil
        fileListLoadedPath = nil
        await loadFiles()
    }

    func goToRoot() async {
        guard !path.isEmpty, busyText == nil else { return }
        path = ""
        items = []
        breadcrumb = []
        fileListQuota = nil
        fileListLoadedSource = nil
        fileListLoadedPath = nil
        await loadFiles()
    }

    func goUp() async {
        guard !path.isEmpty, busyText == nil else { return }
        var comps = path.split(separator: "/").map(String.init)
        if !comps.isEmpty { comps.removeLast() }
        path = comps.joined(separator: "/")
        items = []
        breadcrumb = []
        fileListQuota = nil
        fileListLoadedSource = nil
        fileListLoadedPath = nil
        await loadFiles()
    }

    // MARK: plan / execute

    private func planAction(operation: String, target: [String: Any], params: [String: Any]) async throws -> CDActionPlan {
        guard let api = api else { throw CDError.notConfigured }
        let body: [String: Any] = ["operation": operation, "target": target, "params": params]
        let res: (data: CDActionPlan, meta: SuperAppMeta?) = try await api.post("actions/plan", body: body)
        guard !res.data.confirmToken.isEmpty else { throw CDError.message("未获取到确认令牌") }
        return res.data
    }

    private func executeAction(_ plan: CDActionPlan, typedText: String?) async throws -> CDActionExecute {
        guard let api = api else { throw CDError.notConfigured }
        var body: [String: Any] = ["action_id": plan.actionId, "confirm_token": plan.confirmToken]
        if let t = typedText, !t.isEmpty { body["typed_text"] = t }
        let res: (data: CDActionExecute, meta: SuperAppMeta?) = try await api.post("actions/execute", body: body)
        let execError = res.data.error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if res.data.ok == false || !execError.isEmpty {
            throw CDError.message(execError.isEmpty ? "操作未完成，请刷新后核对结果" : execError)
        }
        if let status = res.data.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           ["failed", "failure", "error", "rejected", "cancelled", "canceled"].contains(status) {
            throw CDError.message("操作未完成，请刷新后核对结果")
        }
        return res.data
    }

    func createFolder(name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            actionError = "文件夹名称不能为空"
            return
        }
        actionError = nil
        actionInfo = nil
        busyText = "创建文件夹…"
        defer { busyText = nil }
        do {
            let plan = try await planAction(
                operation: "cloud.folder.create",
                target: ["source": source, "path": path, "name": trimmed],
                params: [:]
            )
            let exec = try await executeAction(plan, typedText: nil)
            let status = exec.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let confirmed = ["success", "succeeded", "successful", "completed", "complete", "executed", "done", "ok", "applied"].contains(status)
            guard confirmed else {
                actionError = "创建文件夹结果未能确认，请刷新文件列表后核对"
                await loadFiles()
                return
            }
            actionInfo = "已创建文件夹「\(trimmed)」"
            await loadFiles()
        } catch {
            actionError = describeError(error)
        }
    }

    func rename(item: CDFileItem, newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.name else {
            actionError = "新名称无效"
            return
        }
        actionError = nil
        actionInfo = nil
        busyText = "重命名…"
        defer { busyText = nil }
        do {
            let plan = try await planAction(
                operation: "cloud.file.rename",
                target: ["source": source, "item_id": item.itemId, "path": item.path ?? path, "new_name": trimmed],
                params: [:]
            )
            let exec = try await executeAction(plan, typedText: nil)
            let status = exec.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let confirmed = ["success", "succeeded", "successful", "completed", "complete", "executed", "done", "ok", "applied"].contains(status)
            guard confirmed else {
                actionError = "重命名结果未能确认，请刷新文件列表后核对"
                await loadFiles()
                return
            }
            actionInfo = "已重命名为「\(trimmed)」"
            await loadFiles()
        } catch {
            actionError = describeError(error)
        }
    }

    func delete(item: CDFileItem, typedText: String) async {
        actionError = nil
        actionInfo = nil
        busyText = "删除中…"
        defer { busyText = nil }
        do {
            let plan = try await planAction(
                operation: "cloud.delete",
                target: ["source": source, "item_id": item.itemId, "path": item.path ?? path, "name": item.name],
                params: [:]
            )
            let exec = try await executeAction(plan, typedText: typedText)
            let status = exec.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let confirmed = ["success", "succeeded", "successful", "completed", "complete", "executed", "done", "ok", "applied"].contains(status)
            guard confirmed else {
                actionError = "删除结果未能确认，请刷新文件列表后核对"
                await loadFiles()
                return
            }
            actionInfo = "已删除「\(item.name)」"
            await loadFiles()
            await loadShares()
        } catch {
            actionError = describeError(error)
        }
    }

    func createShare(item: CDFileItem) async -> CDShareResult? {
        actionError = nil
        actionInfo = nil
        busyText = "创建分享…"
        defer { busyText = nil }
        do {
            let plan = try await planAction(
                operation: "cloud.share.create",
                target: ["source": "server", "item_id": item.itemId],
                params: ["expires_in_s": 604800]
            )
            let exec: CDActionExecute
            do {
                exec = try await executeAction(plan, typedText: nil)
            } catch let e as CDError {
                throw e
            } catch {
                // 请求已发出后网络或响应异常均无法确认服务端是否已建分享，禁止直接重试创建
                shareNeedsVerification = true
                shareNeedsVerificationItemId = item.itemId
                actionError = "分享结果未能确认，请关闭本页，在「我的分享」中核对，避免重复创建"
                return nil
            }
            await loadShares()
            let link = exec.result?.link ?? ""
            shareNeedsVerification = link.isEmpty
            shareNeedsVerificationItemId = link.isEmpty ? item.itemId : nil
            actionInfo = link.isEmpty ? nil : "分享已创建"
            return exec.result
        } catch {
            actionError = describeError(error)
            return nil
        }
    }

    func revokeShare(_ share: CDShareItem) async {
        actionError = nil
        actionInfo = nil
        busyText = "撤销分享…"
        defer { busyText = nil }
        do {
            let plan = try await planAction(
                operation: "cloud.share.revoke",
                target: ["share_id": share.shareId],
                params: [:]
            )
            let exec = try await executeAction(plan, typedText: nil)
            let status = exec.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let confirmed = ["success", "succeeded", "successful", "completed", "complete", "executed", "done", "ok", "applied"].contains(status)
            guard confirmed else {
                actionError = "撤销分享结果未能确认，请刷新分享列表后核对"
                await loadShares()
                return
            }
            actionInfo = "已撤销分享"
            await loadShares()
        } catch {
            actionError = describeError(error)
        }
    }

    // MARK: 原始字节通道

    /// 用 URLComponents 构造绝对 URL，避免双斜杠与未编码字符问题
    private func rawURL(path: String, query: [URLQueryItem]) -> URL? {
        guard let base = AppStore.shared.config.baseURL else { return nil }
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        var basePath = comps.path
        while basePath.hasSuffix("/") { basePath.removeLast() }
        let endpoint = SuperAppEndpoint.base.hasPrefix("/") ? SuperAppEndpoint.base : "/" + SuperAppEndpoint.base
        let sub = path.hasPrefix("/") ? path : "/" + path
        comps.path = basePath + endpoint + sub
        if !query.isEmpty { comps.queryItems = query }
        return comps.url
    }

    private func authorizedRequest(url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        let token = AppStore.shared.config.token
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    func fetchContent(itemId: String, source: String, disposition: String, confirmToken: String?) async throws -> Data {
        let query = [
            URLQueryItem(name: "source", value: source),
            URLQueryItem(name: "disposition", value: disposition)
        ]
        guard let url = rawURL(path: "cloud/files/\(itemId)/content", query: query) else {
            throw CDError.message("服务器地址无效")
        }
        var req = authorizedRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 60
        if let c = confirmToken, !c.isEmpty {
            req.setValue(c, forHTTPHeaderField: "X-Cloud-Confirm")
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw CDError.message("网络响应异常")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CDError.message("文件内容暂时读不到（错误码 \(http.statusCode)），请稍后重试")
        }
        return data
    }

    private func uploadContent(data: Data, name: String, source: String, path: String, confirmToken: String) async throws {
        let query = [
            URLQueryItem(name: "source", value: source),
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "name", value: name)
        ]
        guard let url = rawURL(path: "cloud/files", query: query) else {
            throw CDError.message("服务器地址无效")
        }
        var req = authorizedRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.setValue(confirmToken, forHTTPHeaderField: "X-Cloud-Confirm")

        let (respData, response) = try await URLSession.shared.upload(for: req, from: data)
        guard let http = response as? HTTPURLResponse else {
            throw CDError.message("网络响应异常")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CDError.message("上传失败（错误码 \(http.statusCode)），请稍后重试")
        }
        // 严格校验 envelope：无法解析也视为失败，避免吞掉服务端错误
        guard let env = try? JSONDecoder().decode(CDEnvelope<CDEmpty>.self, from: respData) else {
            throw CDError.message("上传结果未能确认，请刷新文件列表后核对，勿重复上传")
        }
        let envError = env.error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if env.ok == false || !envError.isEmpty {
            throw CDError.message(envError.isEmpty ? "上传被拒绝" : envError)
        }
        guard env.ok == true else {
            throw CDError.message("上传结果未能确认，请刷新文件列表后核对，勿重复上传")
        }
    }

    func download(item: CDFileItem) async throws -> URL {
        let plan = try await planAction(
            operation: "cloud.download",
            target: ["source": source, "item_id": item.itemId, "name": item.name],
            params: [:]
        )
        let data = try await fetchContent(
            itemId: item.itemId,
            source: source,
            disposition: "attachment",
            confirmToken: plan.confirmToken
        )
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cloud-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = item.name.isEmpty ? "download" : item.name.replacingOccurrences(of: "/", with: "_")
        let fileURL = dir.appendingPathComponent(safeName)
        try await Task.detached(priority: .userInitiated) {
            try data.write(to: fileURL, options: .atomic)
        }.value
        return fileURL
    }

    private func uploadData(data: Data, name: String, refresh: Bool = true) async -> String? {
        let limit: Int64 = 50 * 1024 * 1024
        actionInfo = nil
        defer { busyText = nil }
        do {
            guard Int64(data.count) <= limit else {
                throw CDError.message("文件超过 50MiB 上限，暂不支持上传")
            }
            busyText = "准备上传 \(name)…"
            let plan = try await planAction(
                operation: "cloud.upload",
                target: ["source": source, "path": path, "name": name, "size_bytes": data.count],
                params: [:]
            )
            busyText = "上传中 \(name)（\(Fmt.bytes(Int64(data.count)))）…"
            do {
                try await uploadContent(data: data, name: name, source: source, path: path, confirmToken: plan.confirmToken)
            } catch let e as CDError {
                throw e
            } catch {
                throw CDError.message("上传结果未能确认，请刷新文件列表后核对，勿重复上传")
            }
            actionInfo = "已上传「\(name)」"
            if refresh { await loadFiles() }
            return nil
        } catch {
            let message = describeError(error)
            actionError = message
            return message
        }
    }

    func uploadPicked(url: URL, refresh: Bool = true) async {
        actionError = nil
        actionInfo = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        let limit: Int64 = 50 * 1024 * 1024

        do {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize, Int64(size) > limit {
                throw CDError.message("文件超过 50MiB 上限，暂不支持上传")
            }
            busyText = "读取文件 \(name)…"
            // 后台线程读取，避免主线程阻塞
            let data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
            _ = await uploadData(data: data, name: name, refresh: refresh)
        } catch {
            actionError = describeError(error)
            busyText = nil
        }
    }

    func uploadPickedPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        actionError = nil
        actionInfo = nil
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: Date())

        var failures: [String] = []
        var unconfirmed: [String] = []
        var successCount = 0
        for (index, item) in items.enumerated() {
            busyText = "读取照片 \(index + 1)/\(items.count)…"
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw CDError.message("无法读取所选照片")
                }
                let rawExt = item.supportedContentTypes.first?.preferredFilenameExtension
                let ext: String
                if let rawExt, !rawExt.isEmpty {
                    ext = rawExt
                } else {
                    ext = "jpg"
                }
                let name = "IMG_\(stamp)_\(index + 1).\(ext)"
                if let err = await uploadData(data: data, name: name, refresh: false) {
                    if err.contains("上传结果未能确认") {
                        unconfirmed.append(name)
                    } else {
                        failures.append("\(name)：\(err)")
                    }
                } else {
                    successCount += 1
                }
            } catch {
                failures.append("第 \(index + 1) 张：\(describeError(error))")
            }
        }
        if successCount > 0 || !unconfirmed.isEmpty {
            await loadFiles()
        }
        busyText = nil
        var messages: [String] = []
        if !unconfirmed.isEmpty {
            messages.append("\(unconfirmed.count) 张照片上传结果未确认，请刷新文件列表核对，勿重复上传")
        }
        if !failures.isEmpty {
            messages.append("部分照片上传失败：" + failures.joined(separator: "；"))
        }
        if successCount > 0 && !messages.isEmpty {
            messages.append("另有 \(successCount) 张已成功")
        }
        actionError = messages.isEmpty ? nil : messages.joined(separator: "。")
        actionInfo = successCount > 0 && messages.isEmpty ? "已上传 \(successCount) 张照片" : nil
    }
}

// MARK: - 主视图

private struct CDUploadFailure: Identifiable {
    let id = UUID()
    let name: String
    let url: URL
    let message: String
    let source: String
    let path: String
}

@MainActor
struct CloudDriveModuleView: View {

    @StateObject private var store = CloudDriveStore()
    @SceneStorage("perf3.clouddrive.source") private var savedSource: String = "server"
    @SceneStorage("perf3.clouddrive.path") private var savedPath: String = ""
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var showImporter = false
    @State private var showPhotoPicker = false
    @State private var pickedPhotoItems: [PhotosPickerItem] = []
    @State private var detailItem: CDFileItem?
    @State private var uploadFailures: [CDUploadFailure] = []
    @State private var shareToRevoke: CDShareItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.groupGap) {
                    sourcePicker
                    statusLine
                    if sourceDisconnected {
                        offlinePanel
                    } else {
                        browserPanel
                    }
                    sharesPanel
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.top, Space.md)
                .padding(.bottom, 120)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("云盘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await store.reload() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(Palette.accent)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .disabled(store.loading)
                    .accessibilityLabel("刷新云盘")
                }
            }
            .refreshable { await store.reload() }
            .task { @MainActor in
                store.applyPersistedLocation(source: savedSource, path: savedPath)
                await store.reload()
            }
            .onChange(of: store.source) { _, newValue in
                savedSource = newValue
                uploadFailures.removeAll { !$0.message.contains("上传结果未能确认") }
            }
            .onChange(of: store.path) { _, newValue in
                savedPath = newValue
                uploadFailures.removeAll { !$0.message.contains("上传结果未能确认") }
            }
            .onChange(of: store.items) { _, items in
                uploadFailures.removeAll { failure in
                    let messageMatched = failure.message.contains("上传结果未能确认") || failure.message.contains("刷新后未找到该文件")
                    guard messageMatched else { return false }
                    let sameSource = failure.source == store.source
                    let samePath = failure.path == store.path
                    let loadedSourceMatches = store.fileListLoadedSource == store.source
                    let loadedPathMatches = store.fileListLoadedPath == store.path
                    let fileListErrorAbsent = store.fileListErrorText == nil && store.errorText == nil
                    let notLoading = !store.loading
                    let sourceConnected = !sourceDisconnected
                    guard sameSource, samePath, loadedSourceMatches, loadedPathMatches, fileListErrorAbsent, notLoading, sourceConnected else { return false }
                    return items.contains { $0.name == failure.name && $0.isDirectory == false }
                }
            }
            .sheet(item: $detailItem) { item in
                FileDetailSheet(item: item, store: store)
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    Task { @MainActor in
                        for url in urls {
                            store.actionError = nil
                            await store.uploadPicked(url: url, refresh: false)
                            if let message = store.actionError {
                                uploadFailures.append(CDUploadFailure(name: url.lastPathComponent, url: url, message: message, source: store.source, path: store.path))
                            } else {
                                uploadFailures.removeAll { $0.url == url && $0.source == store.source && $0.path == store.path }
                            }
                        }
                        store.actionError = nil
                        if !uploadFailures.isEmpty { store.actionInfo = nil }
                        await store.loadFiles()
                    }
                case .failure(let error):
                    let message = error.localizedDescription
                    Task { @MainActor in
                        store.actionError = message
                    }
                }
            }
            .photosPicker(
                isPresented: $showPhotoPicker,
                selection: $pickedPhotoItems,
                maxSelectionCount: 9,
                matching: .images,
                preferredItemEncoding: .current
            )
            .onChange(of: pickedPhotoItems) { _, items in
                guard !items.isEmpty else { return }
                let selected = items
                pickedPhotoItems = []
                Task { @MainActor in
                    await store.uploadPickedPhotos(selected)
                }
            }
            .alert("新建文件夹", isPresented: $showNewFolderAlert) {
                TextField("文件夹名称", text: $newFolderName)
                Button("创建") {
                    let name = newFolderName
                    newFolderName = ""
                    Task { await store.createFolder(name: name) }
                }
                Button("取消", role: .cancel) {
                    newFolderName = ""
                }
            } message: {
                Text(store.path.isEmpty ? "将在根目录下创建" : "将在「\(store.path)」下创建")
            }
            .alert(
                "撤销分享",
                isPresented: Binding(
                    get: { shareToRevoke != nil },
                    set: { if !$0 { shareToRevoke = nil } }
                ),
                presenting: shareToRevoke
            ) { share in
                Button("撤销", role: .destructive) {
                    Task { await store.revokeShare(share) }
                }
                Button("取消", role: .cancel) {}
            } message: { share in
                Text("撤销后对方将无法再通过该链接下载「\(share.fileName ?? "未命名文件")」，确定撤销吗？")
            }
        }
    }

    // MARK: 来源切换

    private var sourcePicker: some View {
        let serverLabel = "服务器"
        let museLabel = store.sourceLabel(for: "muse", fallback: "Muse 云盘")
        let pcLabel = store.sourceLabel(for: "personal_pc", fallback: "个人电脑")
        return Picker("来源", selection: Binding(
            get: { store.source },
            set: { newValue in store.selectSource(newValue) }
        )) {
            Text(serverLabel).tag("server")
            Text(museLabel).tag("muse")
            Text(pcLabel).tag("personal_pc")
        }
        .pickerStyle(.segmented)
        .frame(minHeight: 44)
        .disabled(store.busyText != nil)
        .accessibilityLabel("云盘来源")
    }

    // MARK: 离线与容量

    private var currentSourceTitle: String {
        if store.source == "server" { return "服务器" }
        return store.sourceLabel(
            for: store.source,
            fallback: store.source == "muse" ? "Muse 云盘" : "个人电脑"
        )
    }

    private var sourceDisconnected: Bool {
        if store.sourceOffline { return true }
        return store.source != "server" && store.currentSource?.id != store.source
    }

    private var offlinePanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(
                    title: currentSourceTitle,
                    trailing: store.sourceOffline ? "暂未连接" : "状态未知",
                    trailingColor: Palette.dim,
                    symbol: store.source == "muse" ? "cloud" : "desktopcomputer"
                )
                HStack(spacing: Space.sm) {
                    Image(systemName: "info.circle")
                        .foregroundColor(Palette.dim)
                    Text(store.sourceOffline ? "该来源暂未连接，当前无法读取文件" : "暂未获取该来源的连接状态，请重试")
                        .font(Typo.auxText)
                        .foregroundColor(Palette.text)
                    Spacer()
                    Button("重试") {
                        Task { await store.reload() }
                    }
                    .font(Typo.ui(13, .medium))
                    .foregroundColor(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                }
                if !store.currentLastSeenText.isEmpty && store.currentLastSeenText != "未知" {
                    Text("最近在线 \(store.currentLastSeenText)")
                        .font(Typo.auxText)
                        .foregroundColor(Palette.dim)
                }
            }
        }
    }

    private var capacityHeader: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let q = store.fileListQuota {
                let usedCapacityText = q.usedBytes.flatMap { cdCapacityText($0) } ?? "—"
                let quotaCapacityText = q.quotaBytes.flatMap { cdCapacityText($0) } ?? "—"
                HStack(alignment: .firstTextBaseline) {
                    Text("容量")
                        .font(Typo.ui(14, .semibold))
                        .foregroundColor(Palette.text)
                    Spacer()
                    Text("已用 \(usedCapacityText) / \(quotaCapacityText)")
                        .font(Typo.auxText)
                        .monospacedDigit()
                        .foregroundColor(Palette.dim)
                }
                if let progress = quotaProgress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.fieldBackground)
                            Capsule().fill(Palette.accent)
                                .frame(width: geo.size.width * progress)
                        }
                    }
                    .frame(height: 4)
                }
                Text(quotaCaption(q))
                    .font(Typo.auxText)
                    .foregroundColor(Palette.dim)
                let quotaIsStale = store.fileListErrorText != nil || store.errorText != nil || store.loading || sourceDisconnected || store.fileListLoadedSource != store.source || store.fileListLoadedPath != store.path
                if quotaIsStale {
                    Text("容量为上次读取")
                        .font(Typo.auxText)
                        .foregroundColor(Palette.dim)
                }
            } else if store.loading {
                Text("正在读取容量…")
                    .font(Typo.auxText)
                    .foregroundColor(Palette.dim)
            } else if store.fileListErrorText == nil && store.errorText == nil && !store.sourceOffline {
                HStack(spacing: Space.sm) {
                    Text("容量暂未获取")
                        .font(Typo.auxText)
                        .foregroundColor(Palette.dim)
                    Spacer()
                    Button("重试") {
                        Task { await store.loadFiles() }
                    }
                    .font(Typo.ui(13, .medium))
                    .foregroundColor(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                }
            } else {
                HStack(spacing: Space.sm) {
                    Text("容量暂时读不到")
                        .font(Typo.auxText)
                        .foregroundColor(Palette.dim)
                    Spacer()
                    Button("重试") {
                        Task { await store.loadFiles() }
                    }
                    .font(Typo.ui(13, .medium))
                    .foregroundColor(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }

    private var quotaProgress: Double? {
        guard let q = store.fileListQuota else { return nil }
        guard let used = q.usedBytes else { return nil }
        guard let total = q.quotaBytes else { return nil }
        guard total > 0 else { return nil }
        return min(max(Double(used) / Double(total), 0), 1)
    }

    private func quotaCaption(_ q: SuperAppCloudQuota) -> String {
        var parts: [String] = []
        if q.usedBytes == nil { parts.append("已用容量暂未获取") }
        if let count = q.fileCount {
            parts.append("文件 \(count)（服务端口径，可能不含文件夹）")
        }
        if let free = q.freeDiskBytes { parts.append("磁盘剩余 \(cdCapacityText(free) ?? "—")") }
        return parts.isEmpty ? "容量明细暂未获取" : parts.joined(separator: " · ")
    }

    // MARK: 文件浏览

    private var browserPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(
                    title: "\(currentSourceTitle) · 文件",
                    trailing: "",
                    trailingColor: Palette.dim,
                    symbol: store.source == "muse" ? "cloud" : "folder"
                )
                capacityHeader
                Divider()
                breadcrumbRow
                let fileListRefreshFailed = store.fileListErrorText != nil || store.errorText != nil
                let fileListSourceIssue = sourceDisconnected
                if (fileListRefreshFailed || fileListSourceIssue), !store.loading, !store.items.isEmpty {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundColor(Palette.warn)
                        Text(fileListRefreshFailed ? "刷新失败，当前显示的是上次读取的文件" : (store.sourceOffline ? "当前来源暂未连接，显示的是上次读取的文件" : "当前来源状态未知，显示的是上次读取的文件"))
                            .font(Typo.auxText)
                            .foregroundColor(Palette.text)
                        Spacer()
                        Button("重试") {
                            Task { await store.loadFiles() }
                        }
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(store.loading)
                    }
                    .frame(minHeight: 44)
                } else if store.loading, !store.items.isEmpty {
                    HStack(spacing: Space.sm) {
                        Text("正在刷新，当前显示的是上次读取的文件")
                            .font(Typo.auxText)
                            .foregroundColor(Palette.dim)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                } else if !store.loading, !store.items.isEmpty, store.fileListErrorText == nil, store.errorText == nil, (store.fileListLoadedSource != store.source || store.fileListLoadedPath != store.path) {
                    HStack(spacing: Space.sm) {
                        Text("当前显示的是上次读取的文件列表")
                            .font(Typo.auxText)
                            .foregroundColor(Palette.dim)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                }
                if let busy = store.busyText {
                    HStack(spacing: Space.sm) {
                        ProgressView()
                            .frame(width: 44)
                        Text(busy)
                            .font(Typo.auxText)
                            .foregroundColor(Palette.text)
                            .lineLimit(2)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                }
                ForEach(uploadFailures) { failure in
                    HStack(spacing: Space.sm) {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundColor(Palette.warn)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("\(failure.message.contains("上传结果未能确认") ? "结果待核对" : "上传失败") · \(failure.name)")
                                .font(Typo.ui(14, .medium))
                                .foregroundColor(Palette.text)
                                .lineLimit(1)
                            Text(failure.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "上传失败" : failure.message)
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .lineLimit(2)
                        }
                        Spacer()
                        Button(failure.message.contains("上传结果未能确认") ? "刷新核对" : "重试") {
                            Task {
                                if failure.message.contains("上传结果未能确认") {
                                    store.source = failure.source
                                    store.path = failure.path
                                    store.items = []
                                    store.breadcrumb = []
                                    store.fileListQuota = nil
                                    store.fileListLoadedSource = nil
                                    store.fileListLoadedPath = nil
                                    store.errorText = nil
                                    let refreshed = await store.loadFiles()
                                    if refreshed {
                                        if store.items.contains(where: { item in !item.isDirectory && item.name == failure.name }) {
                                            uploadFailures.removeAll { pending in pending.id == failure.id }
                                        } else if let index = uploadFailures.firstIndex(where: { pending in pending.id == failure.id }) {
                                            uploadFailures[index] = CDUploadFailure(
                                                name: failure.name,
                                                url: failure.url,
                                                message: "刷新后未找到该文件",
                                                source: failure.source,
                                                path: failure.path
                                            )
                                        }
                                    }
                                    let stillPending = uploadFailures.contains(where: { pending in pending.id == failure.id })
                                    let noListErrors = store.errorText == nil && store.fileListErrorText == nil
                                    let emptyList = store.items.isEmpty
                                    let notLoading = !store.loading
                                    let shouldReportRefreshFailure = !refreshed && stillPending && noListErrors && emptyList && notLoading
                                    if shouldReportRefreshFailure {
                                        store.errorText = "刷新核对失败，请重试"
                                    }
                                } else {
                                    await retryUpload(failure)
                                }
                            }
                        }
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(store.busyText != nil)
                    }
                    .frame(minHeight: 56)
                }
                if store.loading && store.items.isEmpty {
                    fileSkeleton
                } else if store.items.isEmpty, (store.fileListErrorText != nil || store.errorText != nil) {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundColor(Palette.warn)
                        let listErrorMessage = (store.fileListErrorText ?? store.errorText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        Text(listErrorMessage.isEmpty ? "文件列表暂时读不到" : listErrorMessage)
                            .font(Typo.bodyText)
                            .foregroundColor(Palette.text)
                        Spacer()
                        Button("重试") {
                            Task { await store.loadFiles() }
                        }
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .frame(minHeight: 56)
                } else if store.items.isEmpty, !sourceDisconnected, hasPendingUploadFailureForCurrentLocation {
                    EmptyView()
                } else if store.items.isEmpty, !sourceDisconnected,
                          store.fileListLoadedSource == store.source, store.fileListLoadedPath == store.path {
                    if store.loading {
                        HStack(spacing: Space.sm) {
                            Text("正在刷新，当前显示的是上次读取的文件列表")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    } else if let err = store.fileListErrorText ?? store.errorText {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "exclamationmark.circle")
                                .foregroundColor(Palette.warn)
                            Text(err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "文件列表暂时读不到，当前显示的是上次读取的文件列表" : "\(err)，当前显示的是上次读取的文件列表")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button("重试") {
                                Task { await store.loadFiles() }
                            }
                            .font(Typo.ui(13, .medium))
                            .foregroundColor(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                        .frame(minHeight: 44)
                    } else {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "folder")
                                .foregroundColor(Palette.dim)
                            Text("这个文件夹是空的")
                                .font(Typo.bodyText)
                                .foregroundColor(Palette.dim)
                            Spacer()
                        }
                        .frame(minHeight: 48)
                    }
                } else if store.items.isEmpty {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "info.circle")
                            .foregroundColor(Palette.dim)
                        let listUnknownText = store.sourceOffline ? "该来源暂未连接，当前无法读取文件" : (sourceDisconnected ? "暂未获取该来源的连接状态，请重试" : "文件列表暂时读不到")
                        Text(listUnknownText)
                            .font(Typo.bodyText)
                            .foregroundColor(Palette.dim)
                        Spacer()
                        Button("重试") {
                            Task { await store.loadFiles() }
                        }
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .frame(minHeight: 56)
                } else {
                    if store.loading {
                        HStack(spacing: Space.sm) {
                            Text("正在刷新，当前显示的是上次读取的文件列表")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    } else if let err = store.fileListErrorText ?? store.errorText {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "exclamationmark.circle")
                                .foregroundColor(Palette.warn)
                            Text(err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "文件列表暂时读不到，当前显示的是上次读取的文件列表" : "\(err)，当前显示的是上次读取的文件列表")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button("重试") {
                                Task { await store.loadFiles() }
                            }
                            .font(Typo.ui(13, .medium))
                            .foregroundColor(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                        .frame(minHeight: 44)
                    } else if sourceDisconnected {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "info.circle")
                                .foregroundColor(Palette.dim)
                            Text(store.sourceOffline ? "该来源暂未连接，当前显示的是上次读取的文件列表" : "暂未获取该来源的连接状态，当前显示的是上次读取的文件列表")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    } else if store.fileListLoadedSource != store.source || store.fileListLoadedPath != store.path {
                        HStack(spacing: Space.sm) {
                            Image(systemName: "info.circle")
                                .foregroundColor(Palette.dim)
                            Text("当前显示的是上次读取的文件列表")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(store.items) { item in
                            itemRow(item)
                        }
                    }
                }
                actionButtons
                if let reason = uploadDisabledReason {
                    HStack(spacing: Space.sm) {
                        Text(reason)
                            .font(Typo.auxText)
                            .foregroundColor(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if reason == "暂未获取上传权限，请刷新后重试" {
                            Button("刷新") {
                                Task { await store.reload() }
                            }
                            .font(Typo.ui(13, .medium))
                            .foregroundColor(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }
            }
        }
    }

    private var hasPendingUploadFailureForCurrentLocation: Bool {
        uploadFailures.contains(where: { pending in
            let isPendingResult = pending.message.contains("上传结果未能确认") || pending.message.contains("刷新后未找到该文件")
            return isPendingResult && pending.source == store.source && pending.path == store.path
        })
    }

    private var fileSkeleton: some View {
        VStack(spacing: Space.sm) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: Space.sm) {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Palette.fieldBackground)
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                            .fill(Palette.fieldBackground)
                            .frame(width: 120, height: 10)
                        RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                            .fill(Palette.fieldBackground)
                            .frame(width: 80, height: 8)
                    }
                    Spacer()
                }
                .frame(minHeight: 44)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载文件")
    }

    private var uploadDisabledReason: String? {
        guard !store.canUpload else { return nil }
        if store.sourceOffline {
            return "当前源离线或不可达，无法上传"
        }
        if store.source != "server" && store.source != "muse" && store.source != "personal_pc" {
            return "当前源不支持上传"
        }
        if store.currentSource?.id != store.source || store.currentSource?.capabilities == nil {
            return "暂未获取上传权限，请刷新后重试"
        }
        if let caps = store.currentSource?.capabilities {
            if caps.upload == nil {
                return "暂未获取上传权限，请刷新后重试"
            }
            if caps.upload != true {
                if caps.delete == false {
                    return "该源为只读，无法上传"
                }
                return "当前源不支持上传"
            }
        }
        return "当前源不支持上传"
    }

    private var visibleBreadcrumbs: [CDCrumb] {
        var seen = Set<String>()
        return store.breadcrumb.filter { crumb in
            let normalized = (crumb.path ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !normalized.isEmpty, !seen.contains(normalized) else { return false }
            seen.insert(normalized)
            return true
        }
    }

    private var breadcrumbRow: some View {
        HStack(spacing: Space.xxs) {
            if !store.path.isEmpty {
                Button {
                    Task { await store.goUp() }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(Typo.ui(13, .semibold))
                        .foregroundColor(Palette.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回上级目录")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    if store.path.isEmpty {
                        Text("根目录")
                            .font(Typo.ui(13, .medium))
                            .foregroundColor(Palette.dim)
                    } else {
                        Button {
                            Task { await store.goToRoot() }
                        } label: {
                            Text("根目录")
                                .font(Typo.ui(13, .medium))
                                .foregroundColor(Palette.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("返回根目录")
                    }
                    ForEach(visibleBreadcrumbs) { crumb in
                        Text("/")
                            .font(Typo.ui(12))
                            .foregroundColor(Palette.dim)
                            .accessibilityHidden(true)
                        if crumb.id == visibleBreadcrumbs.last?.id {
                            Text(crumb.name)
                                .font(Typo.ui(13, .semibold))
                                .foregroundColor(Palette.text)
                        } else {
                            Button {
                                Task { await store.openCrumb(crumb) }
                            } label: {
                                Text(crumb.name)
                                    .font(Typo.ui(13, .medium))
                                    .foregroundColor(Palette.accent)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("打开目录 \(crumb.name)")
                        }
                    }
                }
            }
        }
    }

    private func itemRow(_ item: CDFileItem) -> some View {
        Button {
            if item.isDirectory {
                Task { await store.openFolder(item) }
            } else {
                detailItem = item
            }
        } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: item.isDirectory ? "folder.fill" : (item.isImageLike ? "photo.fill" : "doc.fill"))
                    .font(Typo.ui(17))
                    .foregroundColor(item.isDirectory ? Palette.accent : Palette.dim)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(item.name)
                        .font(Typo.bodyText)
                        .foregroundColor(Palette.text)
                        .lineLimit(1)
                    if let time = cdDateText(item.modifiedAt) {
                        Text("修改于 \(time)")
                            .font(Typo.auxText)
                            .monospacedDigit()
                            .foregroundColor(Palette.dim)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if !item.isDirectory {
                    Text(item.sizeBytes == nil ? "—" : item.displaySize)
                        .font(Typo.mono(12, .regular))
                        .foregroundColor(Palette.dim)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(Typo.ui(12, .semibold))
                    .foregroundColor(Palette.dim)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .overlay(alignment: .bottom) {
                Divider()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.isDirectory ? "文件夹 \(item.name)" : "文件 \(item.name)，大小 \(item.sizeBytes == nil ? "—" : item.displaySize)")
        .accessibilityHint(item.isDirectory ? "打开文件夹" : "查看文件详情")
    }

    private var actionButtons: some View {
        HStack(spacing: Space.xs) {
            CDActionButton(title: "上传文件", symbol: "arrow.up.doc", color: Palette.accent, isDisabled: !store.canUpload || store.busyText != nil, compact: true) {
                showImporter = true
            }
            CDActionButton(title: "新建文件夹", symbol: "folder.badge.plus", color: Palette.dim, isDisabled: !store.canModify || store.busyText != nil, compact: true) {
                newFolderName = ""
                showNewFolderAlert = true
            }
            CDActionButton(title: "上传照片", symbol: "photo.on.rectangle", color: Palette.dim, isDisabled: !store.canUpload || store.busyText != nil, compact: true) {
                showPhotoPicker = true
            }
        }
    }

    // MARK: 分享列表

    private var shareSummaryText: String {
        let hasUnknownShare = store.shares.contains(where: { share in
            let activeUnknown = share.active == nil && !share.isRevoked && !share.isExpired
            let inactiveUnknown = !share.isActive && !(share.active == false || share.isRevoked || share.isExpired)
            return activeUnknown || inactiveUnknown
        })
        let hasUnknown = store.shareNeedsVerification || store.sharesError != nil || store.sharesLoading || hasUnknownShare
        guard let count = store.activeShareCount else { return "有效状态未知" }
        if store.sharesError != nil || store.sharesLoading {
            return "有效状态未知"
        }
        if hasUnknown {
            return count == 0 ? "有效状态未知" : "\(count) 个有效 · 另有状态未知"
        }
        return "\(count) 个有效"
    }

    private var sharesPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(
                    title: "我的分享",
                    trailing: (store.shares.isEmpty && !store.shareNeedsVerification && store.sharesError == nil && !store.sharesLoading && store.activeShareCount.map { (count: Int) in count == 0 } == true) ? "" : shareSummaryText,
                    trailingColor: shareSummaryText.contains("状态未知") ? Palette.dim : (store.activeShareCount.map { (count: Int) in count > 0 } == true ? Palette.ok : Palette.dim),
                    symbol: "link"
                )
                if store.shareNeedsVerification {
                    HStack(spacing: Space.sm) {
                        Text("有分享结果待核对，核对下方列表后可继续创建")
                            .font(Typo.auxText)
                            .foregroundColor(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("刷新核对") {
                            Task {
                                if await store.loadShares() {
                                    store.acknowledgeShareVerification()
                                }
                            }
                        }
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    }
                }
                if !store.shares.isEmpty, store.shareNeedsVerification, store.sharesError == nil, !store.sharesLoading {
                    HStack(spacing: Space.sm) {
                        Text("当前显示的是上次读取的分享")
                            .font(Typo.auxText)
                            .foregroundColor(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                }
                if !store.shares.isEmpty, let err = store.sharesError {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        if !err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Label(err, systemImage: "exclamationmark.triangle.fill")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("当前显示的是上次读取的分享")
                            .font(Typo.auxText)
                            .foregroundColor(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            Task { await store.loadShares() }
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                                .font(Typo.ui(13, .medium))
                                .foregroundColor(Palette.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.sharesLoading)
                    }
                } else if !store.shares.isEmpty, store.sharesLoading {
                    HStack(spacing: Space.sm) {
                        Text("正在刷新，当前显示的是上次读取的分享")
                            .font(Typo.auxText)
                            .foregroundColor(Palette.dim)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                }
                if store.shares.isEmpty, let err = store.sharesError {
                    ATEmptyState(symbol: "exclamationmark.triangle", message: err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "分享列表暂时读不到" : err, actionTitle: "重试", action: {
                        Task { await store.loadShares() }
                    })
                } else if store.sharesLoading && store.shares.isEmpty {
                    ATLoadingRow(text: "正在加载分享…")
                } else if store.shares.isEmpty {
                    ATEmptyState(symbol: "link", message: store.shareNeedsVerification ? "分享结果待核对" : (store.activeShareCount.map { $0 == 0 } == true ? "暂无分享" : "有效状态未知"))
                } else {
                    LazyVStack(spacing: Space.sm) {
                        ForEach(store.shares) { share in
                            shareRow(share)
                        }
                    }
                }
            }
        }
    }

    private func shareRow(_ share: CDShareItem) -> some View {
        HStack(spacing: Space.sm) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text((share.fileName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名文件" : (share.fileName ?? "未命名文件"))
                    .font(Typo.bodyText)
                    .foregroundColor(Palette.text)
                    .lineLimit(1)
                Text(shareSubtitle(share))
                    .font(Typo.auxText)
                    .monospacedDigit()
                    .foregroundColor(Palette.dim)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if share.isActive {
                ATStatusDot(color: Palette.ok, text: "有效")
                Button {
                    shareToRevoke = share
                } label: {
                    Text("撤销")
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.danger)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.busyText != nil)
                .accessibilityLabel("撤销分享 \((share.fileName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名文件" : (share.fileName ?? "未命名文件"))")
            } else if share.active == false || share.isRevoked || share.isExpired {
                ATStatusDot(color: Palette.inactive, text: "已失效")
            } else {
                ATStatusDot(color: Palette.inactive, text: "状态未知")
            }
        }
        .padding(Space.sm)
        .frame(minHeight: 64)
        .background(Palette.bg)
        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .stroke(Palette.stroke, lineWidth: 1)
        )
    }

    private func shareSubtitle(_ share: CDShareItem) -> String {
        var parts: [String] = []
        if let e = share.expiresAt, !e.isEmpty {
            parts.append(cdDateText(e).map { "\($0) 过期" } ?? "到期时间未知")
        } else if share.isActive {
            parts.append("长期有效")
        }
        let downloads = share.downloadCount.map { String($0) } ?? "—"
        if let m = share.maxDownloads {
            parts.append("下载 \(downloads)/\(m)")
        } else {
            parts.append("已下载 \(downloads)")
        }
        return parts.joined(separator: " · ")
    }

    private func retryUpload(_ failure: CDUploadFailure) async {
        guard store.busyText == nil else { return }
        uploadFailures.removeAll { $0.id == failure.id }
        store.actionError = nil
        await store.uploadPicked(url: failure.url, refresh: true)
        if let message = store.actionError {
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            uploadFailures.append(CDUploadFailure(name: failure.name, url: failure.url, message: trimmed.isEmpty ? "上传失败" : message, source: failure.source, path: failure.path))
            store.actionError = nil
        }
    }

    // MARK: 状态提示

    @ViewBuilder
    private var statusLine: some View {
        if store.busyText == nil && (store.actionError != nil || !(store.actionInfo ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let e = store.actionError {
                    Label(e.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "操作失败" : e, systemImage: "exclamationmark.triangle.fill")
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let i = store.actionInfo, !i.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label(i, systemImage: "checkmark.circle.fill")
                        .font(Typo.ui(13, .medium))
                        .foregroundColor(Palette.ok)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(statusBannerColor.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .stroke(statusBannerColor.opacity(0.24), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel(statusAccessibilityLabel)
            .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var statusBannerColor: Color {
        if store.busyText != nil { return Palette.accent }
        if store.actionError != nil { return Palette.danger }
        if !(store.actionInfo ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return Palette.ok }
        return Palette.accent
    }

    private var statusAccessibilityLabel: String {
        if let busy = store.busyText, !busy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "正在处理：\(busy)" }
        if let error = store.actionError {
            let text = error.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "操作失败" : "操作失败：\(error)"
        }
        if let info = store.actionInfo, !info.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "操作成功：\(info)" }
        return "云盘状态更新"
    }
}

// MARK: - 详情 / 预览

private enum CDPreviewState {
    case idle
    case loading
    case text(String)
    case image(UIImage)
    case note(String)
    case failed(String)
}

/// 跨后台任务传递已解码图片的包装（UIImage 非 Sendable，仅本文件内部使用）
private struct CDImagePayload: @unchecked Sendable {
    let image: UIImage?
}

private func cdPreviewImage(data: Data, maxPixelSize: Int) -> UIImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return UIImage(cgImage: image)
}

@MainActor
private struct CDActionButton: View {
    let title: String
    let symbol: String
    let color: Color
    var isDisabled: Bool = false
    var compact: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(Typo.ui(compact ? 13 : 15, .semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(color.opacity(0.12))
                .foregroundColor(color)
                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .stroke(color.opacity(0.22), lineWidth: 1)
                )
                .opacity(isDisabled ? 0.55 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

@MainActor
private struct FileDetailSheet: View {

    let item: CDFileItem
    @ObservedObject var store: CloudDriveStore
    @Environment(\.dismiss) private var dismiss

    @State private var previewState: CDPreviewState = .idle
    @State private var busyText: String?
    @State private var localError: String?
    @State private var shareResult: CDShareResult?
    @State private var shareNeedsCheck = false
    @State private var downloadedURL: URL?
    @State private var showRenameAlert = false
    @State private var renameText = ""
    @State private var showDeleteAlert = false
    @State private var deleteText = ""

    private var isBusy: Bool { busyText != nil || store.busyText != nil }

    private var isPreviewing: Bool {
        if case .loading = previewState { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    metaPanel
                    previewPanel
                    actionPanel
                    if let e = localError {
                        Label(e.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "操作失败" : e, systemImage: "exclamationmark.triangle.fill")
                            .font(Typo.ui(13, .medium))
                            .foregroundColor(Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, Space.md)
                            .padding(.vertical, Space.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .fill(Palette.danger.opacity(0.10))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .stroke(Palette.danger.opacity(0.24), lineWidth: 1)
                            )
                            .accessibilityElement(children: .combine)
                    }
                    if let r = shareResult {
                        shareResultPanel(r)
                    }
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.vertical, Space.md)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: store.shareNeedsVerification) { _, needsVerification in
                guard !needsVerification, shareNeedsCheck else { return }
                let noShareLink = (shareResult?.link ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if noShareLink {
                    shareResult = nil
                }
                shareNeedsCheck = false
                if localError == "请求已返回，但未拿到分享信息，请关闭本页，在「我的分享」中核对，避免重复创建。" {
                    localError = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .alert("重命名", isPresented: $showRenameAlert) {
                TextField("新名称", text: $renameText)
                Button("确定") {
                    let name = renameText
                    Task {
                        await store.rename(item: item, newName: name)
                        if let e = store.actionError {
                            localError = e
                        } else {
                            dismiss()
                        }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("当前名称：\(item.name)")
            }
            .alert("删除文件", isPresented: $showDeleteAlert) {
                TextField("输入文件名以确认", text: $deleteText)
                Button("删除", role: .destructive) {
                    let typed = deleteText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard typed == item.name else {
                        localError = "输入的文件名不一致，已取消删除"
                        return
                    }
                    Task {
                        await store.delete(item: item, typedText: typed)
                        if let e = store.actionError {
                            localError = e
                        } else {
                            store.items.removeAll { existing in existing.itemId == item.itemId }
                            dismiss()
                        }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("此操作不可撤销。请输入「\(item.name)」确认删除。")
            }
        }
    }

    // MARK: 元信息

    private var typeText: String {
        if item.isDirectory { return "文件夹" }
        if item.isImageLike { return "图片" }
        if item.isTextLike { return "文本" }
        if !item.extLower.isEmpty { return item.extLower.uppercased() }
        return "文件"
    }

    private var metaPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.itemGap) {
                ATSectionHeader(title: "文件信息", symbol: "info.circle")
                MetricRow(label: "名称", value: item.name)
                MetricRow(label: "类型", value: typeText)
                if !item.isDirectory {
                    MetricRow(label: "大小", value: item.sizeBytes == nil ? "—" : item.displaySize)
                }
                MetricRow(label: "修改时间", value: cdDateText(item.modifiedAt) ?? "—")
                MetricRow(label: "来源", value: store.source == "server" ? "服务器" : store.source == "muse" ? "Muse 云盘" : store.sourceLabel(for: store.source, fallback: "—"))
                let itemStillListed = store.items.contains(where: { existing in
                    existing.itemId == item.itemId &&
                    existing.name == item.name &&
                    existing.isDirectory == item.isDirectory &&
                    existing.isImageLike == item.isImageLike &&
                    existing.isTextLike == item.isTextLike &&
                    existing.extLower == item.extLower &&
                    existing.sizeBytes == item.sizeBytes &&
                    existing.modifiedAt == item.modifiedAt
                })
                let hasListError = store.errorText != nil || store.fileListErrorText != nil
                let sourceMismatch = store.sourceOffline == true || store.currentSource?.id != store.source
                let listLocationMismatch = store.fileListLoadedSource != store.source || store.fileListLoadedPath != store.path
                let showsStaleFileInfo = hasListError || store.loading || sourceMismatch || listLocationMismatch || !itemStillListed
                if showsStaleFileInfo {
                    Text("当前显示的是上次读取的文件信息")
                        .font(Typo.auxText)
                        .foregroundColor(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: 预览

    private var previewPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "预览", symbol: "eye")
                switch previewState {
                case .idle:
                    if item.canPreview {
                        ATEmptyState(symbol: "eye", message: "尚未加载预览", actionTitle: "加载预览", action: {
                            Task { await loadPreview() }
                        })
                    } else {
                        ATEmptyState(symbol: "doc", message: "此文件类型不支持内联预览，可下载后查看")
                    }
                case .loading:
                    ATLoadingRow(text: "加载中…")
                case .text(let content):
                    ScrollView {
                        Text(content)
                            .font(Typo.mono(13, .regular))
                            .foregroundColor(Palette.text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: 240, alignment: .topLeading)
                    .padding(Space.sm)
                    .background(Palette.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .stroke(Palette.fieldBorder, lineWidth: 1)
                    )
                case .image(let image):
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.sm))
                        .accessibilityLabel("\(item.name) 预览图")
                case .note(let note):
                    ATEmptyState(symbol: "doc", message: note)
                case .failed(let message):
                    ATEmptyState(symbol: "exclamationmark.triangle", message: message, actionTitle: "重试", action: {
                        Task { await loadPreview() }
                    })
                }
            }
        }
    }

    // MARK: 操作

    private var actionPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "操作", symbol: "slider.horizontal.3")
                if let busy = busyText {
                    ATLoadingRow(text: busy)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    if item.canDownload {
                        CDActionButton(title: "下载", symbol: "arrow.down.circle", color: Palette.ok, isDisabled: isBusy) {
                            Task { await download() }
                        }
                    }
                    if store.source == "server" && item.canShare {
                        CDActionButton(title: "创建分享", symbol: "link", color: Palette.accent, isDisabled: isBusy || shareNeedsCheck || store.shareNeedsVerification) {
                            Task { await createShare() }
                        }
                        if store.shareNeedsVerification && !shareNeedsCheck {
                            Text("有分享结果未确认，请先核对「我的分享」，核对无误后再继续")
                                .font(Typo.auxText)
                                .foregroundColor(Palette.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if shareNeedsCheck || (store.shareNeedsVerification && store.shareNeedsVerificationItemId == item.itemId) {
                            CDActionButton(title: "刷新核对分享", symbol: "checkmark.circle", color: Palette.accent, isDisabled: isBusy) {
                                Task {
                                    if await store.loadShares() {
                                        if store.shareNeedsVerification {
                                            store.acknowledgeShareVerification()
                                        }
                                        let noShareLink = (shareResult?.link ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        if shareNeedsCheck && noShareLink {
                                            shareResult = nil
                                        }
                                        shareNeedsCheck = false
                                        localError = nil
                                    } else {
                                        let message = store.sharesError ?? ""
                                        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
                                        localError = trimmed.isEmpty ? "分享列表暂时读不到" : message
                                    }
                                }
                            }
                        }
                    }
                }
                if store.canModify {
                    HStack(spacing: Space.sm) {
                        CDActionButton(title: "重命名", symbol: "pencil", color: Palette.accent, isDisabled: isBusy) {
                            renameText = item.name
                            showRenameAlert = true
                        }
                        CDActionButton(title: "删除", symbol: "trash", color: Palette.danger, isDisabled: isBusy) {
                            deleteText = ""
                            showDeleteAlert = true
                        }
                    }
                }
                if let url = downloadedURL {
                    Divider().opacity(0.3)
                    ShareLink(item: url) {
                        Label("分享已下载文件", systemImage: "square.and.arrow.up")
                            .font(Typo.ui(14, .medium))
                            .foregroundColor(Palette.ok)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, Space.sm)
                            .background(Palette.ok.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    Text("下载已完成，可点上方按钮分享或存储文件")
                        .font(Typo.mono(12, .regular))
                        .foregroundColor(Palette.dim)
                }
            }
        }
    }

    private func shareResultPanel(_ result: CDShareResult) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "分享信息", symbol: (result.link ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "link" : "checkmark.seal")
                if let link = result.link, !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(link)
                        .font(Typo.mono(13))
                        .lineSpacing(Space.xxs)
                        .monospacedDigit()
                        .foregroundColor(Palette.accent)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let token = result.token, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("提取码：\(token)")
                        .font(Typo.mono(12))
                        .monospacedDigit()
                        .foregroundColor(Palette.text)
                        .textSelection(.enabled)
                }
                if (result.link ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ATEmptyState(symbol: "link", message: "请求已返回，但未拿到可用链接，请关闭本页，在「我的分享」中核对，避免重复创建。")
                }
            }
        }
    }

    // MARK: 行为

    private func loadPreview() async {
        localError = nil
        let maxPreviewBytes: Int64 = 20 * 1024 * 1024
        if let size = item.sizeBytes, size > maxPreviewBytes {
            previewState = .note("文件过大（\(Fmt.bytes(size))），为避免占用过多内存，请下载后查看。")
            return
        }
        previewState = .loading
        do {
            let data = try await store.fetchContent(
                itemId: item.itemId,
                source: store.source,
                disposition: "inline",
                confirmToken: nil
            )
            if item.isTextLike {
                let text = await Task.detached(priority: .userInitiated) { () -> String in
                    let decoded = String(data: data, encoding: .utf8)
                        ?? String(decoding: data, as: UTF8.self)
                    if decoded.count > 20000 {
                        return String(decoded.prefix(20000)) + "\n…（内容过长，已截断）"
                    }
                    return decoded
                }.value
                if text.isEmpty {
                    previewState = .note("文件内容为空")
                } else {
                    previewState = .text(text)
                }
            } else if item.isImageLike {
                let payload = await Task.detached(priority: .userInitiated) {
                    CDImagePayload(image: cdPreviewImage(data: data, maxPixelSize: 780))
                }.value
                if let image = payload.image {
                    previewState = .image(image)
                } else if data.isEmpty {
                    previewState = .note("图片文件为空，无法预览。")
                } else {
                    previewState = .failed("图片预览加载失败，文件大小 \(Fmt.bytes(Int64(data.count)))，可下载后查看。")
                }
            } else {
                let sizeText = item.sizeBytes.map { size in Fmt.bytes(size) } ?? "—"
                previewState = .note("该类型暂不支持内联预览，文件大小 \(sizeText)。")
            }
        } catch {
            let message = store.describeError(error)
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            previewState = .failed(trimmed.isEmpty ? "预览加载失败" : message)
        }
    }

    private func download() async {
        localError = nil
        downloadedURL = nil
        busyText = "准备下载…"
        do {
            let url = try await store.download(item: item)
            downloadedURL = url
            busyText = nil
        } catch {
            busyText = nil
            let message = store.describeError(error)
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            localError = trimmed.isEmpty ? "操作失败" : message
        }
    }

    private func createShare() async {
        let canCreateShare = !isBusy && !store.shareNeedsVerification && !shareNeedsCheck
        guard canCreateShare else { return }
        localError = nil
        shareResult = nil
        shareNeedsCheck = false
        busyText = "创建分享…"
        let result = await store.createShare(item: item)
        busyText = nil
        if let r = result {
            shareResult = r
            shareNeedsCheck = (r.link ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } else if let e = store.actionError {
            let trimmed = e.trimmingCharacters(in: .whitespacesAndNewlines)
            localError = trimmed.isEmpty ? "操作失败" : e
            shareNeedsCheck = store.shareNeedsVerification
        } else {
            shareNeedsCheck = true
            localError = "请求已返回，但未拿到分享信息，请关闭本页，在「我的分享」中核对，避免重复创建。"
        }
    }
}
