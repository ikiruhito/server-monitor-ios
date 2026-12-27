import Foundation
import SwiftUI

// MARK: - AllTime 步骤3 学习栏三入口
//
// DeepTutor 课程（mastery 学习路径）+ 学习类知识库文件（白名单，个人库不展示）
// + Anki（待复习/入口，stats 降级如实显示）；学习计划区衔接 plan 域今日 study 条目。
// 题卡原生是步骤3b（卡型未拍板），本页不宣称完成、不改真实学习记录。

extension SuperAppEndpoint {
    static let learningCourses = base + "/learning/courses"
    static let learningKBFiles = base + "/learning/kb-files"
    static let learningKBList = base + "/learning/kb-list"
    static let learningKBSearch = base + "/learning/kb-search"
    static let learningKBFile = base + "/learning/kb-file"
}

struct LearningCourse: Decodable, Identifiable {
    let id: String
    let title: String
    let description: String?
    let status: String?
    let updatedAt: Double?
    let interactions: Int?
    enum CodingKeys: String, CodingKey {
        case id, title, description, status, interactions
        case updatedAt = "updated_at"
    }
}

struct LearningCourses: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [LearningCourse]?
}

struct LearningKBFile: Decodable, Identifiable {
    let name: String
    let ext: String?
    var id: String { name }
}

struct LearningKBLibrary: Decodable, Identifiable {
    let name: String
    let ok: Bool?
    let description: String?
    let lastUpdated: String?
    let fileCount: Int?
    let files: [LearningKBFile]?
    let error: SuperAppErrorPayload?
    var id: String { name }
    enum CodingKeys: String, CodingKey {
        case name, ok, description, files, error
        case lastUpdated = "last_updated"
        case fileCount = "file_count"
    }
}

struct LearningKBFiles: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let libraries: [LearningKBLibrary]?
}

struct LearningKBSummary: Identifiable {
    let name: String
    let description: String?
    let fileCount: Int?
    var id: String { name }
}

struct LearningKBListResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [LearningKBListEntry]?
    let libraries: [LearningKBListEntry]?
    let kbs: [LearningKBListEntry]?

    enum CodingKeys: String, CodingKey {
        case ok, error, items, libraries, kbs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? c.decode(Bool.self, forKey: .ok)
        error = try? c.decode(SuperAppErrorPayload.self, forKey: .error)
        items = try? c.decode([LearningKBListEntry].self, forKey: .items)
        libraries = try? c.decode([LearningKBListEntry].self, forKey: .libraries)
        kbs = try? c.decode([LearningKBListEntry].self, forKey: .kbs)
    }
}

struct LearningKBListEntry: Decodable {
    let name: String?
    let description: String?
    let fileCount: Int?

    enum CodingKeys: String, CodingKey {
        case name, id, title, description
        case fileCount = "file_count"
        case fileCountAlt = "fileCount"
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(),
           let single = try? container.decode(String.self) {
            name = single.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : single
            description = nil
            fileCount = nil
            return
        }
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            name = nil
            description = nil
            fileCount = nil
            return
        }
        let n = try? c.decode(String.self, forKey: .name)
        let i = try? c.decode(String.self, forKey: .id)
        let t = try? c.decode(String.self, forKey: .title)
        var resolvedName: String? = nil
        for candidate in [n, i, t] {
            if let candidate,
               !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                resolvedName = candidate
                break
            }
        }
        name = resolvedName
        description = try? c.decode(String.self, forKey: .description)
        fileCount = Self.flexibleInt(c, .fileCount) ?? Self.flexibleInt(c, .fileCountAlt)
    }

    private static func flexibleInt(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let v = try? c.decode(Int.self, forKey: key), v >= 0 { return v }
        if let s = try? c.decode(String.self, forKey: key), let v = Int(s), v >= 0 { return v }
        return nil
    }
}

struct LearningKBFilesByKB: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let libraries: [LearningKBLibrary]?
    let files: [LearningKBFile]?
    let singleLibrary: LearningKBLibrary?

    enum CodingKeys: String, CodingKey {
        case ok, error, libraries, files
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? c.decode(Bool.self, forKey: .ok)
        error = try? c.decode(SuperAppErrorPayload.self, forKey: .error)
        libraries = try? c.decode([LearningKBLibrary].self, forKey: .libraries)
        files = try? c.decode([LearningKBFile].self, forKey: .files)
        if (libraries?.isEmpty ?? true) {
            singleLibrary = try? LearningKBLibrary(from: decoder)
        } else {
            singleLibrary = nil
        }
    }
}

struct LearningKBSearchResponse: Decodable {
    let ok: Bool?
    let error: SuperAppErrorPayload?
    let items: [LearningKBSearchHit]?
    let results: [LearningKBSearchHit]?
    let hits: [LearningKBSearchHit]?

    enum CodingKeys: String, CodingKey {
        case ok, error, items, results, hits
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try? c.decode(Bool.self, forKey: .ok)
        error = try? c.decode(SuperAppErrorPayload.self, forKey: .error)
        items = try? c.decode([LearningKBSearchHit].self, forKey: .items)
        results = try? c.decode([LearningKBSearchHit].self, forKey: .results)
        hits = try? c.decode([LearningKBSearchHit].self, forKey: .hits)
    }
}

struct LearningKBSearchHit: Decodable {
    let name: String?
    let file: String?
    let path: String?
    let library: String?
    let kb: String?
    let snippet: String?
    let preview: String?
    let excerpt: String?
    let content: String?
    let score: Double?

    enum CodingKeys: String, CodingKey {
        case name, file, path, library, kb, snippet, preview, excerpt, content, score
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            name = nil
            file = nil
            path = nil
            library = nil
            kb = nil
            snippet = nil
            preview = nil
            excerpt = nil
            content = nil
            score = nil
            return
        }
        name = try? c.decode(String.self, forKey: .name)
        file = try? c.decode(String.self, forKey: .file)
        path = try? c.decode(String.self, forKey: .path)
        library = try? c.decode(String.self, forKey: .library)
        kb = try? c.decode(String.self, forKey: .kb)
        snippet = try? c.decode(String.self, forKey: .snippet)
        preview = try? c.decode(String.self, forKey: .preview)
        excerpt = try? c.decode(String.self, forKey: .excerpt)
        content = try? c.decode(String.self, forKey: .content)
        if let d = try? c.decode(Double.self, forKey: .score), d.isFinite, d >= 0 {
            score = d
        } else if let s = try? c.decode(String.self, forKey: .score),
                  let d = Double(s), d.isFinite, d >= 0 {
            score = d
        } else {
            score = nil
        }
    }
}

struct LearningKBSearchResult: Identifiable {
    let id = UUID()
    let name: String?
    let library: String?
    let snippet: String?
    let score: Double?

    init(name: String?, library: String?, snippet: String?, score: Double?) {
        self.name = name
        self.library = library
        self.snippet = snippet
        self.score = score
    }
}

struct LearningKBFileRef: Identifiable {
    let library: String
    let name: String
    var id: String { library + "/" + name }
}

struct LearningKBFileContent: Decodable {
    let ok: Bool?
    let library: String?
    let name: String?
    let ext: String?
    let size: Int?
    let truncated: Bool?
    let content: String?
    let error: LearningKBFileContentError?

    struct LearningKBFileContentError: Decodable {
        let code: String?
        let message: String?
        let source: String?
        let retryable: Bool?
    }
}

@MainActor
final class LearningLibraryStore: ObservableObject {
    @Published private(set) var courses: LearningCourses?
    @Published private(set) var kbFiles: LearningKBFiles?
    @Published private(set) var isLoading = false
    @Published var error: String?
    @Published private(set) var coursesError: String?
    @Published private(set) var kbError: String?
    @Published private(set) var kbLibraries: [LearningKBSummary] = []
    @Published private(set) var selectedKB: String?
    @Published private(set) var kbListNotice: String?
    @Published private(set) var selectedKBFiles: [LearningKBFile]?
    @Published private(set) var selectedKBFilesLoading = false
    @Published private(set) var selectedKBFilesError: String?
    @Published private(set) var kbSearchResults: [LearningKBSearchResult] = []
    @Published private(set) var kbSearchQuery: String?
    @Published private(set) var isSearchingKB = false
    @Published private(set) var kbSearchError: String?

