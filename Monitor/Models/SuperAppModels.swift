import Foundation

// MARK: - 超级 App 统一接口数据层（/api/v1/superapp/*）
//
// 契约：{api_version, ok, data, error, meta}；所有字段可选解码，未知保持 nil，不补 0。
// 错误只按 error.code 映射，不解析自由文本。时间为 RFC 3339 UTC。

// MARK: Envelope

struct SuperAppEnvelope<T: Decodable>: Decodable {
    let apiVersion: String?
    let ok: Bool?
    let data: T?
    let dataDecodeFailed: Bool
    let error: SuperAppErrorPayload?
    let meta: SuperAppMeta?

    var usableData: T? {
        if dataDecodeFailed { return nil }
        if ok == false { return nil }
        return data
    }

    enum CodingKeys: String, CodingKey {
        case apiVersion = "api_version"
        case ok, data, error, meta
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiVersion = try? c.decodeIfPresent(String.self, forKey: .apiVersion)
        ok = try? c.decodeIfPresent(Bool.self, forKey: .ok)
        let decodedMeta = (try? c.decodeIfPresent(SuperAppMeta.self, forKey: .meta)) ?? nil
        meta = decodedMeta
        var decodedData: T?
        var decodedDataFailed = false
        do {
            decodedData = try c.decodeIfPresent(T.self, forKey: .data)
        } catch {
            decodedData = nil
            decodedDataFailed = true
        }
        if var list = decodedData as? SuperAppListPaginationProviding {
            if let pagination = decodedMeta?.pagination { list.pagination = pagination }
            data = list as? T
        } else {
            data = decodedData
        }
        dataDecodeFailed = decodedDataFailed
        error = (try? c.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)) ?? nil
    }
}

// MARK: 错误对象

struct SuperAppErrorPayload: Decodable, Equatable {
    let code: String?
    let message: String?
    let source: String?
    let retryable: Bool?
    let details: SuperAppFlexJSON?

    enum CodingKeys: String, CodingKey { case code, message, source, retryable, details }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let str = try? single.decode(String.self) {
            code = nil
            message = str
            source = nil
            retryable = nil
            details = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        message = try? c.decodeIfPresent(String.self, forKey: .message)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        retryable = try? c.decodeIfPresent(Bool.self, forKey: .retryable)
        details = (try? c.decodeIfPresent(SuperAppFlexJSON.self, forKey: .details)) ?? nil
    }
}

/// 错误码表（统一接口回执 §3.3）。未知 code 不猜测，保留原始字符串。
enum SuperAppErrorCode: String {
    case authMissing = "AUTH_MISSING"
    case authInvalid = "AUTH_INVALID"
    case authScopeInsufficient = "AUTH_SCOPE_INSUFFICIENT"
    case validationFailed = "VALIDATION_FAILED"
    case invalidCursor = "INVALID_CURSOR"
    case notFound = "NOT_FOUND"
    case methodNotAllowed = "METHOD_NOT_ALLOWED"
    case conflict = "CONFLICT"
    case confirmationRequired = "CONFIRMATION_REQUIRED"
    case confirmationInvalid = "CONFIRMATION_INVALID"
    case confirmationExpired = "CONFIRMATION_EXPIRED"
    case payloadTooLarge = "PAYLOAD_TOO_LARGE"
    case unsupportedMediaType = "UNSUPPORTED_MEDIA_TYPE"
    case lengthRequired = "LENGTH_REQUIRED"
    case rangeNotSatisfiable = "RANGE_NOT_SATISFIABLE"
    case rateLimited = "RATE_LIMITED"
    case versionUnsupported = "VERSION_UNSUPPORTED"
    case pathForbidden = "PATH_FORBIDDEN"
    case quotaExceeded = "QUOTA_EXCEEDED"
    case sourceOffline = "SOURCE_OFFLINE"
    case sourceUnavailable = "SOURCE_UNAVAILABLE"
    case upstreamTimeout = "UPSTREAM_TIMEOUT"
    case upstreamUnavailable = "UPSTREAM_UNAVAILABLE"
    case serviceUnavailable = "SERVICE_UNAVAILABLE"
    case shareGone = "SHARE_GONE"
    case internalError = "INTERNAL_ERROR"
    case notImplemented = "NOT_IMPLEMENTED"
    case sourceDegraded = "SOURCE_DEGRADED"
}

