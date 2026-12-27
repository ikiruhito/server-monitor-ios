import SwiftUI
import Foundation
import Combine

extension SuperAppEndpoint {
    static let dtPending = base + "/learning/dt/pending"
    static let dtAnswer = base + "/learning/dt/answer"
    static let dtNextQuestion = base + "/learning/dt/next-question"
    static let dtPracticeReview = base + "/learning/dt/practice/review"
    static let dtHint = base + "/learning/dt/hint"
    static let dtSkip = base + "/learning/dt/skip"
}

// MARK: - Helpers

private func dtClean(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private func dtDisplayCourseTitle(_ raw: String?) -> String? {
    guard let value = dtClean(raw) else { return nil }
    return value
        .replacingOccurrences(of: "topik\\s*([0-9]+)\\s*", with: "TOPIK $1 ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func dtText(_ value: DTJSONValue?) -> String? {
    guard let value else { return nil }
    if let text = value.stringValue { return text }
    if case .object(let object) = value {
        return object["text"]?.stringValue
            ?? object["message"]?.stringValue
            ?? object["content"]?.stringValue
    }
    return nil
}

private func dtScalarText(_ value: DTJSONValue?) -> String? {
    guard let value else { return nil }
    if let text = dtText(value) { return text }
    switch value {
    case .number(let number):
        return String(number)
    case .bool(let bool):
        return bool ? "true" : "false"
    default:
        return nil
    }
}

private func dtCorrectAnswerText(_ value: DTJSONValue?) -> String? {
    guard let value else { return nil }
    if case .bool(let bool) = value {
        return bool ? "正确" : "错误"
    }
    return dtClean(dtScalarText(value))
}

private func dtBool(_ value: DTJSONValue?) -> Bool? {
    guard let value else { return nil }
    switch value {
    case .bool(let bool):
        return bool
    case .number(let number):
        return number != 0
    case .string(let string):
        let normalized = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["true", "1", "yes", "y"].contains(normalized) { return true }
        if ["false", "0", "no", "n"].contains(normalized) { return false }
        return nil
    default:
        return nil
    }
}

private func dtMasteryRaw(_ value: DTJSONValue?) -> Double? {
    guard let value else { return nil }
    if case .string(let string) = value {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("%") {
            let numberString = String(trimmed.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(numberString).flatMap { value in
                guard value >= 0, value <= 100 else { return nil }
                return value / 100.0
            }
        }
        return Double(trimmed)
    }
    if case .number = value {
        return value.doubleValue
    }
    return nil
}

private func dtNormalizeMastery(_ raw: Double?) -> Double? {
    guard let raw, raw.isFinite else { return nil }
    let fraction = raw > 1 ? raw / 100.0 : raw
    guard fraction >= 0, fraction <= 1 else { return nil }
    return fraction
}

private let dtOptionLetters: [String] = [
    "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
    "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z"
]

private func dtLetter(_ index: Int) -> String {
    if index >= 0 && index < dtOptionLetters.count {
        return dtOptionLetters[index]
    }
    return "\(index + 1)"
}

private func dtOption(from value: DTJSONValue, index: Int) -> DTPendingOption {
    let fallbackLabel = dtLetter(index)
    switch value {
    case .object(let object):
        let rawLabel = object["key"]?.stringValue
            ?? object["label"]?.stringValue
            ?? object["id"]?.stringValue
            ?? ""
        let rawBody = object["body"]?.stringValue
            ?? object["text"]?.stringValue
            ?? object["value"]?.stringValue
            ?? object["content"]?.stringValue
            ?? object["label"]?.stringValue
            ?? ""
        let label: String
        if let candidate = dtClean(rawLabel),
           candidate.range(of: "^[A-Za-z]{1,2}$|^[0-9]{1,2}$", options: .regularExpression) != nil {
            label = candidate
        } else {
            label = fallbackLabel
        }
        let body = dtClean(rawBody) ?? label
        return DTPendingOption(label: label, body: body)
    case .string(let string):
        let body = dtClean(string) ?? fallbackLabel
        return DTPendingOption(label: fallbackLabel, body: body)
    case .number(let number):
        return DTPendingOption(label: fallbackLabel, body: String(number))
    case .bool(let bool):
        return DTPendingOption(label: fallbackLabel, body: bool ? "正确" : "错误")
    default:
        return DTPendingOption(label: fallbackLabel, body: "")
    }
}

private func dtAPIMessage(_ error: Error) -> String {
    if let apiError = error as? SuperAppAPIError {
        return dtClean(apiError.message) ?? "服务端未返回错误信息"
    }
    if error is DecodingError {
        return "题目数据格式异常，请稍后重试"
    }
    return "网络异常，请稍后重试"
}

private func dtIsCancellation(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    if let apiError = error as? SuperAppAPIError, case .cancelled = apiError { return true }
    if Task.isCancelled { return true }
    let nsError = error as NSError
    return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
}

// MARK: - Models

struct DTPendingOption: Decodable {
    let label: String
    let body: String

    init(label: String, body: String) {
        self.label = label
        self.body = body
    }

    init(from decoder: Decoder) throws {
        let value = try DTJSONValue(from: decoder)
        let parsed = dtOption(from: value, index: 0)
        self.label = parsed.label
        self.body = parsed.body
    }
}

struct DTPendingQuestion: Decodable {
    let questionID: String?
    let courseID: String?
    let knowledgePointID: String?
    let knowledgePointName: String?
    let moduleID: String?
    let prompt: String?
    let questionType: String?
    let options: [DTPendingOption]
    let difficulty: String?
    let status: String?
    let createdAt: String?

    private enum CodingKeys: String, CodingKey {
        case questionID = "question_id"
        case id
        case courseID = "course_id"
        case knowledgePointID = "knowledge_point_id"
        case knowledgePointName = "knowledge_point_name"
        case knowledgePoint = "knowledge_point"
        case moduleID = "module_id"
        case prompt
        case question
        case text
        case stem
        case questionType = "question_type"
        case type
        case options
        case difficulty
        case status
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        questionID = try dtClean(dtScalarText(container.decodeIfPresent(DTJSONValue.self, forKey: .questionID)))
            ?? dtClean(dtScalarText(container.decodeIfPresent(DTJSONValue.self, forKey: .id)))

        courseID = dtClean((try container.decodeIfPresent(DTJSONValue.self, forKey: .courseID))?.stringValue)

        let knowledgePointValue = try container.decodeIfPresent(DTJSONValue.self, forKey: .knowledgePoint)
        let rawKnowledgePointID = dtClean((try container.decodeIfPresent(DTJSONValue.self, forKey: .knowledgePointID))?.stringValue)
        var resolvedKnowledgePointName = dtClean((try container.decodeIfPresent(DTJSONValue.self, forKey: .knowledgePointName))?.stringValue)
        if resolvedKnowledgePointName == nil,
           let knowledgePointValue,
           case .object(let object) = knowledgePointValue {
            resolvedKnowledgePointName = dtClean(object["name"]?.stringValue ?? object["title"]?.stringValue)
        }
        if let rawKnowledgePointID {
            knowledgePointID = rawKnowledgePointID
        } else if let knowledgePointValue {
            if case .object(let object) = knowledgePointValue {
                let value = object["id"]?.stringValue
                    ?? object["knowledge_point_id"]?.stringValue
                    ?? object["name"]?.stringValue
                    ?? object["title"]?.stringValue
                knowledgePointID = dtClean(value)
            } else {
                knowledgePointID = dtClean(knowledgePointValue.stringValue)
            }
        } else {
            knowledgePointID = nil
        }
        if resolvedKnowledgePointName == nil,
           let knowledgePointValue,
           case .string(let string) = knowledgePointValue,
           let text = dtClean(string),
           !text.hasPrefix("topic_"),
           text.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) == nil {
            resolvedKnowledgePointName = text
        }
        knowledgePointName = resolvedKnowledgePointName

        moduleID = dtClean((try container.decodeIfPresent(DTJSONValue.self, forKey: .moduleID))?.stringValue)

        prompt = try dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .prompt)))
            ?? dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .question)))
            ?? dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .text)))
            ?? dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .stem)))

        questionType = try dtClean((container.decodeIfPresent(DTJSONValue.self, forKey: .questionType))?.stringValue)
            ?? dtClean((container.decodeIfPresent(DTJSONValue.self, forKey: .type))?.stringValue)

        if let optionsValue = try container.decodeIfPresent(DTJSONValue.self, forKey: .options) {
            if case .array(let array) = optionsValue {
                options = array.enumerated().map { dtOption(from: $0.element, index: $0.offset) }
            } else {
                throw DecodingError.typeMismatch(
                    [DTPendingOption].self,
                    DecodingError.Context(codingPath: container.codingPath, debugDescription: "options 字段不是数组")
                )
            }
        } else {
            options = []
        }

        difficulty = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .difficulty)))
        status = dtClean((try container.decodeIfPresent(DTJSONValue.self, forKey: .status))?.stringValue)
        createdAt = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .createdAt)))
    }

    var isChoice: Bool {
        let type = questionType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return type.contains("choice") || !options.isEmpty
    }

    var displayPrompt: String {
        dtClean(prompt) ?? "题目内容缺失，请尝试下一题"
    }

    var displayKnowledgePoint: String? {
        guard let name = dtClean(knowledgePointName),
              !name.hasPrefix("topic_"),
              name.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) == nil else {
            return nil
        }
        return name
    }

    var displayDifficulty: String? {
        guard let rawDifficulty = dtClean(difficulty) else { return nil }
        switch rawDifficulty.lowercased() {
        case "easy": return "简单"
        case "medium": return "中等"
        case "hard": return "困难"
        default:
            if let value = Double(rawDifficulty), value == 0 { return nil }
            return rawDifficulty.range(of: "^[A-Za-z _-]+$", options: .regularExpression) == nil ? rawDifficulty : nil
        }
    }
}

