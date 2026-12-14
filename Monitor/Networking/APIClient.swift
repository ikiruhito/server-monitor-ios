import Foundation
#if canImport(FoundationNetworking)
// 仅用于在非 Apple 平台（Linux CI / 本机自检）上做类型检查；
// iOS 构建走 Foundation 自带的 URLSession，不会进入这个分支。
import FoundationNetworking
#endif

// MARK: - 错误模型
//
// 每个 case 都带一句人话，UI 直接展示 `message` + `hint`。
// 不把 URL、header、token 拼进错误文案。

enum APIError: LocalizedError, Equatable {
    case notConfigured
    case invalidServerURL(String)
    case offline(String)
    case timeout
    case unauthorized
    case forbidden
    case notFound(String)
    case rateLimited
    case server(code: Int, detail: String?)
    case badResponse(String)
    case decoding(String)
    case tls(String)
    case cancelled
    case unknown(String)

    var errorDescription: String? { message }

    var message: String {
        switch self {
        case .notConfigured:
            return "尚未配置服务器"
        case .invalidServerURL(let raw):
            return "服务器地址无效：\(raw)"
        case .offline:
            return "无法连接服务器"
        case .timeout:
            return "请求超时"
        case .unauthorized:
            return "Token 无效或已轮换（401）"
        case .forbidden:
            return "没有权限访问（403）"
        case .notFound(let path):
            return "接口不存在：\(path)"
        case .rateLimited:
            return "请求过于频繁，请稍后再试（429）"
        case .server(let code, let detail):
            if let detail, !detail.isEmpty { return "\(detail)（\(code)）" }
            return code == 400 ? "请求内容有问题，请检查后重试（400）"
                               : "服务器出错，请稍后再试（\(code)）"
        case .badResponse(let why):
            return "服务器返回了无法解析的内容（\(why)）"
        case .decoding(let why):
            return "数据格式不匹配（\(why)）"
        case .tls(let why):
            return "TLS 连接失败（\(why)）"
        case .cancelled:
            return "请求已取消"
        case .unknown(let why):
            return "未知错误（\(why)）"
        }
    }

    /// 第二行提示：告诉用户下一步能做什么。
    var hint: String {
        switch self {
        case .notConfigured:
            return "到「设置」填写服务器地址与 token。"
        case .invalidServerURL:
            return "地址需要是 https:// 开头的完整 URL，例如 https://deeptutor-server.tail5a78ba.ts.net:8443"
        case .offline:
            return "检查手机是否连着 Tailscale、服务器是否在跑。断网时数据保留上次结果。"
        case .timeout:
            return "服务器可能繁忙或链路很慢，稍后下拉刷新重试。"
        case .unauthorized:
            return "到「设置 → Token 管理」重新粘贴 ios 客户端 token，保存时会自动校验。"
        case .forbidden:
            return "这个 token 没有该接口权限，请换用 ios 客户端 token。"
        case .notFound:
            return "后端版本可能较旧，升级 server-monitor 后再试。"
        case .rateLimited:
            return "测试推送每小时上限 10 次，等待一会儿。"
        case .server(_, let detail):
            if let detail, !detail.isEmpty {
                return "后端返回：\(detail)。详情见 journalctl -u server-monitor。"
            }
            return "后端处理异常，详情见 journalctl -u server-monitor。"
        case .badResponse:
            return "多半是地址指向了别的服务，检查端口与路径前缀。"
        case .decoding:
            return "字段不兼容，通常是后端版本与 app 不匹配。"
        case .tls:
            return "仅支持 TLS 1.2+。Tailscale 证书异常时请确认 tailnet 名称。"
        case .cancelled:
            return "无"
        case .unknown:
            return "重试一次；持续失败请查看后端日志。"
        }
    }