extension SuperAppErrorPayload {
    var knownCode: SuperAppErrorCode? { code.flatMap(SuperAppErrorCode.init(rawValue:)) }
    var isRetryable: Bool { retryable ?? false }
    var displayText: String {
        switch knownCode {
        case .authMissing, .authInvalid: return "登录状态已失效，请重新登录"
        case .authScopeInsufficient, .pathForbidden: return "当前账号没有执行此操作的权限"
        case .validationFailed, .invalidCursor: return "请求参数有误，请检查后重试"
        case .notFound: return "请求的内容不存在或已被移除"
        case .methodNotAllowed, .notImplemented: return "当前接口暂不支持此操作"
        case .conflict, .confirmationInvalid: return "操作与当前状态冲突，请刷新后重试"
        case .confirmationRequired: return "此操作需要确认后继续"
        case .confirmationExpired: return "确认已过期，请重新发起操作"
        case .payloadTooLarge: return "提交内容过大，请精简后重试"
        case .unsupportedMediaType: return "文件或内容格式不受支持"
        case .lengthRequired, .rangeNotSatisfiable: return "请求范围或长度不符合要求"
        case .rateLimited: return "操作过于频繁，请稍后重试"
        case .versionUnsupported: return "客户端版本不受支持，请升级后重试"
        case .quotaExceeded: return "额度已用尽，请稍后再试"
        case .sourceOffline, .sourceUnavailable, .serviceUnavailable: return "服务暂时不可用，请稍后重试"
        case .upstreamTimeout: return "上游服务响应超时，请稍后重试"
        case .upstreamUnavailable: return "上游服务暂时不可用，请稍后重试"
        case .sourceDegraded: return "数据源部分降级，展示结果可能不完整"
        case .shareGone: return "分享内容已失效"
        case .internalError: return "服务出现异常，请稍后重试"
        case nil:
            if let rawCode = code?.trimmingCharacters(in: .whitespacesAndNewlines), !rawCode.isEmpty {
                return "未知错误（\(rawCode)），请稍后重试"
            }
            return "未知错误，请稍后重试"
        }
    }
}

// MARK: 分页

struct SuperAppPagination: Decodable, Equatable {
    let limit: Int?
    let nextCursor: String?
    let hasMore: Bool?
    let total: Int?

    enum CodingKeys: String, CodingKey {
        case limit
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
        case total
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        limit = try? c.decodeIfPresent(Int.self, forKey: .limit)
        nextCursor = try? c.decodeIfPresent(String.self, forKey: .nextCursor)
        hasMore = try? c.decodeIfPresent(Bool.self, forKey: .hasMore)
        total = try? c.decodeIfPresent(Int.self, forKey: .total)
    }
}

struct SuperAppMeta: Decodable, Equatable {
    let requestId: String?
    let generatedAt: String?
    let timezone: String?
    let durationMs: Int?
    let degraded: Bool?
    let warnings: [SuperAppErrorPayload]?
    let pagination: SuperAppPagination?
    let serverVersion: String?