struct DTPendingResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let pending: DTPendingQuestion?
    let hasPendingKey: Bool
    let revision: Int?
    let masteryLevel: Double?

    var masteryFraction: Double? {
        dtNormalizeMastery(masteryLevel)
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
        case pending
        case revision
        case masteryLevel = "mastery_level"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .ok))
        error = try container.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        hasPendingKey = container.contains(.pending)
        pending = try container.decodeIfPresent(DTPendingQuestion.self, forKey: .pending)
        revision = (try container.decodeIfPresent(DTJSONValue.self, forKey: .revision))?.countValue
        masteryLevel = dtMasteryRaw(try container.decodeIfPresent(DTJSONValue.self, forKey: .masteryLevel))
    }
}

struct DTHintResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let hint: String?
    let hintsUsed: Int?

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
        case hint
        case hintsUsed = "hints_used"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .ok))
        error = try container.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        hint = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .hint)))
        hintsUsed = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .hintsUsed)))
            .flatMap { value in Double(value) }
            .flatMap { value in Int(exactly: value) }
    }
}

struct DTSkipResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let skipped: Bool?
    let revision: Int?

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
        case skipped
        case revision
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .ok))
        error = try container.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        skipped = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .skipped))
        revision = (try container.decodeIfPresent(DTJSONValue.self, forKey: .revision))?.countValue
    }
}

struct DTAnswerResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let graded: Bool?
    let isCorrect: Bool?
    let result: String?
    let feedback: String?
    let correctAnswer: String?
    let explanation: String?
    let masteryLevel: Double?
    let revision: Int?

    var masteryFraction: Double? {
        dtNormalizeMastery(masteryLevel)
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
        case graded
        case isCorrect = "is_correct"
        case result
        case feedback
        case correctAnswer = "correct_answer"
        case explanation
        case masteryLevel = "mastery_level"
        case revision
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .ok))
        error = try container.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        graded = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .graded))
        isCorrect = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .isCorrect))
        result = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .result)))
        feedback = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .feedback)))
        correctAnswer = dtCorrectAnswerText(try container.decodeIfPresent(DTJSONValue.self, forKey: .correctAnswer))
        explanation = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .explanation)))
        masteryLevel = dtMasteryRaw(try container.decodeIfPresent(DTJSONValue.self, forKey: .masteryLevel))
        revision = (try container.decodeIfPresent(DTJSONValue.self, forKey: .revision))?.countValue
    }
}

struct DTNextQuestionResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let pending: DTPendingQuestion?
    let hasPendingKey: Bool
    let revision: Int?
    let masteryLevel: Double?

    var masteryFraction: Double? {
        dtNormalizeMastery(masteryLevel)
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
        case pending
        case revision
        case masteryLevel = "mastery_level"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .ok))
        error = try container.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        hasPendingKey = container.contains(.pending)
        pending = try container.decodeIfPresent(DTPendingQuestion.self, forKey: .pending)
        revision = (try container.decodeIfPresent(DTJSONValue.self, forKey: .revision))?.countValue
        masteryLevel = dtMasteryRaw(try container.decodeIfPresent(DTJSONValue.self, forKey: .masteryLevel))
    }
}

