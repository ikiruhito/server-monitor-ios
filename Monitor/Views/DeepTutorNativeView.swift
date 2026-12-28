import SwiftUI

// MARK: - AllTime 步骤3b DeepTutor 原生手机适配页
//
// 禁止 WKWebView 套壳：按手机单手使用重新设计 —— 卡片流、横滑课程卡、
// 对话气泡流 + 底部输入（键盘避让）、题卡全屏翻面判对错。
// 后端 /learning/dt/* 契约字段可能微调，所有 Decodable 全可选 + 容错解码
// （id/计数/时间戳兼容数字与字符串，概览的 courses/sessions 兼容计数或数组）。
// 历史对话续聊：POST /learning/dt/chat 带上下文发送；续聊消息本地持久化并在 loadMessages 后合并显示。

extension SuperAppEndpoint {
    static let dtOverview = base + "/learning/dt/overview"
    static let dtCourse = base + "/learning/dt/course"
    static let dtCreateCourse = base + "/learning/dt/course/create"
    static let dtSessions = base + "/learning/dt/sessions"
    static let dtMessages = base + "/learning/dt/messages"
    static let dtQuestions = base + "/learning/dt/questions"
}

// MARK: - 容错解码基础件

/// 任意 JSON 值，用于吸收后端字段类型微调。
enum DTJSONValue: Decodable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([DTJSONValue])
    case object([String: DTJSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if (try? c.decodeNil()) == true {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([DTJSONValue].self) {
            self = .array(a)
        } else if let o = try? c.decode([String: DTJSONValue].self) {
            self = .object(o)
        } else {
            self = .null
        }
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .number(let n):
            return n == n.rounded() ? (Int(exactly: n).map(String.init) ?? String(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let n): return n.isFinite ? n : nil
        case .string(let s):
            guard let n = Double(s), n.isFinite else { return nil }
            return n
        default: return nil
        }
    }

    /// 计数语义：数字本身 / 数字字符串 / 数组长度 / {count|total|value|items}。
    var countValue: Int? {
        switch self {
        case .number(let n):
            guard n.isFinite, n >= 0 else { return nil }
            return Int(exactly: n)
        case .string(let s):
            guard let n = Int(s), n >= 0 else { return nil }
            return n
        case .array(let a): return a.count
        case .object(let o):
            for key in ["count", "total", "value", "items"] {
                if let v = o[key]?.countValue { return v }
            }
            return nil
        default: return nil
        }
    }
}

/// 兼容 String / Int 的 id。
struct DTFlexibleID: Decodable, Hashable {
    let value: String
    init(value: String) {
        self.value = value
    }
    init(from decoder: Decoder) throws {
        let v = try DTJSONValue(from: decoder)
        value = v.stringValue ?? ""
    }
}

/// 兼容数字 / 字符串 / 数组长度的计数。
struct DTFlexibleCount: Decodable {
    let value: Int?
    init(from decoder: Decoder) throws {
        value = try DTJSONValue(from: decoder).countValue
    }
}

/// 兼容数字 / 字符串的浮点（掌握度、时间戳）。
struct DTFlexibleDouble: Decodable {
    let value: Double?
    init(from decoder: Decoder) throws {
        value = try DTJSONValue(from: decoder).doubleValue
    }
}

/// 兼容字符串 / 数字 / 布尔的文本（难度、结果、时间戳文本）。
struct DTFlexibleText: Decodable {
    let value: String?
    init(value: String) {
        self.value = value
    }
    init(from decoder: Decoder) throws {
        value = try DTJSONValue(from: decoder).stringValue
    }
}

// MARK: - 接口模型（全可选容错）

struct DTCourseSummary: Decodable {
    let id: DTFlexibleID?
    let title: DTFlexibleText?
    let name: DTFlexibleText?
    let description: DTFlexibleText?
    let status: DTFlexibleText?
    let currentStage: DTFlexibleText?
    let interactions: DTFlexibleCount?
    let updatedAt: DTFlexibleText?

    var stableID: String { if let v = id?.value, !v.isEmpty { return v }; return displayTitle }
    var displayTitle: String {
        if let t = title?.value?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let n = name?.value?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return "未命名课程"
    }

    enum CodingKeys: String, CodingKey {
        case id, title, name, description, status, interactions
        case currentStage = "current_stage"
        case updatedAt = "updated_at"
    }
}

struct DTCoursesResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [DTCourseSummary]?
    let courses: [DTCourseSummary]?
    var list: [DTCourseSummary]? {
        if let items, !items.isEmpty { return items }
        if let courses { return courses }
        if let items { return items }
        return nil
    }
}

struct DTKnowledgePoint: Decodable {
    let id: DTFlexibleID?
    let name: String?
    let title: String?
    let type: String?
    let mastery: DTFlexibleDouble?

    var stableID: String { if let v = id?.value, !v.isEmpty { return v }; return displayName }
    var displayName: String {
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        return "知识点"
    }
    /// 掌握度归一到 0...1（后端可能是 0-1 或 0-100）。
    var masteryFraction: Double? {
        guard let m = mastery?.value, m.isFinite, m >= 0 else { return nil }
        let f = m > 1 ? m / 100 : m
        return min(max(f, 0), 1)
    }
}

struct DTModule: Decodable {
    let id: DTFlexibleID?
    let name: String?
    let title: String?
    let objective: String?
    let description: String?
    let knowledgePoints: [DTKnowledgePoint]?

    var stableID: String { if let v = id?.value, !v.isEmpty { return v }; return displayName }
    var displayName: String {
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        return "模块"
    }
    var displayObjective: String? {
        if let o = objective?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty { return o }
        if let d = description?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty { return d }
        return nil
    }
    var points: [DTKnowledgePoint] { knowledgePoints ?? [] }
    var averageMastery: Double? {
        guard let points = knowledgePoints, !points.isEmpty else { return nil }
        let vals: [Double] = points.compactMap { (point: DTKnowledgePoint) -> Double? in point.masteryFraction }
        guard vals.count == points.count else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, title, objective, description
        case knowledgePoints = "knowledge_points"
    }
}

struct DTCourseDetail: Decodable {
    let id: DTFlexibleID?
    let title: String?
    let name: String?
    let description: String?
    let status: String?
    let currentModuleID: DTFlexibleID?
    let currentStage: String?
    let interactions: DTFlexibleCount?
    let modules: [DTModule]?

    var displayTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return "课程详情"
    }

    var hasContent: Bool {
        if let v = title, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let v = name, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let v = id?.value, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let v = status, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let v = description, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let v = currentStage, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let v = currentModuleID?.value, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let v = interactions?.value, v > 0 { return true }
        if let modules = modules, !modules.isEmpty { return true }
        return false
    }

    enum CodingKeys: String, CodingKey {
        case id, title, name, description, status, interactions, modules
        case currentModuleID = "current_module_id"
        case currentStage = "current_stage"
    }
}

struct DTCourseResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let course: DTCourseDetail?

    enum CodingKeys: String, CodingKey { case ok, error, course }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        error = try c.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        if let nested = try c.decodeIfPresent(DTCourseDetail.self, forKey: .course) {
            course = nested
        } else {
            // 容错：课程字段直接平铺在 data 层；避免把 {ok:true} 解成空课程。
            let flat = try? DTCourseDetail(from: decoder)
            if flat?.hasContent == true {
                course = flat
            } else {
                course = nil
            }
        }
    }
}

struct DTSessionSummary: Decodable {
    let id: DTFlexibleID?
    let title: String?
    let name: String?
    let updatedAt: DTFlexibleText?
    let messageCount: DTFlexibleCount?
    let preview: DTFlexibleText?
    let lastMessage: DTFlexibleText?
    let courseID: DTFlexibleID?
    let courseTitle: DTFlexibleText?
    let knowledgePointID: DTFlexibleID?

    var stableID: String { if let v = id?.value, !v.isEmpty { return v }; return displayTitle }
    var displayTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return "未命名对话"
    }
    var displayPreview: String? {
        if let p = preview?.value, !p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return p }
        if let l = lastMessage?.value, !l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return l }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, title, name, preview
        case updatedAt = "updated_at"
        case messageCount = "message_count"
        case lastMessage = "last_message"
        case courseID = "course_id"
        case courseTitle = "course_title"
        case knowledgePointID = "knowledge_point_id"
    }
}

struct DTSessionsResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [DTSessionSummary]?
    let sessions: [DTSessionSummary]?
    var list: [DTSessionSummary]? {
        if let items, !items.isEmpty { return items }
        if let sessions { return sessions }
        if let items { return items }
        return nil
    }
}

struct DTMessage: Decodable {
    let id: DTFlexibleID?
    let role: String?
    let sender: String?
    let content: String?
    let text: String?
    let capability: String?
    let createdAt: DTFlexibleText?

    var stableID: String { if let v = id?.value, !v.isEmpty { return v }; return "\(role ?? "")-\(createdAt?.value ?? "")-\(displayContent.prefix(24))" }
    var displayContent: String {
        if let c = content, !c.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return c }
        if let t = text, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return t }
        return ""
    }
    var isUser: Bool {
        let roleText = role?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let senderText = sender?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let r = (roleText.isEmpty ? senderText : roleText).lowercased()
        return r == "user" || r == "human"
    }

    init(localID: String, role: String, content: String, createdAt: String) {
        self.id = DTFlexibleID(value: localID)
        self.role = role
        self.sender = nil
        self.content = content
        self.text = nil
        self.capability = nil
        self.createdAt = DTFlexibleText(value: createdAt)
    }

    enum CodingKeys: String, CodingKey {
        case id, role, sender, content, text, capability
        case createdAt = "created_at"
    }
}

struct DTMessagesResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [DTMessage]?
    let messages: [DTMessage]?
    let hasMoreBefore: Bool?
    let nextBefore: DTFlexibleText?
    var list: [DTMessage]? {
        if let items, !items.isEmpty { return items }
        if let messages { return messages }
        if let items { return items }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case ok, error, items, messages
        case hasMoreBefore = "has_more_before"
        case nextBefore = "next_before"
    }
}

struct DTOption {
    let key: String
    let label: String
}

struct DTQuestion: Decodable {
    let id: DTFlexibleID?
    let question: DTFlexibleText?
    let text: DTFlexibleText?
    let stem: DTFlexibleText?
    let prompt: DTFlexibleText?
    let questionType: String?
    let type: String?
    /// 归一后的选项：[(key: "A", label: "...")]，按 key 排序。
    let options: [DTOption]
    let correctAnswer: String?
    let explanation: String?
    let difficulty: String?
    let materialTitle: String?
    let sectionTitle: String?
    let result: String?
    let entryID: String?
    let questionID: String?
    let courseID: String?
    let knowledgePointName: String?
    let attemptCount: Int?
    let practice: DTPracticeState?

    var reviewEntryID: String? {
        for candidate in [entryID, questionID, id?.value] {
            if let v = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                return v
            }
        }
        return nil
    }
    var stableID: String { reviewEntryID ?? displayQuestion }
    var displayQuestion: String {
        for candidate in [question?.value, text?.value, stem?.value, prompt?.value] {
            if let v = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                return v
            }
        }
        return "这道题还没有题干内容"
    }
    var displayType: String? {
        if let q = questionType?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty { return q }
        if let t = type?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        return nil
    }

    /// 正确答案对应的选项 key：correct_answer 可能是 "A" 也可能是选项全文。
    var correctKey: String? {
        guard let ans = correctAnswer?.trimmingCharacters(in: .whitespacesAndNewlines),
              !ans.isEmpty else { return nil }
        if let hit = options.first(where: { $0.key.caseInsensitiveCompare(ans) == .orderedSame }) {
            return hit.key
        }
        if let hit = options.first(where: {
            $0.label.trimmingCharacters(in: .whitespacesAndNewlines) == ans
        }) {
            return hit.key
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, question, text, stem, prompt, type, options, explanation, difficulty, result
        case questionType = "question_type"
        case correctAnswer = "correct_answer"
        case answer
        case analysis
        case materialTitle = "material_title"
        case sectionTitle = "section_title"
        case entryID = "entry_id"
        case questionID = "question_id"
        case courseID = "course_id"
        case knowledgePoint = "knowledge_point"
        case knowledgePointID = "knowledge_point_id"
        case attemptCount = "attempt_count"
        case practice
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(DTFlexibleID.self, forKey: .id)
        question = try c.decodeIfPresent(DTFlexibleText.self, forKey: .question)
        text = try c.decodeIfPresent(DTFlexibleText.self, forKey: .text)
        stem = try c.decodeIfPresent(DTFlexibleText.self, forKey: .stem)
        prompt = try? c.decode(DTFlexibleText.self, forKey: .prompt)
        questionType = try c.decodeIfPresent(String.self, forKey: .questionType)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        let correct = try c.decodeIfPresent(DTFlexibleText.self, forKey: .correctAnswer)?.value
        let answer = try c.decodeIfPresent(DTFlexibleText.self, forKey: .answer)?.value
        correctAnswer = (correct?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? correct : answer
        let expl = try c.decodeIfPresent(String.self, forKey: .explanation)
        let analysis = try c.decodeIfPresent(String.self, forKey: .analysis)
        let explTrimmed = expl?.trimmingCharacters(in: .whitespacesAndNewlines)
        let analysisTrimmed = analysis?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = explTrimmed, !e.isEmpty {
            explanation = e
        } else if let a = analysisTrimmed, !a.isEmpty {
            explanation = a
        } else {
            explanation = nil
        }
        difficulty = try c.decodeIfPresent(DTFlexibleText.self, forKey: .difficulty)?.value
        materialTitle = try c.decodeIfPresent(String.self, forKey: .materialTitle)
        sectionTitle = try c.decodeIfPresent(String.self, forKey: .sectionTitle)
        result = try c.decodeIfPresent(DTFlexibleText.self, forKey: .result)?.value

        let entryRaw = try? c.decode(DTFlexibleText.self, forKey: .entryID)
        entryID = entryRaw?.value
        let questionRaw = try? c.decode(DTFlexibleText.self, forKey: .questionID)
        questionID = questionRaw?.value
        let courseRaw = try? c.decode(DTFlexibleText.self, forKey: .courseID)
        courseID = courseRaw?.value
        let attemptRaw = try? c.decode(DTFlexibleCount.self, forKey: .attemptCount)
        attemptCount = attemptRaw?.value
        practice = try? c.decode(DTPracticeState.self, forKey: .practice)

        var kpName: String? = nil
        if let raw = try? c.decode(DTJSONValue.self, forKey: .knowledgePoint) {
            switch raw {
            case .string(let s):
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { kpName = trimmed }
            case .object(let obj):
                let candidate = obj["name"]?.stringValue ?? obj["title"]?.stringValue
                if let cand = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !cand.isEmpty {
                    kpName = cand
                }
            default:
                break
            }
        }
        if kpName == nil {
            let kpID = (try? c.decode(DTFlexibleText.self, forKey: .knowledgePointID))?.value
            if let idText = kpID?.trimmingCharacters(in: .whitespacesAndNewlines), !idText.isEmpty {
                kpName = idText
            }
        }
        knowledgePointName = kpName

        options = Self.decodeOptions(from: c)
    }

    private static func decodeOptions(
        from c: KeyedDecodingContainer<CodingKeys>
    ) -> [DTOption] {
        // 形态一：{"A": "...", "B": "..."}，值兼容数字/布尔等标量。
        if let dict = try? c.decodeIfPresent([String: DTJSONValue].self, forKey: .options),
           !dict.isEmpty {
            return dict.compactMap { (key: String, value: DTJSONValue) -> DTOption? in
                guard let label = value.stringValue else { return nil }
                return DTOption(key: key, label: label)
            }.sorted { $0.key < $1.key }
        }
        // 形态二：["...", "..."] -> A/B/C...
        if let arr = try? c.decodeIfPresent([String].self, forKey: .options),
           !arr.isEmpty {
            return arr.enumerated().map {
                DTOption(key: Self.optionKey(for: $0.offset),
                         label: $0.element)
            }
        }
        // 形态三：[{"key":"A","label":"..."}, ...] 或 [{"label":"A","body":"..."}, ...]
        if let arr = try? c.decodeIfPresent([[String: DTJSONValue]].self, forKey: .options),
           !arr.isEmpty {
            return arr.enumerated().map { idx, item in
                let keyField = item["key"]?.stringValue ?? item["id"]?.stringValue
                let labelField = item["label"]?.stringValue
                let bodyField = item["body"]?.stringValue
                let altText = item["text"]?.stringValue
                    ?? item["value"]?.stringValue
                    ?? item["content"]?.stringValue

                // pending 形态 {label:"A", body:"选项文案"}：label 是 key，body 才是文案。
                // 只有 label 时：key 用 key/id/序号，文案用 label。
                if let l = labelField, let b = bodyField, keyField == nil || keyField == l {
                    return DTOption(key: l, label: b)
                }
                if keyField == nil, let l = labelField, let alt = altText,
                   l.count <= 2, !l.isEmpty,
                   l.utf8.allSatisfy({ ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) }) {
                    return DTOption(key: l, label: alt)
                }
                let key = keyField ?? Self.optionKey(for: idx)
                let label = labelField ?? altText ?? bodyField ?? ""
                return DTOption(key: key, label: label)
            }.sorted { $0.key < $1.key }
        }
        return []
    }

    /// A...Z、AA... 生成选项 key，避免超过 26 个时重复。
    private static func optionKey(for index: Int) -> String {
        var n = index
        var key = ""
        repeat {
            key = String(UnicodeScalar(UInt8(65 + n % 26))) + key
            n = n / 26 - 1
        } while n >= 0
        return key
    }
}