    enum CodingKeys: String, CodingKey {
        case requestId = "request_id"
        case generatedAt = "generated_at"
        case timezone
        case durationMs = "duration_ms"
        case degraded, warnings, pagination
        case serverVersion = "server_version"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        requestId = try? c.decodeIfPresent(String.self, forKey: .requestId)
        generatedAt = try? c.decodeIfPresent(String.self, forKey: .generatedAt)
        timezone = try? c.decodeIfPresent(String.self, forKey: .timezone)
        durationMs = try? c.decodeIfPresent(Int.self, forKey: .durationMs)
        degraded = try? c.decodeIfPresent(Bool.self, forKey: .degraded)
        warnings = (try? c.decodeIfPresent([SuperAppErrorPayload].self, forKey: .warnings)) ?? nil
        pagination = (try? c.decodeIfPresent(SuperAppPagination.self, forKey: .pagination)) ?? nil
        serverVersion = try? c.decodeIfPresent(String.self, forKey: .serverVersion)
    }
}

// MARK: 柔性 JSON（details 等未知形状，不因形状漂移炸整页）

enum SuperAppFlexJSON: Decodable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: SuperAppFlexJSON])
    case array([SuperAppFlexJSON])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let d = try? c.decode(Double.self) { self = .number(d); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([SuperAppFlexJSON].self) { self = .array(a); return }
        if let o = try? c.decode([String: SuperAppFlexJSON].self) { self = .object(o); return }
        self = .null
    }
}

// MARK: RFC 3339 UTC 时间解码

enum SuperAppTime {
    private static let formatterLock = NSLock()

    // 静态复用：ISO8601DateFormatter 构造昂贵，避免视图 body / 列表解析时每次新建。
    private static let internetFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// 严格解析 RFC 3339 UTC（带 Z 或偏移）。失败返回 nil，绝不回退成本地时间或 0。
    static func date(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        formatterLock.lock()
        defer { formatterLock.unlock() }
        if let d = internetFormatter.date(from: raw) { return d }
        // 仅带小数秒时归一化到 3 位，避免无小数时白跑解析。
        let normalized: String
        if let dot = raw.firstIndex(of: ".") {
            let fracStart = raw.index(after: dot)
            let fracEnd = raw[fracStart...].firstIndex(where: { !$0.isNumber }) ?? raw.endIndex
            let frac = raw[fracStart..<fracEnd]
            guard !frac.isEmpty else { return nil }
            let padded: String
            if frac.count >= 3 {
                padded = String(frac.prefix(3))
            } else {
                padded = String(frac) + String(repeating: "0", count: 3 - frac.count)
            }
            normalized = String(raw[..<dot]) + "." + padded + String(raw[fracEnd...])
        } else {
            normalized = raw
        }
        return fractionalFormatter.date(from: normalized)
    }

    static func date(_ raw: String?, decoder: Decoder) -> Date? { date(raw) }
}

// MARK: 列表结果（data.items + meta.pagination）

protocol SuperAppListPaginationProviding {
    var pagination: SuperAppPagination? { get set }
    var itemsPresent: Bool { get }
    var droppedCount: Int { get }
}

struct SuperAppList<T: Decodable>: Decodable, SuperAppListPaginationProviding {
    let items: [T]
    let itemsPresent: Bool
    let droppedCount: Int
    var pagination: SuperAppPagination?

    enum CodingKeys: String, CodingKey { case items, pagination }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if var arr = try? c.nestedUnkeyedContainer(forKey: .items) {
            itemsPresent = true
            var decoded: [T] = []
            var dropped = 0
            while !arr.isAtEnd {
                let idx = arr.currentIndex
                if let item = try? arr.decode(T.self) {
                    decoded.append(item)
                } else {
                    dropped += 1
                }
                if arr.currentIndex == idx {
                    _ = try? arr.decode(SuperAppFlexJSON.self)
                    if arr.currentIndex == idx { break }
                }
            }
            items = decoded
            droppedCount = dropped
        } else {
            itemsPresent = false
            items = []
            droppedCount = 0
        }
        pagination = (try? c.decodeIfPresent(SuperAppPagination.self, forKey: .pagination)) ?? nil
    }
}

// 条件合成 Equatable：仅当元素可比较时成立，便于视图层做等值 diff；不改变解码行为。
extension SuperAppList: Equatable where T: Equatable {}

extension SuperAppEnvelope: Equatable where T: Equatable {}