struct DTPracticeState: Decodable {
    let dueAt: String?
    let intervalDays: Double?
    let streak: Int?
    let lapses: Int?
    let reviewCount: Int?
    let isMistake: Bool?

    private enum CodingKeys: String, CodingKey {
        case dueAt = "due_at"
        case intervalDays = "interval_days"
        case streak
        case lapses
        case reviewCount = "review_count"
        case isMistake = "is_mistake"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dueAt = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .dueAt)))
        intervalDays = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .intervalDays))).flatMap { value in Double(value) }
        streak = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .streak)))
            .flatMap { value in Double(value) }
            .flatMap { value in Int(exactly: value) }
        lapses = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .lapses)))
            .flatMap { value in Double(value) }
            .flatMap { value in Int(exactly: value) }
        reviewCount = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .reviewCount)))
            .flatMap { value in Double(value) }
            .flatMap { value in Int(exactly: value) }
        isMistake = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .isMistake))
    }
}

struct DTPracticeReviewResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let isCorrect: Bool?
    let result: String?
    let correctAnswer: String?
    let explanation: String?
    let practice: DTPracticeState?

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
        case isCorrect = "is_correct"
        case result
        case correctAnswer = "correct_answer"
        case explanation
        case practice
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .ok))
        error = try container.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        isCorrect = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .isCorrect))
        result = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .result)))
        correctAnswer = dtCorrectAnswerText(try container.decodeIfPresent(DTJSONValue.self, forKey: .correctAnswer))
        explanation = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .explanation)))
        practice = try container.decodeIfPresent(DTPracticeState.self, forKey: .practice)
    }
}

// MARK: - Store

@MainActor
final class DTPendingStore: ObservableObject {
    enum RetryAction {
        case load
        case submit
        case nextQuestion
    }

    enum Phase {
        case loading
        case ready
        case empty
        case submitting
        case graded(DTAnswerResponse)
        case generating
        case failed(String, RetryAction)
    }

    @Published private(set) var pending: DTPendingQuestion? {
        didSet {
            clearHintState()
        }
    }
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var masteryBefore: Double?
    @Published private(set) var submittedAnswer: String?
    @Published private(set) var emptyHint: String = "暂无待答题目"
    @Published private(set) var attemptToken: Int = 0
    @Published private(set) var displayedHints: [String] = []
    @Published private(set) var hintsUsed: Int?
    @Published private(set) var isHintLoading: Bool = false
    @Published private(set) var hintError: String?
    @Published private(set) var isSkipping: Bool = false
    @Published private(set) var skipNotice: String?