struct DTQuestionsResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [DTQuestion]?
    let questions: [DTQuestion]?
    var list: [DTQuestion]? {
        if let items, !items.isEmpty { return items }
        if let questions { return questions }
        if let items { return items }
        return nil
    }
}

/// 概览：courses/sessions 兼容「计数」或「数组」两种形态，数组时顺带留作列表。
struct DTOverview: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let courseCount: Int?
    let sessionCount: Int?
    let questionCount: Int?
    let dueCount: Int?
    let mistakeCount: Int?
    let courseItems: [DTCourseSummary]?
    let sessionItems: [DTSessionSummary]?

    enum CodingKeys: String, CodingKey {
        case ok, error, courses, sessions, questions, due, mistakes
        case courseCountAlt = "course_count"
        case sessionCountAlt = "session_count"
        case questionCountAlt = "question_count"
        case dueCountAlt = "due_count"
        case mistakeCountAlt = "mistake_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        error = try c.decodeIfPresent(SuperAppErrorPayload.self, forKey: .error)
        courseItems = (try? c.decodeIfPresent([DTCourseSummary].self, forKey: .courses)) ?? nil
        sessionItems = (try? c.decodeIfPresent([DTSessionSummary].self, forKey: .sessions)) ?? nil
        courseCount = Self.count(c, .courseCountAlt)
            ?? courseItems?.count ?? Self.count(c, .courses)
        sessionCount = Self.count(c, .sessionCountAlt)
            ?? sessionItems?.count ?? Self.count(c, .sessions)
        questionCount = Self.count(c, .questionCountAlt) ?? Self.count(c, .questions)
        dueCount = Self.count(c, .dueCountAlt) ?? Self.count(c, .due)
        mistakeCount = Self.count(c, .mistakeCountAlt) ?? Self.count(c, .mistakes)
    }

    private static func count(
        _ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys
    ) -> Int? {
        ((try? c.decodeIfPresent(DTFlexibleCount.self, forKey: key)) ?? nil)?.value
    }
}

// MARK: - 数据层

/// 历史对话续聊的本地消息（后端 chat 无状态、不写回会话库）。
private struct DTLocalChatMessage: Codable, Sendable {
    let id: String
    let role: String
    let content: String
    let createdAt: Double

    func asDTMessage() -> DTMessage {
        DTMessage(localID: id, role: role, content: content, createdAt: String(createdAt))
    }
}

struct DTCreateCourseSheet: View {
    @ObservedObject var store: DeepTutorStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var submitting = false

    var body: some View {
        NavigationStack {
            Form {
                Section("课程信息") {
                    LuxuryTextField("课程名称", text: $title, icon: "book.fill")
                    LuxuryTextField("课程描述（可选）", text: $description, icon: "text.alignleft")
                }
                if let message = store.createCourseError, !message.isEmpty {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.bg)
            .navigationTitle("新建课程")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        submitting = true
                        Task {
                            let ok = await store.createCourse(title: title, description: description)
                            submitting = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(submitting || store.isCreatingCourse || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onAppear {
            store.createCourseError = nil
            title = ""
            description = ""
            submitting = false
        }
    }
}

@MainActor
final class DeepTutorStore: ObservableObject {
    @Published private(set) var overview: DTOverview?
    @Published private(set) var courses: [DTCourseSummary] = []
    @Published private(set) var sessions: [DTSessionSummary] = []
    @Published private(set) var courseDetail: DTCourseDetail?
    @Published private(set) var messages: [DTMessage] = []
    @Published private(set) var questions: [DTQuestion] = []
    @Published private(set) var isHomeLoading = false
    @Published private(set) var isLoadingCourseDetail = false
    @Published private(set) var isLoadingMessages = false
    @Published private(set) var isLoadingQuestions = false
    var isLoading: Bool {
        isHomeLoading || isLoadingCourseDetail || isLoadingMessages || isLoadingQuestions
    }
    @Published private(set) var isCreatingCourse = false
    @Published private(set) var activeSessionID: String?
    @Published private(set) var overviewError: String? {
        didSet {
            if let overviewError {
                error = overviewError
            } else if error == oldValue {
                error = overviewError ?? coursesError ?? sessionsError
            }
        }
    }
    @Published private(set) var coursesError: String? {
        didSet {
            if let coursesError {
                error = coursesError
            } else if error == oldValue {
                error = overviewError ?? coursesError ?? sessionsError
            }
        }
    }
    @Published private(set) var sessionsError: String? {
        didSet {
            if let sessionsError {
                error = sessionsError
            } else if error == oldValue {
                error = overviewError ?? coursesError ?? sessionsError
            }
        }
    }
    @Published var error: String?
    @Published var createCourseError: String?

    private var api: SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }
    private var overviewRequestID = 0
    private var courseRequestID = 0
    private var messageRequestID = 0
    private var questionRequestID = 0

    private func report(_ e: Error, _ fallback: String) {
        let raw: String? = (e as? SuperAppAPIError)?.message
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let message: String
        if let trimmed, !trimmed.isEmpty {
            message = trimmed
        } else {
            message = fallback
        }
        switch fallback {
        case "读取 DeepTutor 概览失败": overviewError = message
        case "读取课程失败": coursesError = message
        case "读取对话列表失败": sessionsError = message
        default: error = message
        }
    }

    func loadOverview() async {
        overviewRequestID += 1
        let token = overviewRequestID
        guard let api else { overviewError = "尚未配置服务器"; return }
        do {
            let r: (data: DTOverview, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.dtOverview)
            guard token == overviewRequestID else { return }
            if let message = r.data.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                overviewError = message
            } else if r.data.error != nil || r.data.ok == false {
                overviewError = "读取 DeepTutor 概览失败"
            } else if r.data.courseCount == nil && r.data.sessionCount == nil &&
                        r.data.questionCount == nil && r.data.dueCount == nil &&
                        r.data.mistakeCount == nil &&
                        (r.data.courseItems?.isEmpty ?? true) &&
                        (r.data.sessionItems?.isEmpty ?? true) {
                // 空壳成功响应不代表真实全 0：保持旧概览并按失败标注。
                overviewError = "读取 DeepTutor 概览失败"
            } else {
                overview = r.data
                overviewError = nil
            }
        } catch is CancellationError {
            return
        } catch let e as URLError where e.code == .cancelled {
            return
        } catch {
            guard token == overviewRequestID else { return }
            if Task.isCancelled { return }
            report(error, "读取 DeepTutor 概览失败")
        }
    }

    func loadHome() async {
        guard !isHomeLoading else { return }
        isHomeLoading = true
        defer { isHomeLoading = false }
        error = overviewError ?? coursesError ?? sessionsError
        await loadOverview()
        await loadCourses()
        await loadSessions()
    }

    func loadCourses() async {
        coursesRequestID += 1
        let token = coursesRequestID
        guard let api else { coursesError = "尚未配置服务器"; return }
        do {
            // 课程列表以本次接口响应为准，空列表也是有效结果。
            let r: (data: DTCoursesResponse, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningCourses)
            guard token == coursesRequestID else { return }
            if let message = r.data.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                coursesError = message
            } else if r.data.error != nil || r.data.ok == false {
                coursesError = "读取课程失败"
            } else if let list = r.data.list {
                courses = list
                coursesError = nil
            } else {
                coursesError = "读取课程失败"
            }
        } catch is CancellationError {
            return
        } catch let e as URLError where e.code == .cancelled {
            return
        } catch {
            guard token == coursesRequestID else { return }
            if Task.isCancelled { return }
            report(error, "读取课程失败")
        }
    }

    func loadSessions() async {
        sessionsRequestID += 1
        let token = sessionsRequestID
        guard let api else { sessionsError = "尚未配置服务器"; return }
        do {
            let r: (data: DTSessionsResponse, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.dtSessions)
            guard token == sessionsRequestID else { return }
            if let message = r.data.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sessionsError = message
            } else if r.data.error != nil || r.data.ok == false {
                sessionsError = "读取对话列表失败"
            } else if let list = r.data.list {
                sessions = list
                sessionsError = nil
            } else {
                sessionsError = "读取对话列表失败"
            }
        } catch is CancellationError {
            return
        } catch let e as URLError where e.code == .cancelled {
            return
        } catch {
            guard token == sessionsRequestID else { return }
            if Task.isCancelled { return }
            report(error, "读取对话列表失败")
        }
    }

    func createCourse(title: String, description: String) async -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            createCourseError = "请输入课程名称"
            return false
        }
        guard !isCreatingCourse else { return false }
        isCreatingCourse = true
        createCourseError = nil
        defer { isCreatingCourse = false }
        do {
            let client = APIClient()
            let r = try await client.createDeepTutorCourse(
                config: AppStore.shared.config,
                title: trimmedTitle,
                description: trimmedDescription
            )
            if let message = r.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                createCourseError = message
                return false
            }
            if r.error != nil || r.ok != true {
                createCourseError = "新建课程失败"
                return false
            }
            await loadOverview()
            await loadCourses()
            return true
        } catch is CancellationError {
            return false
        } catch let e as URLError where e.code == .cancelled {
            return false
        } catch {
            if Task.isCancelled { return false }
            if let apiError = error as? APIError {
                let message: String? = apiError.message
                let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let trimmed, !trimmed.isEmpty {
                    createCourseError = trimmed
                } else {
                    createCourseError = "新建课程失败"
                }
            } else {
                createCourseError = "新建课程失败"
            }
            return false
        }
    }

    func loadCourse(id: String) async {
        courseRequestID += 1
        let token = courseRequestID
        isLoadingCourseDetail = true
        defer { if token == courseRequestID { isLoadingCourseDetail = false } }
        if courseDetail?.id?.value != id {
            courseDetail = nil
        }
        guard !id.isEmpty else { error = "课程标识缺失"; return }
        guard let api else { error = "尚未配置基础设施，请先在设置中配置"; return }
        do {
            let r: (data: DTCourseResponse, meta: SuperAppMeta?) = try await api.get(
                SuperAppEndpoint.dtCourse,
                query: [URLQueryItem(name: "id", value: id)]
            )
            guard token == courseRequestID else { return }
            if let message = r.data.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                error = message
            } else if r.data.error != nil || r.data.ok == false {
                error = "读取课程详情失败"
            } else if let course = r.data.course {
                let hasContent = course.hasContent
                if hasContent {
                    courseDetail = course
                    error = overviewError ?? coursesError ?? sessionsError
                } else {
                    error = "课程详情缺失或为空"
                }
            } else {
                error = "课程详情缺失或为空"
            }
        } catch is CancellationError {
            return
        } catch let e as URLError where e.code == .cancelled {
            return
        } catch {
            guard token == courseRequestID else { return }
            if Task.isCancelled { return }
            report(error, "读取课程详情失败")
        }
    }

    private var coursesRequestID = 0
    private var sessionsRequestID = 0
    @Published private(set) var messageHasMoreBefore = false
    private var messageBeforeCursor: String?
    @Published private(set) var isLoadingEarlierMessages = false

    func loadMessages(sessionID: String) async {
        messageRequestID += 1
        let token = messageRequestID
        isLoadingMessages = true
        defer { if token == messageRequestID { isLoadingMessages = false } }
        guard !sessionID.isEmpty else {
            error = "对话标识缺失"
            return
        }
        if activeSessionID != sessionID {
            messages = []
        }
        activeSessionID = sessionID
        messageBeforeCursor = nil
        messageHasMoreBefore = false
        isLoadingEarlierMessages = false
        guard let api else {
            let localMessages = await loadLocalDTMessages(sessionID)
            guard token == messageRequestID else { return }
            if let localMessages {
                if !localMessages.isEmpty {
                    messages = localMessages
                }
                error = "尚未配置基础设施，请先在设置中配置"
            } else {
                error = "尚未配置基础设施，本地历史对话读取失败"
            }
            return
        }
        do {
            let r: (data: DTMessagesResponse, meta: SuperAppMeta?) = try await api.get(
                SuperAppEndpoint.dtMessages,
                query: [
                    URLQueryItem(name: "session", value: sessionID),
                    URLQueryItem(name: "limit", value: "100"),
                ]
            )
            guard token == messageRequestID else { return }
            let localMessages = await loadLocalDTMessages(sessionID)
            guard token == messageRequestID else { return }
            if let message = r.data.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let localMessages, !localMessages.isEmpty {
                    messages = localMessages
                }
                error = message
            } else if r.data.error != nil || r.data.ok == false {
                if let localMessages, !localMessages.isEmpty {
                    messages = localMessages
                }
                error = "读取对话失败"
            } else if r.data.items == nil && r.data.messages == nil {
                if let localMessages, !localMessages.isEmpty {
                    messages = localMessages
                }
                error = "读取对话失败"
            } else {
                guard let serverMessages = r.data.list else {
                    error = "读取对话失败"
                    return
                }
                if let localMessages {
                    messages = mergeMessages(existing: serverMessages, incoming: localMessages, prepend: false)
                    error = overviewError ?? coursesError ?? sessionsError
                } else {
                    messages = serverMessages
                    error = "本地历史对话读取失败"
                }
                let nextCursor = r.data.nextBefore?.value
                messageBeforeCursor = nextCursor
                messageHasMoreBefore = (r.data.hasMoreBefore ?? (nextCursor != nil)) && nextCursor != nil
            }
        } catch is CancellationError {
            return
        } catch let e as URLError where e.code == .cancelled {
            return
        } catch {
            guard token == messageRequestID, !Task.isCancelled else { return }
            let localMessages = await loadLocalDTMessages(sessionID)
            guard token == messageRequestID, !Task.isCancelled else { return }
            if let localMessages {
                if !localMessages.isEmpty {
                    messages = localMessages
                }
                report(error, "读取对话失败")
            } else {
                self.error = "读取对话失败"
            }
        }
    }

    private func mergeMessages(existing: [DTMessage], incoming: [DTMessage], prepend: Bool) -> [DTMessage] {
        var merged = existing
        var seen = Set(existing.compactMap { (message: DTMessage) -> String? in message.id?.value }.filter { !$0.isEmpty })
        var unique: [DTMessage] = []
        for message in incoming {
            if let id = message.id?.value, !id.isEmpty {
                if seen.contains(id) { continue }
                seen.insert(id)
            }
            unique.append(message)
        }
        return prepend ? unique + merged : merged + unique
    }

    func loadEarlierMessages(sessionID: String) async {
        guard activeSessionID == sessionID,
              messageHasMoreBefore,
              let before = messageBeforeCursor,
              !isLoadingEarlierMessages else { return }
        guard let api else { error = "尚未配置基础设施，请先在设置中配置"; return }
        let token = messageRequestID
        isLoadingEarlierMessages = true
        defer {
            if token == messageRequestID {
                isLoadingEarlierMessages = false
            }
        }
        do {
            let r: (data: DTMessagesResponse, meta: SuperAppMeta?) = try await api.get(
                SuperAppEndpoint.dtMessages,
                query: [
                    URLQueryItem(name: "session", value: sessionID),
                    URLQueryItem(name: "limit", value: "100"),
                    URLQueryItem(name: "before", value: String(before)),
                ]
            )
            guard token == messageRequestID, activeSessionID == sessionID else { return }
            if let message = r.data.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                error = message
                return
            }
            if r.data.error != nil || r.data.ok == false {
                error = "读取更早对话失败"
                return
            }
            if r.data.items == nil && r.data.messages == nil {
                error = "读取更早对话失败"
                return
            }
            guard let older = r.data.list else {
                error = "读取更早对话失败"
                return
            }
            messages = mergeMessages(existing: messages, incoming: older, prepend: true)
            let nextCursor = r.data.nextBefore?.value
            messageBeforeCursor = nextCursor
            messageHasMoreBefore = (r.data.hasMoreBefore ?? (nextCursor != nil)) && nextCursor != nil
            error = overviewError ?? coursesError ?? sessionsError
        } catch is CancellationError {
            return
        } catch let e as URLError where e.code == .cancelled {
            return
        } catch {
            guard token == messageRequestID, activeSessionID == sessionID, !Task.isCancelled else { return }
            report(error, "读取更早对话失败")
        }
    }

    private nonisolated static func localMessagesKey(_ sessionID: String) -> String? {
        guard !sessionID.isEmpty else { return nil }
        return "dt.chat.local.\(sessionID)"
    }

    private func loadLocalDTMessages(_ sessionID: String) async -> [DTMessage]? {
        let stored: [DTLocalChatMessage]? = await Task.detached(priority: .userInitiated) { [sessionID] in
            Self.decodeLocalMessages(sessionID)
        }.value
        return stored?.map { $0.asDTMessage() }
    }

    private nonisolated static func decodeLocalMessages(_ sessionID: String) -> [DTLocalChatMessage]? {
        guard let key = Self.localMessagesKey(sessionID) else { return nil }
        guard let data = UserDefaults.standard.data(forKey: key) else {
            if UserDefaults.standard.object(forKey: key) == nil { return [] }
            return nil
        }
        do {
            return try JSONDecoder().decode([DTLocalChatMessage].self, from: data)
        } catch {
            // 解码失败不删除旧本地数据，避免把旧数据误当真空并永久丢失。
            return nil
        }
    }

    private func loadLocalMessages(_ sessionID: String) -> [DTLocalChatMessage]? {
        Self.decodeLocalMessages(sessionID)
    }

    private func saveLocalMessages(_ list: [DTLocalChatMessage], sessionID: String) {
        guard let key = Self.localMessagesKey(sessionID) else { return }
        let defaults = UserDefaults.standard
        let indexKey = "dt.chat.localIndex"
        var order: [String]
        if let storedOrder = defaults.stringArray(forKey: indexKey), !storedOrder.isEmpty {
            order = storedOrder
        } else {
            order = defaults.dictionaryRepresentation().keys
                .filter { $0.hasPrefix("dt.chat.local.") }
                .map { String($0.dropFirst("dt.chat.local.".count)) }
        }
        order.removeAll { $0 == sessionID }
        if list.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            guard let data = try? JSONEncoder().encode(list) else { return }
            defaults.set(data, forKey: key)
            order.append(sessionID)
        }
        let maxSessions = 50
        while order.count > maxSessions {
            let old = order.removeFirst()
            if let oldKey = Self.localMessagesKey(old) {
                defaults.removeObject(forKey: oldKey)
            }
        }
        defaults.set(order, forKey: indexKey)
    }

    @discardableResult
    func appendLocalMessage(sessionID: String, role: String, content: String) -> String {
        let local = DTLocalChatMessage(
            id: UUID().uuidString,
            role: role,
            content: content,
            createdAt: Date().timeIntervalSince1970
        )
        guard var list = loadLocalMessages(sessionID) else { return "" }
        list.append(local)
        var droppedIDs = Set<String>()
        if list.count > 200 {
            let overflow = list.count - 200
            droppedIDs = Set(list.prefix(overflow).map(\.id))
            list = Array(list.suffix(200))
        }
        saveLocalMessages(list, sessionID: sessionID)
        if activeSessionID == sessionID {
            if !droppedIDs.isEmpty {
                messages.removeAll { message in
                    guard let id = message.id?.value else { return false }
                    return droppedIDs.contains(id)
                }
            }
            messages.append(local.asDTMessage())
        }
        return local.id
    }

    func removeLocalMessage(sessionID: String, localID: String) {
        guard var list = loadLocalMessages(sessionID) else {
            if activeSessionID == sessionID {
                messages.removeAll { $0.id?.value == localID }
            }
            return
        }
        list.removeAll { $0.id == localID }
        saveLocalMessages(list, sessionID: sessionID)
        if activeSessionID == sessionID {
            messages.removeAll { $0.id?.value == localID }
        }
    }

    @Published private(set) var questionsKPFiltered: Bool?

    func loadQuestions(filter: String, type: String? = nil, course: String? = nil, limit: Int = 50, knowledgePointID: String? = nil, knowledgePointName: String? = nil) async {
        questionRequestID += 1
        let token = questionRequestID
        isLoadingQuestions = true
        defer { if token == questionRequestID { isLoadingQuestions = false } }
        guard let api else { error = "尚未配置服务器"; return }
        do {
            var query: [URLQueryItem] = [URLQueryItem(name: "filter", value: filter)]
            if let type, !type.isEmpty { query.append(URLQueryItem(name: "type", value: type)) }
            if let course, !course.isEmpty { query.append(URLQueryItem(name: "course", value: course)) }
            let trimmedKPID = knowledgePointID?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmedKPID, !trimmedKPID.isEmpty {
                query.append(URLQueryItem(name: "knowledge_point_id", value: trimmedKPID))
            }
            query.append(URLQueryItem(name: "limit", value: String(limit)))
            let r: (data: DTQuestionsResponse, meta: SuperAppMeta?) = try await api.get(
                SuperAppEndpoint.dtQuestions,
                query: query
            )
            guard token == questionRequestID else { return }
            if let message = r.data.error?.displayText,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                error = message
            } else if r.data.error != nil || r.data.ok == false {
                error = "读取题卡失败"
            } else if r.data.items == nil && r.data.questions == nil {
                error = "读取题卡失败"
            } else {
                guard let all = r.data.list else {
                    error = "读取题卡失败"
                    return
                }
                let kpName = knowledgePointName?.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasKP = !(kpName?.isEmpty ?? true)
                let hasKPID = !(trimmedKPID?.isEmpty ?? true)
                if hasKPID {
                    questions = all
                    questionsKPFiltered = true
                } else if hasKP {
                    let matched = all.filter { question in
                        guard let targetName = kpName, !targetName.isEmpty,
                              let qName = question.knowledgePointName?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !qName.isEmpty else { return false }
                        return qName == targetName
                    }
                    if !matched.isEmpty {
                        questions = matched
                        questionsKPFiltered = true
                    } else {
                        questions = all
                        questionsKPFiltered = false
                    }
                } else {
                    questions = all
                    questionsKPFiltered = nil
                }
                error = overviewError ?? coursesError ?? sessionsError
            }
        } catch is CancellationError {
            return
        } catch let e as URLError where e.code == .cancelled {
            return
        } catch {
            guard token == questionRequestID else { return }
            if Task.isCancelled { return }
            report(error, "读取题卡失败")
        }
    }

    func submitPracticeReview(entryID: String, answer: String, rating: String,
                              clientRequestID: String, responseTime: Double) async throws -> DTPracticeReviewResponse {
        guard let api else { throw SuperAppAPIError.notConfigured }
        let body: [String: Any] = [
            "entry_id": entryID,
            "answer": answer,
            "rating": rating,
            "client_request_id": clientRequestID,
            "response_time": responseTime
        ]
        let r: (data: DTPracticeReviewResponse, meta: SuperAppMeta?) = try await api.post(
            SuperAppEndpoint.dtPracticeReview,
            body: body
        )
        if let err = r.data.error {
            throw SuperAppAPIError.envelope(err)
        }
        if r.data.ok != true {
            throw SuperAppAPIError.transport("服务端未计分")
        }
        return r.data
    }

    func refreshOverviewAndQuestions(filter: String, course: String?) async {
        await loadOverview()
        let overviewFailure = overviewError
        await loadQuestions(filter: filter, course: course)
        let questionsError = error
        if let course, !course.isEmpty {
            await loadCourse(id: course)
        }
        if error == nil {
            error = questionsError ?? overviewFailure
        }
    }
}

