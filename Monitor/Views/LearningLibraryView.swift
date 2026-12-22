import SwiftUI

// MARK: - AllTime 步骤3 学习栏三入口
//
// DeepTutor 课程（mastery 学习路径）+ 学习类知识库文件（白名单，个人库不展示）
// + Anki（待复习/入口，stats 降级如实显示）；学习计划区衔接 plan 域今日 study 条目。
// 题卡原生是步骤3b（卡型未拍板），本页不宣称完成、不改真实学习记录。

extension SuperAppEndpoint {
    static let learningCourses = base + "/learning/courses"
    static let learningKBFiles = base + "/learning/kb-files"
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
            error = "尚未配置服务器"
            coursesError = "尚未配置服务器"
            kbError = "尚未配置服务器"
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
    }
}

struct LearningHomeView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var overview = SuperAppStore.shared
    @StateObject private var library = LearningLibraryStore()
    @StateObject private var plan = PlanStore()
    @StateObject private var dtStore = DeepTutorStore()
    @State private var expandedLibrary: String?
    @State private var selectedKBFile: LearningKBFileRef?

    private var learning: SuperAppLearningSection? { overview.overview?.learning }
    private var studyItems: [PlanItem] {
        (plan.today?.items ?? []).filter { $0.category == "study" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    OverviewStatusBanner()
                    DeepTutorEntryCard()
                    if let first = library.courses?.items?.first {
                        DTPendingQuestionCard(courseID: first.id, courseTitle: first.title)
                    }
                    studyPlanPanel
                    coursesPanel
                    kbPanel
                    ankiPanel
                    languagePanel
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 92)
            }
            .scrollIndicators(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("学习")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await library.load()
                await plan.load()
            }
            .refreshable {
                await library.load()
                await plan.load()
                await overview.refresh(force: true)
            }
            .sheet(item: $selectedKBFile) { item in
                LearningKBFileViewer(library: item.library, name: item.name)
            }
        }
    }

    // 学习计划：今日 study 条目（plan 域，勾选存服务器）
    private var studyPlanPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "今日学习计划",
                              trailing: studyItems.isEmpty ? nil
                                  : "\(studyItems.filter { $0.done }.count)/\(studyItems.count) 已做",
                              symbol: "checklist")
                if plan.today == nil {
                    if plan.error == nil {
                        Text("学习计划加载中…")
                            .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                    }
                } else if studyItems.isEmpty {
                    Text("今日还没有学习类计划条目，去计划总览添加或 AI 生成。")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else {
                    ForEach(studyItems) { item in
                        Button {
                            Task { await plan.toggle(item) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.done ? Palette.green : Palette.dim)
                                Text(item.title)
                                    .font(Typo.ui(13))
                                    .foregroundStyle(item.done ? Palette.dim : Palette.text)
                                    .strikethrough(item.done)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let err = plan.error {
                    Text(err).font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                }
            }
        }
    }

    // 入口一：DeepTutor 课程
    private var coursesPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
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
                                    Text("\(course.status ?? "—") · " + (course.interactions.map { "已互动 \($0) 次" } ?? "互动数未知"))
                                        .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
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
                            .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                    }
                } else if library.isLoading && library.courses == nil && library.coursesError == nil {
                    Text("课程加载中…").font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else {
                    Text(library.courses?.error?.displayText ?? library.coursesError
                         ?? (library.courses?.items == nil ? "课程列表未知" : "暂无课程数据"))
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                    if !library.isLoading, library.coursesError != nil || library.courses?.error != nil {
                        Button {
                            Task { await library.load() }
                        } label: {
                            Text("重试")
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.cyan)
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
                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.cyan)
                } else {
                    Text(learning == nil ? "DeepTutor 入口状态未知：概览未加载"
                         : (learning?.links?.deeptutor == nil ? "DeepTutor 入口未配置" : "DeepTutor 入口链接无效"))
                        .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                }
            }
        }
    }

    // 入口二：学习类知识库文件（个人库不在此展示）
    private var kbPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "知识库文件", symbol: "folder.fill")
                if let libraries = library.kbFiles?.libraries, !libraries.isEmpty {
                    ForEach(libraries) { lib in
                        VStack(alignment: .leading, spacing: 4) {
                            Button {
                                expandedLibrary = expandedLibrary == lib.name ? nil : lib.name
                            } label: {
                                HStack(spacing: 8) {
                                    Text(lib.name)
                                        .font(Typo.ui(13, .semibold)).foregroundStyle(Palette.text)
                                    Text(lib.fileCount.map { "\($0) 个文件" }
                                         ?? lib.files.map { "\($0.count) 个文件" }
                                         ?? "文件数未知")
                                        .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                                    Spacer(minLength: 0)
                                    Image(systemName: expandedLibrary == lib.name
                                          ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 10)).foregroundStyle(Palette.dim)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if lib.ok == false || lib.error != nil {
                                Text(lib.error?.displayText ?? "知识库不可用")
                                    .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                            }
                            if expandedLibrary == lib.name {
                                ForEach(lib.files ?? []) { file in
                                    Button {
                                        selectedKBFile = LearningKBFileRef(library: lib.name, name: file.name)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: "doc.text")
                                                .font(.system(size: 10)).foregroundStyle(Palette.dim)
                                            Text(file.name)
                                                .font(Typo.ui(11.5)).foregroundStyle(Palette.text)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: 0)
                                            if let ext = file.ext {
                                                Text(ext.uppercased())
                                                    .font(Typo.mono(8.5)).foregroundStyle(Palette.dim)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                if lib.ok == false || lib.error != nil {
                                    EmptyView()
                                } else if let files = lib.files {
                                    if let total = lib.fileCount, files.count < total {
                                        Text("文件列表不完整：显示 \(files.count)/\(total) 个文件")
                                            .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                                    } else if files.isEmpty {
                                        Text("该库暂无文件")
                                            .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                                    }
                                } else if lib.fileCount == 0 {
                                    Text("该库暂无文件")
                                        .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                                } else {
                                    Text("文件列表未知")
                                        .font(Typo.mono(9.5)).foregroundStyle(Palette.dim)
                                }
                                if let updated = lib.lastUpdated {
                                    Text("更新于 \(updated)")
                                        .font(Typo.mono(9)).foregroundStyle(Palette.dim)
                                }
                            }
                        }
                    }
                    if let err = library.kbError {
                        Text("刷新失败，以上为旧数据：\(err)")
                            .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                    }
                } else if library.isLoading && library.kbFiles == nil && library.kbError == nil {
                    Text("知识库加载中…").font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else {
                    Text(library.kbFiles?.error?.displayText ?? library.kbError
                         ?? (library.kbFiles == nil ? "知识库状态未知"
                             : (library.kbFiles?.libraries == nil ? "知识库列表未知" : "暂无知识库文件")))
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                    if library.kbError != nil || library.kbFiles?.error != nil {
                        Button {
                            Task { await library.load() }
                        } label: {
                            Text("重试")
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.cyan)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // 入口三：Anki
    private var ankiPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                let review = learning?.anki?.review
                SectionHeader(title: "Anki 复习",
                              trailing: learning == nil ? "状态未知"
                                  : (review?.ok == true ? "ok" : "不可用"),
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
                    Text(learning == nil ? "Anki 状态未知：概览未加载" : "Anki 未接入")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                }
                let stats = learning?.anki?.stats
                if stats?.ok == true {
                    MetricRow(label: "今日复习",
                              value: stats?.reviewsToday.map { "\($0) 次" } ?? "不可用")
                    MetricRow(label: "保持率",
                              value: stats?.retentionPct.map { String(format: "%.0f%%", $0) } ?? "不可用")
                } else if learning != nil {
                    Text(stats == nil ? "统计状态未知：anki.stats 未返回"
                         : "统计不可用：\(stats?.error?.displayText ?? "anki.stats 降级")")
                        .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                }
                if let urlString = learning?.links?.anki, let url = URL(string: urlString) {
                    Link("打开 Anki 复习", destination: url)
                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.cyan)
                } else {
                    Text(learning == nil ? "Anki 入口状态未知：概览未加载"
                         : (learning?.links?.anki == nil ? "Anki 入口未配置" : "Anki 入口链接无效"))
                        .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
                }
            }
        }
    }

    private var languagePanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "语言频道", symbol: "waveform")
                if learning == nil {
                    Text("语言频道状态未知：概览未加载")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                } else if learning?.languageChannel?.available != true {
                    Text("暂无真实只读数据源：\(learning?.languageChannel?.error?.displayText ?? "未配置")")
                        .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                }
                if let urlString = learning?.links?.languageChannel, let url = URL(string: urlString) {
                    Link("打开语言频道", destination: url)
                        .font(Typo.ui(12, .semibold)).foregroundStyle(Palette.cyan)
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
                VStack(alignment: .leading, spacing: 10) {
                    if isLoading && (content == nil || content?.ok == false || content?.error != nil) {
                        Text("加载中…")
                            .font(Typo.ui(12)).foregroundStyle(Palette.dim)
                    } else if let message = errorMessage {
                        Text(message)
                            .font(Typo.ui(12)).foregroundStyle(Palette.amber)
                        Button {
                            Task { await load() }
                        } label: {
                            Text("重试")
                                .font(Typo.ui(12, .semibold))
                                .foregroundStyle(Palette.cyan)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    } else if let loaded = content {
                        contentBody(loaded)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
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
                 ? "该文件类型不支持预览"
                 : (content.error?.message ?? "读取文件失败"))
                .font(Typo.ui(12)).foregroundStyle(Palette.amber)
            if content.error?.retryable == true {
                Button {
                    Task { await load() }
                } label: {
                    Text("重试")
                        .font(Typo.ui(12, .semibold))
                        .foregroundStyle(Palette.cyan)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        } else {
            if content.truncated == true {
                Text("文件过大，仅显示部分内容")
                    .font(Typo.mono(9.5)).foregroundStyle(Palette.amber)
            }
            if let text = content.content, !text.isEmpty {
                Text(text)
                    .font(Typo.mono(11))
                    .foregroundStyle(Palette.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("文件内容为空")
                    .font(Typo.ui(12)).foregroundStyle(Palette.dim)
            }
        }
    }

    private func load() async {
        guard !isLoading else { return }
        guard let api = SuperAppAPI(config: AppStore.shared.config) else {
            errorMessage = "尚未配置服务器"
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