    private var api: SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }
    private var requestSeq: Int = 0
    private var hintRequestSeq: Int = 0
    private var hintQuestionID: String?
    private var pendingAnswer: String?
    private var activeSubmissionKey: String?
    private var activeRequestID: String?
    private var lastKnownMastery: Double?
    private var masteryCourseID: String?

    private func nextSequence() -> Int {
        requestSeq += 1
        return requestSeq
    }

    private func clearHintState() {
        hintRequestSeq += 1
        displayedHints = []
        hintsUsed = nil
        hintError = nil
        isHintLoading = false
        hintQuestionID = nil
    }

    func load(courseID: String) async {
        let cid = courseID.trimmingCharacters(in: .whitespacesAndNewlines)
        let seq = nextSequence()
        guard !cid.isEmpty else {
            pending = nil
            masteryBefore = nil
            lastKnownMastery = nil
            submittedAnswer = nil
            pendingAnswer = nil
            activeSubmissionKey = nil
            activeRequestID = nil
            skipNotice = nil
            phase = .failed("课程标识缺失，无法加载当前题目。请检查课程后重试。", .load)
            return
        }

        masteryCourseID = cid
        lastKnownMastery = nil

        phase = .loading
        skipNotice = nil
        emptyHint = "暂无待答题目"
        isSkipping = false
        pending = nil
        masteryBefore = nil
        submittedAnswer = nil
        pendingAnswer = nil
        activeSubmissionKey = nil
        activeRequestID = nil

        guard let client = api else {
            phase = .failed("服务配置不可用，无法加载当前题目。请检查后重试。", .load)
            return
        }

        do {
            let result: (data: DTPendingResponse, meta: SuperAppMeta?) = try await client.get(
                SuperAppEndpoint.dtPending,
                query: [URLQueryItem(name: "course", value: cid)]
            )
            guard seq == requestSeq else { return }
            if Task.isCancelled {
                phase = .failed("当前题目加载已取消，请重试。", .load)
                return
            }

            let response = result.data
            let errorMessage = dtClean(response.error?.displayText)
            if response.ok != true || response.error != nil {
                let message = errorMessage ?? "服务端未确认题目加载成功"
                phase = .failed("当前题目加载失败：\(message)。请重试。", .load)
                return
            }

            if response.pending == nil && !response.hasPendingKey {
                phase = .failed("当前题目加载失败：服务端未确认题目加载成功。请重试。", .load)
                return
            }

            masteryBefore = response.masteryFraction
            lastKnownMastery = response.masteryFraction

            if let question = response.pending {
                if dtClean(question.questionID) == nil || dtClean(question.prompt) == nil || (question.isChoice && question.options.isEmpty) {
                    pending = nil
                    masteryBefore = nil
                    lastKnownMastery = nil
                    phase = .failed("这道题缺少有效标识或题干内容，暂时无法提交或跳过", .nextQuestion)
                    return
                }
                pending = question
                attemptToken += 1
                phase = .ready
            } else {
                pending = nil
                emptyHint = "暂无待答题目"
                attemptToken += 1
                phase = .empty
            }
        } catch {
            guard seq == requestSeq else { return }
            if dtIsCancellation(error) {
                phase = .failed("当前题目加载已取消，请重试。", .load)
                return
            }
            phase = .failed("当前题目加载失败：\(dtAPIMessage(error))。请重试。", .load)
        }
    }

    func submit(courseID: String, answer: String) async {
        if isSkipping { return }
        if case .submitting = phase { return }
        if case .generating = phase { return }

        skipNotice = nil
        let cid = courseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            phase = .failed("课程标识缺失，无法提交答案。请检查课程后重试。", .submit)
            return
        }
        guard masteryCourseID == cid else {
            pending = nil
            masteryBefore = nil
            lastKnownMastery = nil
            submittedAnswer = nil
            pendingAnswer = nil
            activeSubmissionKey = nil
            activeRequestID = nil
            phase = .failed("课程已切换，请重新加载当前题目。", .load)
            return
        }

        guard let question = pending,
              let questionID = dtClean(question.questionID) else {
            phase = .failed("题目缺少标识，无法提交答案。请重新加载当前题目。", .load)
            return
        }

        let trimmedAnswer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAnswer.isEmpty else { return }
        skipNotice = nil

        let submissionKey = "\(questionID)|\(trimmedAnswer)"
        if activeSubmissionKey != submissionKey || activeRequestID == nil {
            activeSubmissionKey = submissionKey
            activeRequestID = UUID().uuidString
        }
        let requestID = activeRequestID ?? UUID().uuidString
        pendingAnswer = trimmedAnswer

        let seq = nextSequence()
        phase = .submitting

        guard let client = api else {
            phase = .failed("服务配置不可用，答案未提交。请检查后重试。", .submit)
            return
        }

        let body: [String: Any] = [
            "course_id": cid,
            "question_id": questionID,
            "answer": trimmedAnswer,
            "client_request_id": requestID
        ]

        do {
            let result: (data: DTAnswerResponse, meta: SuperAppMeta?) = try await client.post(
                SuperAppEndpoint.dtAnswer,
                body: body
            )
            guard seq == requestSeq else { return }
            if Task.isCancelled {
                phase = .failed("答案提交已取消，本次作答未确认，请重试。", .submit)
                return
            }

            let response = result.data
            let errorMessage = dtClean(response.error?.displayText)
            if response.ok != true || response.error != nil {
                let message = errorMessage ?? "服务端未确认提交"
                phase = .failed("答案提交失败：\(message)。本次作答结果未确认，请重试。", .submit)
                return
            }
            if response.graded == false {
                phase = .failed("答案已提交，但服务端未完成判分。本次作答结果未确认，请重试。", .submit)
                return
            }

            submittedAnswer = trimmedAnswer
            if let mastery = response.masteryFraction {
                lastKnownMastery = mastery
            } else {
                lastKnownMastery = nil
            }
            phase = .graded(response)
        } catch {
            guard seq == requestSeq else { return }
            if dtIsCancellation(error) {
                phase = .failed("答案提交已取消，本次作答未确认，请重试。", .submit)
                return
            }
            phase = .failed("答案提交失败：\(dtAPIMessage(error))。本次作答未确认，请重试。", .submit)
        }
    }

    func nextQuestion(courseID: String) async {
        if isSkipping { return }
        if case .generating = phase { return }
        if case .submitting = phase { return }

        skipNotice = nil
        let cid = courseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            phase = .failed("课程标识缺失，无法出题。请检查课程后重试。", .nextQuestion)
            return
        }
        guard masteryCourseID == cid else {
            pending = nil
            masteryBefore = nil
            lastKnownMastery = nil
            submittedAnswer = nil
            pendingAnswer = nil
            activeSubmissionKey = nil
            activeRequestID = nil
            phase = .failed("课程已切换，请重新加载当前题目。", .load)
            return
        }

        let hadSubmittedAnswer = submittedAnswer != nil
        pending = nil
        lastKnownMastery = nil
        masteryBefore = nil
        submittedAnswer = nil
        pendingAnswer = nil
        activeSubmissionKey = nil
        activeRequestID = nil
        if !hadSubmittedAnswer {
            attemptToken += 1
        }
        let seq = nextSequence()
        phase = .generating
        skipNotice = nil
        emptyHint = "暂无待答题目"

        guard let client = api else {
            phase = .failed("服务配置不可用，无法出题。请检查后重试。", .nextQuestion)
            return
        }

        do {
            let result: (data: DTNextQuestionResponse, meta: SuperAppMeta?) = try await client.post(
                SuperAppEndpoint.dtNextQuestion,
                body: ["course_id": cid]
            )
            guard seq == requestSeq else { return }
            if Task.isCancelled {
                phase = .failed("出题已取消，请重试。", .nextQuestion)
                return
            }

            let response = result.data
            let errorMessage = dtClean(response.error?.displayText)
            if response.ok != true || response.error != nil {
                let message = errorMessage ?? "服务端未确认出题成功"
                phase = .failed("出题失败：\(message)。请重试。", .nextQuestion)
                return
            }

            if response.pending == nil && !response.hasPendingKey {
                phase = .failed("出题失败：服务端未确认出题成功。请重试。", .nextQuestion)
                return
            }

            submittedAnswer = nil
            pendingAnswer = nil
            activeSubmissionKey = nil
            activeRequestID = nil
            clearHintState()

            if let question = response.pending {
                if dtClean(question.questionID) == nil || dtClean(question.prompt) == nil || (question.isChoice && question.options.isEmpty) {
                    pending = nil
                    masteryBefore = nil
                    lastKnownMastery = nil
                    phase = .failed("这道题缺少有效标识或题干内容，暂时无法提交或跳过", .nextQuestion)
                    return
                }
                pending = question
                masteryBefore = response.masteryFraction
                lastKnownMastery = response.masteryFraction
                attemptToken += 1
                phase = .ready
            } else {
                pending = nil
                masteryBefore = response.masteryFraction
                lastKnownMastery = response.masteryFraction
                emptyHint = "这会儿没有新题，稍后再来看看。"
                attemptToken += 1
                phase = .empty
            }
        } catch {
            guard seq == requestSeq else { return }
            if dtIsCancellation(error) {
                phase = .failed("出题已取消，请重试。", .nextQuestion)
                return
            }
            phase = .failed("出题失败：\(dtAPIMessage(error))。请重试。", .nextQuestion)
        }
    }

    func requestHint(courseID: String) async {
        if isHintLoading { return }

        let cid = courseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            hintError = "课程标识缺失，无法获取提示。请检查课程后重试。"
            return
        }
        guard masteryCourseID == cid else {
            hintError = "课程已切换，请重新加载当前题目。"
            return
        }

        guard let question = pending,
              let questionID = dtClean(question.questionID) else {
            hintError = "题目缺少标识，无法获取提示。请重新加载当前题目。"
            return
        }

        guard let client = api else {
            hintError = "服务配置不可用，无法获取提示。请检查后重试。"
            return
        }

        hintRequestSeq += 1
        let seq = hintRequestSeq
        hintQuestionID = questionID
        hintError = nil
        isHintLoading = true

        defer {
            if seq == hintRequestSeq {
                isHintLoading = false
            }
        }

        do {
            let result: (data: DTHintResponse, meta: SuperAppMeta?) = try await client.get(
                SuperAppEndpoint.dtHint,
                query: [
                    URLQueryItem(name: "course", value: cid),
                    URLQueryItem(name: "question_id", value: questionID)
                ]
            )
            guard seq == hintRequestSeq else { return }
            if Task.isCancelled {
                hintError = "获取提示已取消，请重试。"
                return
            }
            guard hintQuestionID == questionID,
                  dtClean(pending?.questionID) == questionID else {
                return
            }

            let response = result.data
            let errorMessage = dtClean(response.error?.displayText)
            if response.ok != true || response.error != nil {
                let message = errorMessage ?? "服务端未确认提示返回"
                hintError = "获取提示失败：\(message)。请重试。"
                return
            }

            if let hint = dtClean(response.hint) {
                hintsUsed = response.hintsUsed
                displayedHints.append(hint)
                hintQuestionID = questionID
            } else {
                hintError = "服务端未返回提示"
            }
        } catch {
            guard seq == hintRequestSeq else { return }
            if dtIsCancellation(error) {
                hintError = "获取提示已取消，请重试。"
                return
            }
            hintError = "获取提示失败：\(dtAPIMessage(error))。请重试。"
        }
    }

    func skip(courseID: String) async {
        if isSkipping { return }
        if case .submitting = phase { return }
        if case .generating = phase { return }

        let cid = courseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            skipNotice = "跳过失败：课程标识缺失，请检查课程后重试。"
            return
        }

        guard masteryCourseID == cid else {
            skipNotice = "课程已切换，请重新加载当前题目。"
            return
        }

        guard let question = pending,
              let questionID = dtClean(question.questionID) else {
            skipNotice = "跳过失败：题目缺少标识，请重新加载后重试。"
            return
        }

        guard let client = api else {
            skipNotice = "跳过失败：服务配置不可用，请检查后重试。"
            return
        }

        isSkipping = true
        skipNotice = nil
        let seq = nextSequence()
        defer {
            isSkipping = false
        }

        do {
            let result: (data: DTSkipResponse, meta: SuperAppMeta?) = try await client.post(
                SuperAppEndpoint.dtSkip,
                body: [
                    "course_id": cid,
                    "question_id": questionID
                ]
            )
            guard seq == requestSeq else { return }
            if Task.isCancelled {
                skipNotice = "跳过已取消，请重试。"
                return
            }

            let response = result.data
            let errorMessage = dtClean(response.error?.displayText)
            if response.ok != true || response.error != nil {
                let message = errorMessage ?? "服务端未确认跳过"
                skipNotice = "跳过失败：\(message)。请重试。"
                return
            }
            if response.skipped != true {
                skipNotice = "跳过失败：服务端未确认跳过，请重试。"
                return
            }

            clearHintState()
            pending = nil
            attemptToken += 1
            await load(courseID: cid)
            guard masteryCourseID == cid else { return }

            if case let .failed(message, _) = phase {
                skipNotice = "已跳过，但刷新当前题目失败：\(message)。请重新加载。"
            } else if let newPending = pending {
                let newID = dtClean(newPending.questionID)
                if newID == nil || dtClean(newPending.prompt) == nil || (newPending.isChoice && newPending.options.isEmpty) {
                    skipNotice = "已跳过，但新题目内容不完整，请换一题或重新加载。"
                } else if newID == questionID {
                    skipNotice = "已跳过，但服务端仍返回同一道题。"
                } else {
                    skipNotice = "已跳过，已换一题。"
                }
            } else if case .empty = phase {
                let hint = dtClean(emptyHint)
                if hint == nil || hint == "暂无待答题目" {
                    skipNotice = "已跳过，暂无下一题。"
                } else {
                    skipNotice = "已跳过：\(hint ?? "")"
                }
            }
        } catch {
            guard seq == requestSeq else { return }
            if dtIsCancellation(error) {
                skipNotice = "跳过已取消，请重试。"
                return
            }
            skipNotice = "跳过失败：\(dtAPIMessage(error))。请重试。"
        }
    }

    func retry(courseID: String) async {
        guard case let .failed(_, action) = phase else { return }
        switch action {
        case .load:
            await load(courseID: courseID)
        case .submit:
            if let answer = pendingAnswer {
                await submit(courseID: courseID, answer: answer)
            } else {
                await load(courseID: courseID)
            }
        case .nextQuestion:
            await nextQuestion(courseID: courseID)
        }
    }
}