// MARK: - 小工具

enum DTFormat {
    private static let timeTodayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let timeFullFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    private static let isoFractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoBasicFormatter = ISO8601DateFormatter()

    /// updated_at / created_at 可能是 epoch 秒、epoch 毫秒或 ISO 文本。
    static func time(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("1970-01-01") else { return nil }
        let date: Date?
        if let epoch = Double(trimmed) {
            guard epoch.isFinite, epoch > 0 else { return nil }
            let seconds = epoch > 10_000_000_000 ? epoch / 1000 : epoch
            date = Date(timeIntervalSince1970: seconds)
        } else {
            date = isoFractionalFormatter.date(from: trimmed) ?? isoBasicFormatter.date(from: trimmed)
        }
        if let date {
            guard date.timeIntervalSince1970 > 0 else { return nil }
            let f = Calendar.current.isDateInToday(date) ? timeTodayFormatter : timeFullFormatter
            return f.string(from: date)
        }
        return String(trimmed.prefix(16))
    }

    static func percent(_ fraction: Double?) -> String {
        guard let fraction, fraction.isFinite else { return "—" }
        let bounded = min(max(fraction * 100, -99999), 99999)
        return "\(Int(bounded.rounded()))%"
    }

    static func courseTitle(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "topik", with: "TOPIK", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "TOPIK3", with: "TOPIK 3")
        text = text.replacingOccurrences(of: "TOPIK 3目标", with: "TOPIK 3 目标")
        return text
    }

    static func statusText(_ raw: String?) -> String {
        let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch value.lowercased() {
        case "active", "in_progress", "learning", "studying", "ongoing": return "进行中"
        case "completed", "done", "finished", "complete": return "已完成"
        case "draft": return "草稿"
        case "paused": return "已暂停"
        case "pending", "not_started", "not started", "todo": return "待开始"
        case "archived": return "已归档"
        default:
            return value.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } ? value : "状态未知"
        }
    }

    static func knowledgeTypeText(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        switch value.lowercased() {
        case "grammar", "grammar_point", "grammarpoint": return "语法"
        case "vocabulary", "vocab", "word", "lexis": return "词汇"
        case "concept", "knowledge", "theory": return "概念"
        case "skill", "technique": return "技能"
        case "pronunciation", "phonetic": return "发音"
        case "listening": return "听力"
        case "reading": return "阅读"
        case "writing": return "写作"
        case "speaking": return "口语"
        default:
            return value.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } ? value : nil
        }
    }
}

/// 概览数字格：大数字 + 小标签，单手扫读。
struct DTStatCell: View {
    let value: Int?
    let label: String
    var color: Color = Palette.text