    /// 供 UI 决定配色/图标。
    var symbol: String {
        switch self {
        case .notConfigured, .invalidServerURL: return "gearshape.fill"
        case .offline: return "wifi.slash"
        case .timeout: return "hourglass"
        case .unauthorized, .forbidden: return "key.slash"
        case .notFound: return "questionmark.folder"
        case .rateLimited: return "hand.raised.fill"
        case .server, .badResponse, .decoding: return "exclamationmark.icloud"
        case .tls: return "lock.slash"
        case .cancelled: return "xmark"
        case .unknown: return "exclamationmark.triangle"
        }
    }

    var isAuthError: Bool {
        if case .unauthorized = self { return true }
        return false
    }
}

// MARK: - 服务器配置

struct ServerConfig: Equatable {
    var baseURLString: String
    var token: String

    static let defaultBaseURL = "https://deeptutor-server.tail5a78ba.ts.net:8443"

    var baseURL: URL? {
        Self.normalize(baseURLString)
    }

    /// 接受 "host:port" / 末尾带斜杠 / 带 /api/v1 的输入，统一成 scheme+host+port(+prefix)。
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix("/api/v1") {
            s.removeLast("/api/v1".count)
        }
        guard let url = URL(string: s), let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    var isReady: Bool {
        baseURL != nil && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - API 客户端

/// 只读客户端。全部走 URLSession + async/await，超时 10s，无缓存。
/// 刻意不实现任何 POST/PUT/DELETE：一期写操作不开放（见 README「二期」）。
final class APIClient {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 20
        cfg.httpAdditionalHeaders = ["Accept": "application/json"]
        cfg.urlCache = nil
        #if canImport(Darwin)
        // Apple 平台专有：TLS 下限双保险（Info.plist 的 ATS 也限制了 TLSv1.2）。
        cfg.waitsForConnectivity = false
        cfg.tlsMinimumSupportedProtocolVersion = .TLSv12
        #endif
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: cfg)
    }

    // MARK: 端点

    func health(baseURL: URL) async throws -> HealthResponse {
        try await get(baseURL: baseURL, path: "/api/v1/health", token: nil)
    }

    func summary(config: ServerConfig) async throws -> Summary {
        try await get(baseURL: try require(config), path: "/api/v1/summary", token: config.token)
    }

    func services(config: ServerConfig) async throws -> ServicesResponse {
        try await get(baseURL: try require(config), path: "/api/v1/services", token: config.token)
    }

    func history(config: ServerConfig, metric: HistoryMetric, range: HistoryRange) async throws -> HistorySeries {
        try await get(
            baseURL: try require(config),
            path: "/api/v1/history",
            query: [URLQueryItem(name: "metric", value: metric.rawValue),
                    URLQueryItem(name: "range", value: range.rawValue)],
            token: config.token
        )
    }

    func logs(config: ServerConfig, limit: Int = 80, source: LogSource = .all) async throws -> LogsResponse {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if source != .all {
            query.append(URLQueryItem(name: "source", value: source.rawValue))
        }
        return try await get(
            baseURL: try require(config),
            path: "/api/v1/logs",
            query: query,
            token: config.token
        )
    }

    func llm(config: ServerConfig) async throws -> LLMResponse {
        try await get(baseURL: try require(config), path: "/api/v1/llm", token: config.token)
    }

    func providers(config: ServerConfig) async throws -> ProvidersResponse {
        try await get(baseURL: try require(config), path: "/api/v1/api-providers", token: config.token)
    }

    func company(config: ServerConfig) async throws -> CompanyResponse {
        try await get(baseURL: try require(config), path: "/api/v1/company", token: config.token)
    }

    /// 应用内版本检查（追加需求 A）。current 传 App 的 CFBundleShortVersionString。
    func version(config: ServerConfig, current: String) async throws -> VersionResponse {
        try await get(
            baseURL: try require(config),
            path: "/api/v1/version",
            query: [URLQueryItem(name: "current", value: current)],
            token: config.token
        )
    }

