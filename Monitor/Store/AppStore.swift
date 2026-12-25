import Foundation
import SwiftUI

// MARK: - 单区块加载状态

enum SectionState<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(APIError, Value?)

    var value: Value? {
        switch self {
        case .loaded(let v): return v
        case .failed(_, let previous): return previous
        default: return nil
        }
    }

    var error: APIError? {
        if case .failed(let e, _) = self { return e }
        return nil
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    var hasLoadedOnce: Bool {
        switch self {
        case .loaded, .failed: return true
        default: return false
        }
    }
}

// MARK: - 全局状态

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    // 配置
    @Published private(set) var config: ServerConfig
    @Published private(set) var isConfigured: Bool

    // 各栏数据
    @Published var summary: SectionState<Summary> = .idle
    @Published var services: SectionState<ServicesResponse> = .idle
    @Published var history: SectionState<HistorySeries> = .idle
    @Published var logs: SectionState<LogsResponse> = .idle
    @Published var llm: SectionState<LLMResponse> = .idle
    @Published var providers: SectionState<ProvidersResponse> = .idle
    @Published var company: SectionState<CompanyResponse> = .idle
    @Published var version: SectionState<VersionResponse> = .idle
    @Published var interfaces: SectionState<InterfacesResponse> = .idle
    @Published var timers: SectionState<TimersResponse> = .idle
    @Published var keys: SectionState<KeysResponse> = .idle
    @Published var priority: SectionState<PriorityResponse> = .idle
    @Published var teamMessages: SectionState<TeamMessagesResponse> = .idle
    @Published var historyBatch: SectionState<HistoryBatchResponse> = .idle
    @Published var writeInFlight = false
    /// 五栏选中项（总览待处理/全局搜索跨栏跳转用）。
    @Published var selectedTab: Int = 0
    @Published var focusTaskId: String?
    @Published var focusAgentName: String?
    @Published var logSource: LogSource = .all {
        didSet {
            if oldValue != logSource {
                logs = .idle
                Task { await loadLogs() }
            }
        }
    }

    // 曲线选择
    @Published var historyMetric: HistoryMetric = .cpu {
        didSet {
            if oldValue != historyMetric {
                history = .idle
                Task { await loadHistory() }
            }
        }
    }
    @Published var historyRange: HistoryRange = .h1 {
        didSet {
            if oldValue != historyRange {
                history = .idle
                Task { await loadHistory() }
            }
        }
    }

    // 未读日志
    @Published private(set) var lastReadLogTs: Int64

    // 全局刷新节流
    private(set) var lastRefreshAt: Date?
    @Published private(set) var isRefreshing = false

    let client = APIClient()
    let notifications = NotificationManager.shared

    private var refreshTask: Task<Void, Never>?
    private var refreshSeq = 0
    private var timerTask: Task<Void, Never>?
    private var interfacesLoadGen = 0
    private var timersLoadGen = 0
    private var keysLoadGen = 0
    private var teamMessagesLoadGen = 0
    private var historyBatchLoadGen = 0
    private var priorityLoadGen = 0
    private var servicesLoadGen = 0
    private var historyLoadGen = 0
    private var logsLoadGen = 0
    private var llmLoadGen = 0
    private var providersLoadGen = 0
    private var companyLoadGen = 0
    private var versionLoadGen = 0
    @Published private(set) var configRevision = 0

    // MARK: 初始化

    private init() {
        var savedURL: String?
        var savedToken: String?
        var savedReadTs: String?
        do {
            savedURL = try Keychain.string(for: .baseURL)
            savedToken = try Keychain.string(for: .token)
            savedReadTs = try Keychain.string(for: .lastReadTs)
        } catch {
            // 未找到返回 nil；读取故障时仅在内存回退默认值，不写入或删除 Keychain。
            savedURL = nil
            savedToken = nil
            savedReadTs = nil
        }
        let url = savedURL ?? ServerConfig.defaultBaseURL
        let token = savedToken ?? ""
        // 先构造局部变量：此时 self 尚未完成初始化，不能通过 self.config 读回。
        let cfg = ServerConfig(baseURLString: url, token: token)
        self.config = cfg
        self.isConfigured = cfg.isReady
        self.lastReadLogTs = Int64(savedReadTs ?? "") ?? 0
    }

    // MARK: 配置读写

    func saveConfig(baseURLString: String, token: String) throws {
        guard let url = ServerConfig.normalize(baseURLString) else {
            throw APIError.invalidServerURL(baseURLString)
        }
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousURL = try Keychain.readString(for: .baseURL)
        let previousToken = try Keychain.readString(for: .token) ?? ""
        let identityChanged = trimmedToken != previousToken || url.absoluteString != config.baseURLString
        do {
            try Keychain.set(url.absoluteString, for: .baseURL)
            if trimmedToken.isEmpty {
                Keychain.delete(.token)
            } else {
                try Keychain.set(trimmedToken, for: .token)
            }
        } catch {
            if let previousURL = previousURL {
                try? Keychain.set(previousURL, for: .baseURL)
            } else {
                Keychain.delete(.baseURL)
            }
            if previousToken.isEmpty {
                Keychain.delete(.token)
            } else {
                try? Keychain.set(previousToken, for: .token)
            }
            throw error
        }
        if trimmedToken.isEmpty || identityChanged {
            Keychain.delete(.lastReadTs)
            lastReadLogTs = 0
            if !trimmedToken.isEmpty { notifications.resetBaseline() }
        }
        config = ServerConfig(baseURLString: url.absoluteString, token: trimmedToken)
        isConfigured = config.isReady
        resetSections()
    }

    func clearToken() {
        Keychain.delete(.token)
        Keychain.delete(.lastReadTs)
        config = ServerConfig(baseURLString: config.baseURLString, token: "")
        isConfigured = false
        lastReadLogTs = 0
        resetSections()
    }

    func resetAll() {
        Keychain.deleteAll()
        config = ServerConfig(baseURLString: ServerConfig.defaultBaseURL, token: "")
        isConfigured = false
        lastReadLogTs = 0
        resetSections()
    }

    private func resetSections() {
        configRevision += 1
        SuperAppStore.shared.clear()
        refreshSeq += 1
        refreshTask?.cancel()
        refreshTask = nil
        isRefreshing = false
        writeInFlight = false
        lastRefreshAt = nil
        focusTaskId = nil
        focusAgentName = nil
        if !isConfigured { notifications.resetBaseline() }
        interfacesLoadGen += 1
        timersLoadGen += 1
        keysLoadGen += 1
        teamMessagesLoadGen += 1
        historyBatchLoadGen += 1
        priorityLoadGen += 1
        servicesLoadGen += 1
        historyLoadGen += 1
        logsLoadGen += 1
        llmLoadGen += 1
        providersLoadGen += 1
        companyLoadGen += 1
        versionLoadGen += 1
        summary = .idle
        services = .idle
        history = .idle
        logs = .idle
        llm = .idle
        providers = .idle
        company = .idle
        version = .idle
        interfaces = .idle
        timers = .idle
        keys = .idle
        priority = .idle
        teamMessages = .idle
        historyBatch = .idle
        cachedUnreadLogCount = -1
    }

    // MARK: 刷新

    /// 全量刷新。`force=false` 时 20 秒内重复调用直接返回，避免切栏抖动。
    func refreshAll(force: Bool = false) async {
        guard isConfigured else { return }
        if !force, let running = refreshTask, isRefreshing {
            await running.value
            return
        }
        if !force, let last = lastRefreshAt, Date().timeIntervalSince(last) < 20,
           summary.value != nil, summary.error == nil,
           services.hasLoadedOnce, services.error == nil,
           history.hasLoadedOnce, history.error == nil,
           logs.hasLoadedOnce, logs.error == nil,
           llm.hasLoadedOnce, llm.error == nil,
           providers.hasLoadedOnce, providers.error == nil,
           company.hasLoadedOnce, company.error == nil,
           version.hasLoadedOnce, version.error == nil,
           priority.hasLoadedOnce, priority.error == nil {
            return
        }
        refreshSeq += 1
        let seq = refreshSeq
        refreshTask?.cancel()
        isRefreshing = true
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performRefresh(seq: seq)
        }
        refreshTask = task
        await task.value
        if seq == refreshSeq { refreshTask = nil }
    }

    private func performRefresh(seq: Int) async {
        guard isConfigured, seq == refreshSeq, !Task.isCancelled else {
            if seq == refreshSeq { isRefreshing = false }
            return
        }
        defer {
            if seq == refreshSeq {
                isRefreshing = false
                if !Task.isCancelled {
                    lastRefreshAt = Date()
                }
            }
        }
        guard !Task.isCancelled else { return }

        let cfg = config
        let client = self.client

        // 总览先走：其它栏的摘要依赖它，但失败也各自独立，互不阻塞。
        if summary.value == nil { summary = .loading }
        do {
            let s = try await client.summary(config: cfg)
            guard !Task.isCancelled else { return }
            summary = .loaded(s)
            notifications.process(summary: s)
        } catch {
            guard !Task.isCancelled else { return }
            summary = .failed(Self.apiError(error), summary.value)
        }
        guard !Task.isCancelled else { return }

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadServicesIntoState(cfg: cfg, client: client) }
            group.addTask { await self.loadHistoryIntoState(cfg: cfg, client: client) }
            group.addTask { await self.loadLogsIntoState(cfg: cfg, client: client) }
            group.addTask { await self.loadLLMIntoState(cfg: cfg, client: client) }
            group.addTask { await self.loadProvidersIntoState(cfg: cfg, client: client) }
            group.addTask { await self.loadCompanyIntoState(cfg: cfg, client: client) }
            group.addTask { await self.loadVersionIntoState(cfg: cfg, client: client) }
            group.addTask { await self.loadPriorityIntoState(cfg: cfg, client: client) }
        }
    }

    func loadServices() async {
        guard isConfigured else { return }
        await loadServicesIntoState(cfg: config, client: client)
    }

    func loadLogs() async {
        guard isConfigured else { return }
        await loadLogsIntoState(cfg: config, client: client)
    }

    func loadHistory() async {
        guard isConfigured else { return }
        await loadHistoryIntoState(cfg: config, client: client)
    }

    func loadProviders() async {
        guard isConfigured else { return }
        await loadProvidersIntoState(cfg: config, client: client)
    }

    func loadCompany() async {
        guard isConfigured else { return }
        await loadCompanyIntoState(cfg: config, client: client)
    }

    func loadVersion() async {
        guard isConfigured else { return }
        await loadVersionIntoState(cfg: config, client: client)
    }

    func loadInterfaces() async {
        guard isConfigured else { return }
        let previous = interfaces
        interfacesLoadGen += 1
        guard !interfaces.isLoading else {
            interfacesLoadGen -= 1
            return
        }
        let gen = interfacesLoadGen
        interfaces = .loading
        do {
            let v = try await client.interfaces(config: config)
            guard gen == interfacesLoadGen else { return }
            interfaces = .loaded(v)
        } catch {
            guard gen == interfacesLoadGen else { return }
            let apiError = Self.apiError(error)
            if error is CancellationError {
                interfaces = previous
                return
            }
            if case .cancelled = apiError {
                interfaces = previous
                return
            }
            interfaces = .failed(apiError, previous.value)
        }
    }

    func loadTimers() async {
        guard isConfigured else { return }
        let previous = timers
        timersLoadGen += 1
        guard !timers.isLoading else {
            timersLoadGen -= 1
            return
        }
        let gen = timersLoadGen
        if timers.value == nil { timers = .loading }
        do {
            let v = try await client.timers(config: config)
            guard gen == timersLoadGen else { return }
            timers = .loaded(v)
        } catch {
            guard gen == timersLoadGen else { return }
            let apiError = Self.apiError(error)
            if error is CancellationError {
                timers = previous
                return
            }
            if case .cancelled = apiError {
                timers = previous
                return
            }
            timers = .failed(apiError, previous.value)
        }
    }

    func loadKeys() async {
        guard isConfigured else { return }
        let previous = keys
        keysLoadGen += 1
        guard !keys.isLoading else {
            keysLoadGen -= 1
            return
        }
        let gen = keysLoadGen
        keys = .loading
        do {
            let v = try await client.keys(config: config)
            guard gen == keysLoadGen else { return }
            keys = .loaded(v)
        } catch {
            guard gen == keysLoadGen else { return }
            let apiError = Self.apiError(error)
            if error is CancellationError {
                keys = previous
                return
            }
            if case .cancelled = apiError {
                keys = previous
                return
            }
            keys = .failed(apiError, previous.value)
        }
    }

    func loadPriority() async {
        guard isConfigured else { return }
        await loadPriorityIntoState(cfg: config, client: client)
    }

    func loadTeamMessages() async {
        guard isConfigured else { return }
        guard !teamMessages.isLoading else { return }
        let previous = teamMessages
        teamMessagesLoadGen += 1
        let gen = teamMessagesLoadGen
        teamMessages = .loading
        do {
            let v = try await client.teamMessages(config: config)
            guard gen == teamMessagesLoadGen else { return }
            teamMessages = .loaded(v)
        } catch {
            guard gen == teamMessagesLoadGen else { return }
            let apiError = Self.apiError(error)
            if error is CancellationError {
                teamMessages = previous
                return
            }
            if case .cancelled = apiError {
                teamMessages = previous
                return
            }
            teamMessages = .failed(apiError, previous.value)
        }
    }

    func loadHistoryBatch24h() async {
        guard isConfigured else { return }
        guard !historyBatch.isLoading else { return }
        let previous = historyBatch
        historyBatchLoadGen += 1
        let gen = historyBatchLoadGen
        historyBatch = .loading
        do {
            let v = try await client.historyBatch24h(config: config)
            guard gen == historyBatchLoadGen else { return }
            historyBatch = .loaded(v)
        } catch {
            guard gen == historyBatchLoadGen else { return }
            let apiError = Self.apiError(error)
            if error is CancellationError {
                historyBatch = previous
                return
            }
            if case .cancelled = apiError {
                historyBatch = previous
                return
            }
            historyBatch = .failed(apiError, previous.value)
        }
    }

    // MARK: 各栏实现

    private func loadServicesIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        servicesLoadGen += 1
        let gen = servicesLoadGen
        if services.value == nil { services = .loading }
        do {
            let v = try await client.services(config: cfg)
            guard !Task.isCancelled, gen == servicesLoadGen else { return }
            services = .loaded(v)
        } catch {
            guard !Task.isCancelled, gen == servicesLoadGen else { return }
            services = .failed(Self.apiError(error), services.value)
        }
    }

    private func loadHistoryIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        historyLoadGen += 1
        let gen = historyLoadGen
        let metric = historyMetric
        let range = historyRange
        if history.value == nil { history = .loading }
        do {
            let series = try await client.history(config: cfg, metric: metric, range: range)
            // 防止用户在请求期间又切了参数
            guard !Task.isCancelled, gen == historyLoadGen, metric == historyMetric, range == historyRange else { return }
            history = .loaded(series)
        } catch {
            guard !Task.isCancelled, gen == historyLoadGen, metric == historyMetric, range == historyRange else { return }
            history = .failed(Self.apiError(error), history.value)
        }
    }

    private func loadLogsIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        logsLoadGen += 1
        let gen = logsLoadGen
        if logs.value == nil { logs = .loading }
        let source = logSource
        do {
            let response = try await client.logs(config: cfg, source: source)
            guard !Task.isCancelled, gen == logsLoadGen, source == logSource else { return }
            logs = .loaded(response)
            // 首次装好 app 时把基线定在最新一条，红点只统计「之后新到的」，
            // 而不是一上来就顶着 80 条未读。
            if source == .all {
                var newestTs: Int64 = 0
                for item in response.items {
                    if let ts = item.ts, ts > newestTs { newestTs = ts }
                }
                if lastReadLogTs == 0, newestTs > 0 {
                    lastReadLogTs = newestTs
                    try? Keychain.set(String(newestTs), for: .lastReadTs)
                    cachedUnreadLogCount = 0
                } else if lastReadLogTs > 0 {
                    var unread = 0
                    var sawReadBoundary = false
                    var hasMissingTs = false
                    for item in response.items {
                        guard let ts = item.ts, ts > 0 else {
                            hasMissingTs = true
                            continue
                        }
                        if ts > lastReadLogTs {
                            unread += 1
                        } else {
                            sawReadBoundary = true
                        }
                    }
                    if hasMissingTs || (!response.items.isEmpty && !sawReadBoundary) {
                        cachedUnreadLogCount = -1
                    } else {
                        cachedUnreadLogCount = unread
                    }
                } else {
                    cachedUnreadLogCount = response.items.isEmpty ? 0 : -1
                }
            }
        } catch {
            guard !Task.isCancelled, gen == logsLoadGen, source == logSource else { return }
            if source == .all { cachedUnreadLogCount = -1 }
            logs = .failed(Self.apiError(error), logs.value)
        }
    }

    private func loadLLMIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        llmLoadGen += 1
        let gen = llmLoadGen
        if llm.value == nil { llm = .loading }
        do {
            let v = try await client.llm(config: cfg)
            guard !Task.isCancelled, gen == llmLoadGen else { return }
            llm = .loaded(v)
        } catch {
            guard !Task.isCancelled, gen == llmLoadGen else { return }
            llm = .failed(Self.apiError(error), llm.value)
        }
    }

    private func loadProvidersIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        providersLoadGen += 1
        let gen = providersLoadGen
        if providers.value == nil { providers = .loading }
        do {
            let v = try await client.providers(config: cfg)
            guard !Task.isCancelled, gen == providersLoadGen else { return }
            providers = .loaded(v)
        } catch {
            guard !Task.isCancelled, gen == providersLoadGen else { return }
            providers = .failed(Self.apiError(error), providers.value)
        }
    }

    private func loadCompanyIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        companyLoadGen += 1
        let gen = companyLoadGen
        if company.value == nil { company = .loading }
        do {
            let v = try await client.company(config: cfg)
            guard !Task.isCancelled, gen == companyLoadGen else { return }
            company = .loaded(v)
        } catch {
            guard !Task.isCancelled, gen == companyLoadGen else { return }
            company = .failed(Self.apiError(error), company.value)
        }
    }

    private func loadVersionIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        versionLoadGen += 1
        let gen = versionLoadGen
        if version.value == nil { version = .loading }
        do {
            let v = try await client.version(config: cfg, current: AppVersion.marketing)
            guard !Task.isCancelled, gen == versionLoadGen else { return }
            version = .loaded(v)
        } catch {
            guard !Task.isCancelled, gen == versionLoadGen else { return }
            version = .failed(Self.apiError(error), version.value)
        }
    }

    private func loadPriorityIntoState(cfg: ServerConfig, client: APIClient) async {
        guard !Task.isCancelled else { return }
        priorityLoadGen += 1
        let gen = priorityLoadGen
        if priority.value == nil { priority = .loading }
        do {
            let v = try await client.priority(config: cfg)
            guard !Task.isCancelled, gen == priorityLoadGen else { return }
            priority = .loaded(v)
        } catch {
            guard !Task.isCancelled, gen == priorityLoadGen else { return }
            priority = .failed(Self.apiError(error), priority.value)
        }
    }

    // MARK: 未读

    private var cachedUnreadLogCount = -1

    /// 未读 = 时间戳晚于「上次打开日志页」的日志条数。
    var unreadLogCount: Int { cachedUnreadLogCount }

    func markLogsRead() {
        guard logSource == .all else { return }
        guard logs.error == nil else { return }
        guard let items = logs.value?.items, !items.isEmpty else { return }
        var newest: Int64 = 0
        for item in items {
            if let ts = item.ts, ts > newest { newest = ts }
        }
        guard newest > 0 else { return }
        guard newest > lastReadLogTs else { return }
        lastReadLogTs = newest
        cachedUnreadLogCount = 0
        try? Keychain.set(String(newest), for: .lastReadTs)
    }

    // MARK: 定时刷新

    func startAutoRefresh() {
        guard timerTask == nil else { return }
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                guard let self else { break }
                await self.refreshAll(force: false)
            }
        }
    }

    func stopAutoRefresh() {
        timerTask?.cancel()
        timerTask = nil
    }

    // MARK: 便捷

    /// 总览整体灯：优先用后端 status；后端没有时按 reasons 兜底。
    var overallStatus: String {
        if let s = summary.value?.status?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        return overallReasons.isEmpty ? "unknown" : "degraded"
    }

    /// 有旧数据但最近一次刷新失败：仅表示数据陈旧，不代表服务本身降级。
    var isSummaryStale: Bool {
        summary.value != nil && summary.error != nil
    }

    var overallReasons: [String] {
        summary.value?.reasons ?? []
    }

    /// 有新版才亮红点（后端明确返回 update_available=true）。
    var hasAppUpdate: Bool {
        version.value?.updateAvailable == true
    }

    var latestAppVersion: String? {
        version.value?.latest?.latestVersion
    }

    static func apiError(_ error: Error) -> APIError {
        if let e = error as? APIError { return e }
        if error is CancellationError { return .cancelled }
        let message = (error as NSError).localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return .unknown(message.isEmpty ? "未知错误" : message)
    }
}
