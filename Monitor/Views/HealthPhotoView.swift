import SwiftUI
import UIKit
import PhotosUI
import AVFoundation

// MARK: - AllTime 拍照自动读取
//
// 流程：拍照 / 相册选图 → 压缩为长边 2048 的 JPEG（base64 ≤ 100MB）→ POST health/photo/extract
// 只识别不写库，返回 draft；弹出可编辑表单（类型 / 数值 / 单位 / 日期时间 / 备注 / 食物营养都可改）；
// 只有点「确认入库」才 POST health/photo/confirm 写入（健康记录 + 个人知识库）。
// 取消、关闭页面、识别失败都不会入库。提取不到的字段保持空，不编造。
//
// Info.plist 需要（如已有勿重复添加）：
//   NSCameraUsageDescription        = 用于拍摄体重秤 / 血糖仪 / 血压计 / 食物照片，AI 识别后由你确认入库
//   NSPhotoLibraryUsageDescription  = 用于从相册选择健康数据或食物照片，AI 识别后由你确认入库

extension SuperAppEndpoint {
    static let healthPhotoExtract = base + "/health/photo/extract"
    static let healthPhotoConfirm = base + "/health/photo/confirm"
}

// MARK: - 数据模型

/// 食物草稿：name / calories_kcal / protein_g / carbs_g / fat_g / portion
struct PhotoFoodDraft: Decodable, Equatable {
    let name: String?
    let caloriesKcal: Double?
    let proteinG: Double?
    let carbsG: Double?
    let fatG: Double?
    let portion: String?

    enum CodingKeys: String, CodingKey {
        case name, portion
        case caloriesKcal = "calories_kcal"
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        caloriesKcal = Self.flex(c, .caloriesKcal)
        proteinG = Self.flex(c, .proteinG)
        carbsG = Self.flex(c, .carbsG)
        fatG = Self.flex(c, .fatG)
        portion = try c.decodeIfPresent(String.self, forKey: .portion)
    }

    /// 模型偶尔把数字写成字符串，宽松解析，避免整包解码失败。
    private static func flex(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let d = try? c.decode(Double.self, forKey: key) { return d }
        if let s = try? c.decode(String.self, forKey: key) { return HealthPhotoFormat.parseNumber(s) }
        return nil
    }
}

/// extract 返回的 draft（全部字段可空，缺失即 null，不编造）
struct PhotoDraft: Decodable, Equatable {
    let type: String?
    let date: String?
    let time: String?
    let value: Double?
    let unit: String?
    let systolic: Double?
    let diastolic: Double?
    let pulse: Double?
    let context: String?
    let food: PhotoFoodDraft?
    let note: String?
    let confidence: Double?
    let rawText: String?

    enum CodingKeys: String, CodingKey {
        case type, date, time, value, unit, systolic, diastolic, pulse, context, food, note, confidence
        case rawText = "raw_text"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        time = try c.decodeIfPresent(String.self, forKey: .time)
        value = Self.flex(c, .value)
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
        systolic = Self.flex(c, .systolic)
        diastolic = Self.flex(c, .diastolic)
        pulse = Self.flex(c, .pulse)
        context = try c.decodeIfPresent(String.self, forKey: .context)
        food = try c.decodeIfPresent(PhotoFoodDraft.self, forKey: .food)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        confidence = Self.flex(c, .confidence)
        rawText = try c.decodeIfPresent(String.self, forKey: .rawText)
    }

    private static func flex(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let d = try? c.decode(Double.self, forKey: key) { return d }
        if let s = try? c.decode(String.self, forKey: key) { return HealthPhotoFormat.parseNumber(s) }
        return nil
    }
}

struct PhotoExtractResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let draft: PhotoDraft?

    enum CodingKeys: String, CodingKey {
        case ok, error, draft
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        error = try c.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        draft = try c.decodeIfPresent(PhotoDraft.self, forKey: .draft)
    }
}

/// 通用 JSON 值，用于展示 confirm 返回的 record.fields（后端字段结构不固定）
enum PhotoJSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case object([String: PhotoJSONValue])
    case array([PhotoJSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let d = try? c.decode(Double.self) { self = .number(d); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let o = try? c.decode([String: PhotoJSONValue].self) { self = .object(o); return }
        if let a = try? c.decode([PhotoJSONValue].self) { self = .array(a); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "unsupported json value")
    }

    var displayText: String {
        switch self {
        case .string(let s): return HealthPhotoFormat.clean(s).isEmpty ? "—" : s
        case .number(let d):
            let text = HealthPhotoFormat.numberText(d)
            return text.isEmpty ? "—" : text
        case .bool(let b): return b ? "true" : "false"
        case .null: return "—"
        case .array(let a):
            return a.isEmpty ? "—" : a.map(\.displayText).joined(separator: ", ")
        case .object(let o):
            return o.isEmpty ? "—" : o.keys.sorted().map { "\($0): \(o[$0]?.displayText ?? "—")" }.joined(separator: ", ")
        }
    }
}

struct PhotoRecord: Decodable {
    let id: String?
    let type: String?
    let date: String?
    let time: String?
    let note: String?
    let source: String?
    let createdAt: String?
    let fields: [String: PhotoJSONValue]?

    enum CodingKeys: String, CodingKey {
        case id, type, date, time, note, source, fields
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.stringValue(c, .id)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        time = try c.decodeIfPresent(String.self, forKey: .time)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        fields = try c.decodeIfPresent([String: PhotoJSONValue].self, forKey: .fields)
    }

    private static func stringValue(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        if let s = try? c.decode(String.self, forKey: key) { return s }
        if let i = try? c.decode(Int.self, forKey: key) { return String(i) }
        return nil
    }
}

struct PhotoConfirmResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let record: PhotoRecord?
    let kbWritten: Bool?

    enum CodingKeys: String, CodingKey {
        case ok, error, record
        case kbWritten = "kb_written"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        error = try c.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        record = try c.decodeIfPresent(PhotoRecord.self, forKey: .record)
        kbWritten = try c.decodeIfPresent(Bool.self, forKey: .kbWritten)
    }
}

struct PhotoConfirmResult {
    let record: PhotoRecord?
    let kbWritten: Bool?
}

// MARK: - 格式化 / 解析工具

enum HealthPhotoFormat {
    /// 全 app 统一按 Asia/Shanghai 处理日期时间（与 HealthModuleView 一致）
    static let shanghaiTimeZone: TimeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone.current

    static let typeOptions: [(key: String, label: String)] = [
        ("weight", "体重"),
        ("glucose", "血糖"),
        ("blood_pressure", "血压"),
        ("heart_rate", "心率"),
        ("temperature", "体温"),
        ("food", "饮食"),
        ("other", "其他")
    ]

    static func normalizeType(_ raw: String?) -> String {
        let t = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if typeOptions.contains(where: { $0.key == t }) { return t }
        return "other"
    }

    static func typeLabel(_ key: String) -> String {
        typeOptions.first(where: { $0.key == key })?.label ?? "其他"
    }

    static func defaultUnit(for type: String) -> String {
        switch type {
        case "weight": return "kg"
        case "glucose": return "mmol/L"
        case "blood_pressure": return "mmHg"
        case "heart_rate": return "bpm"
        case "temperature": return "℃"
        default: return ""
        }
    }

    static func contextLabel(_ context: String) -> String {
        switch context {
        case "fasting": return "空腹"
        case "postprandial": return "餐后"
        case "random": return "随机"
        default: return context
        }
    }