    var body: some View {
        VStack(spacing: Space.xxs) {
            Text(value.map(String.init) ?? "—")
                .font(Typo.coreNumber)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(Typo.auxText)
                .foregroundStyle(Palette.dim)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 学习栏顶部入口卡

/// 学习栏顶部 DeepTutor 原生入口：概览数字 + 点进原生页（非网页套壳）。
struct DeepTutorEntryCard: View {
    @StateObject private var store = DeepTutorStore()

    var body: some View {
        NavigationLink {
            DeepTutorNativeView()
        } label: {
            ATCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    SectionHeader(title: "DeepTutor",
                                  trailing: nil,
                                  symbol: "sparkles")
                    HStack(spacing: Space.xxs) {
                        DTStatCell(value: store.overview?.courseCount, label: "课程")
                        DTStatCell(value: store.overview?.sessionCount, label: "对话")
                        DTStatCell(value: store.overview?.dueCount,
                                   label: "到期题卡", color: Palette.warn)
                        DTStatCell(value: store.overview?.mistakeCount,
                                   label: "错题",
                                   color: (store.overview?.mistakeCount).map { count in count > 0 ? Palette.danger : Palette.text } ?? Palette.dim)
                    }
                    if store.overview == nil, store.overviewError == nil, store.isLoading {
                        ATLoadingRow(text: "概览加载中…")
                    } else if store.overview == nil, store.overviewError != nil {
                        Text("概览加载失败，进入后可重试")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if store.overview != nil, store.overviewError != nil {
                        Text("概览刷新失败，显示的是上次数据")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if store.overview == nil {
                        Text("指标暂未获取")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .task { await store.loadOverview() }
    }
}

// MARK: - DeepTutor 原生首页

struct DeepTutorNativeView: View {
    @StateObject private var store = DeepTutorStore()
    @State private var showCreateCourse = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.groupGap) {
                overviewPanel
                if store.overviewError != nil || store.coursesError != nil || store.sessionsError != nil {
                    HStack(spacing: Space.sm) {
                        Text("部分内容加载或刷新失败，可重试")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("重试") {
                            Task { await store.loadHome() }
                        }
                        .font(Typo.ui(13, .medium))
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .disabled(store.isLoading)
                    }
                }
                coursesSection
                practiceEntry
                DTChatEntryCard()
                DTBooksSection()
                sessionsSection
            }
            .padding(.horizontal, Space.pageMargin)
            .padding(.top, Space.sm)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("DeepTutor")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showCreateCourse = true
                } label: {
                    Label("新建课程", systemImage: "plus")
                }
            }
        }
        .task { await store.loadHome() }
        .refreshable { await store.loadHome() }
        .sheet(isPresented: $showCreateCourse) {
            DTCreateCourseSheet(store: store)
        }
    }

    private var overviewPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(title: "学习概览",
                              trailing: store.isLoading ? "同步中…" : nil,
                              symbol: "chart.bar.fill")
                if store.overview == nil && store.overviewError == nil && store.isLoading {
                    ATLoadingRow(text: "学习概览加载中…")
                } else {
                    if let overview = store.overview {
                        HStack(spacing: Space.xs) {
                            DTStatCell(value: overview.courseCount, label: "课程")
                            DTStatCell(value: overview.sessionCount, label: "对话")
                            DTStatCell(value: overview.dueCount,
                                       label: "到期题卡", color: Palette.warn)
                            DTStatCell(value: overview.mistakeCount,
                                       label: "错题",
                                       color: overview.mistakeCount.map { count in count > 0 ? Palette.danger : Palette.text } ?? Palette.dim)
                        }
                        if store.overviewError != nil {
                            Text("概览刷新失败，显示的是上次数据")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if store.overviewError != nil {
                        Text("学习概览加载失败，可点上方重试")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("指标暂未获取")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                }
            }
        }
    }

    /// 顶部横滑课程卡：横向滚动与纵向页面滚动轴向分离，不抢手势。
    private var coursesSection: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionHeader(title: "我的课程",
                          trailing: store.courses.isEmpty ? nil : "\(store.courses.count) 门",
                          symbol: "graduationcap.fill")
            if store.courses.isEmpty {
                let coursesUnavailable = store.coursesError != nil || (store.overview == nil && store.overviewError != nil)
                if store.isHomeLoading || (!coursesUnavailable && (store.isLoading || (store.overview == nil && store.overviewError == nil))) {
                    ATLoadingRow(text: "课程加载中…")
                } else {
                    ATEmptyState(symbol: coursesUnavailable ? "exclamationmark.triangle" : "graduationcap", message: coursesUnavailable ? "暂时无法确认课程列表，可点上方重试" : "还没有课程", actionTitle: nil, action: nil)
                }
            } else {
                if store.coursesError != nil {
                    Text("课程刷新失败，显示的是上次数据")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.sm) {
                        ForEach(store.courses, id: \.stableID) { course in
                            NavigationLink {
                                DTCourseDetailView(
                                    courseID: course.id?.value ?? "",
                                    fallbackTitle: course.displayTitle,
                                    store: store
                                )
                            } label: {
                                courseCard(course)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func courseCard(_ course: DTCourseSummary) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(DTFormat.courseTitle(course.displayTitle))
                    .font(Typo.ui(15, .semibold)).foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                if let desc = course.description?.value, !desc.isEmpty {
                    Text(desc)
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                HStack(spacing: Space.xs) {
                    StatusPill(raw: course.status?.value, text: DTFormat.statusText(course.status?.value),
                               compact: true)
                    if let count = course.interactions?.value {
                        Text(count == 0 ? "尚未互动" : "已互动 \(count) 次")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                            .monospacedDigit()
                    } else {
                        Text("互动次数 —")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                }
                if let stage = course.currentStage?.value, !stage.isEmpty {
                    Text(stage)
                        .font(Typo.auxText).foregroundStyle(Palette.accent)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(minWidth: 216, maxWidth: 216, minHeight: 132, alignment: .topLeading)
        }
    }

    private var practiceEntry: some View {
        NavigationLink {
            DTQuestionPracticeView(store: store)
        } label: {
            ATCard {
                HStack(spacing: Space.md) {
                    Image(systemName: "rectangle.stack.fill")
                        .font(.title2)
                        .foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("题卡练习")
                            .font(Typo.moduleTitle).foregroundStyle(Palette.text)
                        Text("到期题卡 \(store.overview?.dueCount.map(String.init) ?? "—") · "
                             + "错题记录 \(store.overview?.mistakeCount.map(String.init) ?? "—")"
                             + (store.overviewError != nil
                                ? (store.overview != nil ? "（上次数据）" : "（获取失败）")
                                : ""))
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.dim)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("题卡练习")
        .accessibilityValue("到期题卡 \(store.overview?.dueCount.map(String.init) ?? "—")，错题记录 \(store.overview?.mistakeCount.map(String.init) ?? "—")\(store.overviewError != nil ? (store.overview != nil ? "，上次数据" : "，获取失败") : "")")
        .accessibilityHint("打开题卡练习页面")
    }

    private var sessionsSection: some View {
        LazyVStack(alignment: .leading, spacing: Space.sm) {
            SectionHeader(title: "最近对话",
                          trailing: store.sessions.isEmpty ? nil : "\(store.sessions.count) 个",
                          symbol: "bubble.left.and.bubble.right.fill")
            if store.sessions.isEmpty {
                let sessionsUnavailable = store.sessionsError != nil || (store.overview == nil && store.overviewError != nil)
                if store.isHomeLoading || (!sessionsUnavailable && (store.isLoading || (store.overview == nil && store.overviewError == nil))) {
                    ATLoadingRow(text: "对话加载中…")
                } else {
                    ATEmptyState(symbol: sessionsUnavailable ? "exclamationmark.triangle" : "bubble.left.and.bubble.right", message: sessionsUnavailable ? "暂时无法确认对话列表，可点上方重试" : "还没有对话", actionTitle: nil, action: nil)
                }
            } else {
                if store.sessionsError != nil {
                    Text("对话刷新失败，显示的是上次数据")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(store.sessions, id: \.stableID) { session in
                    NavigationLink {
                        DTChatView(session: session, store: store)
                    } label: {
                        sessionRow(session)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func sessionRow(_ session: DTSessionSummary) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.sm) {
                    Text(session.displayTitle)
                        .font(Typo.bodyText).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if let t = DTFormat.time(session.updatedAt?.value) {
                        Text(t)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .monospacedDigit()
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.dim)
                }
                if let preview = session.displayPreview, !preview.isEmpty {
                    Text(preview)
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                if let count = session.messageCount?.value {
                    Text("\(count) 条消息")
                        .font(Typo.mono(12)).foregroundStyle(Palette.dim)
                }
            }
        }
    }
}

// MARK: - 课程详情：模块 / 知识点 / 掌握度

struct DTCourseDetailView: View {
    let courseID: String
    let fallbackTitle: String
    @ObservedObject var store: DeepTutorStore
    @State private var loadedCourseID: String?
    @State private var loadedDetail: DTCourseDetail?
    @State private var detailLoadFailed = false
    @State private var isLoadingDetail = false
    @State private var detailRequestID = 0

    private var detail: DTCourseDetail? {
        !courseID.isEmpty && loadedCourseID == courseID ? loadedDetail : nil
    }

    private var resolvedTitle: String {
        DTFormat.courseTitle(detail?.displayTitle ?? fallbackTitle)
    }

    @MainActor private func loadDetail() async {
        guard !courseID.isEmpty else {
            detailLoadFailed = false
            return
        }
        detailRequestID &+= 1
        let requestID = detailRequestID
        isLoadingDetail = true
        detailLoadFailed = false
        defer {
            if requestID == detailRequestID {
                isLoadingDetail = false
            }
        }
        await store.loadCourse(id: courseID)
        guard requestID == detailRequestID, !Task.isCancelled else { return }
        detailLoadFailed = store.error != nil
        if !detailLoadFailed {
            loadedDetail = store.courseDetail
            loadedCourseID = courseID
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                headerPanel
                if detail != nil, detailLoadFailed {
                    HStack(spacing: Space.sm) {
                        let detailError = (store.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        Text(detailError.isEmpty ? "更新失败，显示的是上次数据" : "更新失败，显示的是上次数据：" + detailError)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("重试") {
                            Task { await loadDetail() }
                        }
                        .font(Typo.ui(13, .medium))
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(isLoadingDetail)
                    }
                }
                if !courseID.isEmpty {
                    DTPendingQuestionCard(courseID: courseID, courseTitle: resolvedTitle)
                }
                NavigationLink {
                    DTQuestionPracticeView(
                        store: store,
                        courseID: courseID.isEmpty ? nil : courseID,
                        courseTitle: resolvedTitle
                    )
                } label: {
                    ATCard {
                        HStack(spacing: Space.md) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(courseID.isEmpty ? "练习题卡" : "练本课题目")
                                    .font(Typo.ui(14, .semibold))
                                    .foregroundStyle(Palette.text)

                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.dim)
                        }
                        .frame(minHeight: 44)
                    }
                }
                .buttonStyle(.plain)
                NavigationLink {
                    DTNewChatView(
                        courseID: courseID.isEmpty ? nil : courseID,
                        courseTitle: resolvedTitle
                    )
                } label: {
                    ATCard {
                        HStack(spacing: Space.md) {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(courseID.isEmpty ? "和 DeepTutor 聊聊" : "和 DeepTutor 聊本课")
                                    .font(Typo.ui(14, .semibold))
                                    .foregroundStyle(Palette.text)
                                if courseID.isEmpty {
                                    Text("课程信息不完整，将开启通用对话")
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.dim)
                        }
                        .frame(minHeight: 44)
                    }
                }
                .buttonStyle(.plain)
                if let modules = detail?.modules, !modules.isEmpty {
                    ForEach(modules, id: \.stableID) { module in
                        modulePanel(module)
                    }
                } else if detail == nil && !courseID.isEmpty && (isLoadingDetail || (!detailLoadFailed && loadedCourseID != courseID)) {
                    ATLoadingRow(text: "课程详情加载中…")
                } else {
                    ATEmptyState(symbol: detail == nil && detailLoadFailed ? "exclamationmark.triangle" : "square.stack.3d.up", message: detail == nil ? (courseID.isEmpty ? "课程编号缺失，无法加载课程详情" : (detailLoadFailed ? ((store.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "课程详情加载失败，请重试" : (store.error ?? "课程详情加载失败，请重试")) : "课程信息暂未获取")) : (detail?.modules == nil ? "模块信息暂未获取" : "还没有模块数据"), actionTitle: detail == nil && detailLoadFailed ? "重试" : nil, action: detail == nil && detailLoadFailed ? { Task { await loadDetail() } } : nil)
                }
            }
            .padding(.horizontal, Space.pageMargin)
            .padding(.top, Space.sm)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle(resolvedTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if loadedCourseID != courseID {
                Task { await loadDetail() }
            }
        }
        .onDisappear {
            detailRequestID &+= 1
            loadedCourseID = nil
            loadedDetail = nil
            isLoadingDetail = false
            detailLoadFailed = false
        }
        .refreshable {
            await loadDetail()
        }
    }

    private var headerPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(resolvedTitle)
                    .font(Typo.moduleTitle).foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let desc = detail?.description, !desc.isEmpty {
                    Text(desc)
                        .font(Typo.bodyText).foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    if let detail {
                        StatusPill(raw: detail.status,
                                   text: DTFormat.statusText(detail.status), compact: true)
                        if let stage = detail.currentStage, !stage.isEmpty {
                            Text(stage).font(Typo.auxText).foregroundStyle(Palette.accent)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text(courseID.isEmpty ? "课程信息不完整" : (isLoadingDetail ? "课程信息加载中…" : (detailLoadFailed ? "课程信息加载失败" : (loadedCourseID == courseID ? "课程信息暂未获取" : "课程信息加载中…"))))
                            .font(Typo.auxText)
                            .foregroundStyle(detailLoadFailed && !isLoadingDetail ? Palette.warn : Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let count = detail?.interactions?.value {
                        Text(count == 0 ? "尚未互动" : "已互动 \(count) 次")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                    } else {
                        Text("互动次数 —")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func modulePanel(_ module: DTModule) -> some View {
        let isCurrent = detail?.currentModuleID?.value != nil
            && detail?.currentModuleID?.value == module.id?.value
        return ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader(
                    title: module.displayName,
                    trailing: isCurrent ? "当前模块"
                        : (module.averageMastery.map { DTFormat.percent($0) } ?? "—"),
                    trailingColor: isCurrent ? Palette.accent : Palette.dim,
                    symbol: isCurrent ? "location.fill" : "square.stack.3d.up.fill"
                )
                if let objective = module.displayObjective, !objective.isEmpty {
                    Text(objective)
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if module.knowledgePoints == nil {
                    Text("知识点信息暂未获取")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                } else if module.points.isEmpty {
                    ATEmptyState(symbol: "square.stack.3d.up", message: "还没有知识点", actionTitle: nil, action: nil)
                } else {
                    ForEach(module.points, id: \.stableID) { point in
                        knowledgeRow(point, moduleName: module.displayName)
                    }
                }
            }
        }
    }

    private func knowledgeRow(_ point: DTKnowledgePoint, moduleName: String) -> some View {
        return DTKnowledgePointRow(
            point: point,
            moduleName: moduleName,
            store: store,
            courseID: courseID,
            courseTitle: resolvedTitle,
            isStale: detailLoadFailed
        )
    }

    private func masteryColor(_ fraction: Double?) -> Color {
        guard let fraction else { return Palette.dim }
        if fraction >= 0.8 { return Palette.ok }
        if fraction >= 0.5 { return Palette.accent }
        if fraction >= 0.25 { return Palette.warn }
        return Palette.danger
    }
}

private struct DTKnowledgePointSheetItem: Identifiable {
    let id = UUID()
    var point: DTKnowledgePoint
    let moduleName: String?
}

private struct DTKnowledgePointRow: View {
    let point: DTKnowledgePoint
    let moduleName: String?
    let store: DeepTutorStore
    let courseID: String
    let courseTitle: String
    let isStale: Bool
    @State private var selectedItem: DTKnowledgePointSheetItem?

    var body: some View {
        Button {
            selectedItem = DTKnowledgePointSheetItem(point: point, moduleName: moduleName)
        } label: {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xs) {
                    Text(point.displayName)
                        .font(Typo.bodyText).foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let type = DTFormat.knowledgeTypeText(point.type) {
                        Text(type)
                            .font(Typo.auxText).foregroundStyle(Palette.accent)
                            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                            .background(Palette.accent.opacity(0.12), in: Capsule())
                    }
                    Spacer(minLength: 0)
                    Text(point.masteryFraction.map { DTFormat.percent($0) } ?? "—")
                        .font(Typo.mono(11, .medium))
                        .foregroundStyle(masteryColor(point.masteryFraction))
                    Image(systemName: "chevron.right")
                        .font(Typo.ui(11))
                        .foregroundStyle(Palette.dim)
                }
                if let fraction = point.masteryFraction {
                    MeterBar(fraction: fraction,
                             color: masteryColor(fraction),
                             height: 5, showTicks: false)
                }
            }
            .padding(.vertical, 2)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(point.displayName)，掌握度 \(point.masteryFraction.map { DTFormat.percent($0) } ?? "—")")
        .accessibilityHint("打开知识点详情") 
        .sheet(item: $selectedItem) { item in
            DTKnowledgePointDetailSheet(
                item: Binding(
                    get: { selectedItem ?? item },
                    set: { selectedItem = $0 }
                ),
                store: store,
                courseID: courseID,
                courseTitle: courseTitle,
                isStale: isStale
            )
        }
        .onChange(of: point.masteryFraction) { _, _ in
            guard var current = selectedItem else { return }
            current.point = point
            selectedItem = current
        }
        .onChange(of: point.displayName) { _, _ in
            guard var current = selectedItem else { return }
            current.point = point
            selectedItem = current
        }
        .onChange(of: point.type) { _, _ in
            guard var current = selectedItem else { return }
            current.point = point
            selectedItem = current
        }
        .onChange(of: point.id?.value) { _, _ in
            guard var current = selectedItem else { return }
            current.point = point
            selectedItem = current
        }
    }

    private func masteryColor(_ fraction: Double?) -> Color {
        guard let fraction else { return Palette.dim }
        if fraction >= 0.8 { return Palette.ok }
        if fraction >= 0.5 { return Palette.accent }
        if fraction >= 0.25 { return Palette.warn }
        return Palette.danger
    }
}

private struct DTKnowledgePointDetailSheet: View {
    @Binding var item: DTKnowledgePointSheetItem
    let store: DeepTutorStore
    let courseID: String
    let courseTitle: String
    let isStale: Bool
    @Environment(\.dismiss) private var dismiss

    private var point: DTKnowledgePoint { item.point }
    private var pointIDValue: String? {
        guard let raw = point.id?.value.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }
    private var practiceCourseID: String? {
        courseID.isEmpty ? nil : courseID
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(point.displayName)
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)

                    if isStale {
                        Text("更新失败，显示的是上次数据")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let typeText = DTFormat.knowledgeTypeText(point.type) {
                        Text("类型：\(typeText)")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    } else {
                        Text("类型未知")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }

                    if let moduleName = item.moduleName,
                       !moduleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("所属模块：\(moduleName.trimmingCharacters(in: .whitespacesAndNewlines))")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    } else {
                        Text("所属模块未知")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }

                    if let fraction = point.masteryFraction {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("掌握度")
                                    .font(Typo.ui(13))
                                    .foregroundStyle(Palette.text)
                                Spacer()
                                Text(DTFormat.percent(fraction))
                                    .font(Typo.mono(12, .medium))
                                    .foregroundStyle(Palette.accent)
                            }
                            MeterBar(fraction: fraction,
                                     color: Palette.accent,
                                     height: 6, showTicks: false)
                        }
                    } else {
                        Text("掌握度未知")
                            .font(Typo.ui(13))
                            .foregroundStyle(Palette.dim)
                    }

                    if pointIDValue == nil {
                        Text("知识点信息不完整，将按名称练习相关题目")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .padding(Space.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.sm))
                    }

                    NavigationLink {
                        DTQuestionPracticeView(
                            store: store,
                            courseID: practiceCourseID,
                            courseTitle: courseTitle,
                            knowledgePointID: pointIDValue,
                            knowledgePointName: point.displayName
                        )
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "pencil")
                            Text("练本知识点题")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Palette.dim)
                        }
                        .font(Typo.ui(14, .medium))
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(Palette.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    NavigationLink {
                        DTNewChatView(
                            courseID: practiceCourseID,
                            courseTitle: courseTitle,
                            knowledgePointID: pointIDValue
                        )
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "bubble.left.and.bubble.right")
                            Text(pointIDValue == nil ? "问 DeepTutor" : "问 DeepTutor 这个知识点")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Palette.dim)
                        }
                        .font(Typo.ui(14, .medium))
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(Palette.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(Space.pageMargin)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("知识点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 对话页：气泡流 + 底部输入（键盘避让）

struct DTChatView: View {
    let session: DTSessionSummary
    @ObservedObject var store: DeepTutorStore
    @State private var loadedSessionID: String?
    @State private var draft = ""
    @State private var sendNotice: String?
    @State private var isSending = false
    @FocusState private var inputFocused: Bool

    private var sessionID: String { session.id?.value ?? "" }
    private var messages: [DTMessage] {
        loadedSessionID == sessionID && store.activeSessionID == sessionID ? store.messages : []
    }

    private var api: SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if loadedSessionID == sessionID, store.messageHasMoreBefore {
                        Button {
                            Task { await store.loadEarlierMessages(sessionID: sessionID) }
                        } label: {
                            Text(store.isLoadingEarlierMessages ? "加载中…" : "加载更早消息")
                                .font(Typo.ui(12, .medium))
                                .foregroundStyle(store.isLoadingEarlierMessages ? Palette.dim : Palette.accent)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 6)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(store.isLoadingEarlierMessages)
                    }
                    if messages.isEmpty {
                        if store.isLoadingMessages || (store.error == nil && (store.activeSessionID != sessionID || loadedSessionID != sessionID)) {
                            ATLoadingRow(text: "对话加载中…")
                                .padding(.top, Space.lg)
                        } else {
                            ATEmptyState(symbol: store.error != nil ? "exclamationmark.triangle" : "bubble.left.and.bubble.right", message: store.error != nil ? ((store.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "对话加载失败，请重试" : (store.error ?? "对话加载失败，请重试")) : (loadedSessionID == sessionID ? "还没有消息" : "对话加载中…"), actionTitle: store.error != nil ? "重试" : nil, action: store.error != nil ? {
                                Task {
                                    await store.loadMessages(sessionID: sessionID)
                                    if !Task.isCancelled, store.activeSessionID == sessionID, (store.error == nil || !store.messages.isEmpty) {
                                        loadedSessionID = sessionID
                                    }
                                }
                            } : nil)
                            .padding(.top, Space.lg)
                        }
                    }
                    if !messages.isEmpty, !store.isLoadingEarlierMessages, !store.isLoadingMessages, let error = store.error {
                        let trimmedError = error.trimmingCharacters(in: .whitespacesAndNewlines)
                        let prefix = store.messageHasMoreBefore ? "加载更早消息失败：" : "对话加载失败，显示本地记录："
                        Text(prefix + (trimmedError.isEmpty ? "请稍后重试" : trimmedError))
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(messages, id: \.stableID) { message in
                        bubble(message)
                    }
                    if isSending {
                        typingBubble
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("dt-chat-bottom")
                }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.sm)
                .padding(.bottom, Space.md)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.last?.stableID) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: isSending) { _, _ in
                scrollToBottom(proxy)
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle(session.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { inputBar }
        .task {
            await store.loadMessages(sessionID: sessionID)
            if !Task.isCancelled, store.activeSessionID == sessionID, (store.error == nil || !store.messages.isEmpty) {
                loadedSessionID = sessionID
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("dt-chat-bottom", anchor: .bottom)
    }

    private var typingBubble: some View {
        ATLoadingRow(text: "正在思考…")
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bubble(_ message: DTMessage) -> some View {
        let isUser = message.isUser
        let content = message.displayContent
        let timeText = DTFormat.time(message.createdAt?.value)
        return HStack(alignment: .top, spacing: 0) {
            if isUser { Spacer(minLength: 44) }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 3) {
                if let capability = message.capability, !capability.isEmpty, !isUser {
                    Text(capability)
                        .font(Typo.mono(11)).foregroundStyle(Palette.purple)
                }
                Text(content.isEmpty ? "（空消息）" : content)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, Space.xs)
                    .background(
                        isUser ? Palette.accent.opacity(0.22) : Palette.panel,
                        in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                            .strokeBorder(
                                isUser ? Palette.accent.opacity(0.35) : Palette.stroke,
                                lineWidth: 0.8
                            )
                    )
                if let t = timeText {
                    Text(t).font(Typo.mono(11)).foregroundStyle(Palette.dim)
                }
            }
            if !isUser { Spacer(minLength: 44) }
        }
        .frame(maxWidth: .infinity,
               alignment: isUser ? .trailing : .leading)
        .accessibilityLabel("\(isUser ? "我" : "DeepTutor")：\(content)")
    }

    /// 底部输入栏：safeAreaInset 随键盘上移避让；续聊发送带历史上下文。
    private var inputBar: some View {
        let trimmedDraft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 6) {
            if let notice = sendNotice {
                HStack(alignment: .top, spacing: 8) {
                    Label(notice, systemImage: "exclamationmark.triangle.fill")
                        .font(Typo.ui(12)).foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if !isSending && !trimmedDraft.isEmpty {
                        Button("重试") {
                            Task {
                                let isSameSession = loadedSessionID == sessionID && store.activeSessionID == sessionID
                                let hasUsableMessages = store.error == nil || !messages.isEmpty
                                if isSameSession, hasUsableMessages {
                                    await send()
                                } else if !sessionID.isEmpty, !store.isLoading {
                                    await store.loadMessages(sessionID: sessionID)
                                    if store.error == nil, store.activeSessionID == sessionID {
                                        loadedSessionID = sessionID
                                        sendNotice = nil
                                        await send()
                                    }
                                }
                            }
                        }
                        .font(Typo.ui(12, .medium))
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                LuxuryTextField("输入消息…", text: $draft)
                    .lineLimit(1...4)
                    .focused($inputFocused)
                    .disabled(isSending)
                Button {
                    Task { await send() }
                } label: {
                    if isSending {
                        ProgressView()
                            .frame(width: 32, height: 32)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(
                                trimmedDraft.isEmpty
                                    ? Palette.dim : Palette.accent
                            )
                    }
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .disabled(isSending || trimmedDraft.isEmpty)
                .accessibilityLabel(isSending ? "发送中" : "发送")
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.xs)
        .background(Palette.bg)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Palette.stroke)
                .frame(height: 0.5)
                .allowsHitTesting(false)
        }
    }

    @MainActor
    private func buildHistory() -> [[String: String]] {
        var picked: [[String: String]] = []
        var total = 0
        let maxCount = 20
        let maxItem = 4000
        let maxTotal = 16000
        for message in messages.reversed() {
            if picked.count >= maxCount { break }
            let role = message.isUser ? "user" : "assistant"
            let content = message.displayContent.trimmingCharacters(in: .whitespacesAndNewlines)
            if content.isEmpty { continue }
            let truncated = String(content.prefix(maxItem))
            if truncated.isEmpty { continue }
            let remaining = maxTotal - total
            if remaining <= 0 { break }
            let piece = truncated.count > remaining
                ? String(truncated.prefix(remaining))
                : truncated
            if piece.isEmpty { break }
            picked.append(["role": role, "content": piece])
            total += piece.count
        }
        return Array(picked.reversed())
    }

    @MainActor
    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        guard text.count <= 4000 else {
            sendNotice = "消息太长，最多 4000 字"
            return
        }
        let sessionID = session.id?.value ?? ""
        guard !sessionID.isEmpty else {
            sendNotice = "对话标识缺失"
            return
        }
        guard let api else {
            sendNotice = "尚未配置服务器"
            return
        }
        guard !store.isLoading else {
            sendNotice = "消息加载中，请稍候"
            return
        }
        let isSameSession = loadedSessionID == sessionID && store.activeSessionID == sessionID
        let hasUsableMessages = store.error == nil || !messages.isEmpty
        guard isSameSession, hasUsableMessages else {
            sendNotice = "消息尚未加载，请先重试"
            return
        }

        let originalDraft = draft
        let history = buildHistory()
        let sessionCourseTitleRaw = session.courseTitle?.value
        let sessionCourseTitle = sessionCourseTitleRaw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let courseTitleSource: String
        if let sessionCourseTitle, !sessionCourseTitle.isEmpty {
            courseTitleSource = sessionCourseTitle
        } else {
            courseTitleSource = ""
        }
        let courseTitle = String(courseTitleSource.prefix(200))

        sendNotice = nil
        isSending = true
        let localUserID = store.appendLocalMessage(sessionID: sessionID, role: "user", content: text)
        draft = ""

        var payload: [String: Any] = [
            "message": text,
            "history": history,
            "session_id": sessionID,
        ]
        if !courseTitle.isEmpty {
            payload["course_title"] = courseTitle
        }
        if let courseID = session.courseID?.value, !courseID.isEmpty {
            payload["course_id"] = courseID
        }
        if let knowledgePointID = session.knowledgePointID?.value, !knowledgePointID.isEmpty {
            payload["knowledge_point_id"] = knowledgePointID
        }
        do {
            let r: (data: DTChatResponse, meta: SuperAppMeta?) = try await api.post(
                SuperAppEndpoint.dtChat,
                body: payload,
                timeout: 180
            )
            if !r.data.ok {
                if let reply = r.data.reply,
                   !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    store.appendLocalMessage(sessionID: sessionID, role: "assistant", content: reply)
                    let rawError = (r.data.error?.displayText ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    sendNotice = "回复已生成但未保存：" + (rawError.isEmpty ? "会话落库失败" : rawError)
                } else {
                    store.removeLocalMessage(sessionID: sessionID, localID: localUserID)
                    draft = originalDraft
                    let rawError = (r.data.error?.displayText ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    sendNotice = rawError.isEmpty ? "对话失败，请重试" : rawError
                }
            } else if let reply = r.data.reply,
                      !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                store.appendLocalMessage(sessionID: sessionID, role: "assistant", content: reply)
            } else {
                sendNotice = "发送结果未知，请核对是否已送达"
            }
        } catch {
            if Task.isCancelled {
                sendNotice = "发送结果未知，请核对是否已送达"
                isSending = false
                return
            }
            let rawMessage = ((error as? SuperAppAPIError)?.message ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if rawMessage.isEmpty {
                sendNotice = "发送结果未知，请核对是否已送达"
            } else {
                store.removeLocalMessage(sessionID: sessionID, localID: localUserID)
                draft = originalDraft
                sendNotice = rawMessage
            }
        }
        isSending = false
    }
}

// MARK: - 题卡练习：全屏卡片、点选判对错、翻面看解析

enum DTQuestionFilter: String, CaseIterable, Identifiable {
    case all, due, mistake
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "全部"
        case .due: return "到期"
        case .mistake: return "错题"
        }
    }
}

struct DTQuestionPracticeView: View {
    @ObservedObject var store: DeepTutorStore
    private let courseID: String?
    private let courseTitle: String?
    private let knowledgePointID: String?
    private let knowledgePointName: String?

    @SceneStorage("perf3.deeptutor.practice.filter") private var filterRaw: String = DTQuestionFilter.due.rawValue
    @SceneStorage("perf3.deeptutor.practice.context") private var practiceContextKey = ""
    @SceneStorage("perf3.deeptutor.practice.index") private var index = 0
    @SceneStorage("perf3.deeptutor.practice.selectedKey") private var selectedKey: String?
    @SceneStorage("perf3.deeptutor.practice.draftAnswer") private var draftAnswer = ""
    @SceneStorage("perf3.deeptutor.practice.revealedReference") private var revealedReference = false
    @State private var submitState: SubmitState = .answering
    @State private var pendingRequestID: String?
    @State private var pendingAnswer: String?
    @State private var pendingRating: String?
    @SceneStorage("perf3.deeptutor.practice.scoredCount") private var scoredCount = 0
    @SceneStorage("perf3.deeptutor.practice.correctCount") private var correctCount = 0
    @SceneStorage("perf3.deeptutor.practice.unscoredCount") private var unscoredCount = 0
    @SceneStorage("perf3.deeptutor.practice.finished") private var finished = false
    @SceneStorage("perf3.deeptutor.practice.totalQuestionCount") private var totalQuestionCount = 0
    @State private var didRefreshSummary = false
    @State private var questionShownAt = Date()

    private enum SubmitState {
        case answering
        case submitting
        case result(DTPracticeReviewResponse)
        case failed(String)
    }

    private struct SchedulePill: Identifiable {
        let id: String
        let text: String
        let color: Color
    }

    init(store: DeepTutorStore, courseID: String? = nil, courseTitle: String? = nil, knowledgePointID: String? = nil, knowledgePointName: String? = nil) {
        self._store = ObservedObject(wrappedValue: store)
        self.courseID = courseID
        self.courseTitle = courseTitle
        self.knowledgePointID = knowledgePointID
        self.knowledgePointName = knowledgePointName
    }

    private var filter: DTQuestionFilter {
        DTQuestionFilter(rawValue: filterRaw) ?? .due
    }

    private var filterBinding: Binding<DTQuestionFilter> {
        Binding(
            get: { filter },
            set: { filterRaw = $0.rawValue }
        )
    }

    private var questions: [DTQuestion] { store.questions }
    private var current: DTQuestion? {
        questions.indices.contains(index) ? questions[index] : nil
    }
    private var isSubmitting: Bool {
        if case .submitting = submitState { return true }
        return false
    }
    private var resultResponse: DTPracticeReviewResponse? {
        if case .result(let response) = submitState { return response }
        return nil
    }
    private var failureMessage: String? {
        if case .failed(let message) = submitState { return message }
        return nil
    }
    private var canChangeSelection: Bool {
        switch submitState {
        case .answering, .failed: return true
        case .submitting, .result: return false
        }
    }
    private var hasKnowledgePointContext: Bool {
        let idText = knowledgePointID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let nameText = knowledgePointName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !idText.isEmpty || !nameText.isEmpty
    }

    var body: some View {
        let context = [filterRaw, courseID ?? "", knowledgePointID ?? "", knowledgePointName ?? ""].joined(separator: "|")
        let hasCurrentSignature = practiceContextKey.hasPrefix(context + "||DTCTX||")
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                Picker("题卡范围", selection: filterBinding) {
                    ForEach(DTQuestionFilter.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(isSubmitting)

                let hasStaleQuestionData = didInitialPracticeLoad && current != nil && hasCurrentSignature
                let shouldShowStaleBanner = store.error != nil && !finished && !store.isLoading && hasStaleQuestionData
                if shouldShowStaleBanner, let error = store.error {
                    let trimmedError = error.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text("以下为上次加载的题卡：" + (trimmedError.isEmpty ? "题卡加载失败，请重试" : trimmedError))
                        .font(Typo.ui(12, .medium))
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if hasKnowledgePointContext {
                    if let kpName = knowledgePointName?.trimmingCharacters(in: .whitespacesAndNewlines), !kpName.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "target")
                                .font(Typo.ui(12))
                                .foregroundStyle(Palette.accent)
                            Text("知识点：\(kpName)")
                                .font(Typo.ui(13, .medium))
                                .foregroundStyle(Palette.text)
                        }
                    }
                    if !didInitialPracticeLoad {
                        ATLoadingRow(text: "正在加载题卡…")
                    } else if store.error == nil, hasCurrentSignature, let filtered = store.questionsKPFiltered {
                        if filtered {
                            Text("已按知识点过滤")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.ok)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Palette.ok.opacity(0.12), in: Capsule())
                        } else {
                            Text((courseID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "这个知识点还没有专属题，下面是全部题目" : "这个知识点还没有专属题，下面是本课题目")
                                .font(Typo.ui(12, .medium))
                                .foregroundStyle(Palette.warn)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Palette.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                        }
                    }
                }

                if finished && didInitialPracticeLoad && hasCurrentSignature {
                    summaryPanel
                } else if !didInitialPracticeLoad {
                    if !hasKnowledgePointContext {
                        ATLoadingRow(text: "题卡加载中…")
                    }
                } else if let question = current, hasCurrentSignature {
                    progressRow
                    questionCard(question)
                    if let response = resultResponse {
                        resultPanel(response, question: question)
                        nextRow()
                    } else if let message = failureMessage {
                        failurePanel(message, question: question)
                    } else {
                        actionArea(question)
                    }
                } else if store.error != nil {
                    ATEmptyState(symbol: "exclamationmark.triangle", message: ((store.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "题卡加载失败，请重试" : (store.error ?? "题卡加载失败，请重试")), actionTitle: "重试", action: { Task { await loadInitial() } })
                } else if !hasCurrentSignature {
                    ATLoadingRow(text: "题卡加载中…")
                } else {
                    emptyPanel
                }
            }
            .padding(.horizontal, Space.pageMargin)
            .padding(.top, Space.sm)
            .padding(.bottom, 100)
        }
        .scrollIndicators(.hidden)
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle(courseTitle.flatMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        } ?? "题卡练习")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadInitial() }
        .onChange(of: filter) { _, _ in
            Task { await reload() }
        }
        .onChange(of: courseID) { _, _ in
            Task { await reload() }
        }
        .onChange(of: knowledgePointID) { _, _ in
            Task { await reload() }
        }
        .onChange(of: knowledgePointName) { _, _ in
            Task { await reload() }
        }
        .onChange(of: finished) { _, newValue in
            if newValue {
                Task { await refreshSummaryIfNeeded() }
            }
        }
    }

    @State private var didInitialPracticeLoad = false

    @MainActor
    private func loadInitial() async {
        didInitialPracticeLoad = false
        let context = [filterRaw, courseID ?? "", knowledgePointID ?? "", knowledgePointName ?? ""].joined(separator: "|")
        let contextPrefix = context + "||DTCTX||"
        let storedContext = practiceContextKey
        let sameContext = storedContext == context || storedContext.hasPrefix(contextPrefix)
        let previousSignature: String? = storedContext.hasPrefix(contextPrefix)
            ? String(storedContext.dropFirst(contextPrefix.count))
            : nil
        if !sameContext {
            didInitialPracticeLoad = false
            practiceContextKey = context
            index = 0
            selectedKey = nil
            draftAnswer = ""
            revealedReference = false
            submitState = .answering
            pendingRequestID = nil
            pendingAnswer = nil
            pendingRating = nil
            scoredCount = 0
            correctCount = 0
            unscoredCount = 0
            finished = false
            didRefreshSummary = false
            totalQuestionCount = 0
            resetQuestionState()
        }
        await store.loadQuestions(
            filter: filter.rawValue,
            type: nil,
            course: courseID,
            limit: 50,
            knowledgePointID: knowledgePointID,
            knowledgePointName: knowledgePointName
        )
        if store.error == nil {
            let signature = store.questions.map { (question: DTQuestion) -> String in
                let optionKeys = question.options.map { (option: DTOption) -> String in
                    return option.key
                }.joined(separator: ",")
                return String(question.displayQuestion.prefix(120)) + "|" + optionKeys
            }.joined(separator: "||DTQ||")
            practiceContextKey = contextPrefix + signature
            let questionSetChanged: Bool
            if let previousSignature {
                questionSetChanged = previousSignature != signature
            } else {
                questionSetChanged = true
            }
            let previousTotal = totalQuestionCount
            totalQuestionCount = store.questions.count
            if questionSetChanged || index >= store.questions.count || store.questions.count != previousTotal {
                index = 0
                scoredCount = 0
                correctCount = 0
                unscoredCount = 0
                finished = false
                didRefreshSummary = false
                resetQuestionState()
            }
            if scoredCount + unscoredCount > index {
                if index + 1 >= store.questions.count {
                    finished = true
                } else {
                    index += 1
                    finished = false
                    resetQuestionState()
                }
            }
        } else {
            finished = false
            didRefreshSummary = false
        }
        didInitialPracticeLoad = true
        questionShownAt = Date()
    }

    @MainActor
    private func reload() async {
        let context = [filterRaw, courseID ?? "", knowledgePointID ?? "", knowledgePointName ?? ""].joined(separator: "|")
        let contextPrefix = context + "||DTCTX||"
        let storedContext = practiceContextKey
        let sameContext = storedContext == context || storedContext.hasPrefix(contextPrefix)
        if !sameContext {
            practiceContextKey = context
        }
        didInitialPracticeLoad = false
        index = 0
        selectedKey = nil
        draftAnswer = ""
        revealedReference = false
        submitState = .answering
        pendingRequestID = nil
        pendingAnswer = nil
        pendingRating = nil
        pendingResponseTime = nil
        finished = false
        didRefreshSummary = false
        questionShownAt = Date()
        await store.loadQuestions(
            filter: filter.rawValue,
            type: nil,
            course: courseID,
            limit: 50,
            knowledgePointID: knowledgePointID,
            knowledgePointName: knowledgePointName
        )
        if store.error == nil {
            scoredCount = 0
            correctCount = 0
            unscoredCount = 0
            totalQuestionCount = store.questions.count
            let signature = store.questions.map { (question: DTQuestion) -> String in
                let optionKeys = question.options.map { (option: DTOption) -> String in
                    return option.key
                }.joined(separator: ",")
                return String(question.displayQuestion.prefix(120)) + "|" + optionKeys
            }.joined(separator: "||DTQ||")
            practiceContextKey = contextPrefix + signature
        }
        didInitialPracticeLoad = true
        questionShownAt = Date()
    }

    @State private var pendingResponseTime: Double? = nil

    private func resetQuestionState() {
        selectedKey = nil
        draftAnswer = ""
        revealedReference = false
        submitState = .answering
        pendingRequestID = nil
        pendingAnswer = nil
        pendingRating = nil
        pendingResponseTime = nil
        questionShownAt = Date()
    }

    private func advance() {
        if index + 1 >= questions.count {
            finished = true
        } else {
            index += 1
            resetQuestionState()
        }
    }

    private func skipCurrent() {
        unscoredCount += 1
        advance()
    }

    @MainActor
    private func refreshSummaryIfNeeded() async {
        guard !didRefreshSummary else { return }
        didRefreshSummary = true
        await store.loadOverview()
        let overviewFailure = store.overviewError
        await store.loadQuestions(
            filter: filter.rawValue,
            type: nil,
            course: courseID,
            limit: 50,
            knowledgePointID: knowledgePointID,
            knowledgePointName: knowledgePointName
        )
        let questionsError = store.error
        let courseError: String?
        if let courseID, !courseID.isEmpty {
            await store.loadCourse(id: courseID)
            courseError = store.error
        } else {
            courseError = nil
        }
        let summaryErrors: [String] = [questionsError, overviewFailure, courseError].compactMap { (value: String?) -> String? in
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "请稍后重试" : trimmed
        }
        let uniqueErrors = summaryErrors.reduce(into: [String]()) { (result, value) in
            if !result.contains(value) { result.append(value) }
        }
        store.error = uniqueErrors.isEmpty ? nil : uniqueErrors.joined(separator: "；")
    }

    private var progressRow: some View {
        let resolved = resultResponse != nil
        let fraction: Double? = questions.isEmpty ? nil
            : Double(index + (resolved ? 1 : 0)) / Double(questions.count)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Text(questions.isEmpty ? "题数未知" : "\(index + 1)/\(questions.count)" + (store.error != nil ? "（上次数据）" : ""))
                    .font(Typo.mono(13, .semibold))
                    .foregroundStyle(Palette.text)
                Text(filter.label)
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.accent)
                Spacer(minLength: 0)
                Text(questions.isEmpty ? "已计分未知 · 答对未知" : ("已计分 \(scoredCount) · 答对 \(correctCount)" + (store.error != nil ? "（上次数据）" : "")))
                    .font(Typo.mono(11))
                    .foregroundStyle(Palette.dim)
            }
            if let fraction {
                MeterBar(
                    fraction: fraction,
                    color: Palette.accent,
                    height: 5,
                    showTicks: false
                )
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(questions.isEmpty ? "题数未知" : "\(index + 1) / \(questions.count)" + (store.error != nil ? "（上次数据）" : ""))
    }

    @ViewBuilder
    private var emptyPanel: some View {
        if !didInitialPracticeLoad {
            ATLoadingRow(text: "题卡加载中…")
        } else {
            let hasError = store.error != nil
            let trimmedError = store.error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            ATEmptyState(
                symbol: hasError ? "exclamationmark.triangle" : "rectangle.stack",
                message: hasError ? (trimmedError.isEmpty ? "题卡加载失败，请重试" : trimmedError) : "这个范围暂时没有题卡。",
                actionTitle: hasError ? "重试" : nil,
                action: hasError ? { Task { await loadInitial() } } : nil
            )
        }
    }

    private var summaryPanel: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                SectionHeader(title: "本轮完成",
                              trailing: filter.label + (store.error != nil ? " · 上次数据" : ""),
                              symbol: "flag.checkered")
                Text(totalQuestionCount > 0 ? "共 \(totalQuestionCount) 题" + (store.error != nil ? "（上次数据）" : "") : "题数未知")
                    .font(Typo.ui(14, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.text)
                if totalQuestionCount > 0 {
                    HStack(spacing: 10) {
                        DTStatCell(value: scoredCount, label: "已计分",
                                   color: Palette.accent)
                        DTStatCell(value: correctCount, label: "答对",
                                   color: Palette.ok)
                        DTStatCell(value: unscoredCount, label: "未计分",
                                   color: Palette.warn)
                    }
                }
                if scoredCount > 0 {
                    Text("答对率 \(DTFormat.percent(Double(correctCount) / Double(scoredCount)))" + (store.error != nil ? "（上次数据）" : ""))
                        .font(Typo.ui(13))
                        .foregroundStyle(Palette.dim)
                }
                if let error = store.error {
                    let trimmedError = error.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text("汇总刷新失败：" + (trimmedError.isEmpty ? "请稍后重试" : trimmedError))
                        .font(Typo.ui(12, .medium))
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                actionButton(title: "重新开始",
                             systemImage: "arrow.counterclockwise",
                             color: Palette.accent) {
                    Task { await reload() }
                }
            }
        }
    }

    private func questionCard(_ question: DTQuestion) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.md) {
                cardMeta(question)
                Text(question.displayQuestion)
                    .font(Typo.moduleTitle)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                sourceLine(question)
                if question.options.isEmpty {
                    shortAnswerInput(question)
                } else {
                    ForEach(question.options, id: \.key) { option in
                        optionRow(question, option: option)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func cardMeta(_ question: DTQuestion) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let type = question.displayType?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !type.isEmpty {
                    metaPill(type, Palette.purple)
                }
                if let difficulty = question.difficulty?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !difficulty.isEmpty {
                    metaPill("难度 \(difficulty)", Palette.warn)
                }
                if let kp = question.knowledgePointName?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !kp.isEmpty {
                    metaPill(kp, Palette.accent)
                }
                if let attempt = question.attemptCount {
                    metaPill("作答 \(attempt) 次", Palette.dim)
                }
                if let streak = question.practice?.streak, streak > 0 {
                    metaPill("连对 \(streak)", Palette.ok)
                }
                if let result = question.result?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !result.isEmpty {
                    metaPill("上次：\(result)", Palette.dim)
                }
            }
        }
    }

    private func metaPill(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(Typo.auxText)
            .foregroundStyle(color)
            .padding(.horizontal, Space.xs)
            .padding(.vertical, Space.xxs)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func sourceLine(_ question: DTQuestion) -> some View {
        let parts = [question.materialTitle, question.sectionTitle]
            .compactMap { (value: String?) -> String? in value }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return Group {
            if !parts.isEmpty {
                Text(parts.joined(separator: " · "))
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func optionRow(_ question: DTQuestion, option: DTOption) -> some View {
        let gradedResponse: DTPracticeReviewResponse? = {
            if let response = resultResponse, response.isCorrect != nil {
                return response
            }
            return nil
        }()
        let correctKey = gradedResponse.flatMap {
            revealedCorrectKey(question: question, response: $0)
        }
        let isSelected = selectedKey == option.key
        let isCorrectOption = correctKey != nil && correctKey == option.key
        let isWrongSelected = gradedResponse != nil
            && correctKey != nil
            && gradedResponse?.isCorrect == false
            && isSelected
            && correctKey != option.key
        let border: Color = isCorrectOption ? Palette.ok
            : (isWrongSelected ? Palette.danger
               : (isSelected ? Palette.accent : Palette.stroke))
        let fill: Color = isCorrectOption ? Palette.ok.opacity(0.14)
            : (isWrongSelected ? Palette.danger.opacity(0.14)
               : (isSelected ? Palette.accent.opacity(0.12)
                  : Palette.fieldBackground))
        let keyColor: Color = isCorrectOption ? Palette.ok
            : (isWrongSelected ? Palette.danger : Palette.accent)
        let interactive = question.reviewEntryID != nil && canChangeSelection

        return Button {
            selectOption(option.key, question: question)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(option.key)
                    .font(Typo.mono(13, .bold))
                    .foregroundStyle(keyColor)
                    .frame(width: 22, height: 22)
                    .background(keyColor.opacity(0.14), in: Circle())
                Text(option.label)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isCorrectOption {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Palette.ok)
                } else if isWrongSelected {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.danger)
                } else if isSelected {
                    Image(systemName: "circle.inset.filled")
                        .foregroundStyle(Palette.accent)
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(border, lineWidth: (isCorrectOption || isWrongSelected || isSelected) ? 1.4 : 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!interactive)
        .opacity(interactive ? 1 : 0.72)
        .accessibilityLabel("\(option.key)，\(option.label)")
        .accessibilityValue(isCorrectOption ? "正确答案" : (isWrongSelected ? "选择错误" : (isSelected ? "已选择" : "未选择")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func shortAnswerInput(_ question: DTQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {

            LuxuryTextEditor("写下你的答案…", text: $draftAnswer, minHeight: 110)
                .disabled(isSubmitting || resultResponse != nil)
                .onChange(of: draftAnswer) { _, _ in
                    if case .failed = submitState {
                        pendingRequestID = nil
                        pendingAnswer = nil
                        pendingRating = nil
                        submitState = .answering
                    }
                }
            if resultResponse == nil {
                if revealedReference {
                    referencePanel(question)
                } else {
                    actionButton(title: "查看参考答案",
                                 systemImage: "eye.fill",
                                 color: Palette.accent,
                                 disabled: isSubmitting) {
                        revealedReference = true
                    }
                }
            }
        }
    }

    private func referencePanel(_ question: DTQuestion) -> some View {
        let correct = question.correctAnswer?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let explanation = question.explanation?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text("参考答案")
                .font(Typo.ui(12, .semibold))
                .foregroundStyle(Palette.dim)
            if let correct = correct {
                if correct.isEmpty {
                    Text("还没有参考答案")
                        .font(Typo.ui(13))
                        .foregroundStyle(Palette.warn)
                } else {
                    Text(correct)
                        .font(Typo.ui(14, .semibold))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("参考答案未知")
                    .font(Typo.ui(13))
                    .foregroundStyle(Palette.warn)
            }
            if let explanation = explanation {
                if explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("还没有解析。")
                        .font(Typo.ui(13))
                        .foregroundStyle(Palette.dim)
                } else {
                    Text(explanation)
                        .font(Typo.ui(13))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("解析未知")
                    .font(Typo.ui(13))
                    .foregroundStyle(Palette.dim)
            }
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.fieldBackground,
                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(Palette.stroke, lineWidth: 0.8)
        )
    }

    @ViewBuilder
    private func actionArea(_ question: DTQuestion) -> some View {
        if question.reviewEntryID == nil {
            missingEntryPanel()
        } else if isSubmitting {
            submittingPanel()
        } else if question.options.isEmpty {
            selfAssessArea(question)
        } else {
            actionButton(title: "提交答案",
                         systemImage: "paperplane.fill",
                         color: Palette.accent,
                         disabled: selectedKey == nil) {
                submitChoice(question)
            }
        }
    }

    private func missingEntryPanel() -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("缺少题目标识，无法计分",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(Typo.ui(14, .semibold))
                    .foregroundStyle(Palette.warn)

                actionButton(title: "跳过",
                             systemImage: "forward.end.fill",
                             color: Palette.warn) {
                    skipCurrent()
                }
            }
        }
    }

    private func submittingPanel() -> some View {
        ATLoadingRow(text: "提交中…")
    }

    @ViewBuilder
    private func selfAssessArea(_ question: DTQuestion) -> some View {
        if revealedReference {
            VStack(alignment: .leading, spacing: 8) {
                if draftAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("还没写答案。")
                        .font(Typo.ui(12))
                        .foregroundStyle(Palette.warn)
                }
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    actionButton(title: "完全不会",
                                 systemImage: "xmark.circle",
                                 color: Palette.danger,
                                 disabled: isSubmitting) {
                        submitShortAnswer(rating: "again", question: question)
                    }
                    actionButton(title: "想起但吃力",
                                 systemImage: "questionmark.circle",
                                 color: Palette.warn,
                                 disabled: isSubmitting) {
                        submitShortAnswer(rating: "hard", question: question)
                    }
                    actionButton(title: "正常答对",
                                 systemImage: "checkmark.circle",
                                 color: Palette.ok,
                                 disabled: isSubmitting) {
                        submitShortAnswer(rating: "good", question: question)
                    }
                    actionButton(title: "秒答",
                                 systemImage: "bolt.fill",
                                 color: Palette.accent,
                                 disabled: isSubmitting) {
                        submitShortAnswer(rating: "easy", question: question)
                    }
                }
            }
        }
    }

    private func failurePanel(_ message: String, question: DTQuestion) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("提交失败", systemImage: "exclamationmark.triangle.fill")
                    .font(Typo.ui(14, .semibold))
                    .foregroundStyle(Palette.danger)
                Text(message)
                    .font(Typo.ui(13))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    actionButton(title: "重试提交",
                                 systemImage: "arrow.clockwise",
                                 color: Palette.accent) {
                        retrySubmit(question: question)
                    }
                    actionButton(title: "跳过本题",
                                 systemImage: "forward.end.fill",
                                 color: Palette.warn) {
                        skipCurrent()
                    }
                }
            }
        }
    }

    private func resultPanel(_ response: DTPracticeReviewResponse,
                             question: DTQuestion) -> some View {
        ATCard {
            VStack(alignment: .leading, spacing: 12) {
                resultBanner(response)
                if let correct = resolvedCorrectAnswer(response, question: question) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(Palette.ok)
                        Text("正确答案：\(correct)")
                            .font(Typo.ui(15, .semibold))
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if response.correctAnswer == nil && question.correctAnswer == nil {
                    Text("正确答案未知")
                        .font(Typo.ui(14, .medium))
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("还没有参考答案")
                        .font(Typo.ui(14, .medium))
                        .foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(resolvedExplanation(response, question: question))
                    .font(Typo.ui(14))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let practice = response.practice {
                    practiceSchedule(practice)
                }
            }
        }
    }

    private func resultTint(_ response: DTPracticeReviewResponse) -> Color {
        if response.isCorrect == true { return Palette.ok }
        if response.isCorrect == false { return Palette.danger }
        return Palette.accent
    }

    private func resultBanner(_ response: DTPracticeReviewResponse) -> some View {
        let isCorrect = response.isCorrect
        let title = isCorrect == true ? "回答正确"
            : (isCorrect == false ? "回答错误" : "已提交，未计分")
        let symbol = isCorrect == true ? "checkmark.seal.fill"
            : (isCorrect == false ? "xmark.seal.fill" : "info.circle.fill")
        let color = isCorrect == true ? Palette.ok
            : (isCorrect == false ? Palette.danger : Palette.accent)
        return Label(title, systemImage: symbol)
            .font(Typo.ui(15, .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    private func resolvedCorrectAnswer(_ response: DTPracticeReviewResponse,
                                       question: DTQuestion) -> String? {
        if let s = response.correctAnswer?
            .trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return s
        }
        if let s = question.correctAnswer?
            .trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return s
        }
        return nil
    }

    private func resolvedExplanation(_ response: DTPracticeReviewResponse,
                                     question: DTQuestion) -> String {
        if let s = response.explanation?
            .trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return s
        }
        if let s = question.explanation?
            .trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return s
        }
        if response.explanation == nil && question.explanation == nil {
            return "解析未知"
        }
        return "还没有解析。"
    }

    private func practiceSchedule(_ practice: DTPracticeState) -> some View {
        var items: [SchedulePill] = []
        if let due = practice.dueAt, !due.isEmpty {
            if let dueText = formatDue(due) {
                items.append(SchedulePill(id: "due",
                                          text: "下次到期 \(dueText)",
                                          color: Palette.accent))
            } else {
                items.append(SchedulePill(id: "due",
                                          text: "下次到期未知",
                                          color: Palette.warn))
            }
        }
        if let interval = practice.intervalDays, interval > 0 {
            items.append(SchedulePill(id: "interval",
                                      text: "间隔 \(formatInterval(interval)) 天",
                                      color: Palette.purple))
        }
        if let streak = practice.streak, streak > 0 {
            items.append(SchedulePill(id: "streak",
                                      text: "连对 \(streak)",
                                      color: Palette.ok))
        }
        if practice.isMistake == true {
            items.append(SchedulePill(id: "mistake",
                                      text: "已加入错题",
                                      color: Palette.danger))
        }
        return Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("复习安排")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.dim)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 110), spacing: 6)],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(items) { item in
                            Text(item.text)
                                .font(Typo.auxText)
                                .monospacedDigit()
                                .foregroundStyle(item.color)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(item.color.opacity(0.12), in: Capsule())
                        }
                    }
                }
            }
        }
    }

    private func formatDue(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let epoch = Double(trimmed), epoch <= 0 {
            return nil
        }
        if trimmed.hasPrefix("1970-01-01") {
            return nil
        }
        if let formatted = DTFormat.time(trimmed) {
            return formatted
        }
        return trimmed.count > 20 ? String(trimmed.prefix(20)) + "…" : trimmed
    }

    private func formatInterval(_ days: Double) -> String {
        if days.rounded() == days {
            return String(format: "%.0f", days)
        }
        if days < 0.05 {
            return "<0.1"
        }
        return String(format: "%.1f", days)
    }

    private func nextRow() -> some View {
        actionButton(title: index + 1 >= questions.count ? "完成" : "下一题",
                     systemImage: "chevron.right",
                     color: Palette.accent) {
            advance()
        }
    }

    private func revealedCorrectKey(question: DTQuestion,
                                    response: DTPracticeReviewResponse) -> String? {
        let raw = [response.correctAnswer, question.correctAnswer]
            .compactMap { value -> String? in
                value?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .first { !$0.isEmpty } ?? ""
        guard !raw.isEmpty else {
            return nil
        }
        if let hit = question.options.first(where: {
            $0.key.caseInsensitiveCompare(raw) == .orderedSame
        }) {
            return hit.key
        }
        if let hit = question.options.first(where: {
            $0.label.trimmingCharacters(in: .whitespacesAndNewlines) == raw
        }) {
            return hit.key
        }
        return nil
    }

    private func selectOption(_ key: String, question: DTQuestion) {
        guard question.reviewEntryID != nil else { return }
        switch submitState {
        case .answering:
            selectedKey = key
        case .failed:
            selectedKey = key
            pendingRequestID = nil
            pendingAnswer = nil
            pendingRating = nil
            submitState = .answering
        case .submitting, .result:
            return
        }
    }

    private func submitChoice(_ question: DTQuestion) {
        guard case .answering = submitState else { return }
        guard let entryID = question.reviewEntryID, let key = selectedKey else { return }
        let requestID = pendingRequestID ?? UUID().uuidString
        pendingRequestID = requestID
        pendingAnswer = key
        pendingRating = "good" // choice 由服务端判分，rating 仅为契约占位
        let elapsed = max(0, Date().timeIntervalSince(questionShownAt))
        pendingResponseTime = elapsed
        submitState = .submitting
        Task {
            await performSubmit(
                entryID: entryID,
                answer: key,
                rating: "good",
                requestID: requestID,
                responseTime: elapsed
            )
        }
    }

    private func submitShortAnswer(rating: String, question: DTQuestion) {
        guard case .answering = submitState else { return }
        guard let entryID = question.reviewEntryID else { return }
        let answer = draftAnswer
        let requestID = pendingRequestID ?? UUID().uuidString
        pendingRequestID = requestID
        pendingAnswer = answer
        pendingRating = rating
        let elapsed = max(0, Date().timeIntervalSince(questionShownAt))
        pendingResponseTime = elapsed
        submitState = .submitting
        Task {
            await performSubmit(
                entryID: entryID,
                answer: answer,
                rating: rating,
                requestID: requestID,
                responseTime: elapsed
            )
        }
    }

    private func retrySubmit(question: DTQuestion) {
        guard case .failed = submitState else { return }
        guard let entryID = question.reviewEntryID else { return }
        guard let requestID = pendingRequestID else { return }
        guard let answer = pendingAnswer else { return }
        guard let rating = pendingRating else { return }
        guard let elapsed = pendingResponseTime else { return }
        submitState = .submitting
        Task {
            await performSubmit(
                entryID: entryID,
                answer: answer,
                rating: rating,
                requestID: requestID,
                responseTime: elapsed
            )
        }
    }

    @MainActor
    private func performSubmit(entryID: String,
                               answer: String,
                               rating: String,
                               requestID: String,
                               responseTime: Double) async {
        do {
            let response = try await store.submitPracticeReview(
                entryID: entryID,
                answer: answer,
                rating: rating,
                clientRequestID: requestID,
                responseTime: responseTime
            )
            guard pendingRequestID == requestID else { return }
            if response.ok != true || response.error != nil {
                let rawError = (response.error?.displayText ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let message = rawError.isEmpty
                    ? "服务端未接受这次提交，请稍后重试。"
                    : rawError
                submitState = .failed(message)
                return
            }
            submitState = .result(response)
            if response.isCorrect == nil {
                unscoredCount += 1
            } else {
                scoredCount += 1
                if response.isCorrect == true {
                    correctCount += 1
                }
            }
            pendingRequestID = nil
            pendingAnswer = nil
            pendingRating = nil
            pendingResponseTime = nil
            selectedKey = nil
            draftAnswer = ""
        } catch {
            guard pendingRequestID == requestID else { return }
            let message: String
            if let apiError = error as? SuperAppAPIError {
                let trimmed = apiError.message.trimmingCharacters(in: .whitespacesAndNewlines)
                message = trimmed.isEmpty ? "提交失败，请重试" : trimmed
            } else {
                let trimmed = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                message = trimmed.isEmpty ? "提交失败，请重试" : trimmed
            }
            submitState = .failed(message)
        }
    }

    private func actionButton(title: String,
                              systemImage: String,
                              color: Color,
                              disabled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(Typo.ui(14, .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.sm)
                .frame(minHeight: 44)
                .background(
                    color.opacity(disabled ? 0.08 : 0.16),
                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                )
                .foregroundStyle(disabled ? Palette.dim : Palette.text)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

// MARK: - 端点常量（对话与资料）
extension SuperAppEndpoint {
    static let dtChat  = base + "/learning/dt/chat"
    static let dtBooks = base + "/learning/dt/books"
    static let dtBookContent = base + "/learning/dt/book-content"
}

// MARK: - 对话模型

struct DTChatMessage: Identifiable, Equatable {
    let id: UUID
    let role: String
    let content: String

    init(role: String, content: String) {
        self.id = UUID()
        self.role = role
        self.content = content
    }

    var isUser: Bool { role == "user" }
}

struct DTChatResponse: Decodable {
    let ok: Bool
    let reply: String?
    let error: SuperAppErrorPayload?
    let session_id: String?
}

// MARK: - DTNewChatView

struct DTNewChatView: View {
    @StateObject private var courseStore = DeepTutorStore()
    @State private var messages: [DTChatMessage] = []
    @State private var draft: String = ""
    @State private var isSending = false
    @State private var errorText: String?
    @State private var sendTask: Task<Void, Never>?
    @State private var sessionId: String?
    @SceneStorage("perf3.deeptutor.newchat.selectedCourseID") private var selectedCourseID: String?
    @SceneStorage("perf3.deeptutor.newchat.selectedCourseTitle") private var selectedCourseTitle: String?
    @State private var isLoadingCourses = false
    @State private var didLoadCourses = false
    @State private var didApplyInitialCourse = false
    @State private var courseLoadError: String?
    private let knowledgePointID: String?
    private let initialCourseID: String?
    private let initialCourseTitle: String?

    private var api: SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }

    private let bottomID = "dt-chat-bottom"

    init(courseID: String? = nil, courseTitle: String? = nil, knowledgePointID: String? = nil) {
        self.knowledgePointID = knowledgePointID
        self.initialCourseID = courseID
        self.initialCourseTitle = courseTitle

    }

    private func applyInitialCourseIfNeeded() {
        guard !didApplyInitialCourse else { return }
        didApplyInitialCourse = true
        if let initialCourseID {
            selectedCourseID = initialCourseID
            selectedCourseTitle = initialCourseTitle
        } else if knowledgePointID != nil {
            selectedCourseID = nil
            selectedCourseTitle = nil
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    courseContextBar
                    if messages.isEmpty && !isSending && errorText == nil {
                        emptyState
                    }
                    ForEach(messages) { m in
                        messageRow(m)
                            .id(m.id)
                    }
                    if isSending {
                        typingRow
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(bottomID)
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.vertical, Space.sm)
            }
            .onChange(of: messages.count) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: isSending) { _, _ in
                scrollToBottom(proxy)
            }
        }
        .safeAreaInset(edge: .bottom) {
            composer
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("AI 对话")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            sendTask?.cancel()
        }
        .task {
            applyInitialCourseIfNeeded()
            await loadCourseOptions()
        }
    }

    private var conversationStarted: Bool {
        if let sessionId, !sessionId.isEmpty { return true }
        return !messages.isEmpty
    }

    private var selectedCourseKnownTitle: String? {
        guard let id = selectedCourseID, !id.isEmpty else { return nil }
        if let course = courseStore.courses.first(where: { $0.stableID == id }) {
            return course.displayTitle
        }
        if let title = selectedCourseTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        return nil
    }

    private var selectedCourseDisplayTitle: String? {
        if let title = selectedCourseKnownTitle { return title }
        guard let id = selectedCourseID, !id.isEmpty else { return nil }
        return id
    }

    private var courseContextBar: some View {
        ATCard {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: Space.md) {
                Image(systemName: "book.closed.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("课程上下文")
                        .font(Typo.ui(12, .medium))
                        .foregroundStyle(Palette.dim)
                    Text(selectedCourseDisplayTitle ?? "不选课程")
                        .font(Typo.ui(14, .semibold))
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if conversationStarted || knowledgePointID != nil || isSending {
                    Text("上下文已固定")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .padding(.horizontal, Space.sm)
                        .padding(.vertical, Space.xs)
                        .background(Palette.fieldBackground, in: Capsule())
                } else {
                    Menu {
                        Button("不选课程") { selectCourse(nil) }
                        ForEach(courseStore.courses, id: \.stableID) { course in
                            Button(course.displayTitle) { selectCourse(course) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("选择课程")
                            Image(systemName: "chevron.down")
                        }
                        .font(Typo.ui(12, .medium))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, Space.sm)
                        .padding(.vertical, Space.xs)
                        .frame(minHeight: 44)
                        .background(Palette.accent.opacity(0.12), in: Capsule())
                    }
                    .disabled(isLoadingCourses || !didLoadCourses)
                }
            }
            if isLoadingCourses || !didLoadCourses {
                ATLoadingRow(text: "课程列表加载中…")
            } else if let courseLoadError, !courseLoadError.isEmpty {
                ATEmptyState(symbol: "exclamationmark.triangle", message: "无法加载课程列表：" + courseLoadError + (courseStore.courses.isEmpty ? "" : "（仍可使用上次加载的课程）"), actionTitle: "重试", action: {
                    Task { await loadCourseOptions() }
                })
                .disabled(isLoadingCourses)
            } else if didLoadCourses && courseStore.courses.isEmpty {
                ATEmptyState(symbol: "book.closed", message: "还没有可选课程", actionTitle: nil, action: nil)
            }
        }
        }
    }

    private func selectCourse(_ course: DTCourseSummary?) {
        guard !conversationStarted else { return }
        guard let course else {
            selectedCourseID = nil
            selectedCourseTitle = nil
            return
        }
        let id = course.id?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty else { return }
        selectedCourseID = id
        selectedCourseTitle = course.displayTitle
    }

    @MainActor
    private func loadCourseOptions() async {
        guard !isLoadingCourses else { return }
        isLoadingCourses = true
        courseLoadError = nil
        courseStore.error = nil
        guard api != nil else {
            courseLoadError = "尚未配置服务器"
            didLoadCourses = true
            isLoadingCourses = false
            return
        }
        await courseStore.loadCourses()
        if Task.isCancelled {
            courseLoadError = "加载已取消，请重试"
            didLoadCourses = true
            isLoadingCourses = false
            return
        }
        if let error = courseStore.error {
            let trimmed = error.trimmingCharacters(in: .whitespacesAndNewlines)
            courseLoadError = trimmed.isEmpty ? "加载失败，请重试" : trimmed
        } else {
            courseLoadError = nil
        }
        didLoadCourses = true
        isLoadingCourses = false
    }

    private var emptyState: some View {
        ATEmptyState(symbol: "bubble.left.and.bubble.right", message: "开始和 DeepTutor 对话", actionTitle: nil, action: nil)
    }

    private func messageRow(_ m: DTChatMessage) -> some View {
        HStack(alignment: .top) {
            if m.isUser { Spacer(minLength: 40) }
            Text(m.content)
                .font(Typo.bodyText)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.xs)
                .background(
                    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                        .fill(m.isUser ? Palette.accent.opacity(0.16) : Palette.panel)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                        .strokeBorder(m.isUser ? Palette.accent.opacity(0.35) : Palette.stroke, lineWidth: 0.8)
                )
                .textSelection(.enabled)
            if !m.isUser { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(m.isUser ? "我" : "DeepTutor")：\(m.content)")
    }

    private var typingRow: some View {
        ATLoadingRow(text: "正在思考…")
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var composer: some View {
        VStack(spacing: Space.xs) {
            if let errorText, !errorText.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Palette.danger)
                        .accessibilityHidden(true)
                    Text(errorText)
                        .font(Typo.ui(12, .regular))
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Spacer(minLength: 4)
                    if canSend,
                       errorText != "消息太长，最多 4000 字",
                       errorText != "尚未配置服务器",
                       !errorText.hasPrefix("回复已生成但未保存"),
                       !errorText.hasPrefix("发送结果未知") {
                        Button("重试") {
                            sendTask = Task { await send() }
                        }
                        .font(Typo.ui(12, .medium))
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(isSending)
                    }
                }
                .padding(.horizontal, 16)
            }
            HStack(alignment: .bottom, spacing: 8) {
                LuxuryTextField("输入消息…", text: $draft)
                    .lineLimit(1...4)
                    .disabled(isSending)
                Button {
                    sendTask = Task { await send() }
                } label: {
                    if isSending {
                        ProgressView()
                            .frame(width: 32, height: 32)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(canSend ? Palette.accent : Palette.inactive)
                    }
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .disabled(!canSend || isSending)
                .accessibilityLabel(isSending ? "发送中" : "发送")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(Palette.stroke, lineWidth: 1)
            )
            .padding(.horizontal, Space.pageMargin)
        }
        .background(Palette.bg)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(bottomID, anchor: .bottom)
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        guard text.count <= 4000 else {
            errorText = "消息太长，最多 4000 字"
            return
        }
        guard let api else {
            errorText = "尚未配置服务器"
            return
        }

        let history: [[String: String]] = messages.suffix(20).map {
            ["role": $0.role, "content": String($0.content.prefix(4000))]
        }

        errorText = nil
        draft = ""
        isSending = true
        messages.append(DTChatMessage(role: "user", content: text))

        do {
            var payload: [String: Any] = [
                "message": text,
                "history": history,
            ]
            if let sessionId, !sessionId.isEmpty {
                payload["session_id"] = sessionId
            }
            if let courseID = selectedCourseID, !courseID.isEmpty {
                payload["course_id"] = courseID
                if let title = selectedCourseTitle, !title.isEmpty {
                    payload["course_title"] = title
                }
            }
            if let knowledgePointID, !knowledgePointID.isEmpty {
                payload["knowledge_point_id"] = knowledgePointID
            }
            let r: (data: DTChatResponse, meta: SuperAppMeta?) = try await api.post(
                SuperAppEndpoint.dtChat,
                body: payload,
                timeout: 180
            )
            if Task.isCancelled {
                rollback(text: text, error: errorText)
                isSending = false
                return
            }
            if !r.data.ok {
                if let reply = r.data.reply,
                   !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if let sid = r.data.session_id, !sid.isEmpty { sessionId = sid }
                    messages.append(DTChatMessage(role: "assistant", content: reply))
                    let rawError = (r.data.error?.displayText ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    errorText = "回复已生成但未保存：" + (rawError.isEmpty ? "会话落库失败" : rawError)
                } else {
                    let rawError = (r.data.error?.displayText ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    rollback(text: text, error: rawError.isEmpty ? "对话失败，请重试" : rawError)
                }
            } else if let reply = r.data.reply,
                      !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let sid = r.data.session_id, !sid.isEmpty { sessionId = sid }
                messages.append(DTChatMessage(role: "assistant", content: reply))
            } else {
                let rawError = (r.data.error?.displayText ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                rollback(text: text, error: rawError.isEmpty ? nil : rawError)
            }
        } catch {
            if Task.isCancelled {
                rollback(text: text, error: errorText)
                isSending = false
                return
            }
            let rawMessage: String
            if let apiError = error as? SuperAppAPIError {
                rawMessage = apiError.message.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                rawMessage = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let msg = rawMessage.isEmpty ? "发送失败，请重试" : rawMessage
            rollback(text: text, error: msg)
        }
        isSending = false
    }

    private func rollback(text: String, error: String?) {
        if Task.isCancelled || error == nil {
            errorText = "发送结果未知，请核对是否已送达"
            return
        }
        if let last = messages.last, last.isUser, last.content == text {
            messages.removeLast()
        }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft = text
        }
        errorText = error
    }
}

// MARK: - 资料模型

struct DTBook: Decodable {
    let name: String?
    let title: String?
    let kind: String?
    let ext: String?
    let occurrence: Int

    init(name: String?, title: String?, kind: String?, ext: String?, occurrence: Int = 0) {
        self.name = name
        self.title = title
        self.kind = kind
        self.ext = ext
        self.occurrence = occurrence
    }

    private enum CodingKeys: String, CodingKey { case name, title, kind, ext }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        ext = try c.decodeIfPresent(String.self, forKey: .ext)
        occurrence = 0
    }

    var displayTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return "未命名资料"
    }

    var subtitle: String? {
        var parts: [String] = []
        if let k = kind?.trimmingCharacters(in: .whitespacesAndNewlines), !k.isEmpty {
            parts.append(k.uppercased())
        }
        if let e = ext?.trimmingCharacters(in: .whitespacesAndNewlines), !e.isEmpty {
            let up = e.uppercased()
            if parts.isEmpty || parts[0] != up { parts.append(up) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var iconName: String {
        let hint = ((kind ?? "") + " " + (ext ?? "")).lowercased()
        if hint.contains("pdf") { return "doc.richtext" }
        if hint.contains("epub") { return "book" }
        if hint.contains("md") || hint.contains("markdown") { return "doc.text" }
        if hint.contains("doc") { return "doc" }
        return "book.closed"
    }
}

extension DTBook: Identifiable {
    var id: String {
        let occurrenceSuffix = "#\(occurrence)"
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            return "name:\(n)\(occurrenceSuffix)"
        }
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return "title:\(t)\(occurrenceSuffix)"
        }
        return "fallback:\(kind ?? String())-\(ext ?? String())-\(displayTitle)\(occurrenceSuffix)"
    }
}

