import Foundation
import Combine

// MARK: - 统一接口客户端（唯一基路径 /api/v1/superapp）
//
// 本文件只访问 /api/v1/superapp/*；不保留 /api/v1/v3/*、/api/v1/summary、
// /api/v1/lifeos/summary、/api/v1/cloud/*、/api/v1/version 的旧接口回退分支。
// 唯一例外：/api/v1/health 仅作最小连接诊断（见 diagnose()）。

enum SuperAppEndpoint {
    static let base = "/api/v1/superapp"

    static let overview = base + "/overview"
    static let meta = base + "/meta"
    static let search = base + "/search"
    static let analysis = base + "/analysis"
    static let actionsPlan = base + "/actions/plan"
    static let actionsExecute = base + "/actions/execute"

    static let lifeosOverview = base + "/lifeos/overview"
    static let lifeosNews = base + "/lifeos/news"
    static let lifeosPoints = base + "/lifeos/points"

    static let planToday = base + "/plan/today"
    static let planItems = base + "/plan/items"
    static let planItemToggle = base + "/plan/items/toggle"
    static let planItemDelete = base + "/plan/items/delete"
    static let planDiary = base + "/plan/diary"
    static let planGenerate = base + "/plan/generate"
    static let planConfig = base + "/plan/config"
    static let planGoals = base + "/plan/goals"
    static let planGoalUpdate = base + "/plan/goals/update"
    static let planGoalDelete = base + "/plan/goals/delete"
    static let planKB = base + "/plan/kb"
    static let planKBUpdate = base + "/plan/kb/update"
    static let planKBDelete = base + "/plan/kb/delete"

    static let teamOverview = base + "/team/overview"
    static let teamDispatch = base + "/team/dispatch"
    static let teamCluster = base + "/team/cluster"
    static let teamCompany = base + "/team/company"
    static let teamMembers = base + "/team/members"
    static let teamTasks = base + "/team/tasks"
    static let teamCooperation = base + "/team/cooperation"
    static let teamPriority = base + "/team/priority"
    static let teamApprovals = base + "/team/approvals"
    static let teamChat = base + "/team/chat/messages"
    static let teamRules = base + "/team/rules"

    static let monitorOverview = base + "/monitor/overview"
    static let monitorServices = base + "/monitor/services"
    static let monitorHistory = base + "/monitor/history"
    static let monitorEvents = base + "/monitor/events"
    static let monitorLogs = base + "/monitor/logs"
    static let monitorResources = base + "/monitor/resources"
    static let monitorRegistry = base + "/monitor/registry"
    static let monitorInterfaces = base + "/monitor/interfaces"
    static let monitorTimers = base + "/monitor/timers"
    static let monitorAlerts = base + "/monitor/alerts"

    static let learningOverview = base + "/learning/overview"
    static let learningAnki = base + "/learning/anki"
    static let learningDeeptutor = base + "/learning/deeptutor"
    static let learningLanguage = base + "/learning/language-channel"


    static let cloudOverview = base + "/cloud/overview"
    static let cloudSources = base + "/cloud/sources"
    static let cloudFiles = base + "/cloud/files"
    static let cloudShares = base + "/cloud/shares"

    static let settingsOverview = base + "/settings/overview"
    static let settingsAccount = base + "/settings/account"
    static let settingsBudget = base + "/settings/budget"
    static let settingsNotifications = base + "/settings/notifications"
    static let settingsVersion = base + "/settings/version"
    static let settingsKeys = base + "/settings/keys"
    static let settingsBackups = base + "/settings/backups"

    static let backupStatus = base + "/backup/status"
    static let backupUpload = base + "/backup/upload"
    static let backupLatest = base + "/backup/latest"
}

/// 五大领域：统一数据接口的领域层，模块只是入口，数据按领域归口。
enum AllTimeDomain: String, CaseIterable, Identifiable {
    case infrastructure
    case aiResources
    case learning
    case health
    case lifeManagement

    var id: String { rawValue }

    var title: String {
        switch self {
        case .infrastructure: return "基础设施"
        case .aiResources: return "AI 资源"
        case .learning: return "学习"
        case .health: return "健康"
        case .lifeManagement: return "生活管理"
        }
    }
}