    private var kbSearchToken = 0
    private var kbFilesToken = 0
    private var loadTask: Task<Void, Never>?

    func load() async {
        if let task = loadTask {
            await task.value
            return
        }
        let task = Task { @MainActor in
            await self.performLoad()
        }
        loadTask = task
        await task.value
        loadTask = nil
    }

    private func performLoad() async {
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            let msg = "还没配置服务器"
            error = msg
            coursesError = courses == nil ? msg : "本次未更新，以上为上次数据：\(msg)"
            kbError = kbFiles == nil ? msg : "本次未更新，以上为上次数据：\(msg)"
            kbListNotice = kbLibraries.isEmpty ? msg : "本次未更新，以上为上次数据：\(msg)"
            selectedKBFilesError = selectedKBFiles == nil ? msg : "本次未更新，以上为上次数据：\(msg)"
            clearKBSearch()
            return
        }
        isLoading = true
        defer { isLoading = false }
        error = nil
        coursesError = nil
        kbError = nil
        do {
            let c: (data: LearningCourses, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningCourses)
            if c.data.ok != true || c.data.error != nil {
                let rawMsg = c.data.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = (rawMsg?.isEmpty == false ? rawMsg : nil)
                    ?? (c.data.ok == nil ? "状态未知" : "读取课程失败")
                error = msg
                coursesError = msg
            } else if c.data.items == nil {
                let msg = "课程响应缺少列表"
                error = msg
                coursesError = msg
            } else {
                courses = c.data
                coursesError = nil
            }
        } catch let e as SuperAppAPIError {
            let msg = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = msg.isEmpty ? "读取课程失败" : msg
            error = fallback
            coursesError = fallback
        } catch {
            self.error = "读取课程失败"
            coursesError = "读取课程失败"
        }
        do {
            let k: (data: LearningKBFiles, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningKBFiles)
            if k.data.ok != true || k.data.error != nil {
                let rawMsg = k.data.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = (rawMsg?.isEmpty == false ? rawMsg : nil)
                    ?? (k.data.ok == nil ? "读取知识库文件状态未知" : "读取知识库文件失败")
                error = msg
                kbError = msg
            } else if k.data.libraries == nil {
                let msg = "知识库文件响应缺少知识库列表"
                error = msg
                kbError = msg
            } else {
                kbFiles = k.data
                kbError = nil
            }
        } catch let e as SuperAppAPIError {
            let msg = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = msg.isEmpty ? "读取知识库文件失败" : msg
            error = fallback
            kbError = fallback
        } catch {
            self.error = "读取知识库文件失败"
            kbError = "读取知识库文件失败"
        }
        if courses != nil, let err = coursesError {
            coursesError = "本次未更新，以上为上次数据：\(err)"
        }
        if kbFiles != nil, let err = kbError {
            kbError = "本次未更新，以上为上次数据：\(err)"
        }
        await loadKBList(api: api)
    }

    private func loadKBList(api: SuperAppAPI) async {
        do {
            let r: (data: LearningKBListResponse, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningKBList)
            if r.data.ok != true || r.data.error != nil {
                let rawMsg = r.data.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = (rawMsg?.isEmpty == false ? rawMsg : nil)
                    ?? (r.data.ok == nil ? "状态未知" : "读取知识库清单失败")
                applyKBListFallback(message: "知识库清单不可用（\(msg)），已降级为全库文件列表")
                return
            }
            let rawLists = [r.data.items, r.data.libraries, r.data.kbs]
            guard rawLists.contains(where: { $0 != nil }) else {
                applyKBListFallback(message: "知识库清单响应不完整，已保留当前显示")
                return
            }
            let nonEmptyLists = rawLists.compactMap { (list: [LearningKBListEntry]?) -> [LearningKBListEntry]? in
                list
            }.filter { !$0.isEmpty }
            let entries = firstKBEntryList(from: nonEmptyLists) ?? []
            let summaries = entries.compactMap { (entry: LearningKBListEntry) -> LearningKBSummary? in
                guard let name = entry.name, !name.isEmpty else { return nil }
                return LearningKBSummary(name: name, description: entry.description, fileCount: entry.fileCount)
            }
            if summaries.isEmpty {
                if entries.isEmpty {
                    kbLibraries = []
                    selectedKB = nil
                    selectedKBFiles = nil
                    selectedKBFilesError = nil
                    clearKBSearch()
                    if let err = kbError {
                        kbListNotice = "知识库文件读取失败：\(err)"
                    } else if let libraries = kbFiles?.libraries, !libraries.isEmpty {
                        kbListNotice = "知识库清单为空，已降级为全库文件列表"
                    } else {
                        kbListNotice = nil
                    }
                } else {
                    applyKBListFallback(message: "知识库清单条目缺少名称，已降级为全库文件列表", preserveExisting: true)
                }
                return
            }
            kbLibraries = summaries
            kbListNotice = nil
            let selectionChanged = selectedKB == nil || !summaries.contains(where: { $0.name == selectedKB })
            if selectionChanged {
                clearKBSearch()
                selectedKB = summaries.first?.name
            }
            if let selected = selectedKB {
                if selectionChanged {
                    selectedKBFiles = nil
                    selectedKBFilesError = nil
                }
                await loadKBFiles(for: selected, api: api)
            }
        } catch let e as SuperAppAPIError {
            let msg = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            let reason = msg.isEmpty ? "读取知识库清单失败" : msg
            applyKBListFallback(message: "知识库清单不可用（\(reason)），已降级为全库文件列表")
        } catch {
            applyKBListFallback(message: "知识库清单不可用，已降级为全库文件列表")
        }
    }

    private func firstKBEntryList(from lists: [[LearningKBListEntry]]) -> [LearningKBListEntry]? {
        for list in lists {
            let hasNamedEntry = list.contains { (entry: LearningKBListEntry) -> Bool in
                guard let name = entry.name else { return false }
                return !name.isEmpty
            }
            if hasNamedEntry { return list }
        }
        return lists.first
    }

    private func applyKBListFallback(message: String, preserveExisting: Bool = true) {
        if preserveExisting, !kbLibraries.isEmpty {
            kbListNotice = "本次未更新，以上为上次数据：\(message)"
            if selectedKBFiles != nil, selectedKBFilesError == nil {
                selectedKBFilesError = "知识库清单暂未刷新，文件列表可能不是最新"
            }
            return
        }
        kbLibraries = []
        selectedKB = nil
        selectedKBFiles = nil
        selectedKBFilesError = nil
        clearKBSearch()
        kbListNotice = message
    }

    func selectKB(_ name: String) async {
        if selectedKB == name, selectedKBFiles != nil, selectedKBFilesError == nil {
            return
        }
        if selectedKB != name {
            clearKBSearch()
            selectedKBFiles = nil
            selectedKBFilesError = nil
        } else if selectedKBFiles == nil {
            selectedKBFilesError = nil
        }
        selectedKB = name
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            selectedKBFilesError = selectedKBFiles == nil ? "还没配置服务器" : "本次未更新，以上为上次数据：还没配置服务器"
            return
        }
        await loadKBFiles(for: name, api: api)
    }

    func retrySelectedKBFiles() async {
        guard !selectedKBFilesLoading, let name = selectedKB else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            selectedKBFilesError = selectedKBFiles == nil ? "还没配置服务器" : "本次未更新，以上为上次数据：还没配置服务器"
            return
        }
        await loadKBFiles(for: name, api: api)
    }

    private func loadKBFiles(for kb: String, api: SuperAppAPI) async {
        kbFilesToken += 1
        let token = kbFilesToken
        selectedKBFilesLoading = true
        defer { if token == kbFilesToken { selectedKBFilesLoading = false } }
        do {
            let r: (data: LearningKBFilesByKB, meta: SuperAppMeta?) =
                try await api.get(
                    SuperAppEndpoint.learningKBFiles,
                    query: [URLQueryItem(name: "kb", value: kb)]
                )
            guard token == kbFilesToken, selectedKB == kb else { return }
            if r.data.ok != true || r.data.error != nil {
                let rawMsg = r.data.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = (rawMsg?.isEmpty == false ? rawMsg : nil)
                    ?? (r.data.ok == nil ? "读取知识库文件状态未知" : "读取知识库文件失败")
                selectedKBFilesError = selectedKBFiles == nil ? msg : "本次未更新，以上为上次数据：\(msg)"
                return
            }
            let files: [LearningKBFile]?
            var libraryError: String? = nil
            if let libraries = r.data.libraries, !libraries.isEmpty {
                if let lib = libraries.first(where: { $0.name == kb }) {
                    if lib.ok != true || lib.error != nil {
                        let rawMsg = lib.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                        libraryError = (rawMsg?.isEmpty == false ? rawMsg : nil)
                            ?? (lib.ok == nil ? "读取知识库文件状态未知" : "读取知识库文件失败")
                        files = nil
                    } else if let libFiles = lib.files {
                        if libFiles.isEmpty, lib.fileCount == nil {
                            libraryError = "读取知识库文件状态未知"
                            files = nil
                        } else if libFiles.isEmpty, let total = lib.fileCount, total > 0 {
                            libraryError = "知识库文件响应缺少文件列表"
                            files = nil
                        } else {
                            files = libFiles
                        }
                    } else if let directFiles = r.data.files {
                        if directFiles.isEmpty, lib.fileCount == nil {
                            libraryError = "读取知识库文件状态未知"
                            files = nil
                        } else if directFiles.isEmpty, let total = lib.fileCount, total > 0 {
                            libraryError = "知识库文件响应缺少文件列表"
                            files = nil
                        } else {
                            files = directFiles
                        }
                    } else if lib.fileCount == 0 {
                        files = []
                    } else {
                        libraryError = "知识库文件响应缺少文件列表"
                        files = nil
                    }
                } else {
                    libraryError = "响应中未找到知识库「\(kb)」的文件列表"
                    files = nil
                }
            } else if r.data.singleLibrary == nil, let directFiles = r.data.files {
                files = directFiles
            } else if let single = r.data.singleLibrary {
                if single.name != kb {
                    libraryError = "响应中未找到知识库「\(kb)」的文件列表"
                    files = nil
                } else if single.ok != true || single.error != nil {
                    let rawMsg = single.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                    libraryError = (rawMsg?.isEmpty == false ? rawMsg : nil)
                        ?? (single.ok == nil ? "读取知识库文件状态未知" : "读取知识库文件失败")
                    files = nil
                } else if let singleFiles = single.files {
                    if singleFiles.isEmpty, single.fileCount == nil {
                        libraryError = "读取知识库文件状态未知"
                        files = nil
                    } else if singleFiles.isEmpty, let total = single.fileCount, total > 0 {
                        libraryError = "知识库文件响应缺少文件列表"
                        files = nil
                    } else {
                        files = singleFiles
                    }
                } else if single.fileCount == 0 {
                    files = []
                } else {
                    libraryError = "知识库文件响应缺少文件列表"
                    files = nil
                }
            } else {
                libraryError = "知识库文件响应缺少文件列表"
                files = nil
            }
            if let files {
                selectedKBFiles = files
            }
            if let libraryError {
                selectedKBFilesError = selectedKBFiles == nil ? libraryError : "本次未更新，以上为上次数据：\(libraryError)"
            } else {
                selectedKBFilesError = nil
            }
        } catch let e as SuperAppAPIError {
            guard token == kbFilesToken, selectedKB == kb else { return }
            let msg = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = msg.isEmpty ? "读取知识库文件失败" : msg
            selectedKBFilesError = selectedKBFiles == nil ? fallback : "本次未更新，以上为上次数据：\(fallback)"
        } catch {
            guard token == kbFilesToken, selectedKB == kb else { return }
            selectedKBFilesError = selectedKBFiles == nil ? "读取知识库文件失败" : "本次未更新，以上为上次数据：读取知识库文件失败"
        }
    }

    func searchKB(query: String) async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            clearKBSearch()
            return
        }
        if isSearchingKB, kbSearchQuery == q { return }
        kbSearchToken += 1
        let token = kbSearchToken
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            isSearchingKB = false
            kbSearchQuery = q
            kbSearchResults = []
            kbSearchError = "还没配置服务器"
            return
        }
        isSearchingKB = true
        kbSearchQuery = q
        kbSearchResults = []
        kbSearchError = nil
        defer { if token == kbSearchToken { isSearchingKB = false } }
        do {
            var queryItems = [URLQueryItem(name: "q", value: q)]
            if let kb = selectedKB, !kb.isEmpty {
                queryItems.append(URLQueryItem(name: "kb", value: kb))
            }
            let r: (data: LearningKBSearchResponse, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningKBSearch, query: queryItems)
            guard token == kbSearchToken else { return }
            if r.data.ok != true || r.data.error != nil {
                let rawMsg = r.data.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                kbSearchError = (rawMsg?.isEmpty == false ? rawMsg : nil)
                    ?? (r.data.ok == nil ? "状态未知" : "搜索知识库失败")
                return
            }
            let arrays = [r.data.items, r.data.results, r.data.hits].compactMap { (list: [LearningKBSearchHit]?) -> [LearningKBSearchHit]? in
                list
            }
            guard !arrays.isEmpty else {
                kbSearchError = "搜索响应缺少结果列表"
                return
            }
            let hits = arrays.first(where: { !$0.isEmpty }) ?? []
            kbSearchResults = hits.map { (hit: LearningKBSearchHit) -> LearningKBSearchResult in
                makeSearchResult(from: hit)
            }
        } catch let e as SuperAppAPIError {
            guard token == kbSearchToken else { return }
            let msg = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            kbSearchError = msg.isEmpty ? "搜索知识库失败" : msg
        } catch {
            guard token == kbSearchToken else { return }
            kbSearchError = "搜索知识库失败"
        }
    }

    private func firstNonBlankSearchValue(_ values: [String?]) -> String? {
        for value in values {
            if let value,
               !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return nil
    }

    private func makeSearchResult(from hit: LearningKBSearchHit) -> LearningKBSearchResult {
        LearningKBSearchResult(
            name: firstNonBlankSearchValue([hit.name, hit.file, hit.path]),
            library: firstNonBlankSearchValue([hit.library, hit.kb, selectedKB]),
            snippet: firstNonBlankSearchValue([hit.snippet, hit.preview, hit.excerpt, hit.content]),
            score: hit.score
        )
    }

    func clearKBSearch() {
        kbSearchToken += 1
        kbSearchResults = []
        kbSearchQuery = nil
        kbSearchError = nil
        isSearchingKB = false
    }
}

