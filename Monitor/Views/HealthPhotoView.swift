import SwiftUI
import UIKit
import PhotosUI

// MARK: - AllTime 拍照自动读取
//
// 流程：拍照 / 相册选图 → 压缩为长边 4096 的 JPEG（base64 ≤ 100MB）→ POST health/photo/extract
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
        name = try? c.decode(String.self, forKey: .name)
        caloriesKcal = Self.flex(c, .caloriesKcal)
        proteinG = Self.flex(c, .proteinG)
        carbsG = Self.flex(c, .carbsG)
        fatG = Self.flex(c, .fatG)
        portion = try? c.decode(String.self, forKey: .portion)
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
        type = try? c.decode(String.self, forKey: .type)
        date = try? c.decode(String.self, forKey: .date)
        time = try? c.decode(String.self, forKey: .time)
        value = Self.flex(c, .value)
        unit = try? c.decode(String.self, forKey: .unit)
        systolic = Self.flex(c, .systolic)
        diastolic = Self.flex(c, .diastolic)
        pulse = Self.flex(c, .pulse)
        context = try? c.decode(String.self, forKey: .context)
        food = try? c.decode(PhotoFoodDraft.self, forKey: .food)
        note = try? c.decode(String.self, forKey: .note)
        confidence = Self.flex(c, .confidence)
        rawText = try? c.decode(String.self, forKey: .rawText)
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
        case .string(let s): return s
        case .number(let d): return HealthPhotoFormat.numberText(d)
        case .bool(let b): return b ? "true" : "false"
        case .null: return "—"
        case .array(let a): return a.map(\.displayText).joined(separator: ", ")
        case .object(let o):
            return o.keys.sorted().map { "\($0): \(o[$0]?.displayText ?? "—")" }.joined(separator: ", ")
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
        type = try? c.decode(String.self, forKey: .type)
        date = try? c.decode(String.self, forKey: .date)
        time = try? c.decode(String.self, forKey: .time)
        note = try? c.decode(String.self, forKey: .note)
        source = try? c.decode(String.self, forKey: .source)
        createdAt = try? c.decode(String.self, forKey: .createdAt)
        fields = try? c.decode([String: PhotoJSONValue].self, forKey: .fields)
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
}

struct PhotoConfirmResult {
    let record: PhotoRecord?
    let kbWritten: Bool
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
        guard let v else { return "" }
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
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "还没配置服务器，请先去「基础设施」填好"
            return nil
        }
        isExtracting = true
        defer { isExtracting = false }
        do {
            let r: (data: PhotoExtractResponse, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthPhotoExtract,
                                   body: ["image_base64": imageBase64, "mime": mime], timeout: 180)
            if r.data.ok == false {
                let msg = r.data.error?.message ?? "请重试"
                error = "识别失败：\(msg)"
                retryTitle = Self.retryTitle(for: msg)
                return nil
            }
            guard let draft = r.data.draft else {
                let msg = r.data.error?.message ?? "识别结果为空"
                error = "识别失败：\(msg)"
                retryTitle = "重新识别"
                return nil
            }
            error = nil
            return draft
        } catch let e as SuperAppAPIError {
            error = "识别请求失败：\(e.message)"
            retryTitle = "重试"
            return nil
        } catch {
            self.error = "识别失败：网络异常或服务无响应，请检查网络后重试"
            retryTitle = "重试"
            return nil
        }
    }

    /// 用户确认后才写库
    func confirm(draftBody: [String: Any]) async -> PhotoConfirmResult? {
        guard !isConfirming, !isExtracting else { return nil }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            error = "还没配置服务器，请先去「基础设施」填好"
            return nil
        }
        isConfirming = true
        defer { isConfirming = false }
        do {
            let r: (data: PhotoConfirmResponse, meta: SuperAppMeta?) =
                try await api.post(SuperAppEndpoint.healthPhotoConfirm,
                                   body: ["draft": draftBody])
            if r.data.ok == false {
                error = r.data.error?.message ?? "保存失败"
                return nil
            }
            error = nil
            return PhotoConfirmResult(record: r.data.record, kbWritten: r.data.kbWritten ?? false)
        } catch let e as SuperAppAPIError {
            error = e.message
            return nil
        } catch {
            self.error = "保存失败"
            return nil
        }
    }
}