/// AllTime 六模块：总览/计划/学习/健康/基础设施/设置，设置最右。
/// 服务器和AI资源、云盘合并进基础设施，旧枚举名保留为别名，旧视图代码不删。
enum SuperAppTab: Int, CaseIterable, Identifiable {
    case dashboard = 0
    case plan = 1
    case learning = 2
    case health = 3
    case infrastructure = 4
    case settings = 5

    static let serverAI: SuperAppTab = .infrastructure
    static let cloud: SuperAppTab = .infrastructure

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "总览"
        case .plan: return "计划"
        case .learning: return "学习"
        case .health: return "健康"
        case .infrastructure: return "基础设施"
        case .settings: return "设置"
        }
    }

    var shortTitle: String { title }

    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .plan: return "checklist"
        case .learning: return "book"
        case .health: return "heart"
        case .infrastructure: return "server.rack"
        case .settings: return "gearshape"
        }
    }

    var domain: AllTimeDomain {
        switch self {
        case .dashboard: return .lifeManagement
        case .plan: return .lifeManagement
        case .learning: return .learning
        case .health: return .health
        case .infrastructure: return .infrastructure
        case .settings: return .lifeManagement
        }
    }
}

/// 统一深链路由：从任意模块跳到目标模块的指定子页。
struct SuperAppRoute: Equatable {
    var tab: SuperAppTab
    /// 模块内二级页标识（dashboard: home；plan: home/health/life/todo；learning: anki/deeptutor/language；
    /// health: home；infrastructure: dispatch/monitor/members/quota/resources/cloud；settings: account/budget/notify/appearance）。
    var subpage: String
    /// 可选三级详情 ID（任务/成员/服务/事件/文件）。
    var detailId: String?

    static func dashboard(_ subpage: String = "home") -> SuperAppRoute {
        SuperAppRoute(tab: .dashboard, subpage: subpage)
    }
    static func plan(_ subpage: String = "home") -> SuperAppRoute {
        SuperAppRoute(tab: .plan, subpage: subpage)
    }
    static func learning(_ subpage: String = "anki") -> SuperAppRoute {
        SuperAppRoute(tab: .learning, subpage: subpage)
    }
    static func health(_ subpage: String = "home") -> SuperAppRoute {
        SuperAppRoute(tab: .health, subpage: subpage)
    }
    static func infrastructure(_ subpage: String = "dispatch", detailId: String? = nil) -> SuperAppRoute {
        SuperAppRoute(tab: .infrastructure, subpage: subpage, detailId: detailId)
    }
    static func settings(_ subpage: String = "account") -> SuperAppRoute {
        SuperAppRoute(tab: .settings, subpage: subpage)
    }
    static func serverAI(_ subpage: String = "dispatch", detailId: String? = nil) -> SuperAppRoute {
        infrastructure(subpage, detailId: detailId)
    }
    static func cloud(_ subpage: String = "cloud") -> SuperAppRoute {
        infrastructure(subpage)
    }
    static func lifeos(_ subpage: String = "home") -> SuperAppRoute { dashboard(subpage) }
}

/// 统一错误：按 error.code 映射，不解析自由文本。
enum SuperAppAPIError: LocalizedError, Equatable {
    case notConfigured
    case transport(String)
    case http(code: Int)
    case envelope(SuperAppErrorPayload)
    case decoding(String)
    case cancelled

    var errorDescription: String? { message }

    var code: String? {
        switch self {
        case .envelope(let e): return e.code
        case .http(let c): return "HTTP_\(c)"
        default: return nil
        }
    }

    var message: String {
        switch self {
        case .notConfigured: return "尚未配置服务器"
        case .transport: return "无法连接服务器"
        case .http(let code): return code >= 500 ? "服务暂时异常，请稍后重试" : (code > 0 ? "请求未完成，请稍后重试" : "服务器返回异常响应")
        case .envelope(let e):
            switch e.knownCode {
            case .authMissing, .authInvalid: return "登录凭证无效或缺失"
            case .authScopeInsufficient: return "Token 权限不足"
            case .sourceOffline: return "数据源离线"
            case .sourceUnavailable: return "数据源不可用"
            case .confirmationRequired: return "操作需要确认"
            case .confirmationInvalid: return "确认信息无效或已使用"
            case .confirmationExpired: return "确认信息已过期"
            case .pathForbidden: return "无权访问该路径"
            case .rateLimited: return "请求过于频繁"
            case .notImplemented: return "服务器暂不支持该能力"
            case .shareGone: return "分享已失效"
            case .quotaExceeded: return "配额已超限"
            case .payloadTooLarge: return "文件过大"
            case .unsupportedMediaType: return "不支持的文件类型"
            default: return "请求未完成，请稍后重试"
            }
        case .decoding: return "数据加载异常"
        case .cancelled: return "操作已取消"
        }
    }