    static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 数字输入：兼容中英文逗号小数点
    static func parseNumber(_ s: String) -> Double? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // 英文逗号既可能是小数点也可能是千分位：同时存在点号或逗号后恰好 3 位时按千分位处理
        if t.contains(",") && t.contains(".") {
            t = t.replacingOccurrences(of: ",", with: "")
        } else if t.contains(",") {
            let parts = t.split(separator: ",", omittingEmptySubsequences: false)
            let integerPart = String(parts.first ?? "")
            if parts.count > 1 && parts.dropFirst().allSatisfy({ $0.count == 3 }) && !integerPart.isEmpty && integerPart != "-" && integerPart != "+" && integerPart != "0" && integerPart != "-0" && integerPart != "+0" {
                t = t.replacingOccurrences(of: ",", with: "")
            } else {
                t = t.replacingOccurrences(of: ",", with: ".")
            }
        }
        t = t.replacingOccurrences(of: "，", with: ".")
        guard !t.isEmpty, let value = Double(t), value.isFinite else { return nil }
        return value
    }

    private static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f
    }()

    /// 数值回填：整数不带小数点，小数最多两位
    static func numberText(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "" }
        return numberFormatter.string(from: NSNumber(value: v)) ?? String(v)
    }

    private static let dayFormatterShared: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = HealthPhotoFormat.shanghaiTimeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }()

    private static let timeFormatterShared: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = HealthPhotoFormat.shanghaiTimeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }()

    static func dayFormatter() -> DateFormatter { dayFormatterShared }
    static func timeFormatter() -> DateFormatter { timeFormatterShared }

    static func dayString(_ date: Date) -> String { dayFormatterShared.string(from: date) }
    static func timeString(_ date: Date) -> String { timeFormatterShared.string(from: date) }

    private static let parseDayFormatters: [DateFormatter] = ["yyyy-MM-dd", "yyyy/MM/dd", "yyyy-M-d", "yyyy/M/d"].map { fmt in
        let f = DateFormatter()
        f.dateFormat = fmt
        f.timeZone = HealthPhotoFormat.shanghaiTimeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }

    private static let iso8601Plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let iso8601Fraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// 日期字符串 → Date（按上海时区当天 0 点），兼容 yyyy-MM-dd / yyyy/MM/dd / ISO8601
    static func parseDay(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let d = iso8601Plain.date(from: s) { return d }
        if let d = iso8601Fraction.date(from: s) { return d }
        for f in parseDayFormatters {
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    private static let parseTimeFormatters: [DateFormatter] = ["HH:mm", "HH:mm:ss", "H:mm", "H:mm:ss"].map { fmt in
        let f = DateFormatter()
        f.dateFormat = fmt
        f.timeZone = HealthPhotoFormat.shanghaiTimeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        return f
    }

    /// 时间字符串 → Date（只取时分，日期部分无关），兼容 HH:mm / HH:mm:ss
    static func parseTime(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        for f in parseTimeFormatters {
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}

// MARK: - 图片后台处理载荷

fileprivate struct UncheckedSendable<T>: @unchecked Sendable {
    let value: T
}

fileprivate struct PhotoPayload: Sendable {
    let base64: String
    let mime: String
}

fileprivate struct PhotoProcessingResult: Sendable {
    let image: UncheckedSendable<UIImage>?
    let payload: PhotoPayload?
}

// MARK: - 图片压缩

enum HealthPhotoImage {
    static let maxLongEdge: CGFloat = 2048
    static let maxBase64Count = 100 * 1024 * 1024

    /// 压缩到长边 2048 的 JPEG 0.8，超 100MB base64 时逐级降质量；仍不行返回 nil。
    static func payload(from image: UIImage) -> (base64: String, mime: String)? {
        let resized = resizedImage(image, maxLongEdge: maxLongEdge)
        for quality in [CGFloat(0.8), 0.7, 0.6, 0.5, 0.35, 0.25] {
            guard let data = resized.jpegData(compressionQuality: quality) else { continue }
            let b64 = data.base64EncodedString()
            if b64.count <= maxBase64Count {
                return (b64, "image/jpeg")
            }
        }
        return nil
    }

    fileprivate static func process(data: Data) -> PhotoProcessingResult {
        guard let image = UIImage(data: data) else {
            return PhotoProcessingResult(image: nil, payload: nil)
        }
        let compressed = payload(from: image).map {
            PhotoPayload(base64: $0.base64, mime: $0.mime)
        }
        return PhotoProcessingResult(image: UncheckedSendable(value: image), payload: compressed)
    }

    static func previewImage(from image: UIImage) -> UIImage {
        resizedImage(image, maxLongEdge: 512)
    }

    private static func resizedImage(_ image: UIImage, maxLongEdge: CGFloat) -> UIImage {
        // UIImage.size 已反映 orientation，直接使用显示尺寸即可
        let w = image.size.width
        let h = image.size.height
        guard w > 0, h > 0 else { return image }
        let longest = max(w, h)
        guard longest > maxLongEdge else { return image }
        let scale = maxLongEdge / longest
        let target = CGSize(width: max(1, (w * scale).rounded()),
                            height: max(1, (h * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

// MARK: - Store（调用 extract / confirm）

@MainActor
final class HealthPhotoStore: ObservableObject {
    @Published private(set) var isExtracting = false
    @Published private(set) var isConfirming = false
    @Published var error: String?
    @Published private(set) var retryTitle: String = "重试"
    private var photoConfirmIdempotencyKey: String?
    private var photoConfirmDraftBody: NSDictionary?

    private static func retryTitle(for message: String) -> String {
        if message.contains("模糊") || message.contains("清晰") { return "重新拍照" }
        if message.contains("过大") || message.contains("压缩") { return "压缩后重试" }
        if message.contains("超时") { return "稍后重试" }
        if message.contains("不是健康") || message.contains("非健康") { return "更换图片" }
        if message.contains("无法识别") || message.contains("未能识别") { return "重新识别" }
        return "重试"
    }

    /// 只识别不写库
    func extract(imageBase64: String, mime: String) async -> PhotoDraft? {
        guard !isExtracting, !isConfirming else { return nil }
        photoConfirmIdempotencyKey = nil
        photoConfirmDraftBody = nil
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "还没配置服务器，请先去「基础设施」填好"
            retryTitle = "重试"
            return nil
        }
        isExtracting = true
        error = nil
        retryTitle = "重试"
        defer { isExtracting = false }
        do {
            let r: (data: PhotoExtractResponse, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthPhotoExtract,
                                   body: ["image_base64": imageBase64, "mime": mime], timeout: 180)
            let errorText = HealthPhotoFormat.clean(r.data.error?.displayText ?? "")
            if r.data.ok != true || r.data.error != nil {
                let msg = (errorText.isEmpty || errorText == "—") ? "请重试" : errorText
                error = "识别失败：\(msg)"
                retryTitle = Self.retryTitle(for: msg)
                return nil
            }
            guard let draft = r.data.draft else {
                error = "识别失败：识别结果为空"
                retryTitle = "重新识别"
                return nil
            }
            let foodHasValue = draft.food.map {
                !HealthPhotoFormat.clean($0.name ?? "").isEmpty || $0.caloriesKcal != nil || $0.proteinG != nil || $0.carbsG != nil || $0.fatG != nil || !HealthPhotoFormat.clean($0.portion ?? "").isEmpty
            } ?? false
            let draftHasValue = !HealthPhotoFormat.clean(draft.type ?? "").isEmpty || !HealthPhotoFormat.clean(draft.date ?? "").isEmpty || !HealthPhotoFormat.clean(draft.time ?? "").isEmpty || draft.value != nil || !HealthPhotoFormat.clean(draft.unit ?? "").isEmpty || draft.systolic != nil || draft.diastolic != nil || draft.pulse != nil || !HealthPhotoFormat.clean(draft.context ?? "").isEmpty || foodHasValue || !HealthPhotoFormat.clean(draft.note ?? "").isEmpty || !HealthPhotoFormat.clean(draft.rawText ?? "").isEmpty
            guard draftHasValue else {
                error = "识别失败：识别结果为空"
                retryTitle = "重新识别"
                return nil
            }
            photoConfirmIdempotencyKey = UUID().uuidString
            photoConfirmDraftBody = nil
            error = nil
            return draft
        } catch let e as SuperAppAPIError {
            let msg = HealthPhotoFormat.clean(e.message)
            error = msg.isEmpty ? "识别请求失败：请重试" : "识别请求失败：\(msg)"
            retryTitle = "重试"
            return nil
        } catch is DecodingError {
            self.error = "识别失败：服务返回数据异常，请稍后重试"
            retryTitle = "重试"
            return nil
        } catch {
            self.error = "识别失败：网络异常或服务无响应，请检查网络后重试"
            retryTitle = "重试"
            return nil
        }
    }

    /// 用户确认后才写库
    func confirm(draftBody: [String: Any], idempotencyKey suppliedKey: String? = nil) async -> PhotoConfirmResult? {
        guard !isConfirming, !isExtracting else { return nil }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "还没配置服务器，请先去「基础设施」填好"
            retryTitle = "重试"
            return nil
        }
        isConfirming = true
        error = nil
        retryTitle = "重试"
        defer { isConfirming = false }
        let currentBody = draftBody as NSDictionary
        let sameBody = photoConfirmDraftBody?.isEqual(currentBody) ?? true
        let idempotencyKey: String
        if let suppliedKey {
            idempotencyKey = suppliedKey
            photoConfirmIdempotencyKey = suppliedKey
        } else if let existing = photoConfirmIdempotencyKey, sameBody {
            idempotencyKey = existing
        } else {
            idempotencyKey = UUID().uuidString
            photoConfirmIdempotencyKey = idempotencyKey
        }
        photoConfirmDraftBody = currentBody
        do {
            let r: (data: PhotoConfirmResponse, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthPhotoConfirm,
                                   body: ["draft": draftBody, "idempotency_key": idempotencyKey])
            let errorText = HealthPhotoFormat.clean(r.data.error?.displayText ?? "")
            if r.data.ok != true || r.data.error != nil {
                let msg = (errorText.isEmpty || errorText == "—") ? "保存结果未确认，请核对后重试" : errorText
                if msg.contains("不同草稿") || msg.contains("idempotency_key") {
                    photoConfirmIdempotencyKey = nil
                    photoConfirmDraftBody = nil
                    error = "保存请求已失效，请核对健康记录后重试"
                } else {
                    error = msg
                }
                return nil
            }
            guard let record = r.data.record else {
                error = "保存结果未确认，请先查看健康记录，确认未写入后再重试"
                return nil
            }
            photoConfirmIdempotencyKey = nil
            photoConfirmDraftBody = nil
            error = nil
            return PhotoConfirmResult(record: record, kbWritten: r.data.kbWritten)
        } catch let e as SuperAppAPIError {
            let msg = HealthPhotoFormat.clean(e.message)
            if msg.contains("不同草稿") || msg.contains("idempotency_key") {
                photoConfirmIdempotencyKey = nil
                photoConfirmDraftBody = nil
                error = "保存请求已失效，请核对健康记录后重试"
            } else {
                error = msg.isEmpty ? "保存结果未确认，请核对后重试" : msg
            }
            return nil
        } catch is DecodingError {
            self.error = "保存结果未确认，请先查看健康记录，确认未写入后再重试"
            return nil
        } catch {
            self.error = "网络中断或响应超时，是否写入未确认；请先查看健康记录，确认未写入后再重试"
            return nil
        }
    }
}

// MARK: - 可编辑表单状态

private struct PhotoForm {
    var type: String = "other"
    var date: Date = Date()
    var dateWasProvided: Bool = true
    var includeTime: Bool = false
    var time: Date = Date()
    var valueText: String = ""
    var unitText: String = ""
    var systolicText: String = ""
    var diastolicText: String = ""
    var pulseText: String = ""
    var context: String = ""
    var foodName: String = ""
    var foodCalories: String = ""
    var foodProtein: String = ""
    var foodCarbs: String = ""
    var foodFat: String = ""
    var foodPortion: String = ""
    var note: String = ""
    var confidence: Double?
    var rawText: String?
}

private extension PhotoForm {
    /// 从 extract 的 draft 回填表单；缺失字段留空，不编造
    init(draft: PhotoDraft) {
        self.init()
        let t = HealthPhotoFormat.normalizeType(draft.type)
        type = t
        if let rawDate = draft.date, let parsedDate = HealthPhotoFormat.parseDay(rawDate) {
            date = parsedDate
            dateWasProvided = true
        } else {
            date = Date()
            dateWasProvided = false
        }
        if let ts = draft.time, let parsed = HealthPhotoFormat.parseTime(ts) {
            includeTime = true
            time = parsed
        } else {
            includeTime = false
        }
        valueText = HealthPhotoFormat.numberText(draft.value)
        let unit = HealthPhotoFormat.clean(draft.unit ?? "")
        unitText = unit
        systolicText = HealthPhotoFormat.numberText(draft.systolic)
        diastolicText = HealthPhotoFormat.numberText(draft.diastolic)
        pulseText = HealthPhotoFormat.numberText(draft.pulse)
        if let c = draft.context, ["fasting", "postprandial", "random"].contains(c) {
            context = c
        }
        if let f = draft.food {
            foodName = f.name ?? ""
            foodCalories = HealthPhotoFormat.numberText(f.caloriesKcal)
            foodProtein = HealthPhotoFormat.numberText(f.proteinG)
            foodCarbs = HealthPhotoFormat.numberText(f.carbsG)
            foodFat = HealthPhotoFormat.numberText(f.fatG)
            foodPortion = f.portion ?? ""
        }
        note = draft.note ?? ""
        confidence = draft.confidence
        rawText = draft.rawText
    }

    var summaryText: String {
        var parts: [String] = [HealthPhotoFormat.typeLabel(type)]
        switch type {
        case "blood_pressure":
            let s = HealthPhotoFormat.clean(systolicText)
            let d = HealthPhotoFormat.clean(diastolicText)
            let sText = s.isEmpty ? "—" : s
            let dText = d.isEmpty ? "—" : d
            parts.append("\(sText)/\(dText) mmHg")
            let p = HealthPhotoFormat.clean(pulseText)
            if !p.isEmpty { parts.append("脉搏 \(p) bpm") }
        case "food":
            let name = HealthPhotoFormat.clean(foodName)
            if !name.isEmpty { parts.append(name) }
            let kcal = HealthPhotoFormat.clean(foodCalories)
            if !kcal.isEmpty { parts.append("\(kcal) kcal") }
            let hasProtein = !HealthPhotoFormat.clean(foodProtein).isEmpty
            let hasCarbs = !HealthPhotoFormat.clean(foodCarbs).isEmpty
            let hasFat = !HealthPhotoFormat.clean(foodFat).isEmpty
            let hasPortion = !HealthPhotoFormat.clean(foodPortion).isEmpty
            let hasOtherFood = hasProtein || hasCarbs || hasFat || hasPortion
            if name.isEmpty && kcal.isEmpty && !hasOtherFood {
                parts.append("—")
            }
        default:
            let v = HealthPhotoFormat.clean(valueText)
            if v.isEmpty {
                parts.append("—")
            } else {
                let u = HealthPhotoFormat.clean(unitText)
                parts.append(u.isEmpty ? v : "\(v) \(u)")
            }
            if type == "glucose", !context.isEmpty { parts.append(HealthPhotoFormat.contextLabel(context)) }
        }
        if dateWasProvided {
            var when = HealthPhotoFormat.dayString(date)
            if includeTime { when += " " + HealthPhotoFormat.timeString(time) }
            parts.append(when)
        } else {
            var when = "日期未知"
            if includeTime { when += " " + HealthPhotoFormat.timeString(time) }
            parts.append(when)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 相机（UIImagePickerController）

private struct CameraPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    @Binding var image: UIImage?

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
        }
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let picked = info[.originalImage] as? UIImage {
                parent.image = picked
            }
            parent.isPresented = false
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.isPresented = false
        }
    }
}

// MARK: - 主视图

struct HealthPhotoView: View {
    var onConfirmed: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = HealthPhotoStore()

    private enum Stage: Equatable {
        case pick, extracting, editing, confirming, done, failed
    }

    private struct QueuePhoto: Identifiable {
        let id = UUID()
        let image: UIImage
        let base64: String
        let mime: String
    }

    private struct BatchPhotoItem: Identifiable {
        let id = UUID()
        let preview: UIImage?
        var form: PhotoForm
        var error: String? = nil
        var base64: String? = nil
        var saveError: String? = nil
        var confirmKey: String? = nil
        var confirmBody: NSDictionary? = nil
    }

    @State private var stage: Stage = .pick
    @State private var queue: [QueuePhoto] = []
    @State private var queueNotice: String?
    @State private var queueGeneration = 0
    @State private var recognitionTask: Task<Void, Never>?
    @State private var cancelRequested = false
    @State private var batchItems: [BatchPhotoItem] = []
    @State private var batchProgress: Int = 0
    @State private var batchTotal: Int = 0
    @State private var currentBatchIndex: Int?
    @State private var retryingBatchIndex: Int?
    @State private var form = PhotoForm()
    @State private var preview: UIImage?
    @State private var pendingBase64: String?
    @State private var pendingMime: String = "image/jpeg"
    @State private var localError: String?
    @State private var result: PhotoConfirmResult?
    @State private var sessionSaved: [String] = []
    @State private var cameraPermissionDenied = false
    @State private var showDiscardConfirm = false
    @State private var showClearConfirm = false
    @State private var showReselectConfirm = false
    @State private var isBatchSaving = false
    @State private var batchSaveProgress = 0
    @State private var batchSaveTotal = 0
    @State private var batchSaveMessage: String?

    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var cameraImage: UIImage?

    private var hasUnsavedResults: Bool {
        !batchItems.isEmpty || stage == .editing || stage == .confirming
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.md) {
                    stageContent
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, max(Space.xxl, 98))
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("拍照识别")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { requestClose() }
                        .disabled(store.isConfirming || isBatchSaving)
                        .accessibilityHint(store.isConfirming || isBatchSaving ? "正在保存，完成后可关闭" : "关闭拍照识别")
                }
                if !queue.isEmpty || !batchItems.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清空") { showClearConfirm = true }
                            .disabled(store.isConfirming || isBatchSaving || recognitionTask != nil || store.isExtracting || retryingBatchIndex != nil)
                            .accessibilityHint(store.isConfirming || isBatchSaving ? "正在保存，完成后可清空" : (recognitionTask != nil || store.isExtracting || retryingBatchIndex != nil ? "正在识别或重试，完成后可清空" : "清空本次待识别图片和未保存结果"))
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                        to: nil, from: nil, for: nil)
                    }
                }
            }
            .interactiveDismissDisabled(hasUnsavedResults || isBatchSaving || store.isConfirming || recognitionTask != nil)
            .confirmationDialog("结果尚未保存", isPresented: $showDiscardConfirm, titleVisibility: .visible) {
                Button("放弃结果") { discardAndClose() }
                Button("继续核对", role: .cancel) {}
            }
            .confirmationDialog("清空本次内容？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空") { clearCurrentContent() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("只会移除本次待识别图片和未保存结果，不会删除相册原图。")
            }
            .confirmationDialog("重新选图？", isPresented: $showReselectConfirm, titleVisibility: .visible) {
                Button("重新选图") { resetToPick() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将清除当前未保存的识别结果和待识别队列，已保存记录不受影响。")
            }
            .photosPicker(isPresented: $showLibrary,
                          selection: $pickedItems,
                          maxSelectionCount: max(1, 9 - queue.count),
                          matching: .images,
                          preferredItemEncoding: .current)
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker(isPresented: $showCamera, image: $cameraImage)
                    .ignoresSafeArea()
            }
            .onChange(of: pickedItems) { _, items in
                guard !items.isEmpty else { return }
                let selected = items
                pickedItems = []
                Task { @MainActor in await enqueueLibraryItems(selected) }
            }
            .onChange(of: cameraImage) { _, image in
                guard let image else { return }
                cameraImage = nil
                enqueueCameraImage(image)
            }
            .onChange(of: form.type) { oldType, newType in
                let oldDefault = HealthPhotoFormat.defaultUnit(for: oldType)
                let current = HealthPhotoFormat.clean(form.unitText)
                if current.isEmpty || current == oldDefault {
                    form.unitText = HealthPhotoFormat.defaultUnit(for: newType)
                }
            }
            .onDisappear {
                recognitionTask?.cancel()
            }
        }
    }

    @ViewBuilder
    private var stageContent: some View {
        switch stage {
        case .pick:
            pickPanel
        case .extracting:
            extractingPanel
        case .editing:
            editingStageContent
        case .confirming:
            confirmingPanel
        case .done:
            donePanel
        case .failed:
            failedPanel
        }
    }

    @ViewBuilder
    private var editingStageContent: some View {
        if currentBatchIndex != nil {
            VStack(alignment: .leading, spacing: Space.sm) {
                Button("返回批量列表") { returnToBatchList() }
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.accent)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                editingPanel
            }
        } else if batchItems.isEmpty {
            editingPanel
        } else {
            batchPanel
        }
    }

    private func returnToBatchList() {
        if let idx = currentBatchIndex, batchItems.indices.contains(idx) {
            batchItems[idx].form = form
            if buildDraftBody() != nil {
                batchItems[idx].error = nil
            } else if batchItems[idx].saveError == nil {
                batchItems[idx].saveError = HealthPhotoFormat.clean(localError ?? "").isEmpty ? "请核对必填字段后再保存" : (localError ?? "请核对必填字段后再保存")
            }
        }
        // 校验通过才清除识别错误；本地校验失败不覆盖已有的服务端保存失败或写入未确认提示。
        currentBatchIndex = nil
        form = PhotoForm()
        preview = nil
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        localError = nil
    }

    // MARK: - 面板

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private var pickPanel: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text("识别类型由图片内容判断，识别后可修改。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)

                    Button {
                        openCamera()
                    } label: {
                        Label("拍照", systemImage: "camera.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(LuxuryButtonStyle())
                    .controlSize(.large)
                    .disabled(!cameraAvailable || queue.count >= 9)

                    Button {
                        localError = nil
                        showLibrary = true
                    } label: {
                        Label("从相册选择", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(queue.count >= 9)
                    Text("最多选择 9 张")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity, alignment: .center)

                    if !cameraAvailable || cameraPermissionDenied {
                        ATStatusDot(color: Palette.warn, text: cameraPermissionDenied ? "无法使用相机，可去系统设置开启，或从相册选择" : "当前设备没有可用相机，请从相册选择")
                    }
                    if cameraPermissionDenied {
                        HStack(spacing: Space.sm) {
                            Button("去系统设置") {
                                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                                UIApplication.shared.open(url)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            Button("从相册选择") {
                                localError = nil
                                showLibrary = true
                            }
                            .buttonStyle(.bordered)
                            .tint(Palette.accent)
                            .frame(minHeight: 44)
                        }
                    }
                    if let batchSaveMessage {
                        Text(batchSaveMessage)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let queueNotice {
                        Text(queueNotice)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let localError {
                        Label(HealthPhotoFormat.clean(localError).isEmpty ? "请重试" : localError, systemImage: "exclamationmark.circle.fill")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("可连续添加照片，识别前可核对与移除。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    Text("图片仅用于本次识别。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                    Text("过敏提醒：牛奶、牛羊肉。饮食结果会列出命中的相关项，请核对配料。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .padding(Space.sm)
                        .background(Palette.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                }
            }

            if !queue.isEmpty {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("已选 \(queue.count)/9 张")
                            .font(Typo.bodyText)
                            .monospacedDigit()
                            .foregroundStyle(Palette.text)
                        if queue.count >= 9 {
                            Text("最多 9 张，可先移除或开始识别")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 3), spacing: Space.xs) {
                            ForEach(Array(queue.enumerated()), id: \.element.id) { index, item in
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: item.image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(minHeight: 92, maxHeight: 92)
                                        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                                        .overlay(alignment: .bottomLeading) {
                                            Text("\(index + 1)")
                                                .font(Typo.ui(12, .semibold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(.black.opacity(0.55), in: Capsule())
                                                .padding(4)
                                        }
                                    Button {
                                        queue.removeAll { $0.id == item.id }
                                        if queue.count < 9 { queueNotice = nil }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(Typo.ui(20))
                                            .foregroundStyle(.white, Palette.inactive)
                                            .frame(width: 44, height: 44)
                                    }
                                    .accessibilityLabel("移除第 \(index + 1) 张照片")
                                }
                            }
                        }
                        Text("移除只影响本次识别队列，不会删除相册原图。")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                }
            }

            Button {
                startQueuedRecognition()
            } label: {
                Text(queue.isEmpty ? "开始识别" : "识别 \(queue.count) 张照片")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LuxuryButtonStyle())
            .controlSize(.large)
            .disabled(queue.isEmpty || store.isExtracting)

            if !sessionSaved.isEmpty { savedSessionCard }
        }
    }

    private var batchPanel: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            batchSaveBar
            ForEach(Array(batchItems.enumerated()), id: \.element.id) { index, item in
                ATCard {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack(alignment: .top, spacing: Space.sm) {
                            if let image = item.preview {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 64, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                                    .accessibilityLabel("第 \(index + 1) 张照片缩略图")
                            }
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("第 \(index + 1) 张 · \(HealthPhotoFormat.typeLabel(item.form.type))")
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                if let error = item.error {
                                    Text(HealthPhotoFormat.clean(error).isEmpty ? "识别失败，请重试" : error)
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.warn)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    Text(item.form.summaryText)
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        if let saveError = item.saveError {
                            Label(HealthPhotoFormat.clean(saveError).isEmpty ? "请重试" : saveError, systemImage: "exclamationmark.circle.fill")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if item.error == nil {
                            allergyNotice(allergyReviewMessage(for: item.form))
                            if item.form.type == "glucose" && item.form.context.isEmpty {
                                Text("测量情境待选择，选择后才能保存。")
                                    .font(Typo.auxText)
                                    .foregroundStyle(Palette.warn)
                            }
                        }
                        HStack(spacing: Space.sm) {
                            if item.error != nil {
                                Button(retryingBatchIndex == index ? "重试中" : "重试这张") { retryBatchItem(at: index) }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)
                                    .disabled(item.base64 == nil || retryingBatchIndex != nil || store.isExtracting || isBatchSaving)
                                Button("手动填写") { editBatchItem(at: index, manual: true) }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)
                                    .disabled(isBatchSaving || retryingBatchIndex != nil)
                            } else {
                                Button(item.saveError == nil ? "核对并保存" : "核对并重试保存") { editBatchItem(at: index, manual: false) }
                                    .buttonStyle(.bordered)
                                    .tint(Palette.accent)
                                    .frame(minHeight: 44)
                                    .disabled(isBatchSaving)
                            }
                            Spacer(minLength: 0)
                            Button { removeBatchResult(at: index) } label: {
                                Image(systemName: "trash")
                                    .frame(width: 44, height: 44)
                            }
                            .foregroundStyle(Palette.danger)
                            .disabled(isBatchSaving || retryingBatchIndex != nil)
                            .accessibilityLabel("移除第 \(index + 1) 张的识别结果")
                        }
                    }
                }
            }
            if !queue.isEmpty {
                Button("继续识别剩余 \(queue.count) 张") { startQueuedRecognition() }
                    .buttonStyle(LuxuryButtonStyle())
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(store.isExtracting || isBatchSaving || recognitionTask != nil || retryingBatchIndex != nil)
                    .accessibilityHint(store.isExtracting || isBatchSaving || recognitionTask != nil || retryingBatchIndex != nil ? "正在识别、重试或保存，完成后可继续识别" : "识别待识别队列中的剩余照片")
            }
            if !sessionSaved.isEmpty { savedSessionCard }
            Button("关闭（未保存结果需先处理）") { requestClose() }
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .frame(minHeight: 44)
                .disabled(isBatchSaving || store.isConfirming)
                .accessibilityHint(isBatchSaving || store.isConfirming ? "正在保存，完成后可关闭" : "关闭并处理未保存结果")
        }
    }

    private var extractingPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "识别中", symbol: "sparkles")
                if batchTotal > 0 {
                    Text("正在识别 \(min(batchProgress + 1, batchTotal))/\(batchTotal)")
                        .font(Typo.bodyText)
                        .monospacedDigit()
                        .foregroundStyle(Palette.text)
                    ProgressView(value: Double(batchProgress), total: Double(batchTotal))
                        .tint(Palette.accent)
                        .accessibilityLabel("识别进度")
                        .accessibilityValue("已完成 \(batchProgress) 张，共 \(batchTotal) 张")
                } else {
                    ProgressView()
                        .tint(Palette.accent)
                        .accessibilityLabel("识别进度")
                }
                if batchTotal > 0 {
                    Text("已完成 \(batchProgress) 张，结果会保留到待核对列表；尚未开始 \(max(batchTotal - batchProgress - 1, 0)) 张。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(role: .cancel) {
                    cancelRequested = true
                    recognitionTask?.cancel()
                } label: {
                    Text("取消").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(cancelRequested)
                Text(cancelRequested ? "正在结束当前识别，已保留已完成的识别结果" : "取消后尚未开始的图片会保留在待识别队列")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
        }
    }

    @ViewBuilder
    private var savedSessionCard: some View {
        if !sessionSaved.isEmpty {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("本次已保存 \(sessionSaved.count) 条")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                    ForEach(Array(sessionSaved.suffix(5).enumerated()), id: \.offset) { _, text in
                        Text(text)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func allergyNotice(_ text: String?) -> some View {
        if let text {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(Typo.auxText)
                .foregroundStyle(Palette.warn)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Space.sm)
                .background(Palette.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        }
    }

    private var failedPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: HealthPhotoFormat.clean(!HealthPhotoFormat.clean(localError ?? "").isEmpty ? (localError ?? "") : (store.error ?? "")).hasPrefix("已取消") ? "已取消" : "识别失败", symbol: "exclamationmark.triangle.fill")
                previewThumb
                ATEmptyState(symbol: "exclamationmark.triangle.fill",
                             message: !HealthPhotoFormat.clean(localError ?? "").isEmpty ? (localError ?? "") : (!HealthPhotoFormat.clean(store.error ?? "").isEmpty ? (store.error ?? "") : "没读出来，换张更清晰的图或重试。"),
                             actionTitle: pendingBase64 == nil ? "重新选图" : "重试识别") {
                    if pendingBase64 == nil {
                        resetToPick()
                    } else {
                        startExtract()
                    }
                }
                Button("手动填写") {
                    form = PhotoForm()
                    localError = nil
                    batchItems = []
                    batchProgress = 0
                    batchTotal = 0
                    currentBatchIndex = nil
                    batchSaveMessage = nil
                    stage = .editing
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: 44)
                if pendingBase64 != nil {
                    Button("重新选图") { resetToPick() }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
    }

    private var editingPanel: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "识别结果", symbol: "sparkles")
                    previewThumb
                    if let confidenceText {
                        ATStatusDot(color: Palette.accent, text: confidenceText)
                    }
                }
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "类型与数值", symbol: "slider.horizontal.3")
                    HStack {
                        Text("类型")
                            .font(Typo.bodyText)
                            .foregroundStyle(Palette.text)
                        Spacer()
                        Picker("类型", selection: $form.type) {
                            ForEach(HealthPhotoFormat.typeOptions.indices, id: \.self) { index in
                                let opt = HealthPhotoFormat.typeOptions[index]
                                Text(opt.label).tag(opt.key)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(minHeight: 44)
                        .accessibilityLabel("识别类型")
                    }
                    .frame(minHeight: 44)
                    valueFields
                    allergyNotice(allergyReviewMessage(for: form))
                    Divider()
                    dateFields
                    Divider()
                    TextField("备注（可选）", text: $form.note, axis: .vertical)
                        .font(Typo.bodyText)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...3)
                        .frame(minHeight: 44)
                        .accessibilityLabel("备注")
                }
            }

            if let e = localError {
                let message = HealthPhotoFormat.clean(e).isEmpty ? "请重试" : e
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("错误：\(message)")
            }

            Text(saveDestinationText)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                startConfirm()
            } label: {
                Text("确认入库").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LuxuryButtonStyle())
            .controlSize(.large)
            .disabled(store.isConfirming || store.isExtracting || isBatchSaving)

            HStack(spacing: Space.sm) {
                Button {
                    showReselectConfirm = true
                } label: {
                    Text("重新选图").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    requestClose()
                } label: {
                    Text("取消").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    private var confirmingPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "写入中", symbol: "arrow.down.doc.fill")
                ATLoadingRow(text: "正在写入健康记录与个人知识库…")
            }
        }
    }

    private var donePanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "已入库", symbol: "checkmark.seal.fill")
                Text(form.summaryText)
                    .font(Typo.bodyText)
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                if let kb = result?.kbWritten {
                    ATStatusDot(color: kb ? Palette.ok : Palette.warn,
                                text: kb ? "已写入个人知识库" : "健康记录已写入，但知识库写入失败")
                } else {
                    ATStatusDot(color: Palette.dim, text: "个人知识库写入状态未返回")
                }
                Button {
                    dismiss()
                } label: {
                    Text("完成").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(LuxuryButtonStyle())
                .controlSize(.large)
            }
        }
    }

    // MARK: - 表单子视图

    @ViewBuilder
    private var previewThumb: some View {
        if let img = preview {
            Image(uiImage: img)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 170)
                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .accessibilityLabel("照片预览")
        }
    }

    private var confidenceText: String? {
        guard let c = form.confidence, c.isFinite, c >= 0, c <= 1 else { return nil }
        return String(format: "置信度 %.0f%%", c * 100)
    }

    @ViewBuilder
    private var valueFields: some View {
        switch form.type {
        case "blood_pressure":
            numberRow("收缩压 mmHg", $form.systolicText, "请补充")
            numberRow("舒张压 mmHg", $form.diastolicText, "请补充")
            numberRow("脉搏 bpm（可选）", $form.pulseText, "请补充")

        case "food":
            textRow("食物名称", $form.foodName, "请补充")
            numberRow("热量 kcal", $form.foodCalories, "未返回可留空")
            numberRow("蛋白质 g", $form.foodProtein, "未返回可留空")
            numberRow("碳水 g", $form.foodCarbs, "未返回可留空")
            numberRow("脂肪 g", $form.foodFat, "未返回可留空")
            textRow("份量", $form.foodPortion, "请补充")

        default:
            HStack(spacing: Space.sm) {
                TextField(form.valueText.isEmpty ? "请补充" : "数值", text: $form.valueText)
                    .font(Typo.mono(15))
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 44)
                    .accessibilityLabel("数值")
                TextField("单位", text: $form.unitText)
                    .font(Typo.bodyText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 96)
                    .frame(minHeight: 44)
                    .accessibilityLabel("单位")
            }
            if form.type == "glucose" {
                Picker("测量情境", selection: $form.context) {
                    Text("请选择").tag("")
                    Text("空腹").tag("fasting")
                    Text("餐后").tag("postprandial")
                    Text("随机").tag("random")
                }
                .pickerStyle(.menu)
                .frame(minHeight: 44)
                .accessibilityLabel("测量情境")
                if form.context.isEmpty {
                    Text("请选择测量情境，未选择不能保存。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                }
            }

        }
    }

    @ViewBuilder
    private var dateFields: some View {
        HStack {
            Text("日期")
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
            Spacer()
            DatePicker("日期", selection: Binding(
                get: { form.date },
                set: { newDate in
                    form.date = newDate
                    form.dateWasProvided = true
                }
            ), displayedComponents: .date)
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityLabel("日期")
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.timeZone, HealthPhotoFormat.shanghaiTimeZone)
        }
        if !form.dateWasProvided {
            Text("识别未返回日期，当前为默认日期，请确认或修改。")
                .font(Typo.auxText)
                .foregroundStyle(Palette.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
        Toggle(isOn: $form.includeTime) {
            Text("包含时间")
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
        }
        .frame(minHeight: 44)
        if form.includeTime {
            HStack {
                Text("时间")
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                Spacer()
                DatePicker("时间", selection: $form.time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .frame(minHeight: 44)
                    .accessibilityLabel("时间")
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .environment(\.timeZone, HealthPhotoFormat.shanghaiTimeZone)
            }
        }
    }

    private func numberRow(_ title: String, _ text: Binding<String>, _ placeholder: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(title)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.sm)
            TextField(placeholder, text: text)
                .font(Typo.mono(15))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 150)
                .frame(minHeight: 44)
                .layoutPriority(1)
                .accessibilityLabel(title)
        }
        .frame(minHeight: 44)
    }

    private func textRow(_ title: String, _ text: Binding<String>, _ placeholder: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(title)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.sm)
            TextField(placeholder, text: text)
                .font(Typo.bodyText)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 150)
                .frame(minHeight: 44)
                .layoutPriority(1)
                .accessibilityLabel(title)
        }
        .frame(minHeight: 44)
    }

    // MARK: - 选图 → 压缩 → extract

    @MainActor
    private func loadPickedItems(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        let generation = queueGeneration
        cancelRequested = false
        batchItems = []
        batchProgress = 0
        batchTotal = items.count
        currentBatchIndex = nil
        form = PhotoForm()
        preview = nil
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        result = nil
        localError = nil
        batchSaveMessage = nil
        stage = .extracting
        for (index, item) in items.enumerated() {
            guard generation == queueGeneration else { return }
            batchProgress = index
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    guard generation == queueGeneration else { return }
                    batchItems.append(BatchPhotoItem(preview: nil, form: PhotoForm(), error: "无法读取所选图片"))
                    continue
                }
                guard generation == queueGeneration else { return }
                let processed = await Task.detached(priority: .userInitiated) {
                    HealthPhotoImage.process(data: data)
                }.value
                guard generation == queueGeneration else { return }
                guard let boxedImage = processed.image else {
                    batchItems.append(BatchPhotoItem(preview: nil, form: PhotoForm(), error: "无法读取所选图片"))
                    continue
                }
                let image = boxedImage.value
                guard let payload = processed.payload else {
                    batchItems.append(BatchPhotoItem(preview: image, form: PhotoForm(), error: "图片压缩失败或超过 100MB，请换一张更小的图片"))
                    continue
                }
                let draft = await store.extract(imageBase64: payload.base64, mime: payload.mime)
                guard generation == queueGeneration else { return }
                if let draft {
                    batchItems.append(BatchPhotoItem(preview: image, form: PhotoForm(draft: draft), base64: payload.base64))
                } else {
                    batchItems.append(BatchPhotoItem(preview: image, form: PhotoForm(), error: HealthPhotoFormat.clean(store.error ?? "").isEmpty ? "请重试" : (store.error ?? "请重试"), base64: payload.base64))
                }
            } catch {
                guard generation == queueGeneration else { return }
                batchItems.append(BatchPhotoItem(preview: nil, form: PhotoForm(), error: "读取相册图片失败：\(error.localizedDescription)"))
            }
        }
        guard generation == queueGeneration else { return }
        batchProgress = batchTotal
        if batchItems.isEmpty {
            localError = "批量识别失败，请重试"
            stage = .failed
        } else {
            if savableBatchCount == 0 {
                localError = "批量识别失败，请重试"
            }
            stage = .editing
        }
    }

    @MainActor
    private func loadPickedItem(_ item: PhotosPickerItem) async {
        let generation = queueGeneration
        stage = .extracting
        batchItems = []
        batchProgress = 0
        batchTotal = 0
        currentBatchIndex = nil
        form = PhotoForm()
        preview = nil
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        result = nil
        localError = nil
        batchSaveMessage = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                guard generation == queueGeneration else { return }
                localError = "无法读取所选图片"
                stage = .failed
                return
            }
            guard generation == queueGeneration else { return }
            let processed = await Task.detached(priority: .userInitiated) {
                HealthPhotoImage.process(data: data)
            }.value
            guard generation == queueGeneration else { return }
            guard let boxedImage = processed.image else {
                guard generation == queueGeneration else { return }
                localError = "所选文件不是可用图片"
                stage = .failed
                return
            }
            guard generation == queueGeneration else { return }
            handlePicked(boxedImage.value)
        } catch {
            guard generation == queueGeneration else { return }
            localError = "读取相册图片失败：\(error.localizedDescription)"
            stage = .failed
        }
    }

    @MainActor
    private func retryBatchItem(at index: Int) {
        guard batchItems.indices.contains(index) else { return }
        guard retryingBatchIndex == nil,
              !store.isExtracting,
              !store.isConfirming else { return }
        guard let base64 = batchItems[index].base64 else {
            batchSaveMessage = nil
            let message = "这张图片缺少可重试的数据，请重新选图"
            batchItems[index].error = message
            batchItems[index].saveError = nil
            localError = message
            return
        }
        let itemID = batchItems[index].id
        let generation = queueGeneration
        retryingBatchIndex = index
        localError = nil
        batchSaveMessage = nil
        recognitionTask = Task { @MainActor in
            let draft = await store.extract(imageBase64: base64, mime: "image/jpeg")
            if generation == queueGeneration, !Task.isCancelled {
                if let currentIndex = batchItems.firstIndex(where: { $0.id == itemID }) {
                    if let draft {
                        batchItems[currentIndex].form = PhotoForm(draft: draft)
                        batchItems[currentIndex].error = nil
                        batchItems[currentIndex].saveError = nil
                        if currentBatchIndex == currentIndex {
                            form = batchItems[currentIndex].form
                        }
                    } else {
                        let message = HealthPhotoFormat.clean(store.error ?? "").isEmpty ? "请重试" : (store.error ?? "请重试")
                        batchItems[currentIndex].error = message
                        batchItems[currentIndex].saveError = nil
                        if currentBatchIndex == currentIndex {
                            localError = message
                        }
                    }
                }
            }
            if generation == queueGeneration {
                recognitionTask = nil
                retryingBatchIndex = nil
            }
        }
    }

    private func handlePicked(_ image: UIImage) {
        batchItems = []
        batchProgress = 0
        batchTotal = 0
        currentBatchIndex = nil
        form = PhotoForm()
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        stage = .extracting
        preview = image
        localError = nil
        result = nil
        batchSaveMessage = nil
        let generation = queueGeneration
        let boxed = UncheckedSendable(value: image)
        Task { @MainActor in
            let payload = await Task.detached(priority: .userInitiated) { () -> PhotoPayload? in
                guard let p = HealthPhotoImage.payload(from: boxed.value) else { return nil }
                return PhotoPayload(base64: p.base64, mime: p.mime)
            }.value
            guard generation == queueGeneration else { return }
            guard let payload else {
                pendingBase64 = nil
                stage = .failed
                localError = "图片压缩失败或超过 100MB，请换一张更小的图片"
                return
            }
            pendingBase64 = payload.base64
            pendingMime = payload.mime
            startExtract()
        }
    }

    private func startExtract() {
        guard !store.isExtracting, !store.isConfirming, recognitionTask == nil else { return }
        guard let base64 = pendingBase64 else {
            localError = "请先选择图片"
            stage = .pick
            return
        }
        let mime = pendingMime
        localError = nil
        result = nil
        batchItems = []
        currentBatchIndex = nil
        batchProgress = 0
        batchTotal = 1
        cancelRequested = false
        batchSaveMessage = nil
        stage = .extracting
        let generation = queueGeneration
        recognitionTask = Task { @MainActor in
            let draft = await store.extract(imageBase64: base64, mime: mime)
            guard generation == queueGeneration else { return }
            recognitionTask = nil
            if let draft {
                cancelRequested = false
                form = PhotoForm(draft: draft)
                localError = nil
                stage = .editing
            } else if cancelRequested || Task.isCancelled {
                cancelRequested = false
                localError = "已取消识别，可重试这张或重新选图"
                stage = .failed
            } else {
                localError = HealthPhotoFormat.clean(store.error ?? "").isEmpty ? "请重试" : (store.error ?? "请重试")
                stage = .failed
            }
        }
    }

    private func resetToPick() {
        recognitionTask?.cancel()
        recognitionTask = nil
        retryingBatchIndex = nil
        cancelRequested = false
        stage = .pick
        form = PhotoForm()
        preview = nil
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        localError = nil
        result = nil
        pickedItem = nil
        pickedItems = []
        queue = []
        queueNotice = nil
        queueGeneration += 1
        batchItems = []
        batchProgress = 0
        batchTotal = 0
        currentBatchIndex = nil
        batchSaveMessage = nil
    }

    // MARK: - 表单校验 → confirm

    private func startConfirm() {
        guard case .editing = stage, !store.isConfirming, !store.isExtracting, !isBatchSaving, retryingBatchIndex == nil else { return }
        if !batchItems.isEmpty && currentBatchIndex == nil {
            localError = "请先在批量结果中选择要确认的图片"
            return
        }
        localError = nil
        batchSaveMessage = nil
        if let idx = currentBatchIndex, batchItems.indices.contains(idx) {
            batchItems[idx].form = form
        }
        guard let body = buildDraftBody() else { return }
        let currentBody = body as NSDictionary
        let confirmKey: String?
        if let idx = currentBatchIndex, batchItems.indices.contains(idx) {
            if batchItems[idx].confirmKey == nil || !(batchItems[idx].confirmBody?.isEqual(currentBody) ?? false) {
                batchItems[idx].confirmKey = UUID().uuidString
                batchItems[idx].confirmBody = currentBody
            }
            confirmKey = batchItems[idx].confirmKey
        } else {
            confirmKey = nil
        }
        let summary = form.summaryText
        stage = .confirming
        Task { @MainActor in
            let res = await store.confirm(draftBody: body, idempotencyKey: confirmKey)
            if let res {
                result = res
                localError = nil
                batchSaveMessage = nil
                sessionSaved.append(summary + (res.kbWritten == false ? "（个人知识库未写入）" : (res.kbWritten == nil ? "（个人知识库写入状态未返回）" : "")))
                onConfirmed?()
                if let idx = currentBatchIndex, batchItems.indices.contains(idx) {
                    batchItems.remove(at: idx)
                    currentBatchIndex = nil
                    pendingBase64 = nil
                    pendingMime = "image/jpeg"
                    if batchItems.isEmpty {
                        if queue.isEmpty {
                            stage = .done
                        } else {
                            form = PhotoForm()
                            preview = nil
                            result = nil
                            stage = .pick
                        }
                    } else {
                        form = PhotoForm()
                        preview = nil
                        result = nil
                        stage = .editing
                    }
                } else {
                    stage = .done
                }
            } else {
                let message = HealthPhotoFormat.clean(store.error ?? "").isEmpty ? "保存失败" : (store.error ?? "保存失败")
                if let idx = currentBatchIndex, batchItems.indices.contains(idx) {
                    batchItems[idx].saveError = message
                    if message.contains("保存请求已失效") {
                        batchItems[idx].confirmKey = nil
                        batchItems[idx].confirmBody = nil
                    }
                }
                localError = message
                stage = .editing
            }
        }
    }

    /// 把可编辑表单拼成 confirm 的 draft JSON；校验不通过返回 nil 并写入 localError
    private func buildDraftBody() -> [String: Any]? {
        var body: [String: Any] = [:]
        body["type"] = form.type
        body["date"] = HealthPhotoFormat.dayString(form.date)
        if form.includeTime {
            body["time"] = HealthPhotoFormat.timeString(form.time)
        }

        switch form.type {
        case "blood_pressure":
            guard let sys = HealthPhotoFormat.parseNumber(form.systolicText), (50...300).contains(sys) else {
                localError = "收缩压需在 50–300 之间"
                return nil
            }
            guard let dia = HealthPhotoFormat.parseNumber(form.diastolicText), (30...200).contains(dia) else {
                localError = "舒张压需在 30–200 之间"
                return nil
            }
            body["systolic"] = sys
            body["diastolic"] = dia
            let pulseInput = HealthPhotoFormat.clean(form.pulseText)
            if !pulseInput.isEmpty {
                guard let p = HealthPhotoFormat.parseNumber(pulseInput), (30...250).contains(p) else {
                    localError = "脉搏需填写 30–250 之间的数字，或留空"
                    return nil
                }
                body["pulse"] = p
            }
            body["unit"] = "mmHg"

        case "food":
            let name = HealthPhotoFormat.clean(form.foodName)
            guard !name.isEmpty else {
                localError = "请填写食物名称"
                return nil
            }
            var food: [String: Any] = ["name": name]
            let nutritionFields = [("热量", form.foodCalories, "calories_kcal"),
                                   ("蛋白质", form.foodProtein, "protein_g"),
                                   ("碳水", form.foodCarbs, "carbs_g"),
                                   ("脂肪", form.foodFat, "fat_g")]
            for (label, input, key) in nutritionFields {
                let cleaned = HealthPhotoFormat.clean(input)
                if cleaned.isEmpty { continue }
                guard let value = HealthPhotoFormat.parseNumber(cleaned), value >= 0 else {
                    localError = "\(label)请填写非负数字或留空"
                    return nil
                }
                food[key] = value
            }
            let portion = HealthPhotoFormat.clean(form.foodPortion)
            if !portion.isEmpty { food["portion"] = portion }
            body["food"] = food

        default:
            let valueInput = HealthPhotoFormat.clean(form.valueText)
            guard !valueInput.isEmpty, let v = HealthPhotoFormat.parseNumber(valueInput) else {
                localError = form.type == "other" ? "请填写数值" : "请填写\(HealthPhotoFormat.typeLabel(form.type))数值"
                return nil
            }
            guard validateRange(type: form.type, value: v) else { return nil }
            body["value"] = v
            let unit = HealthPhotoFormat.clean(form.unitText)
            if unit.isEmpty, form.type != "other", !HealthPhotoFormat.defaultUnit(for: form.type).isEmpty {
                localError = "单位请填写 \(HealthPhotoFormat.defaultUnit(for: form.type))"
                return nil
            }
            if !unit.isEmpty {
                let canonical = HealthPhotoFormat.defaultUnit(for: form.type)
                if form.type != "other", !canonical.isEmpty,
                   unit.lowercased() != canonical.lowercased() {
                    localError = "\(HealthPhotoFormat.typeLabel(form.type))单位请使用 \(canonical)"
                    return nil
                }
                body["unit"] = unit
            }
            if form.type == "glucose" {
                guard ["fasting", "postprandial", "random"].contains(form.context) else {
                    localError = "请选择血糖测量场景"
                    return nil
                }
                body["context"] = form.context
            }
        }

        let note = HealthPhotoFormat.clean(form.note)
        if !note.isEmpty { body["note"] = note }
        return body
    }

    private func validateRange(type: String, value: Double) -> Bool {
        switch type {
        case "weight":
            if (30...300).contains(value) { return true }
            localError = "体重需在 30–300 kg 之间"
        case "glucose":
            if (1.0...33.3).contains(value) { return true }
            localError = "血糖需在 1.0–33.3 mmol/L 之间"
        case "heart_rate":
            if (30...250).contains(value) { return true }
            localError = "心率需在 30–250 bpm 之间"
        case "temperature":
            if (30...45).contains(value) { return true }
            localError = "体温需在 30–45 ℃ 之间"
        default:
            return true
        }
        return false
    }
    // MARK: - 关闭、清空与相机

    private func requestClose() {
        guard !isBatchSaving, !store.isConfirming else { return }
        if hasUnsavedResults {
            showDiscardConfirm = true
        } else {
            cancelRequested = true
            recognitionTask?.cancel()
            dismiss()
        }
    }

    private func discardAndClose() {
        guard !isBatchSaving, !store.isConfirming else { return }
        cancelRequested = true
        recognitionTask?.cancel()
        recognitionTask = nil
        queue = []
        queueGeneration += 1
        batchItems = []
        currentBatchIndex = nil
        dismiss()
    }

    private func clearCurrentContent() {
        cancelRequested = true
        recognitionTask?.cancel()
        recognitionTask = nil
        queueGeneration += 1
        queue = []
        queueNotice = nil
        batchItems = []
        currentBatchIndex = nil
        batchSaveMessage = nil
        localError = nil
        showClearConfirm = false
        resetToPick()
    }

    private func openCamera() {
        guard cameraAvailable else {
            cameraPermissionDenied = true
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraPermissionDenied = false
            showCamera = true
        case .notDetermined:
            Task { @MainActor in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                cameraPermissionDenied = !granted
                if granted {
                    showCamera = true
                }
            }
        default:
            cameraPermissionDenied = true
        }
    }

    // MARK: - 队列识别与批量结果

    @MainActor
    private func enqueueLibraryItems(_ items: [PhotosPickerItem]) async {
        let generation = queueGeneration
        localError = nil
        batchSaveMessage = nil
        let remaining = max(0, 9 - queue.count)
        if remaining == 0 {
            queueNotice = "最多 9 张，本次选择未加入"
        } else {
            queueNotice = nil
        }
        var failedCount = 0
        for item in items {
            guard generation == queueGeneration else { return }
            guard queue.count < 9 else {
                queueNotice = "最多 9 张，超出的照片未加入"
                break
            }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    failedCount += 1
                    continue
                }
                let processed = await Task.detached(priority: .userInitiated) {
                    HealthPhotoImage.process(data: data)
                }.value
                guard generation == queueGeneration else { return }
                guard queue.count < 9 else {
                    queueNotice = "最多 9 张，超出的照片未加入"
                    break
                }
                guard let image = processed.image?.value, let payload = processed.payload else {
                    failedCount += 1
                    continue
                }
                queue.append(QueuePhoto(image: HealthPhotoImage.previewImage(from: image), base64: payload.base64, mime: payload.mime))
            } catch {
                failedCount += 1
            }
        }
        guard generation == queueGeneration else { return }
        if failedCount > 0 {
            localError = "\(failedCount) 张图片无法读取，未加入本次识别"
        }
    }

    private func enqueueCameraImage(_ image: UIImage) {
        localError = nil
        queueNotice = nil
        guard queue.count < 9 else {
            queueNotice = "最多 9 张，可先移除或开始识别"
            return
        }
        let generation = queueGeneration
        batchSaveMessage = nil
        let boxed = UncheckedSendable(value: image)
        Task { @MainActor in
            let payload = await Task.detached(priority: .userInitiated) { () -> PhotoPayload? in
                guard let p = HealthPhotoImage.payload(from: boxed.value) else { return nil }
                return PhotoPayload(base64: p.base64, mime: p.mime)
            }.value
            guard generation == queueGeneration else { return }
            guard let payload else {
                localError = "图片压缩失败，请换一张更清晰、尺寸更小的照片"
                return
            }
            guard queue.count < 9 else {
                queueNotice = "最多 9 张，这张照片未加入"
                return
            }
            queue.append(QueuePhoto(image: HealthPhotoImage.previewImage(from: image), base64: payload.base64, mime: payload.mime))
            queueNotice = nil
            localError = nil
        }
    }

    private func startQueuedRecognition() {
        guard !queue.isEmpty, recognitionTask == nil, !store.isExtracting, !isBatchSaving else { return }
        let pending = queue
        let generation = queueGeneration
        batchItems = []
        batchTotal = pending.count
        batchProgress = 0
        currentBatchIndex = nil
        form = PhotoForm()
        preview = nil
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        localError = nil
        queueNotice = nil
        result = nil
        batchSaveMessage = nil
        cancelRequested = false
        stage = .extracting

        recognitionTask = Task { @MainActor in
            for item in pending {
                if cancelRequested || Task.isCancelled { break }
                guard queue.contains(where: { $0.id == item.id }) else { continue }

                let draft = await store.extract(imageBase64: item.base64, mime: item.mime)
                if !queue.contains(where: { $0.id == item.id }) { break }
                if (cancelRequested || Task.isCancelled), draft == nil {
                    break
                }
                if let draft {
                    batchItems.append(BatchPhotoItem(
                        preview: item.image,
                        form: PhotoForm(draft: draft),
                        base64: item.base64
                    ))
                } else {
                    batchItems.append(BatchPhotoItem(
                        preview: item.image,
                        form: PhotoForm(),
                        error: HealthPhotoFormat.clean(store.error ?? "").isEmpty ? "请重试" : (store.error ?? "请重试"),
                        base64: item.base64
                    ))
                }
                queue.removeAll { $0.id == item.id }
                batchProgress += 1
            }

            guard generation == queueGeneration else { return }
            let wasCancelled = cancelRequested || Task.isCancelled
            recognitionTask = nil
            cancelRequested = false
            batchTotal = batchProgress + queue.count
            if !batchItems.isEmpty {
                if wasCancelled {
                    localError = "已取消识别，可重试或重新选图"
                } else if savableBatchCount == 0 {
                    localError = "批量识别失败，请重试"
                }
                stage = .editing
            } else {
                if wasCancelled {
                    localError = "已取消识别，可重试或重新选图"
                } else {
                    localError = "批量识别失败，请重试"
                }
                stage = .failed
            }
        }
    }

    private func allergyMessage(for form: PhotoForm) -> String? {
        guard form.type == "food" else { return nil }
        let text = form.foodName + " " + form.note
        var allergens: [String] = []
        let milkKeywords = ["牛奶", "奶粉", "奶油", "奶酪", "芝士", "乳制品", "酸奶"]
        if milkKeywords.contains(where: { text.contains($0) }) {
            allergens.append("牛奶")
        }
        if text.contains("牛肉") { allergens.append("牛肉") }
        if text.contains("羊肉") { allergens.append("羊肉") }
        guard !allergens.isEmpty else { return nil }
        return "过敏提醒：可能含\(allergens.joined(separator: "、"))，请核对配料。"
    }

    private func allergyReviewMessage(for form: PhotoForm) -> String? {
        guard form.type == "food" else { return nil }
        let raw = form.rawText ?? ""
        let lines = raw.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map(String.init)
        var ingredientLines: [String] = []
        var expectsIngredientContinuation = false
        for text in lines {
            let cleanLine = HealthPhotoFormat.clean(text)
            if cleanLine.hasPrefix("营养成分") {
                expectsIngredientContinuation = false
                continue
            }
            let mark = [text.range(of: "配料"), text.range(of: "成分")].compactMap { (range: Range<String.Index>?) -> Range<String.Index>? in range }.min(by: { $0.lowerBound < $1.lowerBound })
            if let mark {
                let content = String(text[mark.upperBound...])
                ingredientLines.append(content)
                expectsIngredientContinuation = true
            } else if expectsIngredientContinuation {
                if cleanLine.isEmpty || text.contains("：") || text.contains(":") {
                    expectsIngredientContinuation = false
                } else {
                    ingredientLines.append(text)
                }
            }
        }
        let ingredientSource = ingredientLines.joined(separator: "\n")
        let inferredSource = form.foodName + " " + form.note + " " + raw
        let milkKeys = ["牛奶", "牛乳", "奶粉", "乳粉", "奶油", "奶酪", "芝士", "乳制品", "酸奶", "黄油", "炼乳", "乳清", "酪蛋白", "乳糖"]
        let beefKeys = ["牛肉", "牛羊肉", "牛腩", "牛柳", "牛腱", "牛杂", "肥牛"]
        let muttonKeys = ["羊肉", "牛羊肉", "羊排", "羊腿", "羊杂", "羊蝎子", "肥羊"]
        func matches(_ keys: [String], _ text: String) -> Bool {
            !text.isEmpty && keys.contains(where: { text.contains($0) })
        }
        var explicit: [String] = []
        if matches(milkKeys, ingredientSource) { explicit.append("牛奶") }
        if matches(beefKeys, ingredientSource) { explicit.append("牛肉") }
        if matches(muttonKeys, ingredientSource) { explicit.append("羊肉") }
        var inferred: [String] = []
        if matches(milkKeys, inferredSource), !explicit.contains("牛奶") { inferred.append("牛奶") }
        if matches(beefKeys, inferredSource), !explicit.contains("牛肉") { inferred.append("牛肉") }
        if matches(muttonKeys, inferredSource), !explicit.contains("羊肉") { inferred.append("羊肉") }
        var parts: [String] = []
        if !explicit.isEmpty {
            parts.append("识别文字中的配料信息明确提到" + explicit.joined(separator: "、") + "相关项，请核对")
        }
        if !inferred.isEmpty {
            parts.append("仅从食物名称或描述推测可能涉及" + inferred.joined(separator: "、") + "，请核对配料")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "；")
    }

    private var saveDestinationText: String {
        if form.type == "food" {
            return "保存去向：写入饮食健康记录，并尝试写入个人知识库；知识库未写入时会明确提示。"
        }
        return "保存去向：写入" + HealthPhotoFormat.typeLabel(form.type) + "健康记录，并尝试写入个人知识库；保存后会通知健康主页刷新。"
    }

    private func editBatchItem(at index: Int, manual: Bool) {
        guard batchItems.indices.contains(index) else { return }
        let item = batchItems[index]
        currentBatchIndex = index
        form = item.form
        if manual, item.error != nil, form.type == "other", form.valueText.isEmpty {
            form.unitText = ""
        }
        preview = item.preview
        pendingBase64 = item.base64
        pendingMime = "image/jpeg"
        result = nil
        localError = item.error ?? item.saveError
        batchSaveMessage = nil
        stage = .editing
    }

    private var savableBatchCount: Int {
        batchItems.filter { $0.error == nil }.count
    }

    private var batchSaveTitle: String {
        if isBatchSaving { return "正在保存 \(batchSaveProgress)/\(batchSaveTotal)" }
        if savableBatchCount > 0 { return "待保存 \(savableBatchCount) 条" }
        if batchItems.isEmpty { return "当前没有可保存项" }
        return "当前有 \(batchItems.count - savableBatchCount) 条失败项，暂无保存项"
    }

    @ViewBuilder
    private var batchSaveBar: some View {
        if isBatchSaving || savableBatchCount > 0 || batchSaveMessage != nil || !batchItems.isEmpty {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text(batchSaveTitle)
                        .font(Typo.bodyText)
                        .monospacedDigit()
                        .foregroundStyle(Palette.text)
                    if isBatchSaving {
                        ProgressView(value: Double(batchSaveProgress), total: Double(max(batchSaveTotal, 1)))
                            .tint(Palette.accent)
                    }
                    Text("保存去向：逐条写入对应健康记录并尝试写入个人知识库；已保存项会移出列表，失败项保留可重试。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    if let batchSaveMessage {
                        Text(batchSaveMessage)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if savableBatchCount > 0 || isBatchSaving {
                        Button { saveAllBatchResults() } label: {
                            Text(isBatchSaving ? "正在保存…" : "保存 \(savableBatchCount) 条记录")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(LuxuryButtonStyle())
                        .disabled(isBatchSaving || savableBatchCount == 0 || store.isExtracting || retryingBatchIndex != nil)
                        .accessibilityHint(isBatchSaving ? "正在批量保存，完成后自动恢复" : (retryingBatchIndex != nil ? "正在重试识别，完成后可批量保存" : "保存当前可保存的识别结果"))
                    }
                }
            }
        }
    }

    @MainActor
    private func saveAllBatchResults() {
        guard !isBatchSaving, !store.isConfirming, !store.isExtracting, retryingBatchIndex == nil else { return }
        if let idx = currentBatchIndex, batchItems.indices.contains(idx) {
            batchItems[idx].form = form
        }
        let currentItemID = currentBatchIndex.flatMap { batchItems.indices.contains($0) ? batchItems[$0].id : nil }
        let ids = batchItems.filter { $0.error == nil }.map(\.id)
        guard !ids.isEmpty else { return }
        isBatchSaving = true
        batchSaveProgress = 0
        batchSaveTotal = ids.count
        batchSaveMessage = nil
        localError = nil
        Task { @MainActor in
            var savedCount = 0
            var failedCount = 0
            var kbFailedCount = 0
            var kbUnknownCount = 0
            for id in ids {
                guard let index = batchItems.firstIndex(where: { $0.id == id }) else {
                    failedCount += 1
                    batchSaveProgress += 1
                    continue
                }
                form = batchItems[index].form
                localError = nil
                guard let body = buildDraftBody() else {
                    batchItems[index].saveError = localError ?? "请核对必填字段后再保存"
                    failedCount += 1
                    batchSaveProgress += 1
                    continue
                }
                let currentBody = body as NSDictionary
                if batchItems[index].confirmKey == nil || !(batchItems[index].confirmBody?.isEqual(currentBody) ?? false) {
                    batchItems[index].confirmKey = UUID().uuidString
                    batchItems[index].confirmBody = currentBody
                }
                let confirmKey = batchItems[index].confirmKey
                let summary = batchItems[index].form.summaryText
                if let confirmResult = await store.confirm(draftBody: body, idempotencyKey: confirmKey) {
                    batchItems.remove(at: index)
                    savedCount += 1
                    sessionSaved.append(summary + (confirmResult.kbWritten == false ? "（个人知识库未写入）" : (confirmResult.kbWritten == nil ? "（个人知识库写入状态未返回）" : "")))
                    if confirmResult.kbWritten == false {
                        kbFailedCount += 1
                    } else if confirmResult.kbWritten == nil {
                        kbUnknownCount += 1
                    }
                } else {
                    let message = HealthPhotoFormat.clean(store.error ?? "").isEmpty ? "保存未成功，请核对后重试" : (store.error ?? "保存未成功，请核对后重试")
                    batchItems[index].saveError = message
                    if message.contains("保存请求已失效") {
                        batchItems[index].confirmKey = nil
                        batchItems[index].confirmBody = nil
                    }
                    failedCount += 1
                }
                batchSaveProgress += 1
            }
            if let currentItemID, let idx = batchItems.firstIndex(where: { $0.id == currentItemID }) {
                currentBatchIndex = idx
                form = batchItems[idx].form
                preview = batchItems[idx].preview
                pendingBase64 = batchItems[idx].base64
                pendingMime = "image/jpeg"
                result = nil
                localError = batchItems[idx].error ?? batchItems[idx].saveError
            } else {
                form = PhotoForm()
                preview = nil
                pendingBase64 = nil
                pendingMime = "image/jpeg"
                currentBatchIndex = nil
                result = nil
                localError = nil
            }
            isBatchSaving = false
            if savedCount > 0 { onConfirmed?() }
            let kbNote = (kbFailedCount > 0 ? "；其中 \(kbFailedCount) 条未写入个人知识库" : "") +
                (kbUnknownCount > 0 ? "；其中 \(kbUnknownCount) 条未返回个人知识库写入状态" : "")
            let remainingRecognitionFailedCount = batchItems.filter { $0.error != nil }.count
            let remainingNote = remainingRecognitionFailedCount > 0 ? "；另有 \(remainingRecognitionFailedCount) 条识别失败未保存" : ""
            if savedCount == 0 && failedCount == 0 {
                if batchItems.isEmpty {
                    batchSaveMessage = nil
                } else {
                    batchSaveMessage = "未保存任何记录" + remainingNote
                }
            } else {
                batchSaveMessage = (savedCount == 0
                    ? "保存未成功，\(failedCount) 条未完成；请先核对各条提示和健康记录，再决定是否重试"
                    : (failedCount == 0
                        ? "已保存 \(savedCount) 条记录"
                        : "已保存 \(savedCount) 条，\(failedCount) 条未完成；请先核对各条提示和健康记录，再决定是否重试")) + kbNote + remainingNote
            }
            if batchItems.isEmpty {
                stage = .pick
            }
        }
    }

    private func removeBatchResult(at index: Int) {
        guard batchItems.indices.contains(index) else { return }
        batchItems.remove(at: index)
        batchSaveMessage = nil
        result = nil
        if let current = currentBatchIndex {
            if current == index {
                currentBatchIndex = nil
                form = PhotoForm()
                preview = nil
                pendingBase64 = nil
                pendingMime = "image/jpeg"
                localError = nil
            } else if current > index {
                currentBatchIndex = current - 1
            }
        } else {
            localError = nil
        }
        if batchItems.isEmpty {
            currentBatchIndex = nil
            form = PhotoForm()
            preview = nil
            pendingBase64 = nil
            pendingMime = "image/jpeg"
            stage = .pick
        } else {
            stage = .editing
        }
    }
}

// MARK: - 健康页入口（可直接放进 HealthModuleView）

struct HealthPhotoEntryButton: View {
    var onConfirmed: (() -> Void)?
    @State private var show = false

    var body: some View {
        ATCard {
            Button {
                show = true
            } label: {
                HStack(spacing: Space.sm) {
                    Image(systemName: "camera.viewfinder")
                        .font(Typo.ui(14, .semibold))
                        .foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("拍照识别")
                            .font(Typo.ui(16, .semibold))
                            .foregroundStyle(Palette.text)
                        Text("体重、血糖、血压或饮食照片")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(Typo.ui(12))
                        .foregroundStyle(Palette.dim)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("拍照识别")
            .accessibilityHint("打开拍照或相册识别健康数据")
        }
        .sheet(isPresented: $show) {
            HealthPhotoView(onConfirmed: onConfirmed)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}