// MARK: - View

struct DTPendingQuestionCard: View {
    let courseID: String
    let courseTitle: String?

    @StateObject private var store = DTPendingStore()
    @SceneStorage("perf3.dtStudy.selectedOptionIndex") private var selectedOptionIndex: Int?
    @SceneStorage("perf3.dtStudy.textAnswer") private var textAnswer: String = ""
    @SceneStorage("perf3.dtStudy.draftQuestionID") private var draftQuestionID: String = ""
    @State private var showSkipConfirmation = false
    @State private var retainedGrade: DTAnswerResponse?

    init(courseID: String, courseTitle: String? = nil) {
        self.courseID = courseID
        self.courseTitle = courseTitle
    }

    private var trimmedCourseID: String {
        courseID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(
                    title: "当前题目",
                    symbol: "questionmark.bubble"
                )
                if let title = dtDisplayCourseTitle(courseTitle) {
                    Text(title)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if trimmedCourseID.isEmpty {
                    emptyCourseView
                } else {
                    content
                }
            }
        }
        .task(id: courseID) {
            showSkipConfirmation = false
            retainedGrade = nil
            guard !trimmedCourseID.isEmpty else { return }
            await store.load(courseID: trimmedCourseID)
        }
        .onChange(of: store.attemptToken) { _, _ in
            let hadRetainedGrade = retainedGrade != nil
            retainedGrade = nil
            let qid = dtClean(store.pending?.questionID) ?? ""
            let draftKey = qid.isEmpty ? "" : "\(trimmedCourseID)|\(qid)"
            if draftQuestionID != draftKey || hadRetainedGrade {
                selectedOptionIndex = nil
                textAnswer = ""
            }
            draftQuestionID = draftKey
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            if let notice = dtClean(store.skipNotice) {
                skipNoticeView(notice)
            }

            switch store.phase {
            case .loading:
                loadingView
            case .ready:
                readyView
            case .empty:
                emptyView
            case .submitting:
                submittingView
            case .graded(let response):
                gradedView(response)
            case .generating:
                generatingView
            case .failed(let message, let action):
                failedContent(message: message, action: action)
            }
        }
    }

    @ViewBuilder
    private var readyView: some View {
        if let pending = store.pending {
            if dtClean(pending.questionID) != nil, dtClean(pending.prompt) != nil, !pending.isChoice || !pending.options.isEmpty {
                questionView(pending, submitting: false)
            } else {
                ATEmptyState(
                    symbol: "exclamationmark.triangle",
                    message: "这道题缺少有效标识或题干内容，暂时无法提交或跳过",
                    actionTitle: "换一题",
                    action: {
                        selectedOptionIndex = nil
                        textAnswer = ""
                        draftQuestionID = ""
                        Task { await store.nextQuestion(courseID: trimmedCourseID) }
                    }
                )
            }
        } else {
            loadingView
        }
    }

    @ViewBuilder
    private var submittingView: some View {
        if let pending = store.pending {
            questionView(pending, submitting: true)
        } else {
            loadingView
        }
    }

    private var emptyCourseView: some View {
        ATEmptyState(symbol: "book.closed", message: "请先选择课程", actionTitle: nil, action: nil)
    }

    private func skipNoticeView(_ notice: String, forceProblem: Bool = false) -> some View {
        let problemKeywords = [
            "失败", "无法", "缺少", "取消", "未更换", "仍返回", "已切换",
            "未确认", "未计入", "未返回", "异常", "错误", "无效", "不完整",
            "不存在", "未提供"
        ]
        let isProblem = forceProblem || problemKeywords.contains { notice.contains($0) }
        let color = isProblem ? Palette.warn : Palette.accent

        return HStack(alignment: .top, spacing: Space.xs) {
            Image(systemName: isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(notice)
                .font(Typo.auxText)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(color.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .stroke(color.opacity(0.30), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private var loadingView: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                .fill(Palette.fieldBackground)
                .frame(height: 18)
            RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                .fill(Palette.fieldBackground)
                .frame(height: 18)
                .padding(.trailing, Space.xl)
            RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
                .fill(Palette.fieldBackground)
                .frame(height: 18)
                .padding(.trailing, Space.xxl)
            VStack(spacing: Space.xs) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Palette.fieldBackground)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
            }
            .padding(.top, Space.xs)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("当前题目加载中")
    }

    private var generatingView: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ATLoadingRow(text: "正在出题…")
            if let retained = retainedGrade, store.submittedAnswer != nil {
                Text("上次作答结果")
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                gradedView(retained)
            }
        }
    }

    private var emptyView: some View {
        let hint = dtClean(store.emptyHint)
        let isDefaultEmpty = hint == nil || hint == "暂无待答题目"
        return ATEmptyState(
            symbol: "questionmark.bubble",
            message: isDefaultEmpty ? "当前没有待答题目" : (hint ?? "当前没有待答题目"),
            actionTitle: "让 DeepTutor 出一道题",
            action: {
                selectedOptionIndex = nil
                textAnswer = ""
                draftQuestionID = ""
                Task { await store.nextQuestion(courseID: trimmedCourseID) }
            }
        )
    }

    @ViewBuilder
    private func failedContent(message: String, action: DTPendingStore.RetryAction) -> some View {
        switch action {
        case .submit:
            if let pending = store.pending {
                skipNoticeView(message, forceProblem: true)
                questionView(pending, submitting: false)
            } else {
                failedView(message: message, action: action)
            }
        case .load:
            failedView(message: message, action: action)
        case .nextQuestion:
            if let retained = retainedGrade, store.submittedAnswer != nil {
                VStack(alignment: .leading, spacing: Space.sm) {
                    skipNoticeView("\(message)下面保留上次作答结果，可点“下一题”重试。", forceProblem: true)
                    gradedView(retained)
                }
            } else {
                failedView(message: message, action: action)
            }
        }
    }

    private func failedView(message: String, action: DTPendingStore.RetryAction) -> some View {
        ATEmptyState(
            symbol: "exclamationmark.triangle.fill",
            message: message,
            actionTitle: retryTitle(for: action),
            action: {
                Task { await store.retry(courseID: trimmedCourseID) }
            }
        )
    }

    private func questionView(_ pending: DTPendingQuestion, submitting: Bool) -> some View {
        let trimmedText = textAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        let choiceSelected = selectedOptionIndex.map { pending.options.indices.contains($0) } ?? false
        let canSubmit = !submitting && !store.isSkipping && (pending.isChoice ? choiceSelected : !trimmedText.isEmpty)
        let displayDifficulty = pending.displayDifficulty
        let displayKnowledgePoint = pending.displayKnowledgePoint

        return VStack(alignment: .leading, spacing: Space.md) {
            Text(pending.displayPrompt)
                .font(Typo.ui(17, .semibold))
                .lineSpacing(3)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: Space.xs) {
                if let difficulty = displayDifficulty {
                    HStack(spacing: Space.xs) {
                        Circle()
                            .fill(Palette.warn)
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                        Text("难度 · \(difficulty)")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                }
                if let knowledgePoint = displayKnowledgePoint {
                    Text(knowledgePoint)
                        .font(Typo.ui(14, .regular))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if pending.isChoice {
                VStack(spacing: Space.xs) {
                    ForEach(pending.options.indices, id: \.self) { index in
                        optionRow(
                            option: pending.options[index],
                            index: index,
                            submitting: submitting
                        )
                    }
                }
            } else {
                answerEditor(submitting: submitting)
            }

            hintSection(submitting: submitting)

            if !canSubmit && !submitting && !store.isSkipping {
                Text(pending.isChoice ? "请先选择一个选项" : "请先填写答案")
                    .font(Typo.ui(13, .regular))
                    .foregroundStyle(Palette.dim)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Button {
                submitAnswer(pending)
            } label: {
                HStack(spacing: Space.xs) {
                    if submitting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.white)
                    }
                    Text(submitting ? "提交中…" : "提交答案")
                        .font(Typo.ui(16, .semibold))
                }
                .foregroundStyle((canSubmit || submitting) ? Color.white : Palette.dim)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill((canSubmit || submitting) ? Palette.accent : Palette.fieldBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .stroke((canSubmit || submitting) ? Palette.accent : Palette.stroke, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit || submitting)
            .accessibilityLabel(submitting ? "正在提交答案" : "提交答案")
            .accessibilityHint((submitting || store.isSkipping) ? "请稍候" : (canSubmit ? "提交当前题目的作答" : "完成作答后才能提交"))

            HStack(spacing: Space.sm) {
                Button {
                    Task { await store.requestHint(courseID: trimmedCourseID) }
                } label: {
                    HStack(spacing: Space.xs) {
                        if store.isHintLoading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Palette.dim)
                        } else {
                            Image(systemName: "lightbulb")
                                .font(Typo.ui(14, .medium))
                        }
                        Text(store.isHintLoading ? "提示加载中…" : "提示")
                            .font(Typo.ui(15, .medium))
                    }
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, Space.md)
                    .frame(minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .fill(Palette.fieldBackground)
                    )
                }
                .buttonStyle(.plain)
                .disabled(submitting || store.isSkipping || store.isHintLoading)

                Spacer(minLength: 0)

                Button {
                    showSkipConfirmation = true
                } label: {
                    HStack(spacing: Space.xxs) {
                        if store.isSkipping {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(store.isSkipping ? "跳过中…" : "跳过")
                            .font(Typo.ui(15, .regular))
                    }
                    .foregroundStyle(Palette.dim)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(submitting || store.isHintLoading || store.isSkipping)
            }
        }
        .confirmationDialog(
            "跳过当前题目？",
            isPresented: $showSkipConfirmation,
            titleVisibility: .visible
        ) {
            Button("确认跳过") {
                Task { await store.skip(courseID: trimmedCourseID) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("跳过后本题不再作答，将刷新下一题。")
        }
    }

    @ViewBuilder
    private func hintSection(submitting: Bool) -> some View {
        let hintError = dtClean(store.hintError)
        if !store.displayedHints.isEmpty || store.isHintLoading || hintError != nil || store.hintsUsed != nil {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let used = store.hintsUsed {
                    Text("已用提示 \(used) 次")
                        .font(Typo.mono(12, .medium))
                        .foregroundStyle(Palette.accent)
                } else if !store.displayedHints.isEmpty {
                    Text("已展示 \(store.displayedHints.count) 条提示")
                        .font(Typo.mono(12, .regular))
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !store.displayedHints.isEmpty {
                    LazyVStack(alignment: .leading, spacing: Space.xs) {
                        ForEach(store.displayedHints.indices, id: \.self) { index in
                            HStack(alignment: .top, spacing: Space.sm) {
                                Image(systemName: "lightbulb.fill")
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.warn)
                                    .padding(.top, Space.xxs)
                                    .accessibilityHidden(true)
                                Text("提示 \(index + 1)：\(store.displayedHints[index])")
                                    .font(Typo.bodyText)
                                    .foregroundStyle(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(Space.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .fill(Palette.warn.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .stroke(Palette.warn.opacity(0.25), lineWidth: 1)
                    )
                }

                if store.isHintLoading {
                    ATLoadingRow(text: "提示加载中…")
                }

                if let error = hintError {
                    HStack(alignment: .top, spacing: Space.sm) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.warn)
                            .accessibilityHidden(true)
                        Text(error)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }

                    Button {
                        Task { await store.requestHint(courseID: trimmedCourseID) }
                    } label: {
                        HStack(spacing: Space.xs) {
                            Image(systemName: "arrow.clockwise")
                                .font(Typo.ui(13, .semibold))
                            Text("重试提示")
                                .font(Typo.ui(13, .semibold))
                        }
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(submitting || store.isHintLoading || store.isSkipping)
                }
            }
        }
    }

    private func optionRow(option: DTPendingOption, index: Int, submitting: Bool) -> some View {
        let isSelected = selectedOptionIndex == index

        return Button {
            if !submitting {
                selectedOptionIndex = index
            }
        } label: {
            HStack(alignment: .top, spacing: Space.sm) {
                Text(option.label)
                    .font(Typo.ui(14, .semibold))
                    .foregroundStyle(isSelected ? Color.white : Palette.dim)
                    .frame(minWidth: 28, minHeight: 28)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(isSelected ? Palette.accent : Palette.stroke.opacity(0.22))
                    )

                Text(option.body)
                    .font(Typo.ui(16, isSelected ? .semibold : .regular))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.xxs)

                Spacer(minLength: 0)

                ZStack {
                    Circle()
                        .stroke(isSelected ? Palette.accent : Palette.dim.opacity(0.65), lineWidth: 1.5)
                    if isSelected {
                        Circle()
                            .fill(Palette.accent)
                            .padding(4)
                    }
                }
                .frame(width: 20, height: 20)
                .padding(.top, Space.xxs)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, Space.sm)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(isSelected ? Palette.accent.opacity(0.14) : Palette.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .stroke(isSelected ? Palette.accent : Palette.stroke, lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(submitting)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("选项 \(option.label)：\(option.body)")
        .accessibilityValue(isSelected ? "已选择" : "未选择")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func answerEditor(submitting: Bool) -> some View {
        LuxuryTextEditor("写下你的答案…", text: $textAnswer, minHeight: 96)
            .disabled(submitting)
            .accessibilityLabel("答案输入框")
    }

    private func submitAnswer(_ pending: DTPendingQuestion) {
        guard !trimmedCourseID.isEmpty else { return }

        let answer: String
        if pending.isChoice {
            guard let index = selectedOptionIndex,
                  pending.options.indices.contains(index) else { return }
            let option = pending.options[index]
            let label = option.label.trimmingCharacters(in: .whitespacesAndNewlines)
            answer = label.isEmpty ? option.body.trimmingCharacters(in: .whitespacesAndNewlines) : label
        } else {
            answer = textAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task { await store.submit(courseID: trimmedCourseID, answer: answer) }
    }

    private var isGeneratingNext: Bool {
        if case .generating = store.phase { return true }
        return false
    }

    private func gradedView(_ response: DTAnswerResponse) -> some View {
        let state = gradeState(response)
        let masteryAfter = response.masteryFraction

        return VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .top, spacing: Space.sm) {
                Image(systemName: state.symbol)
                    .font(Typo.ui(20, .semibold))
                    .foregroundStyle(state.color)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(state.title)
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)

                    if let detail = state.detail {
                        Text(detail)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)
            }

            if let answer = gradedAnswerText() {
                Text("你的答案：\(answer)")
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let pending = store.pending, pending.isChoice, !pending.options.isEmpty {
                VStack(spacing: Space.xs) {
                    ForEach(pending.options.indices, id: \.self) { index in
                        gradedOptionRow(option: pending.options[index], response: response)
                    }
                }
            }

            if let feedback = dtClean(response.feedback) {
                Text(feedback)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let correctAnswer = dtClean(response.correctAnswer) {
                Text("正确答案：\(correctAnswer)")
                    .font(Typo.ui(15, .semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let explanation = dtClean(response.explanation) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("解析")
                        .font(Typo.ui(14, .semibold))
                        .foregroundStyle(Palette.text)
                    Text(explanation)
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Space.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(Palette.fieldBackground)
                )
            }

            if let mastery = masteryLine(before: store.masteryBefore, after: masteryAfter) {
                Text(mastery)
                    .font(Typo.mono(14, .medium))
                    .foregroundStyle(Palette.accent)
            }

            if let fraction = masteryAfter {
                MeterBar(fraction: fraction, color: Palette.accent, height: 8, showTicks: false)
            }

            primaryButton(title: "下一题", symbol: "arrow.right", disabled: isGeneratingNext) {
                selectedOptionIndex = nil
                textAnswer = ""
                draftQuestionID = ""
                Task { await store.nextQuestion(courseID: trimmedCourseID) }
            }
        }
        .onAppear { retainedGrade = response }
    }

    private func gradedOptionRow(option: DTPendingOption, response: DTAnswerResponse) -> some View {
        let label = option.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let submitted = dtClean(store.submittedAnswer)
        let correct = dtClean(response.correctAnswer)
        let isSelected: Bool = submitted.map { (value: String) -> Bool in
            !value.isEmpty && (value.caseInsensitiveCompare(label) == .orderedSame || value == option.body)
        } ?? false
        let matchesCorrect: Bool = correct.map { (value: String) -> Bool in
            !value.isEmpty && (value.caseInsensitiveCompare(label) == .orderedSame || value == option.body)
        } ?? false
        let hasMatchedCorrect: Bool = {
            guard let correct = correct, !correct.isEmpty, let pending = store.pending else { return false }
            return pending.options.contains { (candidate: DTPendingOption) -> Bool in
                correct.caseInsensitiveCompare(candidate.label) == .orderedSame || correct == candidate.body
            }
        }()
        let isCorrectOption = matchesCorrect || (isSelected && response.isCorrect == true && !hasMatchedCorrect)
        let isGraded = response.graded == true && response.isCorrect != nil
        let stateDescription: String
        if !isGraded {
            stateDescription = isSelected ? "已选择" : ""
        } else if isCorrectOption {
            stateDescription = isSelected ? "你的选择，回答正确" : "正确选项"
        } else if isSelected {
            stateDescription = "你的选择，回答错误"
        } else {
            stateDescription = ""
        }
        let highlight: Color? = isGraded ? (isCorrectOption ? Palette.ok : (isSelected ? Palette.danger : nil)) : (isSelected ? Palette.accent : nil)

        return HStack(alignment: .top, spacing: Space.sm) {
            Text(option.label)
                .font(Typo.ui(14, .semibold))
                .foregroundStyle(Palette.dim)
                .frame(minWidth: 28, minHeight: 28)
            Text(option.body)
                .font(Typo.ui(16, .regular))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if isGraded, let highlight {
                Image(systemName: isCorrectOption ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(highlight)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, Space.sm)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .fill(highlight?.opacity(0.10) ?? Palette.fieldBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .stroke(highlight ?? Palette.stroke, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("选项 \(option.label)：\(option.body)")
        .accessibilityValue(stateDescription)
    }

    private func gradeState(_ response: DTAnswerResponse) -> (title: String, symbol: String, color: Color, detail: String?) {
        if response.graded == false {
            return (
                "已提交，未计分",
                "minus.circle",
                Palette.dim,
                "本题按规则不计分，不计入答对或答错。"
            )
        }

        if response.graded == nil {
            return (
                "已提交，计分结果未返回",
                "minus.circle",
                Palette.dim,
                "服务端未返回可确认的计分结果，暂无法判断答对或答错。"
            )
        }

        if response.isCorrect == nil {
            return (
                "已提交，计分结果未返回",
                "minus.circle",
                Palette.dim,
                "服务端未返回可确认的计分结果，暂无法判断答对或答错。"
            )
        }

        if response.isCorrect == true {
            return ("回答正确", "checkmark.circle.fill", Palette.ok, nil)
        }

        return ("回答错误", "xmark.circle.fill", Palette.danger, nil)
    }

    private func gradedAnswerText() -> String? {
        guard let answer = dtClean(store.submittedAnswer) else { return nil }
        guard let pending = store.pending, pending.isChoice else { return answer }
        guard let option = pending.options.first(where: { option in option.label == answer || option.body == answer }) else { return answer }
        return "\(option.label) · \(option.body)"
    }

    private func masteryLine(before: Double?, after: Double?) -> String? {
        let beforeText = before.map { DTFormat.percent($0) }
        let afterText = after.map { DTFormat.percent($0) }

        switch (beforeText, afterText) {
        case let (before?, after?):
            return "掌握度 \(before) → \(after)"
        case let (nil, after?):
            return "掌握度 \(after)"
        default:
            return nil
        }
    }

    private func retryTitle(for action: DTPendingStore.RetryAction) -> String {
        switch action {
        case .load:
            return "重试加载"
        case .submit:
            return "重试提交"
        case .nextQuestion:
            return "重试加载"
        }
    }

    private func primaryButton(
        title: String,
        symbol: String? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(Typo.ui(16, .semibold))
            }
            .foregroundStyle(disabled ? Palette.dim : Color.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(disabled ? Palette.fieldBackground : Palette.accent)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func secondaryActionButton(
        title: String,
        symbol: String,
        loading: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if loading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Palette.dim)
                } else {
                    Image(systemName: symbol)
                        .font(.footnote.weight(.semibold))
                }
                Text(loading ? "\(title)中…" : title)
                    .font(Typo.ui(15, .semibold))
            }
            .foregroundStyle(disabled || loading ? Palette.dim : Palette.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .fill(Palette.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled || loading)
        .accessibilityLabel(loading ? "\(title)处理中" : title)
    }
}