struct DTBooksResponse: Decodable {
    let ok: Bool?
    let error: String?
    let books: [DTBook]
    let reading: [DTBook]
    let decodeError: String?

    enum CodingKeys: String, CodingKey {
        case ok, error, books, reading
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        if let errorValue = try? c.decodeIfPresent(DTJSONValue.self, forKey: .error) {
            if let text = errorValue.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                error = text
            } else if case .object(let object) = errorValue {
                let keys = ["message", "displayText", "display_text", "detail", "msg", "error"]
                var resolved: String?
                for key in keys {
                    if let raw = object[key]?.stringValue {
                        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty {
                            resolved = text
                            break
                        }
                    }
                }
                if resolved == nil {
                    for value in object.values {
                        if let raw = value.stringValue {
                            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !text.isEmpty {
                                resolved = text
                                break
                            }
                        }
                    }
                }
                error = resolved
            } else {
                error = nil
            }
        } else {
            error = nil
        }
        let b = Self.decodeBooks(from: c, key: .books)
        let r = Self.decodeBooks(from: c, key: .reading)
        books = b.items
        reading = r.items
        decodeError = (b.failed || r.failed) ? "学习资料数据解析失败" : nil
    }

    private static func decodeBooks(
        from c: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) -> (items: [DTBook], failed: Bool) {
        guard c.contains(key) else { return ([], true) }
        if (try? c.decodeNil(forKey: key)) == true { return ([], false) }
        guard let raw = try? c.decode([DTJSONValue].self, forKey: key) else {
            return ([], true)
        }
        var skipped = false
        var occurrences: [String: Int] = [:]
        let items = raw.compactMap { value -> DTBook? in
            guard case .object(let o) = value else {
                skipped = true
                return nil
            }
            let book = DTBook(
                name: o["name"]?.stringValue,
                title: o["title"]?.stringValue,
                kind: o["kind"]?.stringValue,
                ext: o["ext"]?.stringValue,
                occurrence: 0
            )
            let baseID = book.id
            let occurrence = occurrences[baseID, default: 0]
            occurrences[baseID] = occurrence + 1
            return DTBook(
                name: o["name"]?.stringValue,
                title: o["title"]?.stringValue,
                kind: o["kind"]?.stringValue,
                ext: o["ext"]?.stringValue,
                occurrence: occurrence
            )
        }
        return (items, skipped)
    }
}

