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
    case conflict(String)
    case confirmationExpired
    case faceIDRequired
    case faceIDUnavailable(String)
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
        case .invalidServerURL(_):
            return "服务器地址无效"
        case .offline:
            return "无法连接服务器"
        case .timeout:
            return "请求超时"
        case .unauthorized:
            return "登录凭证已失效"
        case .forbidden:
            return "没有权限访问"
        case .notFound:
            return "该功能暂不可用"
        case .rateLimited:
            return "请求过于频繁，请稍后再试"
        case .conflict(let why):
            return "状态已变化，请刷新后重试"
        case .confirmationExpired:
            return "确认码已过期，请重新发起"
        case .faceIDRequired:
            return "需要 Face ID 确认"
        case .faceIDUnavailable:
            return "Face ID 不可用，请检查系统设置"
        case .server(let code, _):
            return "服务暂时异常（\(code)）"
        case .badResponse:
            return "服务器返回异常"
        case .decoding:
            return "数据格式不匹配"
        case .tls:
            return "安全连接失败"
        case .cancelled:
            return "请求已取消"
        case .unknown:
            return "请求结果未知，请先刷新确认"
        }
    }

    /// 第二行提示：告诉用户下一步能做什么。
    var hint: String {
        switch self {
        case .notConfigured:
            return "到「设置」填写服务器地址与 token。"
        case .invalidServerURL:
            return "地址需以 https:// 开头，包含完整域名与端口。"
        case .offline:
            return "检查网络与服务器连接；断网时保留上次数据。"
        case .timeout:
            return "服务器可能繁忙或链路很慢，稍后下拉刷新重试。"
        case .unauthorized:
            return "前往「设置」更新访问凭证，保存时会自动校验。"
        case .forbidden:
            return "这个 token 没有该接口权限，请换用 iOS 客户端 token。"
        case .notFound:
            return "后端版本可能较旧，升级 server-monitor 后再试。"
        case .rateLimited:
            return "等待一会儿后重试；频繁触发时降低刷新频率。"
        case .conflict:
            return "目标状态已变化，刷新后重试。"
        case .confirmationExpired:
            return "二次确认有 3 分钟时效，请重新操作。"
        case .faceIDRequired:
            return "到系统设置确认已启用 Face ID，并重试。"
        case .faceIDUnavailable:
            return "请先在设备上设置 Face ID；本 app 不降级为无确认写操作。"
        case .server(_, let detail):
            if let detail, !detail.isEmpty {
                return "请稍后重试；若持续失败，请联系管理员查看服务日志。"
            }
            return "后端处理异常，请稍后重试，或联系管理员查看服务端日志。"
        case .badResponse:
            return "请检查服务器地址与请求参数，或稍后重试。"
        case .decoding:
            return "字段不兼容，通常是后端版本与 app 不匹配。"
        case .tls:
            return "加密连接或证书异常，请确认服务器地址正确且证书有效后重试。"
        case .cancelled:
            return "本次操作已取消，可稍后重新发起。"
        case .unknown:
            return "不要直接重复操作；刷新确认状态后再决定是否重试，持续失败请查看后端日志。"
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
        case .conflict: return "arrow.triangle.2.circlepath"
        case .confirmationExpired, .faceIDRequired: return "faceid"
        case .faceIDUnavailable: return "exclamationmark.triangle"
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
        if s.lowercased().hasPrefix("http://") { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        if let q = s.firstIndex(where: { $0 == "?" || $0 == "#" }) { s = String(s[..<q]) }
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

/// 统一客户端。读操作 GET，写操作统一走 `post`，共用鉴权与错误映射。
final class APIClient {
    private let session: URLSession
    private static let sharedSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 60
        cfg.httpAdditionalHeaders = ["Accept": "application/json"]
        cfg.urlCache = nil
        #if canImport(Darwin)
        // Apple 平台专有：TLS 下限双保险（Info.plist 的 ATS 也限制了 TLSv1.2）。
        cfg.waitsForConnectivity = false
        cfg.tlsMinimumSupportedProtocolVersion = .TLSv12
        #endif
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: cfg)
    }()

    init() {
        self.session = Self.sharedSession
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

    func interfaces(config: ServerConfig) async throws -> InterfacesResponse {
        try await get(baseURL: try require(config), path: "/api/v1/interfaces", token: config.token)
    }

    func timers(config: ServerConfig) async throws -> TimersResponse {
        try await get(baseURL: try require(config), path: "/api/v1/timers", token: config.token)
    }

    func keys(config: ServerConfig) async throws -> KeysResponse {
        try await get(baseURL: try require(config), path: "/api/v1/keys", token: config.token)
    }

    func priority(config: ServerConfig) async throws -> PriorityResponse {
        try await get(baseURL: try require(config), path: "/api/v1/priority", token: config.token)
    }

    func teamMessages(config: ServerConfig) async throws -> TeamMessagesResponse {
        try await get(baseURL: try require(config), path: "/api/v1/team/messages", token: config.token)
    }

    func historyBatch24h(config: ServerConfig) async throws -> HistoryBatchResponse {
        try await get(
            baseURL: try require(config),
            path: "/api/v1/history",
            query: [URLQueryItem(name: "range", value: "24h"),
                    URLQueryItem(name: "metrics", value: "cpu,mem,disk,swap")],
            token: config.token
        )
    }

    // MARK: 统一写通道

    func opsPrepare(config: ServerConfig, action: String, params: [String: Any]) async throws -> WriteResponse {
        try await post(config: config, path: "/api/v1/ops/prepare", body: [
            "action": action,
            "params": params
        ])
    }

    func opsExecute(
        config: ServerConfig,
        confirmId: String,
        nonce: String,
        confirmText: String?
    ) async throws -> WriteResponse {
        var body: [String: Any] = [
            "confirm_id": confirmId,
            "nonce": nonce,
            "face_id": true
        ]
        if let confirmText, !confirmText.isEmpty { body["confirm_text"] = confirmText }
        return try await post(
            config: config,
            path: "/api/v1/ops/execute",
            body: body,
            acceptClientErrors: true
        )
    }

    func rebootStatus(config: ServerConfig) async throws -> RebootStatus {
        try await get(baseURL: try require(config), path: "/api/v1/reboot", token: config.token)
    }

    func sendTeamMessage(config: ServerConfig, to: String, text: String) async throws -> WriteResponse {
        try await post(
            config: config,
            path: "/api/v1/team/message",
            body: ["to": to, "text": text, "face_id": true],
            acceptClientErrors: true
        )
    }

    func createPriority(config: ServerConfig, title: String, text: String, existingTaskId: String?) async throws -> WriteResponse {
        var body: [String: Any] = ["title": title, "text": text, "face_id": true]
        if let existingTaskId, !existingTaskId.isEmpty { body["existing_task_id"] = existingTaskId }
        return try await post(config: config, path: "/api/v1/priority", body: body, acceptClientErrors: true)
    }

    func cancelPriority(config: ServerConfig, id: String) async throws -> WriteResponse {
        try await post(config: config, path: "/api/v1/priority/cancel", body: ["id": id, "face_id": true], acceptClientErrors: true)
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

    func createDeepTutorCourse(config: ServerConfig, title: String, description: String) async throws -> DTCourseResponse {
        try await post(
            config: config,
            path: SuperAppEndpoint.dtCreateCourse,
            body: ["title": title, "description": description],
            acceptClientErrors: true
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
        // 2) 带 token 打 summary，确认权限
        // 两个请求互不依赖，并行发出；await 顺序保持 health 错误优先，返回口径不变。
        async let probe: HealthResponse = health(baseURL: baseURL)
        async let authed: Summary = get(baseURL: baseURL, path: "/api/v1/summary", token: token)
        _ = try await probe
        let summary = try await authed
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


    // MARK: v3
    func v3Cockpit(config: ServerConfig) async throws -> V3Cockpit {
        try await get(baseURL: try require(config), path: "/api/v1/v3/cockpit", token: config.token) }
    /// includeArchived=false（默认）不传 query，保持旧兼容；true 时走审计视图 include_archived=1。
    func v3Tasks(config: ServerConfig, includeArchived: Bool = false) async throws -> V3TasksResponse {
        try await get(baseURL: try require(config), path: "/api/v1/v3/tasks",
                      query: includeArchived ? [URLQueryItem(name: "include_archived", value: "1")] : [],
                      token: config.token) }
    func v3Events(config: ServerConfig) async throws -> V3EventsResponse {
        try await get(baseURL: try require(config), path: "/api/v1/v3/events",
                      query: [URLQueryItem(name: "limit", value: "100")], token: config.token) }
    func v3Resources(config: ServerConfig) async throws -> V3Resources {
        try await get(baseURL: try require(config), path: "/api/v1/v3/resources", token: config.token) }
    func v3WB2APIBalance(config: ServerConfig) async throws -> V3WB2APIBalance {
        try await get(baseURL: try require(config), path: "/api/v1/v3/wb2api/balance", token: config.token) }
    func v3Cooperation(config: ServerConfig) async throws -> V3CooperationResponse {
        try await get(baseURL: try require(config), path: "/api/v1/v3/cooperation", token: config.token) }
    /// Agent Card 名片（后端未上线时 404，调用方回退静态定义并标注来源）。
    func v3AgentCards(config: ServerConfig) async throws -> V3AgentCardsResponse {
        try await get(baseURL: try require(config), path: "/api/v1/v3/agents/cards", token: config.token) }
    func v3Approvals(config: ServerConfig) async throws -> V3ApprovalsResponse {
        try await get(baseURL: try require(config), path: "/api/v1/v3/approvals", token: config.token) }
    func v3Search(config: ServerConfig, q: String) async throws -> V3SearchResponse {
        try await get(baseURL: try require(config), path: "/api/v1/v3/search",
                      query: [URLQueryItem(name: "q", value: q)], token: config.token) }
    func v3Analysis(config: ServerConfig, q: String) async throws -> V3Analysis {
        try await get(baseURL: try require(config), path: "/api/v1/v3/analysis",
                      query: [URLQueryItem(name: "q", value: q)], token: config.token, timeout: 30) }
    func v3CreateTask(config: ServerConfig, title: String, assignee: String) async throws -> V3WriteResponse {
        try await post(config: config, path: "/api/v1/v3/tasks",
                       body: ["title": title, "assignee": assignee], acceptClientErrors: true) }
    func v3Transition(config: ServerConfig, taskId: String, toState: String) async throws -> V3WriteResponse {
        try await post(config: config, path: "/api/v1/v3/tasks/transition",
                       body: ["task_id": taskId, "to_state": toState], acceptClientErrors: true) }
    func v3Decide(config: ServerConfig, approvalId: String, approve: Bool) async throws -> V3WriteResponse {
        try await post(config: config, path: "/api/v1/v3/approvals/decide",
                       body: ["approval_id": approvalId, "approve": approve], acceptClientErrors: true) }
    /// AI 只读问答走 POST（30s 超时，模型回答比 GET 的 10s 慢）；只读不执行。
    func v3Ask(config: ServerConfig, q: String) async throws -> V3Analysis {
        try await post(config: config, path: "/api/v1/v3/analysis",
                       body: ["q": q], acceptClientErrors: true) }
    func v3Backups(config: ServerConfig) async throws -> V3BackupsResponse {
        try await get(baseURL: try require(config), path: "/api/v1/v3/backups", token: config.token) }
    func v3BackupCreate(config: ServerConfig) async throws -> V3BackupResult {
        try await post(config: config, path: "/api/v1/v3/backup",
                       body: [:], acceptClientErrors: true) }
    /// 一键恢复：带列表给的 sha256 校验，confirm 必须显式 true（UI 二次确认后才调）。
    func v3BackupRestore(config: ServerConfig, backup: V3Backup) async throws -> V3BackupResult {
        var body: [String: Any] = ["filename": backup.filename, "confirm": true]
        if let sha = backup.sha256, !sha.isEmpty { body["sha256"] = sha }
        return try await post(config: config, path: "/api/v1/v3/backup/restore",
                              body: body, acceptClientErrors: true)
    }

    // MARK: 底层

    private func require(_ config: ServerConfig) throws -> URL {
        guard let url = config.baseURL else {
            throw APIError.invalidServerURL(config.baseURLString)
        }
        return url
    }

    private final class LimitedResponseDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let limit: Int
        private let lock = NSLock()
        private var data = Data()
        private var response: URLResponse?
        private var continuation: CheckedContinuation<(Data, URLResponse), Error>?
        private var session: URLSession?
        private var task: URLSessionDataTask?
        private var cancelled = false
        private var finished = false

        init(limit: Int) {
            self.limit = limit
            super.init()
        }

        func start(_ request: URLRequest, configuration: URLSessionConfiguration) async throws -> (Data, URLResponse) {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    lock.lock()
                    self.continuation = continuation
                    lock.unlock()
                    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
                    let task = session.dataTask(with: request)
                    lock.lock()
                    self.session = session
                    self.task = task
                    let shouldCancel = cancelled || Task.isCancelled
                    if !shouldCancel { task.resume() }
                    lock.unlock()
                    if shouldCancel { finish(.failure(APIError.cancelled)) }
                }
            } onCancel: {
                lock.lock()
                cancelled = true
                let task = self.task
                lock.unlock()
                task?.cancel()
            }
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            lock.lock()
            self.response = response
            lock.unlock()
            if let http = response as? HTTPURLResponse, http.expectedContentLength > Int64(limit) {
                completionHandler(.cancel)
                finish(.failure(APIError.badResponse("响应过大")))
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            lock.lock()
            let exceeded = finished || data.count + chunk.count > limit
            if !exceeded { data.append(chunk) }
            lock.unlock()
            if exceeded {
                dataTask.cancel()
                finish(.failure(APIError.badResponse("响应过大")))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                finish(.failure(error))
                return
            }
            lock.lock()
            let response = self.response
            let data = self.data
            lock.unlock()
            guard let response else {
                finish(.failure(APIError.badResponse("非 HTTP 响应")))
                return
            }
            finish(.success((data, response)))
        }

        private func finish(_ result: Result<(Data, URLResponse), Error>) {
            lock.lock()
            guard !finished else {
                lock.unlock()
                return
            }
            finished = true
            let continuation = self.continuation
            self.continuation = nil
            let session = self.session
            self.session = nil
            self.task = nil
            lock.unlock()
            session?.invalidateAndCancel()
            continuation?.resume(with: result)
        }
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let delegate = LimitedResponseDelegate(limit: 10 * 1024 * 1024)
        return try await delegate.start(request, configuration: session.configuration)
    }

    private func get<T: Decodable>(
        baseURL: URL,
        path: String,
        query: [URLQueryItem] = [],
        token: String?,
        timeout: TimeInterval = 10
    ) async throws -> T {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidServerURL(baseURL.absoluteString)
        }
        // baseURL 可能带路径前缀（反代场景），保留它
        let prefix = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = prefix + path
        comps.queryItems = query.isEmpty ? nil : query
        if let encoded = comps.percentEncodedQuery {
            comps.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = comps.url else {
            throw APIError.invalidServerURL(baseURL.absoluteString)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("AllTime-iOS/\(AppVersion.marketing)", forHTTPHeaderField: "User-Agent")
        if let token {
            let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedToken.isEmpty {
                req.setValue("Bearer \(trimmedToken)", forHTTPHeaderField: "Authorization")
            }
        }

        let data: Data
        let response: URLResponse
        do {
            let result = try await perform(req)
            data = result.0
            response = result.1
        } catch let err as URLError {
            throw Self.mapURLError(err)
        } catch is CancellationError {
            throw APIError.cancelled
        } catch let err as APIError {
            throw err
        } catch {
            throw APIError.unknown((error as NSError).localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.badResponse("非 HTTP 响应")
        }
        switch http.statusCode {
        case 200...299:
            guard data.count <= 10 * 1024 * 1024 else {
                throw APIError.badResponse("响应过大")
            }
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
        case 408:
            throw APIError.timeout
        case 400...499:
            let detail = Self.errorDetail(from: data) ?? ""
            throw APIError.badResponse(detail.isEmpty ? "HTTP \(http.statusCode)" : detail)
        default:
            throw APIError.server(code: http.statusCode, detail: Self.errorDetail(from: data))
        }
    }

    /// 统一 POST 通道。写操作不各写一套请求构造；4xx 按可读语义映射。
    private func post<T: Decodable>(
        config: ServerConfig,
        path: String,
        body: [String: Any],
        acceptClientErrors: Bool = false
    ) async throws -> T {
        guard let base = config.baseURL else { throw APIError.notConfigured }
        guard let scheme = base.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = base.host, !host.isEmpty else {
            throw APIError.invalidServerURL(base.absoluteString)
        }
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidServerURL(base.absoluteString)
        }
        let prefix = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = prefix + path
        guard let url = comps.url else { throw APIError.invalidServerURL(base.absoluteString) }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("AllTime-iOS/\(AppVersion.marketing)", forHTTPHeaderField: "User-Agent")
        let trimmedToken = config.token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedToken.isEmpty {
            req.setValue("Bearer \(trimmedToken)", forHTTPHeaderField: "Authorization")
        }
        do {
            req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        } catch {
            throw APIError.badResponse("写请求编码失败")
        }

        let data: Data
        let response: URLResponse
        do {
            let result = try await perform(req)
            data = result.0
            response = result.1
        } catch let err as URLError {
            switch err.code {
            case .timedOut, .networkConnectionLost, .cancelled:
                throw APIError.unknown("写操作结果未知，请刷新确认后再决定是否重试")
            default:
                throw Self.mapURLError(err)
            }
        } catch is CancellationError {
            throw APIError.unknown("写操作结果未知，请刷新确认后再决定是否重试")
        } catch let err as APIError {
            if case .cancelled = err {
                throw APIError.unknown("写操作结果未知，请刷新确认后再决定是否重试")
            }
            if case .badResponse(_) = err {
                throw APIError.unknown("写操作结果未知，请刷新确认后再决定是否重试")
            }
            throw err
        } catch {
            throw APIError.unknown((error as NSError).localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.badResponse("非 HTTP 响应")
        }
        if (200...299).contains(http.statusCode) ||
            (acceptClientErrors && (400...499).contains(http.statusCode) && !Self.mappedClientErrorStatuses.contains(http.statusCode)) {
            guard data.count <= 10 * 1024 * 1024 else {
                throw APIError.badResponse("响应过大")
            }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                if (200...299).contains(http.statusCode) {
                    if acceptClientErrors && path != "/api/v1/v3/analysis" {
                        throw APIError.unknown("写操作结果未知，请刷新确认")
                    }
                    throw APIError.decoding(Self.describeDecoding(error))
                }
            }
        }

        let detail = Self.errorDetail(from: data) ?? ""
        switch http.statusCode {
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden
        case 404: throw APIError.notFound(path)
        case 409: throw APIError.conflict(detail.isEmpty ? "状态已变化" : detail)
        case 410: throw APIError.confirmationExpired
        case 428: throw APIError.faceIDRequired
        case 429: throw APIError.rateLimited
        case 408: throw APIError.timeout
        case 400...499:
            let lower = detail.lowercased()
            if lower.contains("expired") || detail.contains("过期") { throw APIError.confirmationExpired }
            if lower.contains("face id") || lower.contains("face_id") { throw APIError.faceIDRequired }
            throw APIError.badResponse(detail.isEmpty ? "HTTP \(http.statusCode)" : detail)
        default:
            throw APIError.server(code: http.statusCode, detail: Self.errorDetail(from: data))
        }
    }

    /// 写通道里即便 acceptClientErrors 也要按语义映射的 4xx，避免每次请求重复构造集合。
    private static let mappedClientErrorStatuses: Set<Int> = [401, 403, 404, 405, 408, 409, 410, 428, 429]

    private static func errorDetail(from data: Data) -> String? {
        guard data.count <= 10 * 1024 * 1024 else { return nil }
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