// MARK: - 可编辑表单状态

private struct PhotoForm {
    var type: String = "other"
    var date: Date = Date()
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
        date = draft.date.flatMap { HealthPhotoFormat.parseDay($0) } ?? Date()
        if let ts = draft.time, let parsed = HealthPhotoFormat.parseTime(ts) {
            includeTime = true
            time = parsed
        } else {
            includeTime = false
            time = Date()
        }
        valueText = HealthPhotoFormat.numberText(draft.value)
        let unit = HealthPhotoFormat.clean(draft.unit ?? "")
        unitText = unit.isEmpty ? HealthPhotoFormat.defaultUnit(for: t) : unit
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
            if !s.isEmpty || !d.isEmpty { parts.append("\(s)/\(d) mmHg") }
            let p = HealthPhotoFormat.clean(pulseText)
            if !p.isEmpty { parts.append("脉搏 \(p) bpm") }
        case "food":
            let name = HealthPhotoFormat.clean(foodName)
            if !name.isEmpty { parts.append(name) }
            let kcal = HealthPhotoFormat.clean(foodCalories)
            if !kcal.isEmpty { parts.append("\(kcal) kcal") }
        default:
            let v = HealthPhotoFormat.clean(valueText)
            if !v.isEmpty {
                let u = HealthPhotoFormat.clean(unitText)
                parts.append(u.isEmpty ? v : "\(v) \(u)")
            }
            if type == "glucose", !context.isEmpty { parts.append(HealthPhotoFormat.contextLabel(context)) }
        }
        var when = HealthPhotoFormat.dayString(date)
        if includeTime { when += " " + HealthPhotoFormat.timeString(time) }
        parts.append(when)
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

    private struct BatchPhotoItem: Identifiable {
        let id = UUID()
        let preview: UIImage?
        var form: PhotoForm
        var error: String? = nil
        var base64: String? = nil
    }

    @State private var stage: Stage = .pick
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

    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var cameraImage: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.md) {
                    switch stage {
                    case .pick: pickPanel
                    case .extracting: extractingPanel
                    case .editing:
                        if currentBatchIndex != nil {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                Button("返回批量列表") {
                                    if let idx = currentBatchIndex, idx < batchItems.count {
                                        batchItems[idx].form = form
                                    }
                                    currentBatchIndex = nil
                                    form = PhotoForm()
                                    preview = nil
                                }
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
                    case .confirming: confirmingPanel
                    case .done: donePanel
                    case .failed: failedPanel
                    }
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, Space.xxl)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("拍照识别")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                        to: nil, from: nil, for: nil)
                    }
                }
            }
            .photosPicker(isPresented: $showLibrary,
                          selection: $pickedItems,
                          maxSelectionCount: 9,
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
                Task { @MainActor in
                    if selected.count == 1, let item = selected.first {
                        await loadPickedItem(item)
                    } else {
                        await loadPickedItems(selected)
                    }
                }
            }
            .onChange(of: cameraImage) { _, image in
                guard let image else { return }
                cameraImage = nil
                handlePicked(image)
            }
            .onChange(of: form.type) { oldType, newType in
                // 切类型时，单位还停留在旧类型默认值才跟着换
                let oldDefault = HealthPhotoFormat.defaultUnit(for: oldType)
                let current = HealthPhotoFormat.clean(form.unitText)
                if current.isEmpty || current == oldDefault {
                    form.unitText = HealthPhotoFormat.defaultUnit(for: newType)
                }
            }
            .onChange(of: stage) { _, newStage in
                guard newStage == .done, let idx = currentBatchIndex else { return }
                if idx < batchItems.count {
                    batchItems.remove(at: idx)
                }
                currentBatchIndex = nil
                if !batchItems.isEmpty {
                    form = PhotoForm()
                    preview = nil
                    stage = .editing
                }
            }
        }
    }

    // MARK: - 面板

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private var pickPanel: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ATCard {
                VStack(alignment: .leading, spacing: Space.md) {
                    ATSectionHeader(title: "选择照片", symbol: "camera.viewfinder")

                    Button {
                        localError = nil
                        showCamera = true
                    } label: {
                        Label("拍照", systemImage: "camera.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(LuxuryButtonStyle())
                    .controlSize(.large)
                    .disabled(!cameraAvailable)

                    Button {
                        localError = nil
                        showLibrary = true
                    } label: {
                        Label("从相册选择（最多 9 张）", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    if !cameraAvailable {
                        ATStatusDot(color: Palette.warn, text: "当前设备没有可用相机，请从相册选择")
                    }

                    if let e = localError {
                        Label(e, systemImage: "exclamationmark.circle.fill")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("错误：\(e)")
                    }
                }
            }

            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    ATSectionHeader(title: "识别说明", symbol: "doc.text.magnifyingglass")
                    Text("支持体重、血糖、血压、心率、体温和饮食照片。识别后先核对类型、数值和时间，点「确认入库」才会保存。")
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("拍清数字和单位，避开反光与遮挡；图片仅用于本次识别。")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    ATStatusDot(color: Palette.warn, text: "过敏提醒：牛奶 / 牛羊肉过敏，饮食结果请核对食材")
                }
            }
        }
    }

    private var batchPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "批量识别结果（共 \(batchItems.count) 张）", symbol: "photo.stack")

                ForEach(batchItems.indices, id: \.self) { index in
                    let item = batchItems[index]
                    HStack(spacing: Space.sm) {
                        if let image = item.preview {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                                .accessibilityLabel("照片缩略图")
                        } else {
                            Image(systemName: "photo")
                                .frame(width: 44, height: 44)
                                .foregroundStyle(Palette.dim)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("第 \(index + 1) 张")
                                .font(Typo.bodyText)
                                .monospacedDigit()
                            ATStatusDot(color: item.error == nil ? Palette.ok : Palette.danger,
                                        text: item.error ?? "识别完成，待确认")
                        }
                        Spacer(minLength: Space.xs)
                        if item.error != nil {
                            Button {
                                retryBatchItem(at: index)
                            } label: {
                                Text(retryingBatchIndex == index ? "识别中" : "重试")
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.bordered)
                            .tint(Palette.accent)
                            .controlSize(.regular)
                            .disabled(item.base64 == nil || retryingBatchIndex != nil || store.isExtracting)
                            .accessibilityLabel("重试识别第 \(index + 1) 张")
                            .accessibilityHint(item.base64 == nil ? "原图不可用，请重新选择" : "重新识别这张图片")
                        } else {
                            Button {
                                localError = nil
                                form = item.form
                                preview = item.preview
                                currentBatchIndex = index
                            } label: {
                                Text("确认")
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.bordered)
                            .tint(Palette.accent)
                            .controlSize(.regular)
                            .accessibilityLabel("确认第 \(index + 1) 张")
                            .accessibilityHint("编辑并确认这条识别结果")
                        }
                    }
                    .frame(minHeight: 56, alignment: .center)
                }
                Button {
                    resetToPick()
                } label: {
                    Text("重新选择").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    private var extractingPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "识别中", symbol: "sparkles")
                previewThumb
                ATLoadingRow(text: batchTotal > 1 ? "正在读取第 \(min(batchProgress + 1, batchTotal)) / \(batchTotal) 张…" : "正在读取图中数据…")
                Text("请不要关闭页面。")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
            }
        }
    }

    private var failedPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                ATSectionHeader(title: "识别失败", symbol: "exclamationmark.triangle.fill")
                previewThumb
                ATEmptyState(symbol: "exclamationmark.triangle.fill",
                             message: localError ?? "没读出来，换张更清晰的图或重试。",
                             actionTitle: pendingBase64 == nil ? "重新选图" : store.retryTitle) {
                    if pendingBase64 == nil {
                        resetToPick()
                    } else {
                        startExtract()
                    }
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    Button {
                        resetToPick()
                    } label: {
                        Text("重新选图").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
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
                Label(e, systemImage: "exclamationmark.circle.fill")
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("错误：\(e)")
            }

            Button {
                startConfirm()
            } label: {
                Text("确认入库").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LuxuryButtonStyle())
            .controlSize(.large)
            .disabled(store.isConfirming || store.isExtracting)

            HStack(spacing: Space.sm) {
                Button {
                    resetToPick()
                } label: {
                    Text("重新选图").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    dismiss()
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
        guard let c = form.confidence else { return nil }
        let clamped = max(0, min(1, c))
        return String(format: "置信度 %.0f%%", clamped * 100)
    }

    @ViewBuilder
    private var valueFields: some View {
        switch form.type {
        case "blood_pressure":
            numberRow("收缩压 mmHg", $form.systolicText, "如 120")
            numberRow("舒张压 mmHg", $form.diastolicText, "如 80")
            numberRow("脉搏 bpm（可选）", $form.pulseText, "如 72")

        case "food":
            textRow("食物名称", $form.foodName, "如 鸡胸肉沙拉")
            numberRow("热量 kcal", $form.foodCalories, "如 420")
            numberRow("蛋白质 g", $form.foodProtein, "如 35")
            numberRow("碳水 g", $form.foodCarbs, "如 30")
            numberRow("脂肪 g", $form.foodFat, "如 12")
            textRow("份量", $form.foodPortion, "如 1 碗 / 200g")

        default:
            HStack(spacing: Space.sm) {
                TextField("数值", text: $form.valueText)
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
                Picker("测量场景", selection: $form.context) {
                    Text("空腹").tag("fasting")
                    Text("餐后").tag("postprandial")
                    Text("随机").tag("random")
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel("测量场景")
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
            DatePicker("日期", selection: $form.date, displayedComponents: .date)
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityLabel("日期")
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.timeZone, HealthPhotoFormat.shanghaiTimeZone)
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
        batchItems = []
        batchProgress = 0
        batchTotal = items.count
        currentBatchIndex = nil
        preview = nil
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        result = nil
        localError = nil
        stage = .extracting
        for (index, item) in items.enumerated() {
            batchProgress = index
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    batchItems.append(BatchPhotoItem(preview: nil, form: PhotoForm(), error: "无法读取所选图片"))
                    continue
                }
                let processed = await Task.detached(priority: .userInitiated) {
                    HealthPhotoImage.process(data: data)
                }.value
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
                if let draft {
                    batchItems.append(BatchPhotoItem(preview: image, form: PhotoForm(draft: draft), base64: payload.base64))
                } else {
                    batchItems.append(BatchPhotoItem(preview: image, form: PhotoForm(), error: store.error ?? "请重试", base64: payload.base64))
                }
            } catch {
                batchItems.append(BatchPhotoItem(preview: nil, form: PhotoForm(), error: "读取相册图片失败：\(error.localizedDescription)"))
            }
        }
        if items.isEmpty {
            stage = .pick
            return
        }
        batchProgress = batchTotal
        if batchItems.allSatisfy({ $0.error != nil }) {
            localError = "批量识别失败，请重试"
            stage = .failed
        } else {
            stage = .editing
        }
    }

    @MainActor
    private func loadPickedItem(_ item: PhotosPickerItem) async {
        stage = .extracting
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                localError = "无法读取所选图片"
                stage = .pick
                return
            }
            let processed = await Task.detached(priority: .userInitiated) {
                HealthPhotoImage.process(data: data)
            }.value
            guard let boxedImage = processed.image else {
                localError = "所选文件不是可用图片"
                stage = .pick
                return
            }
            handlePicked(boxedImage.value)
        } catch {
            localError = "读取相册图片失败：\(error.localizedDescription)"
            stage = .pick
        }
    }

    @MainActor
    private func retryBatchItem(at index: Int) {
        guard batchItems.indices.contains(index),
              retryingBatchIndex == nil,
              !store.isExtracting,
              !store.isConfirming,
              let base64 = batchItems[index].base64 else { return }
        retryingBatchIndex = index
        localError = nil
        Task { @MainActor in
            let draft = await store.extract(imageBase64: base64, mime: "image/jpeg")
            if batchItems.indices.contains(index) {
                if let draft {
                    batchItems[index].form = PhotoForm(draft: draft)
                    batchItems[index].error = nil
                } else {
                    batchItems[index].error = store.error ?? "请重试"
                }
            }
            retryingBatchIndex = nil
        }
    }

    private func handlePicked(_ image: UIImage) {
        batchItems = []
        batchProgress = 0
        batchTotal = 0
        currentBatchIndex = nil
        stage = .extracting
        preview = image
        localError = nil
        result = nil
        let boxed = UncheckedSendable(value: image)
        Task { @MainActor in
            let payload = await Task.detached(priority: .userInitiated) { () -> PhotoPayload? in
                guard let p = HealthPhotoImage.payload(from: boxed.value) else { return nil }
                return PhotoPayload(base64: p.base64, mime: p.mime)
            }.value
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
        guard let base64 = pendingBase64 else {
            localError = "请先选择图片"
            stage = .pick
            return
        }
        let mime = pendingMime
        localError = nil
        stage = .extracting
        Task { @MainActor in
            let draft = await store.extract(imageBase64: base64, mime: mime)
            if let draft {
                form = PhotoForm(draft: draft)
                localError = nil
                stage = .editing
            } else {
                localError = store.error ?? "请重试"
                stage = .failed
            }
        }
    }

    private func resetToPick() {
        stage = .pick
        form = PhotoForm()
        preview = nil
        pendingBase64 = nil
        pendingMime = "image/jpeg"
        localError = nil
        result = nil
        pickedItem = nil
        pickedItems = []
        batchItems = []
        batchProgress = 0
        batchTotal = 0
        currentBatchIndex = nil
    }

    // MARK: - 表单校验 → confirm

    private func startConfirm() {
        guard case .editing = stage, !store.isConfirming, !store.isExtracting else { return }
        if !batchItems.isEmpty && currentBatchIndex == nil {
            localError = "请先在批量结果中选择要确认的图片"
            return
        }
        localError = nil
        guard let body = buildDraftBody() else { return }
        stage = .confirming
        Task { @MainActor in
            let res = await store.confirm(draftBody: body)
            if let res {
                result = res
                localError = nil
                onConfirmed?()
                if let idx = currentBatchIndex, batchItems.indices.contains(idx) {
                    batchItems.remove(at: idx)
                    currentBatchIndex = nil
                                if batchItems.isEmpty {
                        stage = .done
                    } else {
                        form = PhotoForm()
                        preview = nil
                        stage = .editing
                    }
                } else {
                    stage = .done
                }
            } else {
                localError = store.error ?? "保存失败"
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
            if let p = HealthPhotoFormat.parseNumber(form.pulseText) {
                guard (30...250).contains(p) else {
                    localError = "脉搏需在 30–250 之间"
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
            if let c = HealthPhotoFormat.parseNumber(form.foodCalories) { food["calories_kcal"] = c }
            if let p = HealthPhotoFormat.parseNumber(form.foodProtein) { food["protein_g"] = p }
            if let c = HealthPhotoFormat.parseNumber(form.foodCarbs) { food["carbs_g"] = c }
            if let f = HealthPhotoFormat.parseNumber(form.foodFat) { food["fat_g"] = f }
            let portion = HealthPhotoFormat.clean(form.foodPortion)
            if !portion.isEmpty { food["portion"] = portion }
            body["food"] = food

        default:
            if let v = HealthPhotoFormat.parseNumber(form.valueText) {
                guard validateRange(type: form.type, value: v) else { return nil }
                body["value"] = v
            } else if form.type != "other" {
                localError = "请填写\(HealthPhotoFormat.typeLabel(form.type))数值"
                return nil
            }
            let unit = HealthPhotoFormat.clean(form.unitText)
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