    /// 把后端返回的相对 IPA 路径拼成完整下载 URL（走同一条 Tailscale 入口）。
    func downloadURL(config: ServerConfig, path: String) -> URL? {
        guard let base = config.baseURL else { return nil }
        if path.lowercased().hasPrefix("http://") || path.lowercased().hasPrefix("https://") {
            return URL(string: path)
        }
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        let prefix = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = prefix + (path.hasPrefix("/") ? path : "/" + path)
        comps.queryItems = nil
        return comps.url
    }

    /// v2.2 写操作（最高优先级/直聊/服务启停/重启/Key管理）。后端基础版，未上线时如实报错。
    func postAction(config: ServerConfig, path: String, body: [String: String]) async throws -> String {
        let base = try require(config)
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw APIError.invalidServerURL(config.baseURLString) }
        let prefix = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = prefix + path
        guard let url = comps.url else { throw APIError.invalidServerURL(config.baseURLString) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !config.token.isEmpty { req.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data; let response: URLResponse
        do { (data, response) = try await session.data(for: req) }
        catch let err as URLError { throw Self.mapURLError(err) }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse("非 HTTP 响应") }
        let text = String(data: data, encoding: .utf8) ?? ""
        switch http.statusCode {
        case 200...299:
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let msg = (obj["message"] as? String) ?? (obj["detail"] as? String)
                if let task = obj["task"] as? [String: Any], let tid = task["id"] as? String {
                    return (msg ?? "已受理") + "\n任务号 \(tid)"
                }
                if let msg { return msg }
            }
            return text.isEmpty ? "已受理" : String(text.prefix(200))
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden
        case 404: throw APIError.notFound(path)
        case 429: throw APIError.rateLimited
        default: throw APIError.server(code: http.statusCode, detail: Self.errorDetail(from: data) ?? String(text.prefix(120)))
        }
    }

    /// 最高优先级进度回执：最新任务状态/六人进度/结果/额度报告
    func prioritySummary(config: ServerConfig) async throws -> String {
        let base = try require(config)
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidServerURL(config.baseURLString)
        }
        let prefix = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = prefix + "/api/v1/priority"
        guard let url = comps.url else { throw APIError.invalidServerURL(config.baseURLString) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        if !config.token.isEmpty { req.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw APIError.server(code: (response as? HTTPURLResponse)?.statusCode ?? 0,
                                  detail: Self.errorDetail(from: data))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tasks = obj["tasks"] as? [[String: Any]], let t = tasks.first else {
            return "暂无最高优先级任务"
        }
        var lines = ["任务：\(t["title"] as? String ?? "")",
                     "状态：\(t["status"] as? String ?? "") · 进度 \(t["progress"] as? String ?? "-")"]
        if let members = t["members"] as? [String: Any] {
            for name in ["Selene", "Rhea", "Vega", "Atlas", "Nova", "Lyra"] {
                guard let m = members[name] as? [String: Any] else { continue }
                let st = m["status"] as? String ?? ""
                let reply = (m["reply"] as? String ?? "").prefix(160)
                lines.append("\(name)：\(st)\(reply.isEmpty ? "" : " — \(reply)")")
            }
        }
        if let report = t["quota_report"] as? [String: Any], !report.isEmpty {
            lines.append("额度报告：\(report)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: 校验连通性（设置页「保存并校验」用）

    struct ValidationResult: Equatable {
        var reachable: Bool
        var authorized: Bool
        var version: String?
        var status: String?
        var reason: String?
        var latencyMs: Int
    }

    func validate(baseURL: URL, token: String) async throws -> ValidationResult {
        let t0 = Date()
        // 1) 免鉴权探针：先区分「连不上」和「token 不对」
        _ = try await health(baseURL: baseURL)
        // 2) 带 token 打 summary，确认权限
        let summary: Summary = try await get(baseURL: baseURL, path: "/api/v1/summary", token: token)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        return ValidationResult(
            reachable: true,
            authorized: true,
            version: summary.selfInfo?.version,
            status: summary.status,
            reason: summary.reasons.first,
            latencyMs: ms
        )
    }

    // MARK: 底层

    private func require(_ config: ServerConfig) throws -> URL {
        guard let url = config.baseURL else {
            throw APIError.invalidServerURL(config.baseURLString)
        }
        return url
    }

    private func get<T: Decodable>(
        baseURL: URL,
        path: String,
        query: [URLQueryItem] = [],
        token: String?
    ) async throws -> T {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidServerURL(baseURL.absoluteString)
        }
        // baseURL 可能带路径前缀（反代场景），保留它
        let prefix = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = prefix + path
        comps.queryItems = query.isEmpty ? nil : query
        guard let url = comps.url else {
            throw APIError.invalidServerURL(baseURL.absoluteString)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("NekoMoni-iOS/\(AppVersion.marketing)", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let err as URLError {
            throw Self.mapURLError(err)
        } catch is CancellationError {
            throw APIError.cancelled
        } catch {
            throw APIError.unknown((error as NSError).localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.badResponse("非 HTTP 响应")
        }

        switch http.statusCode {
        case 200...299:
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw APIError.decoding(Self.describeDecoding(error))
            }
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        case 404:
            throw APIError.notFound(path)
        case 429:
            throw APIError.rateLimited
        case 400...499:
            throw APIError.badResponse("HTTP \(http.statusCode)")
        default:
            throw APIError.server(code: http.statusCode, detail: Self.errorDetail(from: data))
        }
    }

    private static func errorDetail(from data: Data) -> String? {
        struct Envelope: Decodable { var error: String?; var detail: String? }
        guard let env = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        let parts = [env.error, env.detail].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " / ")
    }

    private static func describeDecoding(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return "unknown" }
        switch e {
        case .keyNotFound(let key, _): return "缺少字段 \(key.stringValue)"
        case .typeMismatch(_, let ctx): return "类型不符 \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case .valueNotFound(_, let ctx): return "空值 \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case .dataCorrupted(let ctx): return "数据损坏 \(ctx.debugDescription.prefix(60))"
        @unknown default: return "unknown"
        }
    }

    private static func mapURLError(_ err: URLError) -> APIError {
        switch err.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
             .internationalRoamingOff, .callIsActive:
            return .offline(err.localizedDescription)
        case .timedOut:
            return .timeout
        case .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .clientCertificateRejected:
            return .tls(err.localizedDescription)
        case .cancelled:
            return .cancelled
        case .badURL, .unsupportedURL:
            return .invalidServerURL(err.localizedDescription)
        default:
            return .unknown(err.localizedDescription)
        }
    }
}

// 只持有不可变的 URLSession，可安全跨 actor 传递。
extension APIClient: @unchecked Sendable {}

// MARK: - 曲线参数

enum HistoryMetric: String, CaseIterable, Identifiable {
    case cpu, mem, swap, disk, net
    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .mem: return "内存"
        case .swap: return "Swap"
        case .disk: return "磁盘"
        case .net: return "网络"
        }
    }

    var unit: String {
        switch self {
        case .cpu, .mem, .swap, .disk: return "%"
        case .net: return "B/s"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .mem: return "memorychip"
        case .swap: return "arrow.left.arrow.right"
        case .disk: return "internaldrive"
        case .net: return "network"
        }
    }
}

/// 日志来源筛选（与后端 /logs?source= 一致）。
enum LogSource: String, CaseIterable, Identifiable {
    case all = "all"
    case alerts = "alerts"
    case company = "company"
    case cleanup = "cleanup"
    case system = "system"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .alerts: return "告警"
        case .company: return "团队"
        case .cleanup: return "清理"
        case .system: return "系统"
        }
    }
}

enum HistoryRange: String, CaseIterable, Identifiable {
    case h1 = "1h"
    case h6 = "6h"
    case h24 = "24h"
    case d7 = "7d"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .h1: return "1 小时"
        case .h6: return "6 小时"
        case .h24: return "24 小时"
        case .d7: return "7 天"
        }
    }
}