struct LearningHomeView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @StateObject private var library = LearningLibraryStore()
    @StateObject private var plan = PlanStore()
    @StateObject private var dtStore = DeepTutorStore()
    @SceneStorage("perf3.learning.expandedLibrary") private var expandedLibrary: String?
    @State private var selectedKBFile: LearningKBFileRef?
    @State private var ankiDataStamp: Date?
    @State private var togglingPlanIDs: Set<String> = []
    @State private var planRetrying = false
    @State private var ankiRetrying = false
    @SceneStorage("perf3.learning.searchText") private var kbSearchText = ""
    @SceneStorage("perf3.learning.selectedKB") private var selectedKBName = ""

    private var learning: SuperAppLearningSection? { overview.overview?.learning }
    private var studyItems: [PlanItem] {
        (plan.today?.items ?? []).filter { $0.category == "study" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.groupGap) {
                    OverviewStatusBanner()
                    studyPlanPanel
                    DeepTutorEntryCard()
                    if library.coursesError == nil, let first = library.courses?.items?.first {
                        DTPendingQuestionCard(courseID: first.id, courseTitle: courseTitleText(first.title))
                    }
                    coursesPanel
                    ankiPanel
                    kbPanel
                    languagePanel
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, 140)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("学习")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .task {
                var refreshedOverview = false
                if overview.overview == nil {
                    await overview.refresh(force: true)
                    refreshedOverview = true
                }
                let searchTextBeforeLoad = kbSearchText
                await library.load()
                let savedKBName = selectedKBName
                let hasSavedKBName = !savedKBName.isEmpty
                let savedKBExists = hasSavedKBName && library.kbLibraries.contains(where: { (summary: LearningKBSummary) -> Bool in
                    summary.name == savedKBName
                })
                let needsSavedKBSelection = savedKBExists && library.selectedKB != savedKBName
                if needsSavedKBSelection {
                    if kbSearchText == searchTextBeforeLoad {
                        kbSearchText = ""
                    }
                    await library.selectKB(selectedKBName)
                } else if let selected = library.selectedKB {
                    if selectedKBName != selected, kbSearchText == searchTextBeforeLoad {
                        kbSearchText = ""
                    }
                    selectedKBName = selected
                }
                await plan.load()
                if refreshedOverview,
                   overview.overview?.learning?.anki?.review?.ok == true {
                    ankiDataStamp = Date()
                }
            }
            .refreshable {
                let searchTextBeforeLoad = kbSearchText
                await library.load()
                let savedKBName = selectedKBName
                let hasSavedKBName = !savedKBName.isEmpty
                let savedKBExists = hasSavedKBName && library.kbLibraries.contains(where: { (summary: LearningKBSummary) -> Bool in
                    summary.name == savedKBName
                })
                let needsSavedKBSelection = savedKBExists && library.selectedKB != savedKBName
                if needsSavedKBSelection {
                    if kbSearchText == searchTextBeforeLoad {
                        kbSearchText = ""
                    }
                    await library.selectKB(selectedKBName)
                } else if let selected = library.selectedKB {
                    if selectedKBName != selected, kbSearchText == searchTextBeforeLoad {
                        kbSearchText = ""
                    }
                    selectedKBName = selected
                }
                await plan.load()
                await overview.refresh(force: true)
                if overview.overview?.learning?.anki?.review?.ok == true {
                    ankiDataStamp = Date()
                }
            }
            .sheet(item: $selectedKBFile) { item in
                LearningKBFileViewer(library: item.library, name: item.name)
            }
        }
    }

    // 学习计划：今日 study 条目（plan 域，勾选存服务器）
    private var studyPlanPanel: some View {
        let items = studyItems
        let doneCount = items.filter { $0.done }.count
        return LearningFlatPanel {
            LazyVStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "今日学习计划", symbol: "checklist")
                if !items.isEmpty {
                    Label("\(doneCount)/\(items.count) 已做", systemImage: doneCount == items.count ? "checkmark.circle.fill" : "circle.lefthalf.righthalf")
                        .font(Typo.ui(14, .semibold)).monospacedDigit()
                        .foregroundStyle(doneCount == items.count ? Palette.ok : Palette.dim)
                }
                if plan.today == nil {
                    if let err = plan.error {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: err, actionTitle: planRetrying ? "重试中" : "重试", action: { retryPlan() })
                    } else {
                        ATLoadingRow(text: "学习计划加载中…")
                    }
                } else if plan.today?.items == nil {
                    ATEmptyState(
                        symbol: "checklist",
                        message: plan.error == nil ? "学习计划列表未知" : "上次获取时学习计划列表未知",
                        actionTitle: nil,
                        action: {}
                    )
                } else if items.isEmpty {
                    ATEmptyState(
                        symbol: "checklist",
                        message: plan.error == nil ? "今天还没有学习计划" : "上次获取时还没有学习计划",
                        actionTitle: nil,
                        action: {}
                    )
                } else {
                    ForEach(items) { item in
                        Button {
                            let key = String(describing: item.id)
                            guard !togglingPlanIDs.contains(key) else { return }
                            togglingPlanIDs.insert(key)
                            Task {
                                await plan.toggle(item)
                                togglingPlanIDs.remove(key)
                            }
                        } label: {
                            HStack(spacing: Space.sm) {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? Palette.ok : Palette.dim)
                                Text(item.title)
                                    .font(Typo.bodyText)
                                    .foregroundStyle(item.done ? Palette.dim : Palette.text)
                                    .strikethrough(item.done)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(togglingPlanIDs.contains(String(describing: item.id)))
                        .accessibilityLabel(item.done ? "取消完成：\(item.title)" : "标记完成：\(item.title)")
                        .accessibilityValue(item.done ? "已完成" : "未完成")
                    }
                }
                if let err = plan.error, plan.today != nil {
                    HStack(spacing: Space.sm) {
                        Label("本次未更新，以上为上次数据：\(err)", systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button(planRetrying ? "重试中" : "重试") {
                            retryPlan()
                        }
                        .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .buttonStyle(.plain)
                        .disabled(planRetrying)
                    }
                }
            }
        }
    }

    private func retryPlan() {
        guard !planRetrying else { return }
        planRetrying = true
        Task {
            await plan.load()
            planRetrying = false
        }
    }

    private func retryAnki() {
        guard !ankiRetrying else { return }
        ankiRetrying = true
        Task {
            await overview.refresh(force: true)
            if overview.overview?.learning?.anki?.review?.ok == true {
                ankiDataStamp = Date()
            }
            ankiRetrying = false
        }
    }

    private func deeptutorStatusColor(available: Bool, failed: Bool) -> Color {
        if available { return Palette.ok }
        if failed { return Palette.danger }
        return Palette.dim
    }

    private func deeptutorStatusText(available: Bool, failed: Bool) -> String {
        if learning == nil || learning?.deeptutor == nil { return "状态未知" }
        if available { return "服务可用" }
        if failed { return "连接异常" }
        return "状态未知"
    }

    // 入口一：DeepTutor 课程
    private var coursesPanel: some View {
        LearningFlatPanel {
            LazyVStack(alignment: .leading, spacing: Space.sm) {
                let deeptutor = learning?.deeptutor
                let deeptutorAvailable = deeptutor?.ok == true && deeptutor?.error == nil
                let deeptutorFailed = deeptutor?.ok == false || deeptutor?.error != nil
                ATSectionHeader(title: "DeepTutor 课程", symbol: "graduationcap.fill")
                ATStatusDot(
                    color: deeptutorStatusColor(available: deeptutorAvailable, failed: deeptutorFailed),
                    text: deeptutorStatusText(available: deeptutorAvailable, failed: deeptutorFailed)
                )
                if let items = library.courses?.items, !items.isEmpty {
                    ForEach(items) { course in
                        NavigationLink {
                            DTCourseDetailView(courseID: course.id,
                                               fallbackTitle: course.title,
                                               store: dtStore)
                        } label: {
                            HStack(spacing: Space.sm) {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(courseTitleText(course.title))
                                        .font(Typo.bodyText).foregroundStyle(Palette.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(courseMetaText(course))
                                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.dim)
                            }
                            .frame(minHeight: 52, alignment: .leading)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                        }
                        .accessibilityHint("轻点两下查看课程详情")
                        .buttonStyle(.plain)
                    }
                    if let err = library.courses?.error?.displayText ?? library.coursesError {
                        HStack(spacing: Space.sm) {
                            Label("刷新失败，以上为旧数据：\(err)", systemImage: "exclamationmark.triangle")
                                .font(Typo.auxText).foregroundStyle(Palette.warn)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button(library.isLoading ? "刷新中" : "重试") {
                                Task { await library.load() }
                            }
                            .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(.plain)
                            .disabled(library.isLoading)
                        }
                    }
                } else if library.isLoading && library.coursesError == nil {
                    ATLoadingRow(text: "课程加载中…")
                } else {
                    ATEmptyState(
                        symbol: "graduationcap",
                        message: (library.courses?.items == nil
                            ? (library.courses?.error?.displayText ?? library.coursesError ?? "课程列表未知")
                            : ((library.courses?.error?.displayText ?? library.coursesError).map { "上次获取时还没有课程（\($0)）" } ?? "还没有课程")),
                        actionTitle: (!library.isLoading && (library.coursesError != nil || library.courses?.error != nil)) ? "重试" : nil,
                        action: { Task { await library.load() } }
                    )
                }
                if let err = learning?.deeptutor?.error {
                    V22WriteError(text: err.displayText)
                }
            }
        }
    }

    private func courseTitleText(_ raw: String) -> String {
        raw.replacingOccurrences(of: "topik", with: "TOPIK", options: .caseInsensitive)
            .replacingOccurrences(of: "TOPIK3", with: "TOPIK 3")
    }

    private func courseMetaText(_ course: LearningCourse) -> String {
        let statusText = course.status == "active" ? "进行中" : "—"
        let interactionText: String
        if let interactions = course.interactions {
            interactionText = interactions == 0 ? "尚未互动" : "已互动 \(interactions) 次"
        } else {
            interactionText = "互动数暂未获取"
        }
        return statusText + " · " + interactionText
    }

    private func kbFileCountText(
        hasKBError: Bool,
        isOK: Bool,
        hasError: Bool,
        fileCount: Int?,
        loadedFileCount: Int?
    ) -> String {
        let prefix = hasKBError ? "上次 " : ""
        if isOK && !hasError {
            if let total = fileCount {
                let count = max(total, loadedFileCount ?? total)
                return prefix + "\(count) 个文件"
            }
            if let loaded = loadedFileCount, loaded > 0 {
                return prefix + "\(loaded) 个文件"
            }
        }
        return prefix + "文件数没拿到"
    }

    // 入口二：学习类知识库文件（个人库不在此展示）
    private var kbListNoticeText: String {
        guard let notice = library.kbListNotice else { return "" }
        if notice == "还没配置服务器" { return "还没配置服务器" }
        if !library.kbLibraries.isEmpty { return "知识库分类暂未刷新，下面显示上次数据" }
        if library.kbFiles?.libraries?.isEmpty == false {
            if notice == "知识库清单为空，已降级为全库文件列表" {
                return "知识库分类为空，下面显示全部资料"
            }
            return "知识库分类暂时没加载出来，下面显示全部资料"
        }
        return "知识库分类暂时没加载出来"
    }

    private var kbEmptyStateMessage: String {
        if let err = library.kbFiles?.error?.displayText ?? library.kbError {
            if library.kbFiles?.libraries?.isEmpty == true {
                return "上次获取时还没有知识库文件（\(err)）"
            }
            return err
        }
        if library.kbListNotice == "还没配置服务器" { return "还没配置服务器" }
        if library.kbFiles == nil { return "知识库状态未知" }
        if library.kbFiles?.libraries == nil { return "知识库列表未知" }
        if library.kbListNotice != nil || library.kbFiles?.libraries?.isEmpty == false {
            return "知识库分类暂时没加载出来"
        }
        return "还没有知识库文件"
    }

    private var kbPanel: some View {
        LearningFlatPanel {
            LazyVStack(alignment: .leading, spacing: Space.sm) {
                ATSectionHeader(title: "知识库", symbol: "folder.fill")
                    .accessibilityAddTraits(.isHeader)
                if library.kbListNotice != nil {
                    HStack(spacing: Space.sm) {
                        Label(kbListNoticeText, systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("重试") {
                            Task { await library.load() }
                        }
                        .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .buttonStyle(.plain)
                    }
                }
                if !library.kbLibraries.isEmpty {
                    if library.kbLibraries.count > 1 {
                        kbLibraryChips
                    }
                    kbSearchSection
                    if !showingKBSearchResults {
                        kbSelectedLibraryFiles
                    }
                    let kbListNoticeCleared = library.kbListNotice == nil
                    let hasKBFilesPayload = library.kbFiles != nil
                    let kbFilesErrText = library.kbFiles?.error?.displayText ?? library.kbError
                    if kbListNoticeCleared && hasKBFilesPayload, let err = kbFilesErrText {
                        Label("刷新失败，以上为旧数据：\(err)", systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if let libraries = library.kbFiles?.libraries, !libraries.isEmpty {
                    ForEach(libraries) { lib in
                        LazyVStack(alignment: .leading, spacing: Space.xxs) {
                            Button {
                                expandedLibrary = expandedLibrary == lib.name ? nil : lib.name
                            } label: {
                                HStack(spacing: Space.sm) {
                                    Text(lib.name)
                                        .font(Typo.bodyText).foregroundStyle(Palette.text)
                                    Text(kbFileCountText(hasKBError: library.kbError != nil || library.kbFiles?.error != nil, isOK: lib.ok == true, hasError: lib.error != nil, fileCount: lib.fileCount, loadedFileCount: lib.files?.count))
                                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                                    Spacer(minLength: 0)
                                    Image(systemName: expandedLibrary == lib.name
                                          ? "chevron.up" : "chevron.down")
                                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.dim)
                                }
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(lib.name)
                            .accessibilityValue(expandedLibrary == lib.name ? "已展开" : "已折叠")
                            .accessibilityHint("轻点两下展开或收起文件列表")
                            if lib.ok != true || lib.error != nil {
                                let rawMessage = lib.error?.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                                let message = (rawMessage?.isEmpty == false ? rawMessage : nil)
                                    ?? (lib.ok == nil ? "知识库状态未知" : "知识库不可用")
                                Label(message, systemImage: "exclamationmark.triangle")
                                    .font(Typo.auxText).foregroundStyle(Palette.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if expandedLibrary == lib.name {
                                let libIsOK = lib.ok == true
                                let libHasNoError = lib.error == nil
                                if libIsOK && libHasNoError, let files = lib.files {
                                    ForEach(files) { file in
                                    Button {
                                        selectedKBFile = LearningKBFileRef(library: lib.name, name: file.name)
                                    } label: {
                                        HStack(spacing: Space.sm) {
                                            Image(systemName: "doc.text")
                                                .font(Typo.ui(14, .regular)).foregroundStyle(Palette.dim)
                                            Text(kbFileTitle(file.name))
                                                .font(Typo.bodyText).foregroundStyle(Palette.text)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right")
                                                .font(Typo.ui(12, .semibold))
                                                .foregroundStyle(Palette.dim)
                                                .accessibilityHidden(true)
                                        }
                                        .frame(minHeight: 52, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(kbFileTitle(file.name))
                                    .accessibilityHint("轻点两下打开文件预览")
                                    }
                                }
                                if lib.ok != true || lib.error != nil {
                                    EmptyView()
                                } else if let files = lib.files {
                                    if let total = lib.fileCount, files.count < total {
                                        Label("只显示了 \(files.count)/\(total) 个文件", systemImage: "exclamationmark.triangle")
                                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.warn)
                                            .fixedSize(horizontal: false, vertical: true)
                                    } else if files.isEmpty {
                                        if lib.fileCount == 0 {
                                            ATEmptyState(symbol: "doc", message: (library.kbError != nil || library.kbFiles?.error != nil) ? "上次获取时还没有文件" : "这个库还没有文件", actionTitle: nil, action: {})
                                        } else {
                                            ATEmptyState(symbol: "doc", message: (library.kbError != nil || library.kbFiles?.error != nil) ? "上次获取时文件列表状态未知" : "文件列表状态暂未获取", actionTitle: nil, action: {})
                                        }
                                    }
                                } else if lib.fileCount == 0 {
                                    ATEmptyState(symbol: "doc", message: (library.kbError != nil || library.kbFiles?.error != nil) ? "上次获取时还没有文件" : "这个库还没有文件", actionTitle: nil, action: {})
                                } else {
                                    ATEmptyState(symbol: "doc", message: (library.kbError != nil || library.kbFiles?.error != nil) ? "上次获取时文件列表没拿到" : "文件列表没拿到", actionTitle: nil, action: {})
                                }
                                if let updated = lib.lastUpdated, let text = kbUpdatedText(updated) {
                                    Text((lib.ok == true && lib.error == nil && library.kbError == nil && library.kbFiles?.error == nil ? "" : "上次") + text)
                                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                    if let err = library.kbFiles?.error?.displayText ?? library.kbError {
                        Label("刷新失败，以上为旧数据：\(err)", systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if library.isLoading && library.kbError == nil {
                    ATLoadingRow(text: "知识库加载中…")
                } else {
                    ATEmptyState(
                        symbol: "folder",
                        message: kbEmptyStateMessage,
                        actionTitle: (library.kbError != nil || library.kbFiles?.error != nil) ? "重试" : nil,
                        action: { Task { await library.load() } }
                    )
                }
            }
        }
    }

    private var kbLibraryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: Space.sm) {
                ForEach(library.kbLibraries) { summary in
                    let selected = library.selectedKB == summary.name
                    Button {
                        if library.selectedKB != summary.name {
                            selectedKBName = summary.name
                            kbSearchText = ""
                            Task { await library.selectKB(summary.name) }
                        }
                    } label: {
                        Text(summary.name)
                            .font(Typo.ui(14, .semibold))
                            .foregroundStyle(selected ? Palette.accent : Palette.text)
                        .padding(.horizontal, Space.md)
                        .padding(.vertical, Space.xs)
                        .frame(minHeight: 44)
                        .background(
                            (selected ? Palette.accent.opacity(0.16) : Palette.bgRaised),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(selected ? Palette.accent : Palette.dim.opacity(0.25), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(summary.fileCount.map { "\(summary.name)，\($0) 个文件" } ?? summary.name)
                    .accessibilityHint("轻点两下切换到该知识库")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, Space.xxs)
        }
    }

    private func kbSelectedFileCount(total: Int, loaded: Int, isStale: Bool) -> Int {
        isStale ? loaded : max(total, loaded)
    }

    private func kbSelectedFilesStatusText(total: Int) -> String {
        if library.selectedKBFilesLoading {
            return "正在获取文件列表…"
        }
        if library.selectedKBFilesError != nil {
            if let loaded = library.selectedKBFiles?.count {
                return "文件列表刷新失败，上次共 \(loaded) 个文件"
            }
            return "文件列表刷新失败，文件数暂未获取"
        }
        if let loaded = library.selectedKBFiles?.count {
            return "文件列表不全，只显示 \(loaded)/\(total) 个文件"
        }
        return "文件列表不全，共 \(total) 个文件"
    }

    private var kbSelectedLibraryFiles: some View {
        let selectedName = library.selectedKB
        let selectedSummary = selectedName.flatMap { name in
            library.kbLibraries.first(where: { $0.name == name })
        }
        let isSelectedStale = library.selectedKBFilesError != nil || library.selectedKBFilesLoading
        let selectedCountText: String
        if let total = selectedSummary?.fileCount {
            let hasLoadedFiles = library.selectedKBFiles != nil
            let prefix = (hasLoadedFiles && isSelectedStale) ? "· 上次 " : "· "
            if let loaded = library.selectedKBFiles?.count {
                let count = kbSelectedFileCount(total: total, loaded: loaded, isStale: isSelectedStale)
                selectedCountText = "\(prefix)\(count) 个文件"
            } else if library.selectedKBFilesError != nil {
                selectedCountText = "· 文件数暂未获取"
            } else {
                selectedCountText = "\(prefix)\(total) 个文件"
            }
        } else if let files = library.selectedKBFiles {
            if files.isEmpty {
                selectedCountText = "· 文件数暂未获取"
            } else {
                let prefix = isSelectedStale ? "· 上次 " : "· "
                selectedCountText = "\(prefix)\(files.count) 个文件"
            }
        } else {
            selectedCountText = "· 文件数暂未获取"
        }
        return LazyVStack(alignment: .leading, spacing: Space.sm) {
            if let selectedName {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(selectedName)
                        .font(Typo.ui(15, .semibold))
                        .foregroundStyle(Palette.text)
                    Text(selectedCountText)
                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                    Spacer(minLength: 0)
                }
                if let desc = selectedSummary?.description {
                    let cleaned = desc
                        .replacingOccurrences(of: "Knowledge base:", with: "", options: .caseInsensitive)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleaned.isEmpty, cleaned != selectedName {
                        Text(cleaned)
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                }
            } else {
                Text("请选择知识库")
                    .font(Typo.auxText).foregroundStyle(Palette.dim)
            }
            if selectedName == nil {
                EmptyView()
            } else if library.selectedKBFilesLoading && library.selectedKBFiles == nil {
                ATLoadingRow(text: "文件加载中…")
            } else if let err = library.selectedKBFilesError, library.selectedKBFiles == nil {
                ATEmptyState(
                    symbol: "exclamationmark.triangle",
                    message: err,
                    actionTitle: "重试",
                    action: {
                        Task { await library.retrySelectedKBFiles() }
                    }
                )
            } else if let files = library.selectedKBFiles {
                if let err = library.selectedKBFilesError {
                    HStack(spacing: Space.sm) {
                        Label("刷新失败，显示上次文件：\(err)", systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button(library.selectedKBFilesLoading ? "刷新中" : "重试") { Task { await library.retrySelectedKBFiles() } }
                            .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                            .disabled(library.selectedKBFilesLoading)
                    }
                }
                if files.isEmpty {
                    let isFreshFileList = !library.selectedKBFilesLoading
                        && library.selectedKBFilesError == nil
                        && library.selectedKBFiles != nil
                    let knownTotal: Int? = selectedSummary?.fileCount
                    if isFreshFileList, let total = knownTotal, total > 0 {
                        let statusText = kbSelectedFilesStatusText(total: total)
                        Label(statusText, systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if library.selectedKBFilesLoading {
                        ATLoadingRow(text: "正在获取文件列表…")
                    } else if library.selectedKBFilesError != nil {
                        ATEmptyState(symbol: "exclamationmark.triangle", message: selectedSummary?.fileCount == 0 ? "文件列表暂时获取失败，上次获取时这个库没有文件" : "文件列表暂时获取失败", actionTitle: nil, action: {})
                    } else if library.selectedKBFiles != nil && selectedSummary?.fileCount == 0 {
                        ATEmptyState(symbol: "doc", message: "这个库还没有文件", actionTitle: nil, action: {})
                    } else {
                        ATEmptyState(symbol: "doc", message: "文件列表状态暂未获取", actionTitle: nil, action: {})
                    }
                } else {
                    ForEach(files) { file in
                        Button {
                            if let selected = selectedName {
                                selectedKBFile = LearningKBFileRef(library: selected, name: file.name)
                            }
                        } label: {
                            HStack(spacing: Space.sm) {
                                Image(systemName: "doc.text")
                                    .font(Typo.ui(14, .regular)).foregroundStyle(Palette.dim)
                                Text(kbFileTitle(file.name))
                                    .font(Typo.bodyText).foregroundStyle(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.dim)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 52, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(kbFileTitle(file.name))
                        .accessibilityHint("轻点两下打开文件预览")
                    }
                    if library.selectedKBFilesLoading {
                        Text("正在刷新，显示上次文件列表")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if library.selectedKBFilesError != nil {
                        Label("刷新失败，显示上次文件列表", systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let knownSummaryTotal: Int? = selectedSummary?.fileCount
                    if let total = knownSummaryTotal, files.count < total {
                        Label("只显示了 \(files.count)/\(total) 个文件", systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if library.selectedKBFilesLoading {
                ATLoadingRow(text: "正在获取文件列表…")
            } else if library.selectedKBFilesError != nil {
                ATEmptyState(symbol: "exclamationmark.triangle", message: "文件列表暂时获取失败", actionTitle: nil, action: {})
            } else {
                ATEmptyState(symbol: "doc", message: "文件列表状态暂未获取", actionTitle: nil, action: {})
            }
        }
    }

    private func kbFileTitle(_ raw: String) -> String {
        let leaf = (raw as NSString).lastPathComponent
        let base = (leaf as NSString).deletingPathExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else {
            return "未命名资料"
        }
        return base
    }

    private func kbUpdatedText(_ raw: String) -> String? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = formatter.date(from: raw)
        if date == nil {
            formatter.formatOptions = [.withInternetDateTime]
            date = formatter.date(from: raw)
        }
        return date.map { "更新于 " + $0.formatted(date: .abbreviated, time: .shortened) }
    }

    private var showingKBSearchResults: Bool {
        library.kbSearchQuery != nil && library.kbSearchError == nil && !library.isSearchingKB
    }

    private var kbSearchDisabled: Bool {
        if library.kbSearchQuery != nil || library.isSearchingKB {
            return false
        }
        let knownFileCount: Int? = library.selectedKB.flatMap { name -> Int? in
            library.kbLibraries.first(where: { $0.name == name })?.fileCount
        }
        let isFreshEmptyFileList = library.selectedKBFilesError == nil
            && library.selectedKBFiles?.isEmpty == true
            && !library.selectedKBFilesLoading
        if isFreshEmptyFileList && knownFileCount == 0 {
            return true
        }
        return false
    }

    private var kbSearchSection: some View {
        LazyVStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                Image(systemName: "magnifyingglass")
                    .font(Typo.ui(15, .regular))
                    .foregroundStyle(Palette.dim)
                TextField("搜索知识库内容", text: $kbSearchText)
                    .textFieldStyle(.plain)
                    .font(Typo.bodyText)
                    .foregroundStyle(Palette.text)
                    .tint(Palette.accent)
                    .submitLabel(.search)
                    .disabled(kbSearchDisabled)
                    .onChange(of: kbSearchText) { newValue in
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty || trimmed != library.kbSearchQuery {
                            library.clearKBSearch()
                        }
                    }
                    .onSubmit {
                        Task { await library.searchKB(query: kbSearchText) }
                    }
                if !kbSearchText.isEmpty {
                    Button {
                        kbSearchText = ""
                        library.clearKBSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(Typo.ui(16, .regular))
                            .foregroundStyle(Palette.dim)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索内容")
                }
            }
            .padding(.leading, Space.sm)
            .frame(minHeight: 44)
            .background(Palette.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Palette.fieldBorder, lineWidth: 1))
            .accessibilityElement(children: .contain)

            if kbSearchDisabled {
                Text("知识库暂无资料，暂不能搜索")
                    .font(Typo.auxText).foregroundStyle(Palette.dim)
            } else if library.isSearchingKB {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(Palette.accent)
                    .accessibilityLabel("正在搜索知识库")
            } else if let err = library.kbSearchError {
                HStack(spacing: Space.sm) {
                    Text(err == "状态未知" ? "搜索状态未知" : "搜索暂时失败，请稍后重试")
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("重试") {
                        Task { await library.searchKB(query: kbSearchText) }
                    }
                    .font(Typo.ui(13, .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
                }
            } else if showingKBSearchResults {
                HStack {
                    Text("找到 \(library.kbSearchResults.count) 条结果")
                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                    Spacer(minLength: 0)
                    Button("清除") {
                        kbSearchText = ""
                        library.clearKBSearch()
                    }
                    .font(Typo.ui(13, .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
                }
                if library.kbSearchResults.isEmpty {
                    Text("没有找到相关内容")
                        .font(Typo.bodyText).foregroundStyle(Palette.dim)
                        .frame(minHeight: 44, alignment: .leading)
                } else {
                    ForEach(library.kbSearchResults) { result in
                        let libName = result.library
                        Button {
                            if let name = result.name, let libName {
                                selectedKBFile = LearningKBFileRef(library: libName, name: name)
                            }
                        } label: {
                            HStack(alignment: .top, spacing: Space.sm) {
                                Image(systemName: "doc.text")
                                    .font(Typo.ui(15, .regular)).foregroundStyle(Palette.dim)
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(kbFileTitle(result.name ?? ""))
                                        .font(Typo.bodyText).foregroundStyle(Palette.text)
                                    if let snippet = result.snippet, !snippet.isEmpty {
                                        Text(snippet)
                                            .font(Typo.auxText).foregroundStyle(Palette.dim)
                                            .lineLimit(3)
                                    }
                                }
                                Spacer(minLength: 0)
                                if result.name != nil && libName != nil {
                                    Image(systemName: "chevron.right")
                                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.dim)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(result.library.map { "\(kbFileTitle(result.name ?? ""))，\($0)" } ?? kbFileTitle(result.name ?? ""))
                        .disabled(result.name == nil || libName == nil)
                    }
                }
            }
        }
    }

    // 入口三：Anki
    private var ankiPanelStatusColor: Color {
        let review = learning?.anki?.review
        let stats = learning?.anki?.stats
        if review?.ok == true {
            return stats?.ok == true ? Palette.ok : Palette.warn
        }
        if review?.ok == false {
            return Palette.warn
        }
        return Palette.dim
    }

    private var ankiPanelStatusText: String {
        let review = learning?.anki?.review
        let stats = learning?.anki?.stats
        if review?.ok == true {
            return stats?.ok == true ? "服务正常" : "部分数据未获取"
        }
        if review?.ok == false {
            return "连接异常"
        }
        if overview.overview == nil {
            return "获取中"
        }
        if learning == nil {
            return "状态未知"
        }
        if learning?.anki == nil {
            return "未接入"
        }
        return "状态未知"
    }

    private var ankiPanel: some View {
        LearningFlatPanel {
            VStack(alignment: .leading, spacing: Space.md) {
                let review = learning?.anki?.review
                let stats = learning?.anki?.stats
                let ankiStatusColor = ankiPanelStatusColor
                let ankiStatusText = ankiPanelStatusText
                HStack(spacing: Space.sm) {
                    ATSectionHeader(title: "Anki 复习", symbol: "book.fill")
                    Spacer(minLength: 0)
                    ATStatusDot(
                        color: ankiStatusColor,
                        text: ankiStatusText
                    )
                }

                if let r = review, r.ok == true || ankiDataStamp != nil {
                    let dueReviewValue: String = r.dueReview.map { ankiCount($0) } ?? "—"
                    let dueReviewUnit: String = r.dueReview != nil ? "张" : ""
                    let todayReviewValue: String = stats?.ok == true ? (stats?.reviewsToday.map { ankiCount($0) } ?? "—") : "—"
                    let todayReviewUnit: String = (stats?.ok == true && stats?.reviewsToday != nil) ? "次" : ""
                    let todayMinutesValue: String = r.todayMinutes.map { String(format: "%.0f", Double($0)) } ?? "—"
                    let todayMinutesUnit: String = r.todayMinutes != nil ? "分钟" : ""
                    VStack(alignment: .leading, spacing: Space.md) {
                        HStack(alignment: .top, spacing: Space.sm) {
                            ankiCoreFact(title: "待复习", value: dueReviewValue, unit: dueReviewUnit, prominent: true)
                            ankiCoreFact(title: "今日复习", value: todayReviewValue, unit: todayReviewUnit, prominent: false)
                            ankiCoreFact(title: "今日学习", value: todayMinutesValue, unit: todayMinutesUnit, prominent: false)
                        }
                        Text("今日学习为自动记录，只读")
                            .font(Typo.auxText).foregroundStyle(Palette.dim)

                        if r.ok == true, stats?.ok != true {
                            HStack(spacing: Space.sm) {
                                Text("复习次数与保持率暂未获取")
                                    .font(Typo.auxText).foregroundStyle(Palette.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Button(ankiRetrying ? "刷新中" : "重试") {
                                    retryAnki()
                                }
                                .disabled(ankiRetrying)
                                .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: Space.md) {
                            ankiSecondaryFact(title: "学习中", value: r.learning.map { "\(ankiCount($0)) 张" } ?? "—")
                            ankiSecondaryFact(title: "新卡", value: r.newCards.map { "\(ankiCount($0)) 张" } ?? "—")
                        }

                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            Text(r.cardsTotal.map { "总卡片 \(ankiCount($0)) 张" } ?? "总卡片 —")
                            Text("·")
                            if stats?.ok == true, let retention = stats?.retentionPct {
                                Text("保持率 \(String(format: "%.0f", Double(retention)))%")
                            } else if stats?.ok != true {
                                Text("保持率暂未获取")
                            } else {
                                Text("保持率暂无数据")
                            }
                        }
                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)

                        if r.ok == true {
                            Text(ankiDataStamp.map { "最近检查于 \($0.formatted(date: .omitted, time: .shortened))" } ?? "数据时间暂未获取")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        } else {
                            HStack(spacing: Space.sm) {
                                Text(ankiDataStamp.map { "显示 \($0.formatted(date: .omitted, time: .shortened)) 的上次数据" } ?? "显示的是上次数据，时间暂未获取")
                                    .font(Typo.auxText).foregroundStyle(Palette.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Button(ankiRetrying ? "刷新中" : "重试") {
                                    retryAnki()
                                }
                                .disabled(ankiRetrying)
                                .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                                .frame(minWidth: 44, minHeight: 44)
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else if review != nil {
                    Label(review?.ok == false ? (ankiDataStamp != nil ? "Anki 暂时连接异常，上次数据暂未刷新" : "Anki 暂时连接异常，暂未获取到可用数据") : "Anki 状态暂未获取", systemImage: "exclamationmark.triangle")
                        .font(Typo.auxText).foregroundStyle(Palette.warn)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(ankiRetrying ? "刷新中" : "重试") {
                        retryAnki()
                    }
                    .disabled(ankiRetrying)
                    .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
                } else if overview.overview == nil {
                    ATLoadingRow(text: "Anki 状态加载中…")
                } else if learning == nil || learning?.anki != nil {
                    Text(learning == nil ? "学习状态暂未获取" : "Anki 状态暂未获取")
                        .font(Typo.auxText).foregroundStyle(Palette.warn)
                    Button(ankiRetrying ? "刷新中" : "重试") {
                        retryAnki()
                    }
                    .disabled(ankiRetrying)
                    .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
                } else {
                    Text("Anki 未接入")
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                }

                if let urlString = learning?.links?.anki, let url = URL(string: urlString) {
                    Link(destination: url) {
                        Text("打开 Anki 复习")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .font(Typo.ui(16, .semibold))
                    .foregroundStyle(Palette.accent)
                    .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .buttonStyle(.plain)
                } else {
                    Text("暂时无法打开 Anki")
                        .font(Typo.ui(16, .semibold)).foregroundStyle(Palette.dim)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Palette.bgRaised, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .accessibilityLabel("暂时无法打开 Anki，按钮已禁用")
                }
            }
        }
    }

    private func ankiCoreFact(title: String, value: String, unit: String, prominent: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(Typo.auxText).foregroundStyle(Palette.dim)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(value)
                    .font(prominent ? Typo.ui(26, .semibold) : Typo.ui(22, .semibold)).monospacedDigit()
                    .foregroundStyle(prominent ? Palette.accent : Palette.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if !unit.isEmpty {
                    Text(unit).font(Typo.auxText).foregroundStyle(Palette.dim)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func ankiCount(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private func ankiSecondaryFact(title: String, value: String) -> some View {
        HStack(spacing: Space.xs) {
            Text(title).font(Typo.auxText).foregroundStyle(Palette.dim)
            Text(value).font(Typo.ui(15, .semibold)).monospacedDigit().foregroundStyle(Palette.text)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var languageChannelURL: URL? {
        guard let urlString = learning?.links?.languageChannel else { return nil }
        return URL(string: urlString)
    }

    private var languagePanel: some View {
        LearningFlatPanel {
            if let url = languageChannelURL, learning?.languageChannel?.available == true {
                Link(destination: url) {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "waveform")
                            .font(Typo.ui(20, .regular)).foregroundStyle(Palette.accent)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("语言频道")
                                .font(Typo.ui(16, .semibold)).foregroundStyle(Palette.text)
                            Text("入口可用，轻点打开")
                                .font(Typo.auxText).foregroundStyle(Palette.dim)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.dim)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if overview.overview == nil {
                languageStatusRow(symbol: "waveform", iconColor: Palette.dim, title: "语言频道", detail: "状态获取中…")
            } else if learning?.languageChannel?.available == false
                        || (learning?.links?.languageChannel != nil && languageChannelURL == nil) {
                languageStatusRow(symbol: "exclamationmark.triangle", iconColor: Palette.warn, title: "语言频道暂不可用", detail: "当前入口无法连接")
            } else if learning == nil || learning?.languageChannel != nil || learning?.links?.languageChannel != nil {
                languageStatusRow(symbol: "waveform", iconColor: Palette.dim, title: "语言频道状态暂未获取", detail: "当前无法确认入口是否可用")
            } else {
                languageStatusRow(symbol: "waveform", iconColor: Palette.dim, title: "尚未配置语言频道", detail: "配置后可在这里查看学习内容")
            }
        }
    }

    private func languageStatusRow(symbol: String, iconColor: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(Typo.ui(20, .regular)).foregroundStyle(iconColor)
                .frame(width: 20, alignment: .center)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(Typo.ui(16, .semibold)).foregroundStyle(Palette.text)
                Text(detail)
                    .font(Typo.auxText).foregroundStyle(Palette.dim)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

struct LearningKBFileViewer: View {
    let library: String
    let name: String
    @Environment(\.dismiss) private var dismiss
    @State private var content: LearningKBFileContent?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.groupGap) {
                    Text("原始文件名：\(name)")
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if isLoading {
                        ATLoadingRow(text: "加载中…")
                    } else if let message = errorMessage {
                        let staleContent = content
                        let canShowStaleContent = staleContent?.ok == true
                            && staleContent?.error == nil
                            && staleContent?.content != nil
                        if canShowStaleContent, let loaded = staleContent {
                            Label(message == "文件读取状态未确认" ? "刷新状态未确认，显示上次内容：\(message)" : "刷新失败，显示上次内容：\(message)", systemImage: "exclamationmark.triangle")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                                .fixedSize(horizontal: false, vertical: true)
                            contentBody(loaded)
                        } else {
                            ATEmptyState(
                                symbol: "exclamationmark.triangle",
                                message: message,
                                actionTitle: "重试",
                                action: { Task { await load() } }
                            )
                        }
                    } else if let loaded = content {
                        contentBody(loaded)
                    } else {
                        ATLoadingRow(text: "加载中…")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.pageMargin)
                .padding(.vertical, Space.md)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("资料预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("关闭文件预览")
                }
            }
            .task { await load() }
        }
    }

    private func kbFileErrorText(_ content: LearningKBFileContent, messageText: String?) -> String {
        if let messageText = messageText, !messageText.isEmpty {
            return messageText
        }
        if content.ok == nil && content.error == nil {
            return "文件读取状态未确认"
        }
        return "读取文件失败"
    }

    private func kbFileCanRetry(_ content: LearningKBFileContent) -> Bool {
        content.error?.retryable == true || (content.ok != true && content.error == nil)
    }

    @ViewBuilder
    private func contentBody(_ content: LearningKBFileContent) -> some View {
        let rawErrorMessage = content.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let messageText: String? = rawErrorMessage?.isEmpty == false ? rawErrorMessage : nil
        let errorText = kbFileErrorText(content, messageText: messageText)
        let canRetry = kbFileCanRetry(content)
        if content.ok != true || content.error != nil {
            ATEmptyState(
                symbol: content.error?.code == "UNSUPPORTED_TYPE" ? "doc.badge.gearshape" : "exclamationmark.triangle",
                message: content.error?.code == "UNSUPPORTED_TYPE"
                    ? "这种文件不能预览"
                    : errorText,
                actionTitle: canRetry ? "重试" : nil,
                action: { Task { await load() } }
            )
        } else {
            if let text = content.content {
                if text.isEmpty {
                    if content.truncated == true || content.truncated == nil {
                        ATEmptyState(symbol: "doc", message: "文件内容暂未获取", actionTitle: "重试", action: { Task { await load() } })
                    } else {
                        ATEmptyState(symbol: "doc", message: "这个文件是空的", actionTitle: nil, action: {})
                    }
                } else {
                    if content.truncated == true {
                        Label("文件太大，只显示一部分", systemImage: "exclamationmark.triangle")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ATCard {
                        Text(text)
                            .font(Typo.bodyText)
                            .lineSpacing(Space.xs)
                            .foregroundStyle(Palette.text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                ATEmptyState(symbol: "doc", message: "文件内容暂未获取", actionTitle: "重试", action: { Task { await load() } })
            }
        }
    }

    private func load() async {
        guard !isLoading else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            errorMessage = "还没配置服务器"
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let r: (data: LearningKBFileContent, meta: SuperAppMeta?) = try await api.get(
                SuperAppEndpoint.learningKBFile,
                query: [
                    URLQueryItem(name: "library", value: library),
                    URLQueryItem(name: "kb", value: library),
                    URLQueryItem(name: "name", value: name)
                ]
            )
            if r.data.error?.code == "UNSUPPORTED_TYPE" {
                content = r.data
                errorMessage = nil
                return
            }
            if r.data.ok != true || r.data.error != nil {
                let rawErrorMessage = r.data.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
                errorMessage = (rawErrorMessage?.isEmpty == false ? rawErrorMessage : nil)
                    ?? (r.data.ok == nil && r.data.error == nil ? "文件读取状态未确认" : "读取文件失败")
                return
            }
            content = r.data
        } catch let e as SuperAppAPIError {
            let msg = e.message.trimmingCharacters(in: .whitespacesAndNewlines)
            errorMessage = msg.isEmpty ? "读取文件失败" : msg
        } catch {
            errorMessage = "读取文件失败"
        }
    }
}

private struct LearningFlatPanel<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        ATCard {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
