import SwiftUI
import Foundation
import Combine

private extension Typo {
    static func ui(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Typo.ui(size, weight)
    }

    static func mono(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Typo.mono(size, weight)
    }
}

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
            return Double(numberString).map { min(max($0 / 100.0, 0), 1) }
        }
        return Double(trimmed)
    }
    return value.doubleValue
}

private func dtNormalizeMastery(_ raw: Double?) -> Double? {
    guard let raw, raw.isFinite else { return nil }
    let fraction = raw > 1 ? raw / 100.0 : raw
    return min(max(fraction, 0), 1)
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
        let label = dtClean(rawLabel) ?? fallbackLabel
        let body = dtClean(rawBody) ?? label
        return DTPendingOption(label: label, body: body)
    case .string(let string):
        let body = dtClean(string) ?? fallbackLabel
        return DTPendingOption(label: fallbackLabel, body: body)
    case .number(let number):
        return DTPendingOption(label: fallbackLabel, body: String(number))
    case .bool(let bool):
        return DTPendingOption(label: fallbackLabel, body: bool ? "true" : "false")
    default:
        return DTPendingOption(label: fallbackLabel, body: "")
    }
}

private func dtAPIMessage(_ error: Error) -> String {
    if let apiError = error as? SuperAppAPIError {
        return apiError.message
    }
    let text = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? "网络异常" : text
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

        questionID = try dtClean((container.decodeIfPresent(DTJSONValue.self, forKey: .questionID))?.stringValue)
            ?? dtClean((container.decodeIfPresent(DTJSONValue.self, forKey: .id))?.stringValue)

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
        knowledgePointName = resolvedKnowledgePointName

        moduleID = dtClean((try container.decodeIfPresent(DTJSONValue.self, forKey: .moduleID))?.stringValue)

        prompt = try dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .prompt)))
            ?? dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .question)))
            ?? dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .text)))
            ?? dtClean(dtText(container.decodeIfPresent(DTJSONValue.self, forKey: .stem)))

        questionType = try dtClean((container.decodeIfPresent(DTJSONValue.self, forKey: .questionType))?.stringValue)
            ?? dtClean((container.decodeIfPresent(DTJSONValue.self, forKey: .type))?.stringValue)

        if let optionsValue = try container.decodeIfPresent(DTJSONValue.self, forKey: .options),
           case .array(let array) = optionsValue {
            options = array.enumerated().map { dtOption(from: $0.element, index: $0.offset) }
        } else {
            options = []
        }

        difficulty = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .difficulty)))
        status = dtClean((try container.decodeIfPresent(DTJSONValue.self, forKey: .status))?.stringValue)
        createdAt = dtClean(dtScalarText(try container.decodeIfPresent(DTJSONValue.self, forKey: .createdAt)))
    }

    var isChoice: Bool {
        guard !options.isEmpty else { return false }
        let type = questionType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if type.isEmpty { return true }
        return type.contains("choice")
    }

    var displayPrompt: String {
        dtClean(prompt) ?? "题目内容缺失，请尝试下一题"
    }

    var displayKnowledgePoint: String? {
        if let name = dtClean(knowledgePointName) {
            return name
        }
        guard let id = dtClean(knowledgePointID), !id.hasPrefix("topic_") else {
            return nil
        }
        return id
    }

    var displayDifficulty: String? {
        guard let rawDifficulty = dtClean(difficulty) else { return nil }
        switch rawDifficulty.lowercased() {
        case "easy": return "简单"
        case "medium": return "中等"
        case "hard": return "困难"
        default: return rawDifficulty
        }
    }
}