struct DTBookContentResponse: Decodable {
    let ok: Bool?
    let name: String?
    let content: String?
    let offset: Int?
    let nextOffset: Int?
    let totalChars: Int?
    let truncated: Bool?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, name, content, offset, truncated, error
        case nextOffset = "next_offset"
        case totalChars = "total_chars"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = Self.decodeBool(c, .ok)
        name = Self.decodeString(c, .name)
        content = Self.decodeString(c, .content)
        offset = Self.decodeCount(c, .offset)
        nextOffset = Self.decodeCount(c, .nextOffset)
        totalChars = Self.decodeCount(c, .totalChars)
        truncated = Self.decodeBool(c, .truncated)
        error = Self.decodeError(c)
    }

    private static func decodeBool(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool? {
        guard let v = try? c.decodeIfPresent(Bool.self, forKey: key) else { return nil }
        return v
    }

    private static func decodeString(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        guard let v = try? c.decodeIfPresent(DTJSONValue.self, forKey: key) else { return nil }
        return v.stringValue
    }

    private static func decodeCount(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        guard let v = try? c.decodeIfPresent(DTFlexibleCount.self, forKey: key) else { return nil }
        return v.value
    }

    private static func decodeError(_ c: KeyedDecodingContainer<CodingKeys>) -> String? {
        guard let v = try? c.decodeIfPresent(DTJSONValue.self, forKey: .error) else { return nil }
        return errorText(from: v)
    }

    private static func errorText(from value: DTJSONValue?) -> String? {
        guard let value else { return nil }
        if let s = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return s
        }
        if case .object(let o) = value {
            for key in ["message", "displayText", "display_text", "detail", "msg", "error"] {
                if let s = o[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    return s
                }
            }
            for nested in o.values {
                if let s = nested.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    return s
                }
            }
        }
        return nil
    }
}

