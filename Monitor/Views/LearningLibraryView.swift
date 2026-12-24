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
            name = single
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
        name = n ?? i ?? t
        description = try? c.decode(String.self, forKey: .description)
        fileCount = Self.flexibleInt(c, .fileCount) ?? Self.flexibleInt(c, .fileCountAlt)
    }

    private static func flexibleInt(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let v = try? c.decode(Int.self, forKey: key) { return v }
        if let s = try? c.decode(String.self, forKey: key) { return Int(s) }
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
        if (libraries?.isEmpty ?? true) && files == nil {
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
        if let d = try? c.decode(Double.self, forKey: .score) {
            score = d
        } else if let s = try? c.decode(String.self, forKey: .score) {
            score = Double(s)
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
            error = "还没配置服务器"
            coursesError = "还没配置服务器"
            kbError = "还没配置服务器"
            kbListNotice = "还没配置服务器"
            selectedKBFilesError = "还没配置服务器"
            return
        }
        isLoading = true
        defer { isLoading = false }
        error = nil
        coursesError = nil
        kbError = nil
        clearKBSearch()
        do {
            let c: (data: LearningCourses, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningCourses)
            if c.data.ok == false || c.data.error != nil {
                let msg = c.data.error?.displayText ?? "读取课程失败"
                error = msg
                coursesError = msg
            } else {
                courses = c.data
                coursesError = nil
            }
        } catch let e as SuperAppAPIError {
            error = e.message
            coursesError = e.message
        } catch {
            self.error = "读取课程失败"
            coursesError = "读取课程失败"
        }
        do {
            let k: (data: LearningKBFiles, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningKBFiles)
            if k.data.ok == false || k.data.error != nil {
                let msg = k.data.error?.displayText ?? "读取知识库文件失败"
                error = msg
                kbError = msg
            } else {
                kbFiles = k.data
                kbError = nil
            }
        } catch let e as SuperAppAPIError {
            error = e.message
            kbError = e.message
        } catch {
            self.error = "读取知识库文件失败"
            kbError = "读取知识库文件失败"
        }
        await loadKBList(api: api)
    }

    private func loadKBList(api: SuperAppAPI) async {
        do {
            let r: (data: LearningKBListResponse, meta: SuperAppMeta?) =
                try await api.get(SuperAppEndpoint.learningKBList)
            if r.data.ok == false || r.data.error != nil {
                let msg = r.data.error?.displayText ?? "读取知识库清单失败"
                applyKBListFallback(message: "知识库清单不可用（\(msg)），已降级为全库文件列表")
                return
            }
            let entries = [r.data.items, r.data.libraries, r.data.kbs]
                .compactMap { $0 }
                .first(where: { !$0.isEmpty }) ?? []
            let summaries = entries.compactMap { entry -> LearningKBSummary? in
                guard let name = entry.name, !name.isEmpty else { return nil }
                return LearningKBSummary(name: name, description: entry.description, fileCount: entry.fileCount)
            }
            if summaries.isEmpty {
                applyKBListFallback(message: "知识库清单为空，已降级为全库文件列表")
                return
            }
            kbLibraries = summaries
            kbListNotice = nil
            if selectedKB == nil || !summaries.contains(where: { $0.name == selectedKB }) {
                selectedKB = summaries.first?.name
            }
            if let selected = selectedKB {
                selectedKBFiles = nil
                await loadKBFiles(for: selected, api: api)
            }
        } catch let e as SuperAppAPIError {
            applyKBListFallback(message: "知识库清单不可用（\(e.message)），已降级为全库文件列表")
        } catch {
            applyKBListFallback(message: "知识库清单不可用，已降级为全库文件列表")
        }
    }

    private func applyKBListFallback(message: String) {
        kbLibraries = []
        selectedKB = nil
        selectedKBFiles = nil
        selectedKBFilesError = nil
        kbListNotice = message
    }

    func selectKB(_ name: String) async {
        selectedKB = name
        selectedKBFiles = nil
        selectedKBFilesError = nil
        clearKBSearch()
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            selectedKBFilesError = "还没配置服务器"
            return
        }
        await loadKBFiles(for: name, api: api)
    }

    private func loadKBFiles(for kb: String, api: SuperAppAPI) async {
        kbFilesToken += 1
        let token = kbFilesToken
        selectedKBFilesLoading = true
        selectedKBFilesError = nil
        defer { if token == kbFilesToken { selectedKBFilesLoading = false } }
        do {
            let r: (data: LearningKBFilesByKB, meta: SuperAppMeta?) =
                try await api.get(
                    SuperAppEndpoint.learningKBFiles,
                    query: [URLQueryItem(name: "kb", value: kb)]
                )
            guard token == kbFilesToken, selectedKB == kb else { return }
            if r.data.ok == false || r.data.error != nil {
                let msg = r.data.error?.displayText ?? "读取知识库文件失败"
                selectedKBFiles = nil
                selectedKBFilesError = msg
                return
            }
            let files: [LearningKBFile]?
            var libraryError: String? = nil
            if let libraries = r.data.libraries, !libraries.isEmpty {
                if let lib = libraries.first(where: { $0.name == kb }) {
                    if lib.ok == false || lib.error != nil {
                        libraryError = lib.error?.displayText ?? "读取知识库文件失败"
                        files = nil
                    } else if let libFiles = lib.files {
                        files = libFiles
                    } else if let directFiles = r.data.files {
                        files = directFiles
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
            } else if let directFiles = r.data.files {
                files = directFiles
            } else if let single = r.data.singleLibrary {
                if single.ok == false || single.error != nil {
                    libraryError = single.error?.displayText ?? "读取知识库文件失败"
                    files = nil
                } else if let singleFiles = single.files {
                    files = singleFiles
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
            selectedKBFiles = files
            selectedKBFilesError = libraryError
        } catch let e as SuperAppAPIError {
            guard token == kbFilesToken, selectedKB == kb else { return }
            selectedKBFiles = nil
            selectedKBFilesError = e.message
        } catch {
            guard token == kbFilesToken, selectedKB == kb else { return }
            selectedKBFiles = nil
            selectedKBFilesError = "读取知识库文件失败"
        }
    }

    func searchKB(query: String) async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            clearKBSearch()
            return
        }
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
            if r.data.ok == false || r.data.error != nil {
                kbSearchError = r.data.error?.displayText ?? "搜索知识库失败"
                return
            }
            let arrays = [r.data.items, r.data.results, r.data.hits].compactMap { $0 }
            guard !arrays.isEmpty else {
                kbSearchError = "搜索响应缺少结果列表"
                return
            }
            let hits = arrays.first(where: { !$0.isEmpty }) ?? []
            kbSearchResults = hits.map { hit in
                LearningKBSearchResult(
                    name: hit.name ?? hit.file ?? hit.path,
                    library: hit.library ?? hit.kb,
                    snippet: hit.snippet ?? hit.preview ?? hit.excerpt ?? hit.content,
                    score: hit.score
                )
            }
        } catch let e as SuperAppAPIError {
            guard token == kbSearchToken else { return }
            kbSearchError = e.message
        } catch {
            guard token == kbSearchToken else { return }
            kbSearchError = "搜索知识库失败"
        }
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
                    DeepTutorEntryCard()
                    if let first = library.courses?.items?.first {
                        DTPendingQuestionCard(courseID: first.id, courseTitle: first.title)
                    }
                    languageOverviewPanel
                    studyPlanPanel
                    coursesPanel
                    kbPanel
                    ankiPanel
                    languagePanel
                }
                .padding(.horizontal, Space.pageMargin)
                .padding(.bottom, 92)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("学习")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await library.load()
                if !selectedKBName.isEmpty,
                   library.kbLibraries.contains(where: { $0.name == selectedKBName }),
                   library.selectedKB != selectedKBName {
                    await library.selectKB(selectedKBName)
                } else if let selected = library.selectedKB {
                    selectedKBName = selected
                }
                await plan.load()
            }
            .refreshable {
                await library.load()
                if !selectedKBName.isEmpty,
                   library.kbLibraries.contains(where: { $0.name == selectedKBName }),
                   library.selectedKB != selectedKBName {
                    await library.selectKB(selectedKBName)
                } else if let selected = library.selectedKB {
                    selectedKBName = selected
                }
                await plan.load()
                await overview.refresh(force: true)
            }
            .sheet(item: $selectedKBFile) { item in
                LearningKBFileViewer(library: item.library, name: item.name)
            }
        }
    }

    // 多语言总览：四门语言与当前目标
    private var languageOverviewPanel: some View {
        LearningFlatPanel {
            LazyVStack(alignment: .leading, spacing: 8) {
                ATSectionHeader(title: "多语言", symbol: "globe")
                languageRow("英语", "雅思备考")
                languageRow("日语", "JLPT N2")
                languageRow("韩语", "TOPIK 3 · 目标 2027-04")
                languageRow("俄语", "入门")
            }
        }
    }

    private func languageRow(_ name: String, _ status: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(name)
                .font(Typo.bodyText).foregroundStyle(Palette.text)
            Spacer(minLength: 0)
            Text(status)
                .font(Typo.auxText).monospacedDigit()
                .foregroundStyle(Palette.dim)
        }
    }

    // 学习计划：今日 study 条目（plan 域，勾选存服务器）
    private var studyPlanPanel: some View {
        let items = studyItems
        let doneCount = items.filter { $0.done }.count
        return LearningFlatPanel {
            LazyVStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "今日学习计划",
                              trailing: items.isEmpty ? nil
                                  : "\(doneCount)/\(items.count) 已做",
                              symbol: "checklist")
                if plan.today == nil {
                    if plan.error == nil {
                        ATLoadingRow(text: "学习计划加载中…")
                    }
                } else if items.isEmpty {
                    Text("今天还没有学习计划，去计划添加或让 AI 生成。")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else {
                    ForEach(items) { item in
                        Button {
                            Task { await plan.toggle(item) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? Palette.ok : Palette.dim)
                                Text(item.title)
                                    .font(Typo.ui(13))
                                    .foregroundStyle(item.done ? Palette.dim : Palette.text)
                                    .strikethrough(item.done)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.done ? "取消完成：\(item.title)" : "标记完成：\(item.title)")
                    }
                }
                if let err = plan.error {
                    Text(err).font(Typo.auxText).foregroundStyle(Palette.warn)
                }
            }
        }
    }

    // 入口一：DeepTutor 课程
    private var coursesPanel: some View {
        LearningFlatPanel {
            LazyVStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "DeepTutor 课程",
                              trailing: learning == nil ? "状态未知"
                                  : (learning?.deeptutor == nil ? "状态未知"
                                      : (learning?.deeptutor?.ok == true ? "在线"
                                          : (learning?.deeptutor?.ok == false ? "不可用" : "状态未知"))),
                              symbol: "graduationcap.fill")
                if let items = library.courses?.items, !items.isEmpty {
                    ForEach(items) { course in
                        NavigationLink {
                            DTCourseDetailView(courseID: course.id,
                                               fallbackTitle: course.title,
                                               store: dtStore)
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(course.title)
                                        .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text("\(course.status ?? "—") · " + (course.interactions.map { "已互动 \($0) 次" } ?? "互动数没拿到"))
                                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(Typo.ui(12, .semibold))
                                    .foregroundStyle(Palette.dim)
                            }
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if let err = library.coursesError {
                        Text("刷新失败，以上为旧数据：\(err)")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                    }
                } else if library.isLoading && library.courses == nil && library.coursesError == nil {
                    ATLoadingRow(text: "课程加载中…")
                } else {
                    Text(library.courses?.error?.displayText ?? library.coursesError
                         ?? (library.courses?.items == nil ? "课程列表未知" : "还没有课程"))
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                    if !library.isLoading, library.coursesError != nil || library.courses?.error != nil {
                        Button {
                            Task { await library.load() }
                        } label: {
                            Text("重试")
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let err = learning?.deeptutor?.error {
                    V22WriteError(text: err.displayText)
                }
                if let urlString = learning?.links?.deeptutor, let url = URL(string: urlString) {
                    Link("打开 DeepTutor 继续学习", destination: url)
                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                } else {
                    Text(learning == nil ? "概览还没加载，看不到 DeepTutor 入口"
                         : (learning?.links?.deeptutor == nil ? "还没配置 DeepTutor 入口" : "DeepTutor 入口链接无效"))
                        .font(Typo.auxText).foregroundStyle(Palette.warn)
                }
            }
        }
    }

    // 入口二：学习类知识库文件（个人库不在此展示）
    private var kbPanel: some View {
        LearningFlatPanel {
            LazyVStack(alignment: .leading, spacing: 8) {
                ATSectionHeader(title: "知识库文件", symbol: "folder.fill")
                if let notice = library.kbListNotice {
                    Text(notice)
                        .font(Typo.auxText).foregroundStyle(Palette.warn)
                }
                if !library.kbLibraries.isEmpty && library.kbListNotice == nil {
                    kbLibraryChips
                    kbSelectedLibraryFiles
                    kbSearchSection
                } else if let libraries = library.kbFiles?.libraries, !libraries.isEmpty {
                    ForEach(libraries) { lib in
                        LazyVStack(alignment: .leading, spacing: 4) {
                            Button {
                                expandedLibrary = expandedLibrary == lib.name ? nil : lib.name
                            } label: {
                                HStack(spacing: 8) {
                                    Text(lib.name)
                                        .font(Typo.bodyText).foregroundStyle(Palette.text)
                                    Text(lib.fileCount.map { "\($0) 个文件" }
                                         ?? lib.files.map { "\($0.count) 个文件" }
                                         ?? "文件数没拿到")
                                        .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                                    Spacer(minLength: 0)
                                    Image(systemName: expandedLibrary == lib.name
                                          ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 10)).foregroundStyle(Palette.dim)
                                }
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityValue(expandedLibrary == lib.name ? "已展开" : "已折叠")
                            if lib.ok == false || lib.error != nil {
                                Text(lib.error?.displayText ?? "知识库不可用")
                                    .font(Typo.auxText).foregroundStyle(Palette.warn)
                            }
                            if expandedLibrary == lib.name {
                                ForEach((lib.ok == false || lib.error != nil) ? [LearningKBFile]() : (lib.files ?? [])) { file in
                                    Button {
                                        selectedKBFile = LearningKBFileRef(library: lib.name, name: file.name)
                                    } label: {
                                        HStack(spacing: Space.sm) {
                                            Image(systemName: "doc.text")
                                                .font(.system(size: 12)).foregroundStyle(Palette.dim)
                                            Text(file.name)
                                                .font(Typo.ui(12)).foregroundStyle(Palette.text)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: 0)
                                            if let ext = file.ext {
                                                Text(ext.uppercased())
                                                    .font(Typo.auxText).foregroundStyle(Palette.dim)
                                            }
                                        }
                                        .frame(minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                if lib.ok == false || lib.error != nil {
                                    EmptyView()
                                } else if let files = lib.files {
                                    if let total = lib.fileCount, files.count < total {
                                        Text("只显示了 \(files.count)/\(total) 个文件")
                                            .font(Typo.mono(9.5)).foregroundStyle(Palette.warn)
                                    } else if files.isEmpty {
                                        Text("这个库还没有文件")
                                            .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                                    }
                                } else if lib.fileCount == 0 {
                                    Text("这个库还没有文件")
                                        .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                                } else {
                                    Text("文件列表没拿到")
                                        .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                                }
                                if let updated = lib.lastUpdated {
                                    Text("更新于 \(updated)")
                                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                    if let err = library.kbError {
                        Text("刷新失败，以上为旧数据：\(err)")
                            .font(Typo.auxText).foregroundStyle(Palette.warn)
                    }
                } else if library.isLoading && library.kbFiles == nil && library.kbError == nil {
                    ATLoadingRow(text: "知识库加载中…")
                } else {
                    Text(library.kbFiles?.error?.displayText ?? library.kbError
                         ?? (library.kbFiles == nil ? "知识库状态未知"
                             : (library.kbFiles?.libraries == nil ? "知识库列表未知" : "还没有知识库文件")))
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                    if library.kbError != nil || library.kbFiles?.error != nil {
                        Button {
                            Task { await library.load() }
                        } label: {
                            Text("重试")
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var kbLibraryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(library.kbLibraries) { summary in
                    let selected = library.selectedKB == summary.name
                    Button {
                        selectedKBName = summary.name
                        Task { await library.selectKB(summary.name) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.name)
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(selected ? Palette.accent : Palette.text)
                            if let count = summary.fileCount {
                                Text("\(count) 个文件")
                                    .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .frame(minHeight: 44)
                        .background(
                            (selected ? Palette.accent.opacity(0.18) : Palette.bg.opacity(0.6)),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(selected ? Palette.accent : Palette.dim.opacity(0.25), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var kbSelectedLibraryFiles: some View {
        let selectedName = library.selectedKB
        let selectedSummary = selectedName.flatMap { name in
            library.kbLibraries.first(where: { $0.name == name })
        }
        return LazyVStack(alignment: .leading, spacing: 4) {
            if let selected = selectedName {
                HStack(spacing: 6) {
                    Text(selected)
                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.text)
                    if let summary = selectedSummary {
                        Text((summary.fileCount ?? library.selectedKBFiles?.count).map { "\($0) 个文件" } ?? "文件数没拿到")
                            .font(Typo.auxText).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                    Spacer(minLength: 0)
                }
                if let desc = selectedSummary?.description, !desc.isEmpty {
                    Text(desc)
                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                }
            } else {
                Text("请选择知识库")
                    .font(Typo.ui(12)).foregroundStyle(Palette.dim)
            }
            if library.selectedKBFilesLoading {
                ATLoadingRow(text: "文件加载中…")
            } else if let err = library.selectedKBFilesError {
                Text(err)
                    .font(Typo.auxText).foregroundStyle(Palette.warn)
                Button {
                    if let selected = selectedName {
                        Task { await library.selectKB(selected) }
                    }
                } label: {
                    Text("重试")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            } else if let files = library.selectedKBFiles {
                if files.isEmpty {
                    if let summary = selectedSummary,
                       let total = summary.fileCount, total > 0 {
                        Text("文件列表不全，只显示 0/\(total) 个文件")
                            .font(Typo.mono(9.5)).foregroundStyle(Palette.warn)
                    } else {
                        Text("这个库还没有文件")
                            .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                    }
                } else {
                    ForEach(files) { file in
                        Button {
                            if let selected = selectedName {
                                selectedKBFile = LearningKBFileRef(library: selected, name: file.name)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 10)).foregroundStyle(Palette.dim)
                                Text(file.name)
                                    .font(Typo.bodyText).foregroundStyle(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if let ext = file.ext {
                                    Text(ext.uppercased())
                                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                                }
                            }
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if let summary = selectedSummary,
                       let total = summary.fileCount, files.count < total {
                        Text("只显示了 \(files.count)/\(total) 个文件")
                            .font(Typo.mono(9.5)).foregroundStyle(Palette.warn)
                    }
                }
            } else {
                Text("文件列表没拿到")
                    .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
            }
        }
    }

    private var kbSearchSection: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("搜索知识库内容", text: $kbSearchText)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Palette.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Palette.fieldBorder, lineWidth: 1))
                    .frame(minHeight: 44)
                    .submitLabel(.search)
                    .disabled(library.isSearchingKB)
                    .onSubmit {
                        Task { await library.searchKB(query: kbSearchText) }
                    }
                Button {
                    Task { await library.searchKB(query: kbSearchText) }
                } label: {
                    Text("搜索")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(library.isSearchingKB)
            }
            if library.kbSearchQuery != nil || library.kbSearchError != nil || !library.kbSearchResults.isEmpty {
                Button {
                    kbSearchText = ""
                    library.clearKBSearch()
                } label: {
                    Text("清除搜索")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            if library.isSearchingKB {
                ATLoadingRow(text: "搜索中…")
            } else if let err = library.kbSearchError {
                Text(err)
                    .font(Typo.auxText).foregroundStyle(Palette.warn)
                Button {
                    Task { await library.searchKB(query: kbSearchText) }
                } label: {
                    Text("重试")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            } else if let q = library.kbSearchQuery {
                if library.kbSearchResults.isEmpty {
                    Text("未找到与“\(q)”相关的结果")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else {
                    ForEach(library.kbSearchResults) { result in
                        let libName = result.library
                        Button {
                            if let name = result.name, let libName {
                                selectedKBFile = LearningKBFileRef(library: libName, name: name)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(result.name ?? "未命名文件")
                                        .font(Typo.ui(12, .semibold))
                                        .foregroundStyle(Palette.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10)).foregroundStyle(Palette.dim)
                                }
                                if let libName {
                                    Text(libName)
                                        .font(Typo.auxText).foregroundStyle(Palette.dim)
                                }
                                if let snippet = result.snippet, !snippet.isEmpty {
                                    Text(snippet)
                                        .font(Typo.auxText)
                                        .foregroundStyle(Palette.dim)
                                        .lineLimit(3)
                                }
                            }
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(result.name == nil || libName == nil)
                    }
                }
            } else {
                Text("输入关键词搜索")
                    .font(Typo.ui(12)).foregroundStyle(Palette.dim)
            }
        }
    }

    // 入口三：Anki
    private var ankiPanel: some View {
        LearningFlatPanel {
            VStack(alignment: .leading, spacing: 8) {
                let review = learning?.anki?.review
                SectionHeader(title: "Anki 复习",
                              trailing: learning == nil ? "状态未知"
                                  : (review?.ok == true ? "正常" : "不可用"),
                              symbol: "book.fill")
                if let r = review, r.ok == true {
                    MetricRow(label: "待复习", value: r.dueReview.map { "\($0) 张" } ?? "不可用")
                    MetricRow(label: "学习中", value: r.learning.map { "\($0) 张" } ?? "不可用")
                    MetricRow(label: "新卡", value: r.newCards.map { "\($0) 张" } ?? "不可用")
                    MetricRow(label: "今日学习",
                              value: r.todayMinutes.map { String(format: "%.0f 分钟", $0) } ?? "不可用")
                    MetricRow(label: "总卡片", value: r.cardsTotal.map { "\($0) 张" } ?? "不可用")
                } else if let r = review {
                    Text(r.error?.displayText ?? "Anki 不可用")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else {
                    Text(learning == nil ? "Anki 状态还没加载" : "Anki 未接入")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                }
                let stats = learning?.anki?.stats
                if stats?.ok == true {
                    MetricRow(label: "今日复习",
                              value: stats?.reviewsToday.map { "\($0) 次" } ?? "不可用")
                    MetricRow(label: "保持率",
                              value: stats?.retentionPct.map { String(format: "%.0f%%", $0) } ?? "不可用")
                } else if learning != nil {
                    Text(stats == nil ? "还没拿到统计数据"
                         : "统计不可用：\(stats?.error?.displayText ?? "加载失败")")
                        .font(Typo.mono(9.5)).foregroundStyle(Palette.warn)
                }
                if let urlString = learning?.links?.anki, let url = URL(string: urlString) {
                    Link("打开 Anki 复习", destination: url)
                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                } else {
                    Text(learning == nil ? "Anki 入口还没加载"
                         : (learning?.links?.anki == nil ? "Anki 入口未配置" : "Anki 入口链接无效"))
                        .font(Typo.mono(9.5)).foregroundStyle(Palette.warn)
                }
            }
        }
    }

    private var languagePanel: some View {
        LearningFlatPanel {
            VStack(alignment: .leading, spacing: 6) {
                ATSectionHeader(title: "语言频道", symbol: "waveform")
                if learning == nil {
                    Text("语言频道还没加载")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else if learning?.languageChannel?.available != true {
                    Text("语言频道还没数据：\(learning?.languageChannel?.error?.displayText ?? "未配置")")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                }
                if let urlString = learning?.links?.languageChannel, let url = URL(string: urlString) {
                    Link("打开语言频道", destination: url)
                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        }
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
                VStack(alignment: .leading, spacing: Space.md) {
                    if isLoading && (content == nil || content?.ok == false || content?.error != nil) {
                        ATLoadingRow(text: "加载中…")
                    } else if let message = errorMessage {
                        Text(message)
                            .font(Typo.ui(12)).foregroundStyle(Palette.warn)
                        Button {
                            Task { await load() }
                        } label: {
                            Text("重试")
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    } else if let loaded = content {
                        contentBody(loaded)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md)
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    @ViewBuilder
    private func contentBody(_ content: LearningKBFileContent) -> some View {
        if content.ok == false || content.error != nil {
            Text(content.error?.code == "UNSUPPORTED_TYPE"
                 ? "这种文件不能预览"
                 : (content.error?.message ?? "读取文件失败"))
                .font(Typo.ui(12)).foregroundStyle(Palette.warn)
            if content.error?.retryable == true {
                Button {
                    Task { await load() }
                } label: {
                    Text("重试")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        } else {
            if content.truncated == true {
                Text("文件太大，只显示一部分")
                    .font(Typo.auxText).foregroundStyle(Palette.warn)
            }
            if let text = content.content, !text.isEmpty {
                Text(text)
                    .font(Typo.bodyText)
                    .lineSpacing(4)
                    .foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("这个文件是空的")
                    .font(Typo.ui(12)).foregroundStyle(Palette.dim)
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
            content = r.data
        } catch let e as SuperAppAPIError {
            errorMessage = e.message
        } catch {
            errorMessage = "读取文件失败"
        }
    }
}

private struct LearningFlatPanel<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .padding(Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Palette.stroke, lineWidth: 1))
    }
}