struct DTPendingResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let pending: DTPendingQuestion?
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
        error = try? container.decode(SuperAppErrorPayload.self, forKey: .error)
        pending = try? container.decode(DTPendingQuestion.self, forKey: .pending)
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
        error = try? container.decode(SuperAppErrorPayload.self, forKey: .error)
        hint = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .hint)))
        hintsUsed = (try container.decodeIfPresent(DTJSONValue.self, forKey: .hintsUsed))?.countValue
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
        error = try? container.decode(SuperAppErrorPayload.self, forKey: .error)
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
        error = try? container.decode(SuperAppErrorPayload.self, forKey: .error)
        graded = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .graded))
        isCorrect = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .isCorrect))
        result = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .result)))
        feedback = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .feedback)))
        correctAnswer = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .correctAnswer)))
        explanation = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .explanation)))
        masteryLevel = dtMasteryRaw(try container.decodeIfPresent(DTJSONValue.self, forKey: .masteryLevel))
        revision = (try container.decodeIfPresent(DTJSONValue.self, forKey: .revision))?.countValue
    }
}

struct DTNextQuestionResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let pending: DTPendingQuestion?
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
        error = try? container.decode(SuperAppErrorPayload.self, forKey: .error)
        pending = try? container.decode(DTPendingQuestion.self, forKey: .pending)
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
        intervalDays = (try container.decodeIfPresent(DTJSONValue.self, forKey: .intervalDays))?.doubleValue
        streak = (try container.decodeIfPresent(DTJSONValue.self, forKey: .streak))?.countValue
        lapses = (try container.decodeIfPresent(DTJSONValue.self, forKey: .lapses))?.countValue
        reviewCount = (try container.decodeIfPresent(DTJSONValue.self, forKey: .reviewCount))?.countValue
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
        error = try? container.decode(SuperAppErrorPayload.self, forKey: .error)
        isCorrect = dtBool(try container.decodeIfPresent(DTJSONValue.self, forKey: .isCorrect))
        result = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .result)))
        correctAnswer = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .correctAnswer)))
        explanation = dtClean(dtText(try container.decodeIfPresent(DTJSONValue.self, forKey: .explanation)))
        practice = try? container.decode(DTPracticeState.self, forKey: .practice)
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

    private let api: SuperAppAPI? = SuperAppAPI(config: AppStore.shared.config)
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
            phase = .failed("课程标识缺失，无法加载当前题目。请检查课程后重试。", .load)
            return
        }

        if masteryCourseID != cid {
            masteryCourseID = cid
            lastKnownMastery = nil
        }

        phase = .loading
        skipNotice = nil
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
            if response.ok == false || (response.ok == nil && response.error != nil) {
                let message = response.error?.displayText ?? "服务端未返回可用题目"
                phase = .failed("当前题目加载失败：\(message)。请重试。", .load)
                return
            }

            masteryBefore = response.masteryFraction ?? lastKnownMastery
            lastKnownMastery = masteryBefore ?? lastKnownMastery

            if let question = response.pending {
                pending = question
                attemptToken += 1
                phase = .ready
            } else {
                pending = nil
                emptyHint = "暂无待答题目"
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

        let cid = courseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            phase = .failed("课程标识缺失，无法提交答案。请检查课程后重试。", .submit)
            return
        }
        guard masteryCourseID == cid else {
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
            if response.ok == false || (response.ok == nil && response.error != nil) {
                let message = response.error?.displayText ?? "服务端未确认提交"
                phase = .failed("答案提交失败：\(message)。本次作答未计入，请重试。", .submit)
                return
            }

            submittedAnswer = trimmedAnswer
            lastKnownMastery = response.masteryFraction ?? lastKnownMastery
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

        let cid = courseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty else {
            phase = .failed("课程标识缺失，无法出题。请检查课程后重试。", .nextQuestion)
            return
        }
        guard masteryCourseID == cid else {
            phase = .failed("课程已切换，请重新加载当前题目。", .load)
            return
        }

        let seq = nextSequence()
        phase = .generating
        skipNotice = nil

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
            if response.ok == false || (response.ok == nil && response.error != nil) {
                let message = response.error?.displayText ?? "服务端未返回新题"
                phase = .failed("出题失败：\(message)。请重试。", .nextQuestion)
                return
            }

            submittedAnswer = nil
            pendingAnswer = nil
            activeSubmissionKey = nil
            activeRequestID = nil
            clearHintState()

            if let question = response.pending {
                pending = question
                masteryBefore = response.masteryFraction ?? lastKnownMastery
                lastKnownMastery = masteryBefore ?? lastKnownMastery
                attemptToken += 1
                phase = .ready
            } else {
                pending = nil
                masteryBefore = response.masteryFraction ?? lastKnownMastery ?? masteryBefore
                lastKnownMastery = masteryBefore ?? lastKnownMastery
                emptyHint = "暂时没有新题"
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
            if response.ok == false || (response.ok == nil && response.error != nil) {
                let message = response.error?.displayText ?? "服务端未返回提示"
                hintError = "获取提示失败：\(message)。请重试。"
                return
            }

            if let hint = dtClean(response.hint) {
                if let used = response.hintsUsed {
                    hintsUsed = used
                }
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
        let seq = requestSeq
        defer {
            if seq == requestSeq {
                isSkipping = false
            }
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
            if response.ok == false || (response.ok == nil && response.error != nil) {
                let message = response.error?.displayText ?? "服务端未确认跳过"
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
                if newID == questionID {
                    skipNotice = "已跳过，但服务端仍返回同一道题。"
                } else {
                    skipNotice = "已跳过，已换一题。"
                }
            } else {
                skipNotice = "已跳过，暂无下一题。"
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

    init(courseID: String, courseTitle: String? = nil) {
        self.courseID = courseID
        self.courseTitle = courseTitle
    }

    private var trimmedCourseID: String {
        courseID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                title: "当前题目",
                trailing: dtClean(courseTitle),
                trailingColor: Palette.dim,
                symbol: "questionmark.bubble"
            )

            if trimmedCourseID.isEmpty {
                emptyCourseView
            } else {
                content
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Palette.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Palette.stroke, lineWidth: 1)
        )
        .task(id: courseID) {
            showSkipConfirmation = false
            guard !trimmedCourseID.isEmpty else { return }
            await store.load(courseID: trimmedCourseID)
        }
        .onChange(of: store.attemptToken) { _, _ in
            let qid = dtClean(store.pending?.questionID)
            if let qid {
                if draftQuestionID != qid {
                    selectedOptionIndex = nil
                    textAnswer = ""
                    draftQuestionID = qid
                }
            } else {
                selectedOptionIndex = nil
                textAnswer = ""
            }
        }
        .onChange(of: dtClean(store.pending?.questionID)) { _, newID in
            guard let newID else { return }
            if draftQuestionID != newID {
                selectedOptionIndex = nil
                textAnswer = ""
            }
            draftQuestionID = newID
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                failedView(message: message, action: action)
            }
        }
    }

    @ViewBuilder
    private var readyView: some View {
        if let pending = store.pending {
            questionView(pending, submitting: false)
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
        Text("缺少课程信息，无法加载题目")
            .font(Typo.ui(size: 15, weight: .regular))
            .foregroundStyle(Palette.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func skipNoticeView(_ notice: String) -> some View {
        let isProblem = notice.contains("失败") || notice.contains("无法") || notice.contains("缺少") || notice.contains("取消") || notice.contains("未更换")
        let color = isProblem ? Palette.amber : Palette.cyan

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
            Text(notice)
                .font(Typo.ui(size: 13, weight: .regular))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(color.opacity(0.30), lineWidth: 1)
        )
    }

    private var loadingView: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(Palette.cyan)
            Text("当前题目加载中…")
                .font(Typo.ui(size: 15, weight: .regular))
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var generatingView: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(Palette.cyan)
            Text("正在出题…")
                .font(Typo.ui(size: 15, weight: .regular))
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var emptyView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.emptyHint)
                .font(Typo.ui(size: 15, weight: .regular))
                .foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)

            primaryButton(title: "让 DeepTutor 出一道题", symbol: "sparkles") {
                Task { await store.nextQuestion(courseID: trimmedCourseID) }
            }
        }
    }

    private func failedView(message: String, action: DTPendingStore.RetryAction) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.amber)
                Text(message)
                    .font(Typo.ui(size: 15, weight: .regular))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            primaryButton(title: retryTitle(for: action), symbol: "arrow.clockwise") {
                Task { await store.retry(courseID: trimmedCourseID) }
            }
        }
    }

    private func questionView(_ pending: DTPendingQuestion, submitting: Bool) -> some View {
        let trimmedText = textAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        let choiceSelected = selectedOptionIndex.map { pending.options.indices.contains($0) } ?? false
        let canSubmit = !submitting && !store.isSkipping && (pending.isChoice ? choiceSelected : !trimmedText.isEmpty)
        let displayDifficulty = pending.displayDifficulty
        let displayKnowledgePoint = pending.displayKnowledgePoint

        return VStack(alignment: .leading, spacing: 12) {
            Text(pending.displayPrompt)
                .font(Typo.ui(size: 17, weight: .semibold))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)

            hintSection(submitting: submitting)

            if displayDifficulty != nil || displayKnowledgePoint != nil {
                HStack(spacing: 8) {
                    if let difficulty = displayDifficulty {
                        DTStudyPill(text: "难度 \(difficulty)", color: Palette.amber)
                    }
                    if let knowledgePoint = displayKnowledgePoint {
                        DTStudyPill(text: "知识点 \(knowledgePoint)", color: Palette.cyan)
                    }
                }
            }

            if pending.isChoice {
                VStack(spacing: 8) {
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

            Button {
                submitAnswer(pending)
            } label: {
                HStack(spacing: 8) {
                    if submitting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Palette.dim)
                    }
                    Text(submitting ? "提交中…" : "提交答案")
                        .font(Typo.ui(size: 16, weight: .semibold))
                }
                .foregroundStyle(canSubmit ? Palette.bg : Palette.dim)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(canSubmit ? Palette.cyan : Palette.stroke)
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit || submitting)

            HStack(spacing: 10) {
                secondaryActionButton(
                    title: "提示",
                    symbol: "lightbulb",
                    loading: store.isHintLoading,
                    disabled: submitting || store.isSkipping
                ) {
                    Task { await store.requestHint(courseID: trimmedCourseID) }
                }

                secondaryActionButton(
                    title: "跳过",
                    symbol: "forward.end",
                    loading: store.isSkipping,
                    disabled: submitting || store.isHintLoading
                ) {
                    showSkipConfirmation = true
                }
            }
        }
        .confirmationDialog(
            "跳过当前题目？",
            isPresented: $showSkipConfirmation,
            titleVisibility: .visible
        ) {
            Button("确认跳过", role: .destructive) {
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
            VStack(alignment: .leading, spacing: 8) {
                if let used = store.hintsUsed {
                    Text("已用提示 \(used) 次")
                        .font(Typo.ui(size: 12, weight: .medium))
                        .foregroundStyle(Palette.cyan)
                } else if !store.displayedHints.isEmpty {
                    Text("已展示 \(store.displayedHints.count) 条提示")
                        .font(Typo.ui(size: 12, weight: .regular))
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !store.displayedHints.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(store.displayedHints.indices, id: \.self) { index in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "lightbulb.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.amber)
                                    .padding(.top, 2)
                                Text("提示 \(index + 1)：\(store.displayedHints[index])")
                                    .font(Typo.ui(size: 14, weight: .regular))
                                    .foregroundStyle(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Palette.amber.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Palette.amber.opacity(0.25), lineWidth: 1)
                    )
                }

                if store.isHintLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Palette.cyan)
                        Text("提示加载中…")
                            .font(Typo.ui(size: 13, weight: .regular))
                            .foregroundStyle(Palette.dim)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                }

                if let error = hintError {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.amber)
                        Text(error)
                            .font(Typo.ui(size: 13, weight: .regular))
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }

                    Button {
                        Task { await store.requestHint(courseID: trimmedCourseID) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                            Text("重试提示")
                                .font(Typo.ui(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(Palette.cyan)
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
            HStack(alignment: .top, spacing: 10) {
                Text(option.label)
                    .font(Typo.mono(size: 14, weight: .semibold))
                    .foregroundStyle(isSelected ? Palette.cyan : Palette.dim)
                    .frame(minWidth: 24, alignment: .leading)

                Text(option.body)
                    .font(Typo.ui(size: 15, weight: .regular))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isSelected ? Palette.cyan.opacity(0.18) : Palette.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? Palette.cyan : Palette.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(submitting)
    }

    private func answerEditor(submitting: Bool) -> some View {
        LuxuryTextEditor("写下你的答案…", text: $textAnswer, minHeight: 96)
            .disabled(submitting)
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

    private func gradedView(_ response: DTAnswerResponse) -> some View {
        let state = gradeState(response)
        let masteryAfter = response.masteryFraction

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: state.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(state.color)

                VStack(alignment: .leading, spacing: 4) {
                    Text(state.title)
                        .font(Typo.ui(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.text)

                    if let detail = state.detail {
                        Text(detail)
                            .font(Typo.ui(size: 13, weight: .regular))
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)
            }

            if let answer = dtClean(store.submittedAnswer) {
                Text("你的答案：\(answer)")
                    .font(Typo.ui(size: 14, weight: .regular))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let result = dtClean(response.result) {
                Text("结果：\(result)")
                    .font(Typo.ui(size: 14, weight: .regular))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let feedback = dtClean(response.feedback) {
                Text(feedback)
                    .font(Typo.ui(size: 14, weight: .regular))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let correctAnswer = dtClean(response.correctAnswer) {
                Text("正确答案：\(correctAnswer)")
                    .font(Typo.ui(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let explanation = dtClean(response.explanation) {
                Text("解析：\(explanation)")
                    .font(Typo.ui(size: 14, weight: .regular))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            } else if response.graded == true {
                Text("还没有解析")
                    .font(Typo.ui(size: 14, weight: .regular))
                    .foregroundStyle(Palette.dim)
            }

            if let mastery = masteryLine(before: store.masteryBefore, after: masteryAfter) {
                Text(mastery)
                    .font(Typo.ui(size: 14, weight: .medium))
                    .foregroundStyle(Palette.cyan)
            }

            if let fraction = masteryAfter ?? store.masteryBefore {
                MeterBar(fraction: fraction, color: Palette.cyan, height: 8, showTicks: false)
            }

            primaryButton(title: "下一题", symbol: "arrow.right") {
                Task { await store.nextQuestion(courseID: trimmedCourseID) }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(state.color.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(state.color.opacity(0.35), lineWidth: 1)
        )
    }

    private func gradeState(_ response: DTAnswerResponse) -> (title: String, symbol: String, color: Color, detail: String?) {
        if response.graded == false || response.isCorrect == nil {
            return (
                "已提交，未计分",
                "minus.circle",
                Palette.dim,
                "本题未返回计分结果，不计入答对或答错。"
            )
        }

        if response.isCorrect == true {
            return ("答对了", "checkmark.circle.fill", Palette.green, nil)
        }

        return ("答错了", "xmark.circle.fill", Palette.red, nil)
    }

    private func masteryLine(before: Double?, after: Double?) -> String? {
        let beforeText = before.map { DTFormat.percent($0) }
        let afterText = after.map { DTFormat.percent($0) }

        switch (beforeText, afterText) {
        case let (before?, after?):
            return "掌握度 \(before) → \(after)"
        case let (before?, nil):
            return "掌握度 \(before)"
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
            return "重试出题"
        }
    }

    private func primaryButton(
        title: String,
        symbol: String? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(title)
                    .font(Typo.ui(size: 16, weight: .semibold))
            }
            .foregroundStyle(disabled ? Palette.dim : Palette.bg)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(disabled ? Palette.stroke : Palette.cyan)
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
            HStack(spacing: 6) {
                if loading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Palette.dim)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(loading ? "\(title)中…" : title)
                    .font(Typo.ui(size: 15, weight: .semibold))
            }
            .foregroundStyle(disabled || loading ? Palette.dim : Palette.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.panel.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled || loading)
    }
}

private struct DTStudyPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(Typo.ui(size: 12, weight: .medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(color.opacity(0.12))
            )
            .overlay(
                Capsule()
                    .stroke(color.opacity(0.35), lineWidth: 1)
            )
    }
}