// MARK: - DTBooksSection

struct DTBooksSection: View {
    @State private var books: [DTBook] = []
    @State private var reading: [DTBook] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var didLoad = false
    @State private var loadGeneration = 0
    @State private var readerBook: DTBook?
    @State private var showMissingNameAlert = false
    @State private var missingNameMessage = ""

    private var api: SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            header
            content
        }
        .task {
            if !didLoad {
                didLoad = true
                await load()
            }
        }
        .sheet(item: $readerBook) { book in
            DTBookReaderView(book: book)
        }
        .alert("无法打开资料", isPresented: $showMissingNameAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(missingNameMessage)
        }
    }

    private var header: some View {
        SectionHeader(
            title: "学习资料",
            trailing: isLoading ? "加载中…" : nil,
            symbol: "books.vertical.fill"
        )
    }

    @ViewBuilder
    private var content: some View {
        if (isLoading || (!didLoad && errorText == nil)) && books.isEmpty && reading.isEmpty {
            ATLoadingRow(text: "学习资料加载中…")
                .padding(.vertical, Space.md)
        } else if let errorText, books.isEmpty && reading.isEmpty {
            ATEmptyState(symbol: "exclamationmark.triangle", message: errorText, actionTitle: "重试", action: {
                Task { await load() }
            })
        } else if books.isEmpty && reading.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: Space.md) {
                if let errorText, !errorText.isEmpty {
                    Text(errorText + "（仍显示上次加载的资料）")
                        .font(Typo.ui(12, .regular))
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !reading.isEmpty {
                    group(title: "继续阅读", items: reading)
                }
                if !books.isEmpty {
                    group(title: "全部资料", items: books)
                }
            }
        }
    }

    private var emptyState: some View {
        ATEmptyState(symbol: "book.closed", message: "还没有学习资料", actionTitle: nil, action: nil)
    }

    private func group(title: String, items: [DTBook]) -> some View {
        LazyVStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(Typo.ui(13, .medium))
                .foregroundStyle(Palette.dim)
            ForEach(items) { book in
                bookRow(book)
            }
        }
    }

    private func bookRow(_ book: DTBook) -> some View {
        Button {
            openBook(book)
        } label: {
            ATCard {
            HStack(spacing: Space.md) {
                Image(systemName: book.iconName)
                    .font(.body)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                            .fill(Palette.accent.opacity(0.12))
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.displayTitle)
                        .font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let sub = book.subtitle {
                        Text(sub)
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.dim)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开 \(book.displayTitle)")
    }

    private func openBook(_ book: DTBook) {
        let n = book.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if n.isEmpty {
            missingNameMessage = "该资料缺少标识（name），无法打开阅读。"
            showMissingNameAlert = true
            return
        }
        readerBook = book
    }

    private func load() async {
        guard !isLoading else { return }
        guard let api else {
            errorText = "尚未配置服务器"
            return
        }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        errorText = nil
        defer {
            if loadGeneration == generation { isLoading = false }
        }
        do {
            let r: (data: DTBooksResponse, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.dtBooks)
            guard generation == loadGeneration else { return }
            if let err = r.data.error, !err.isEmpty {
                errorText = err
            } else if r.data.ok == false {
                errorText = "读取学习资料失败"
            } else if let decodeError = r.data.decodeError, !decodeError.isEmpty {
                errorText = decodeError
            } else if r.data.ok == nil && r.data.books.isEmpty && r.data.reading.isEmpty {
                errorText = "无法确认学习资料是否为空，请重试"
            } else {
                didLoad = true
                books = r.data.books
                reading = r.data.reading
            }
        } catch is CancellationError {
            if generation == loadGeneration {
                if Task.isCancelled {
                    didLoad = false
                    errorText = "加载已取消，请重试"
                } else {
                    didLoad = true
                    errorText = "加载已取消，请重试"
                }
            }
            return
        } catch let e as URLError where e.code == .cancelled {
            if generation == loadGeneration {
                if Task.isCancelled {
                    didLoad = false
                    errorText = "加载已取消，请重试"
                } else {
                    didLoad = true
                    errorText = "加载已取消，请重试"
                }
            }
            return
        } catch {
            guard generation == loadGeneration else { return }
            let rawError: String
            if let apiError = error as? SuperAppAPIError {
                rawError = apiError.message.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                rawError = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            errorText = rawError.isEmpty ? "读取学习资料失败" : rawError
        }
    }
}

struct DTBookReaderView: View {
    let book: DTBook
    @Environment(\.dismiss) private var dismiss

    @State private var content: String = ""
    @State private var contentChunks: [String] = []
    @State private var loadedCharCount = 0
    @State private var totalChars: Int?
    @State private var nextOffset: Int?
    @State private var truncated: Bool?
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var hasLoaded = false
    @State private var pendingOffset = 0
    @State private var pendingAppend = false

    private var api: SuperAppAPI? { SuperAppAPI(config: AppStore.shared.config) }

    private var bookName: String? {
        guard let n = book.name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return nil }
        return n
    }

    private var canLoadMore: Bool {
        truncated != false && nextOffset != nil
    }

    private var isFinished: Bool {
        truncated == false
    }

    private var progressText: String {
        let loaded = loadedCharCount > 0 ? loadedCharCount : content.count
        if let total = totalChars, total > 0 {
            return "已加载 \(loaded) / \(total) 字"
        }
        return "已加载 \(loaded) 字"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    if (isLoading || (!hasLoaded && errorText == nil)) && content.isEmpty {
                        loadingView
                    } else if let errorText, content.isEmpty {
                        errorView(errorText)
                    } else if content.isEmpty && errorText == nil && hasLoaded && isFinished && totalChars == 0 {
                        emptyView
                    } else if content.isEmpty && errorText == nil && hasLoaded && !canLoadMore {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: "无法确认这份资料是否有可读文本，请重试", actionTitle: "重试", action: {
                            Task { await load(offset: 0, append: false) }
                        })
                    } else {
                        if !content.isEmpty {
                            LazyVStack(alignment: .leading, spacing: Space.sm) {
                                ForEach(contentChunks.indices, id: \.self) { index in
                                    Text(contentChunks[index])
                                        .font(Typo.bodyText)
                                        .foregroundStyle(Palette.text)
                                        .lineSpacing(Space.xxs)
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        footer
                    }
                }
                .padding(Space.pageMargin)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(book.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .task {
            await load(offset: 0, append: false)
        }
    }

    private var loadingView: some View {
        ATLoadingRow(text: "正在加载资料…")
            .padding(.vertical, Space.xl)
    }

    private func errorView(_ message: String) -> some View {
        ATEmptyState(symbol: "exclamationmark.triangle", message: message, actionTitle: "重试", action: {
            Task { await load(offset: pendingOffset, append: pendingAppend) }
        })
        .disabled(isLoading || isLoadingMore)
    }

    private var emptyView: some View {
        ATEmptyState(symbol: "doc.text", message: "这份资料没有可读文本", actionTitle: nil, action: nil)
    }

    @ViewBuilder
    private var footer: some View {
        if isLoading {
            ATLoadingRow(text: "正在加载资料…")
        } else if isLoadingMore {
            ATLoadingRow(text: "正在加载下一段…")
        } else if let errorText, !content.isEmpty {
            ATEmptyState(symbol: "exclamationmark.triangle", message: errorText + "（仍显示已加载内容）", actionTitle: "重试", action: {
                Task { await load(offset: pendingOffset, append: pendingAppend) }
            })
            .disabled(isLoading || isLoadingMore)
        } else if let errorText {
            ATEmptyState(symbol: "exclamationmark.triangle", message: errorText, actionTitle: "重试", action: {
                Task { await load(offset: pendingOffset, append: pendingAppend) }
            })
            .disabled(isLoading || isLoadingMore)
        } else if canLoadMore {
            Button {
                guard let next = nextOffset else { return }
                Task { await load(offset: next, append: true) }
            } label: {
                Text("继续加载下一段")
                    .font(Typo.ui(14, .medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.accent)
            .disabled(isLoading || isLoadingMore)
        } else if isFinished && !content.isEmpty {
            Text("已读完")
                .font(Typo.ui(12, .regular))
                .foregroundStyle(Palette.dim)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        if !content.isEmpty && !isLoading && !isLoadingMore {
            Text(progressText)
                .font(Typo.mono(11, .regular))
                .foregroundStyle(Palette.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func splitChunk(_ text: String, limit: Int = 2000) -> [String] {
        guard !text.isEmpty else { return [] }
        var result: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: limit, limitedBy: text.endIndex) ?? text.endIndex
            var cut = end
            if end < text.endIndex, let newline = text[start..<end].lastIndex(of: "\n") {
                cut = text.index(after: newline)
            }
            if cut == start { cut = end }
            result.append(String(text[start..<cut]))
            start = cut
        }
        return result
    }

    private func load(offset: Int, append: Bool) async {
        if isLoading || isLoadingMore { return }
        pendingOffset = offset
        pendingAppend = append
        guard let name = bookName else {
            hasLoaded = true
            errorText = "打不开这份资料，请返回重试"
            return
        }
        guard let api else {
            hasLoaded = true
            errorText = "尚未配置服务器"
            return
        }
        if append {
            isLoadingMore = true
        } else {
            isLoading = true
        }
        errorText = nil
        defer {
            isLoading = false
            isLoadingMore = false
            hasLoaded = true
        }
        do {
            let r: (data: DTBookContentResponse, meta: SuperAppMeta?) =
                try await api.get(
                    SuperAppEndpoint.dtBookContent,
                    query: [
                        URLQueryItem(name: "name", value: name),
                        URLQueryItem(name: "offset", value: String(offset))
                    ]
                )
            let data = r.data
            if let err = data.error {
                let trimmed = err.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    errorText = trimmed
                    return
                }
            }
            if data.ok == false {
                errorText = "读取资料失败"
                return
            }
            if data.ok == nil {
                errorText = "无法确认资料是否完整，请重新加载"
                if (data.content ?? "").isEmpty {
                    return
                }
                pendingOffset = 0
                pendingAppend = false
            }
            guard let chunk = data.content else {
                errorText = "无法确认资料是否完整，请重新加载"
                return
            }
            if append,
               let next = data.nextOffset,
               data.truncated != false,
               next <= offset {
                errorText = "分页信息异常，请重新加载"
                pendingOffset = 0
                pendingAppend = false
                nextOffset = nil
                return
            }
            if append {
                content += chunk
                contentChunks.append(contentsOf: Self.splitChunk(chunk))
            } else {
                content = chunk
                contentChunks = Self.splitChunk(chunk)
            }
            loadedCharCount = content.count
            totalChars = data.totalChars
            truncated = data.truncated
            nextOffset = data.nextOffset
            if let next = data.nextOffset, data.truncated != false, next <= offset {
                errorText = "分页信息异常，请重新加载"
                pendingOffset = 0
                pendingAppend = false
                nextOffset = nil
            } else if data.truncated != false && data.nextOffset == nil {
                errorText = "无法确认资料是否完整，请重新加载"
                pendingOffset = 0
                pendingAppend = false
            }
        } catch is CancellationError {
            errorText = "加载已取消，请重试"
            return
        } catch let e as URLError where e.code == .cancelled {
            errorText = "加载已取消，请重试"
            return
        } catch {
            let rawError: String
            if let apiError = error as? SuperAppAPIError {
                rawError = apiError.message.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                rawError = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            errorText = rawError.isEmpty ? "读取资料失败" : rawError
        }
    }
}

// MARK: - 对话入口卡片
struct DTChatEntryCard: View {
    var body: some View {
        NavigationLink {
            DTNewChatView()
        } label: {
            ATCard {
                HStack(spacing: 12) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.callout)
                        .foregroundStyle(Palette.accent)
                        .frame(width: 36, height: 36)
                        .background(Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    Text("AI 对话")
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.dim)
                }
                .frame(minHeight: 44)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开 AI 对话")
    }
}