    /// 供错误详情的折叠区域使用，不直接作为主标题展示。
    var detailMessage: String? {
        switch self {
        case .transport(let detail), .decoding(let detail):
            let trimmedDetail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedDetail.isEmpty ? nil : trimmedDetail
        case .envelope(let e):
            let trimmedDisplay = e.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedDisplay.isEmpty ? nil : trimmedDisplay
        case .http(let code):
            return code > 0 ? "HTTP \(code)" : nil
        default:
            return nil
        }
    }

    /// 与 symbol 配套的状态标题，避免只依赖图标或颜色表达状态。
    var statusTitle: String {
        switch self {
        case .notConfigured: return "未配置"
        case .transport: return "连接失败"
        case .http(let code): return code >= 500 ? "服务异常" : "请求失败"
        case .envelope(let e):
            switch e.knownCode {
            case .authMissing, .authInvalid, .authScopeInsufficient: return "认证失败"
            case .sourceOffline, .sourceUnavailable: return "数据源异常"
            case .pathForbidden: return "访问受限"
            case .rateLimited: return "请求受限"
            default: return "请求异常"
            }
        case .decoding: return "数据异常"
        case .cancelled: return "已取消"
        }
    }

    var isRetryable: Bool {
        switch self {
        case .envelope(let e): return e.isRetryable
        case .transport: return true
        case .http(let c): return c >= 500
        default: return false
        }
    }

    var symbol: String {
        switch self {
        case .envelope(let e):
            switch e.knownCode {
            case .authMissing, .authInvalid, .authScopeInsufficient: return "key.slash"
            case .sourceOffline, .sourceUnavailable: return "wifi.slash"
            case .pathForbidden: return "hand.raised.fill"
            default: return "exclamationmark.triangle"
            }
        case .transport: return "wifi.slash"
        case .cancelled: return "xmark.circle"
        case .notConfigured: return "gearshape"
        default: return "exclamationmark.triangle"
        }
    }

    var apiError: APIError {
        if self.code == "HTTP_401" { return .unauthorized }
        switch self {
        case .notConfigured: return .notConfigured
        case .transport: return .offline(self.message)
        case .http(let c): return .server(code: c, detail: self.message)
        case .envelope(let e):
            switch e.knownCode {
            case .authMissing, .authInvalid:
                return .unauthorized
            default:
                let suffix = e.code.map { "（\($0)）" } ?? ""
                return .badResponse("\(self.message)\(suffix)")
            }
        case .decoding(let why): return .decoding(why)
        case .cancelled: return .cancelled
        }
    }
}

private struct ErrorOnlyEnvelope: Decodable {
    var ok: Bool?
    var error: SuperAppErrorPayload?
}

// MARK: - 统一请求器

struct SuperAppAPI {
    let baseURL: URL
    let token: String
    private let session: URLSession
    private static let sharedSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 180
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        #if canImport(Darwin)
        cfg.tlsMinimumSupportedProtocolVersion = .TLSv12
        #endif
        return URLSession(configuration: cfg)
    }()

    init?(config: ServerConfig) {
        guard let base = config.baseURL, !config.token.isEmpty else { return nil }
        self.baseURL = base
        self.token = config.token
        self.session = Self.sharedSession
    }

    func url(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SuperAppAPIError.notConfigured
        }
        let prefix = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        let resolvedPath: String
        if path.hasPrefix("/") {
            resolvedPath = path
        } else {
            let endpointBase = SuperAppEndpoint.base.hasSuffix("/") ? String(SuperAppEndpoint.base.dropLast()) : SuperAppEndpoint.base
            resolvedPath = endpointBase + "/" + path
        }
        comps.path = prefix + resolvedPath
        comps.queryItems = query.isEmpty ? nil : query
        if let encoded = comps.percentEncodedQuery, encoded.contains("+") {
            comps.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = comps.url else { throw SuperAppAPIError.transport("无法构建请求 URL") }
        return url
    }

    /// 统一 GET：解码 Envelope<T>，ok=false 或 HTTP 非 2xx 时按 error.code 抛出。
    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> (data: T, meta: SuperAppMeta?) {
        let req = try makeGETRequest(path, query: query)
        return try await send(req)
    }

    /// 与 get 相同的 GET 语义，额外返回原始响应 Data。
    func getWithRaw<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> (data: T, meta: SuperAppMeta?, raw: Data) {
        let req = try makeGETRequest(path, query: query)
        return try await sendWithRaw(req)
    }

    private func makeGETRequest(_ path: String, query: [URLQueryItem] = []) throws -> URLRequest {
        var req = URLRequest(url: try url(path, query: query))
        req.httpMethod = "GET"
        if path.hasPrefix("/api/v1/superapp/learning/dt") || path.hasPrefix(SuperAppEndpoint.learningDeeptutor) {
            req.timeoutInterval = 180
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("AllTime-iOS/\(AppVersion.marketing)", forHTTPHeaderField: "User-Agent")
        req.setValue(AppVersion.marketing, forHTTPHeaderField: "X-Client-Version")
        req.setValue("ios", forHTTPHeaderField: "X-Client-Platform")
        return req
    }

    func post<T: Decodable>(_ path: String, body: [String: Any], timeout: TimeInterval = 30) async throws -> (data: T, meta: SuperAppMeta?) {
        var req = URLRequest(url: try url(path))
        req.httpMethod = "POST"
        req.timeoutInterval = (path.hasPrefix("/api/v1/superapp/learning/dt") || path.hasPrefix(SuperAppEndpoint.learningDeeptutor)) ? 180 : timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("AllTime-iOS/\(AppVersion.marketing)", forHTTPHeaderField: "User-Agent")
        req.setValue(AppVersion.marketing, forHTTPHeaderField: "X-Client-Version")
        req.setValue("ios", forHTTPHeaderField: "X-Client-Platform")
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return try await send(req)
    }

    private func send<T: Decodable>(_ req: URLRequest) async throws -> (data: T, meta: SuperAppMeta?) {
        let raw = try await perform(req)
        return try decodeEnvelope(raw)
    }

    private func sendWithRaw<T: Decodable>(_ req: URLRequest) async throws -> (data: T, meta: SuperAppMeta?, raw: Data) {
        let raw = try await perform(req)
        let decoded: (data: T, meta: SuperAppMeta?) = try decodeEnvelope(raw)
        return (decoded.data, decoded.meta, raw)
    }

    private func perform(_ req: URLRequest) async throws -> Data {
        let raw: Data
        let resp: URLResponse
        do {
            (raw, resp) = try await session.data(for: req)
        } catch let e as URLError where e.code == .cancelled {
            throw SuperAppAPIError.cancelled
        } catch is CancellationError {
            throw SuperAppAPIError.cancelled
        } catch {
            throw SuperAppAPIError.transport((error as NSError).localizedDescription)
        }
        guard let http = resp as? HTTPURLResponse else {
            throw SuperAppAPIError.http(code: 0)
        }

        if raw.count > 10 * 1024 * 1024 {
            throw SuperAppAPIError.decoding("响应体超过 10MB 上限")
        }

        if !(200...299).contains(http.statusCode) {
            if let env = try? JSONDecoder().decode(ErrorOnlyEnvelope.self, from: raw),
               let err = env.error {
                throw SuperAppAPIError.envelope(err)
            }
            throw SuperAppAPIError.http(code: http.statusCode)
        }
        return raw
    }

    private func decodeEnvelope<T: Decodable>(_ raw: Data) throws -> (data: T, meta: SuperAppMeta?) {
        let env: SuperAppEnvelope<T>
        do {
            env = try JSONDecoder().decode(SuperAppEnvelope<T>.self, from: raw)
        } catch {
            throw SuperAppAPIError.decoding(Self.describe(error))
        }
        if env.ok != true {
            if let err = env.error {
                throw SuperAppAPIError.envelope(err)
            }
            if env.ok == false {
                throw SuperAppAPIError.decoding("ok=false 但缺少 error")
            }
            throw SuperAppAPIError.decoding("ok 缺失")
        }
        if env.dataDecodeFailed {
            throw SuperAppAPIError.decoding("data 解析失败")
        }
        guard let data = env.usableData else {
            throw SuperAppAPIError.decoding("data 为空")
        }
        if let list = data as? SuperAppListPaginationProviding, !list.itemsPresent {
            throw SuperAppAPIError.decoding("列表未下发或格式异常")
        }
        return (data, env.meta)
    }

    /// 最小连接诊断：唯一允许的非 /superapp 路径，只返回存活状态。
    func diagnose() async throws -> HealthResponse {
        var req = URLRequest(url: try url("/api/v1/health"))
        req.httpMethod = "GET"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (raw, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw SuperAppAPIError.http(code: (resp as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return try JSONDecoder().decode(HealthResponse.self, from: raw)
    }

    private static func describe(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return "unknown" }
        switch e {
        case .keyNotFound(let key, _): return "缺少字段 \(key.stringValue)"
        case .typeMismatch(_, let ctx): return "类型不符 \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case .valueNotFound(_, let ctx): return "空值 \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case .dataCorrupted: return "数据损坏"
        @unknown default: return "unknown"
        }
    }
}

// MARK: - 统一游标分页器（limit/cursor，不解析 cursor 内容）

@MainActor
final class CursorPaginator<Item: Decodable>: ObservableObject {
    @Published private(set) var items: [Item] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: SuperAppAPIError?
    @Published private(set) var pagination: SuperAppPagination?
    @Published private(set) var droppedCount = 0
    private var generation = 0

    var hasMore: Bool { pagination?.hasMore == true && pagination?.nextCursor != nil }

    /// `fetch` 接收 (limit, cursor) 并返回统一列表结果。
    func reset(limit: Int = 20, fetch: (_ limit: Int, _ cursor: String?) async throws -> (items: [Item], meta: SuperAppMeta?)) async {
        generation += 1
        let gen = generation
        error = nil
        pagination = nil
        await load(limit: limit, cursor: nil, fetch: fetch, replace: true, generation: gen)
    }

    func loadMore(limit: Int = 20, fetch: (_ limit: Int, _ cursor: String?) async throws -> (items: [Item], meta: SuperAppMeta?)) async {
        guard hasMore, !isLoading else { return }
        let gen = generation
        await load(limit: limit, cursor: pagination?.nextCursor, fetch: fetch, replace: false, generation: gen)
    }

    func reset(limit: Int = 20, fetch: (_ limit: Int, _ cursor: String?) async throws -> SuperAppList<Item>) async {
        generation += 1
        let gen = generation
        error = nil
        pagination = nil
        await loadList(limit: limit, cursor: nil, fetch: fetch, replace: true, generation: gen)
    }

    func loadMore(limit: Int = 20, fetch: (_ limit: Int, _ cursor: String?) async throws -> SuperAppList<Item>) async {
        guard hasMore, !isLoading else { return }
        let gen = generation
        await loadList(limit: limit, cursor: pagination?.nextCursor, fetch: fetch, replace: false, generation: gen)
    }

    private func load(limit: Int, cursor: String?, fetch: (_ limit: Int, _ cursor: String?) async throws -> (items: [Item], meta: SuperAppMeta?), replace: Bool, generation gen: Int) async {
        isLoading = true
        defer { if gen == generation { isLoading = false } }
        do {
            let r = try await fetch(limit, cursor)
            guard gen == generation else { return }
            if replace {
                items = r.items
            } else {
                items.append(contentsOf: r.items)
            }
            pagination = r.meta?.pagination
            if replace { droppedCount = 0 }
            error = nil
        } catch let e as SuperAppAPIError {
            guard gen == generation else { return }
            if case .cancelled = e { return }
            error = e
        } catch is CancellationError {
            return
        } catch let err {
            guard gen == generation else { return }
            error = .transport((err as NSError).localizedDescription)
        }
    }

    private func loadList(limit: Int, cursor: String?, fetch: (_ limit: Int, _ cursor: String?) async throws -> SuperAppList<Item>, replace: Bool, generation gen: Int) async {
        isLoading = true
        defer { if gen == generation { isLoading = false } }
        do {
            let list = try await fetch(limit, cursor)
            guard gen == generation else { return }
            guard list.itemsPresent else {
                throw SuperAppAPIError.decoding("列表未下发或格式异常")
            }
            if replace {
                items = list.items
                droppedCount = list.droppedCount
            } else {
                items.append(contentsOf: list.items)
                droppedCount += list.droppedCount
            }
            pagination = list.pagination
            error = nil
        } catch let e as SuperAppAPIError {
            guard gen == generation else { return }
            if case .cancelled = e { return }
            error = e
        } catch is CancellationError {
            return
        } catch let err {
            guard gen == generation else { return }
            error = .transport((err as NSError).localizedDescription)
        }
    }
}
