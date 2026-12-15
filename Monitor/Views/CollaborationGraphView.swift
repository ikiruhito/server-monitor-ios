import SwiftUI

// MARK: - 合作图（3.0.7：真实合作边 + Watch 触发边）
// 真实边 = /api/v1/v3/cooperation 的任务依赖/事件关联/账本审查计数（实线，×N）。
// Watch 触发边 = 谁的产出触发谁开工（紫色虚线，如 Selene 验收标准 → Rhea 实现
// → Vega 审查 → Selene 验收）。优先读后端 watch_edges/Agent Card，未下发时
// 用静态 Watch 定义兜底并明确标注，不冒充真实记录。节点彩色头像；休息保留
// 彩色+月亮角标；工作中绿环高亮。

enum CooperationMode: String, CaseIterable, Identifiable {
    case all = "全部"
    case real = "真实合作"
    case watch = "触发链"
    var id: String { rawValue }
}

struct CollaborationGraphView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var agentCards = AgentCardStore.shared
    let employees: [Employee]
    @Binding var selected: Employee?

    @State private var edges: [V3CooperationEdge] = []
    @State private var generatedTs: Int64?
    @State private var loading = true
    @State private var loadError: String?
    @State private var loadedOnce = false
    @State private var mode: CooperationMode = .all
    @State private var showAllWatch = false

    private var ordered: [Employee] {
        let fixed = ["Selene", "Rhea", "Vega", "Atlas", "Nova", "Lyra"]
        return employees.sorted {
            let a = fixed.firstIndex(of: $0.name ?? "") ?? 99
            let b = fixed.firstIndex(of: $1.name ?? "") ?? 99
            return a == b ? ($0.name ?? "") < ($1.name ?? "") : a < b
        }
    }
    private var knownNames: Set<String> { Set(ordered.compactMap { $0.name }) }
    private var realEdges: [V3CooperationEdge] {
        edges.filter { !$0.isWatch && knownNames.contains($0.fromName)
            && knownNames.contains($0.toName) }
    }
    private var watchEdges: [V3CooperationEdge] {
        agentCards.watchEdges.filter { knownNames.contains($0.fromName)
            && knownNames.contains($0.toName) }
    }
    private var showReal: Bool { mode != .watch }
    private var showWatch: Bool { mode != .real }
    private func isWorking(_ name: String) -> Bool {
        ordered.first(where: { $0.name == name })?.isWorking == true
    }

    var body: some View {
        GlassPanel(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(title: "协作关系",
                                  trailing: loadedOnce && loadError == nil
                                      ? "真实 \(realEdges.count) · 触发 \(watchEdges.count)" : nil,
                                  symbol: "arrow.triangle.branch")
                    Spacer()
                    UpdatedStamp(ts: generatedTs)
                }
                .padding(.horizontal, 4)

                Text(liveChainLine)
                    .font(Typo.mono(10, .semibold))
                    .foregroundStyle(liveChains.isEmpty ? Palette.dim : Palette.purple)
                    .padding(.horizontal, 4)
                Picker("合作图模式", selection: $mode) {
                    ForEach(CooperationMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 4)

                if ordered.isEmpty {
                    DataStateView(kind: .unknown, text: "成员数据未知，合作图暂不可画")
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .topLeading) {
                            Canvas { context, size in drawEdges(context: &context, size: size) }
                            ForEach(ordered) { employee in
                                if let name = employee.name {
                                    Button { selected = employee } label: {
                                        GraphNodeView(employee: employee)
                                    }
                                    .buttonStyle(.plain)
                                    .position(position(for: name, in: geo.size))
                                }
                            }
                        }
                    }
                    .frame(height: 360)
                }

                legend
                    .padding(.horizontal, 4)

                if loading && !loadedOnce {
                    DataStateView(kind: .loading, text: "读取协作记录…")
                        .padding(.horizontal, 4)
                } else if let loadError, showReal {
                    DataStateView(kind: .offline,
                                  text: edges.isEmpty ? "协作记录读取失败：\(loadError)" : "协作记录刷新失败，保留上次数据",
                                  retry: { Task { await load() } })
                        .padding(.horizontal, 4)
                } else if showReal && realEdges.isEmpty && mode == .real {
                    DataStateView(kind: .empty, text: "暂无真实协作记录（任务依赖与事件关联里还没有成员间协作）")
                        .padding(.horizontal, 4)
                }

                if showWatch && !watchEdges.isEmpty {
                    watchList
                        .padding(.horizontal, 4)
                }
            }
        }
        .task { await load() }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Rectangle().fill(Palette.cyan).frame(width: 18, height: 2)
                    Text("真实合作（实线 · 次数）")
                }
                HStack(spacing: 5) {
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { _ in
                            Rectangle().fill(Palette.purple).frame(width: 5, height: 2)
                        }
                    }
                    Text("Watch 触发（虚线 · 产出触发开工）")
                }
            }
            .font(Typo.mono(9))
            .foregroundStyle(Palette.dim)
            Text(agentCards.watchIsBackend
                 ? "触发边来自后端 Agent Card；点节点看成员名片。"
                 : "触发边为静态 Watch 定义（后端未下发）；点节点看成员名片。")
                .font(Typo.mono(9))
                .foregroundStyle(Palette.dim)
        }
    }

    private var watchList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("触发链").font(Typo.mono(10, .semibold)).foregroundStyle(Palette.purple)
                Text("活着的在前").font(Typo.mono(8.5)).foregroundStyle(Palette.dim)
                Spacer()
                if watchEdges.count > 6 {
                    Button(showAllWatch ? "收起" : "全部 \(watchEdges.count) 条") { showAllWatch.toggle() }
                        .font(Typo.mono(9, .semibold)).foregroundStyle(Palette.purple)
                }
            }
            ForEach(visibleWatchEdges) { edge in
                HStack(spacing: 5) {
                    Text(edge.fromName).font(Typo.mono(10, .semibold))
                        .foregroundStyle(Palette.text)
                    if let label = edge.displayLabel, !label.isEmpty {
                        Text(label).font(Typo.mono(9)).foregroundStyle(Palette.dim)
                    }
                    Image(systemName: "arrow.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Palette.purple)
                    Text(edge.toName).font(Typo.mono(10, .semibold))
                        .foregroundStyle(Palette.text)
                    if isWorking(edge.toName) {
                        Text("工作中").font(Typo.mono(8.5, .semibold))
                            .foregroundStyle(Palette.green)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var liveChains: [V3CooperationEdge] { watchEdges.filter { isWorking($0.toName) } }
    private var liveChainLine: String {
        if liveChains.isEmpty { return "暂无正在触发的链" }
        return "活链 " + liveChains.prefix(3).map { "\($0.fromName) → \($0.toName)" }.joined(separator: " · ")
    }
    /// 下游工作中=触发链活着，排前面；默认只露 6 条，信息减法。
    private var visibleWatchEdges: [V3CooperationEdge] {
        let sorted = watchEdges.sorted { isWorking($0.toName) && !isWorking($1.toName) }
        return showAllWatch ? sorted : Array(sorted.prefix(6))
    }

    private func load() async {
        loading = true; defer { loading = false }
        await agentCards.loadIfNeeded(store)
        do {
            let resp = try await store.client.v3Cooperation(config: store.config)
            edges = resp.validEdges
            generatedTs = resp.generatedTs
            await agentCards.ingest(cooperation: resp)
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.message ?? "加载失败"
        }
        loadedOnce = true
    }

    private func position(for name: String, in size: CGSize) -> CGPoint {
        let inset: CGFloat = 54
        let w = max(1, size.width - inset * 2)
        let h = max(1, size.height - inset * 2)
        let point: CGPoint
        switch name {
        case "Selene": point = CGPoint(x: 0.50, y: 0.10)
        case "Rhea": point = CGPoint(x: 0.14, y: 0.36)
        case "Vega": point = CGPoint(x: 0.86, y: 0.36)
        case "Atlas": point = CGPoint(x: 0.14, y: 0.70)
        case "Nova": point = CGPoint(x: 0.86, y: 0.70)
        case "Lyra": point = CGPoint(x: 0.50, y: 0.92)
        default:
            let idx = ordered.firstIndex(where: { $0.name == name }) ?? 0
            point = CGPoint(x: Double(idx) / Double(max(ordered.count, 1)), y: 0.5)
        }
        return CGPoint(x: inset + w * point.x, y: inset + h * point.y)
    }

    private func drawEdges(context: inout GraphicsContext, size: CGSize) {
        if showReal {
            for edge in realEdges { drawRealEdge(context: &context, size: size, edge: edge) }
        }
        if showWatch {
            // 同一对成员多条触发事件时图上只画一条虚线，清单里保留全部。
            var seen = Set<String>()
            for edge in watchEdges where seen.insert("\(edge.fromName)->\(edge.toName)").inserted {
                drawWatchEdge(context: &context, size: size, edge: edge)
            }
        }
    }

    /// 两节点间连线的起止点（避开节点卡片），附单位向量。
    private func endpoints(_ edge: V3CooperationEdge, size: CGSize)
        -> (start: CGPoint, end: CGPoint, ux: CGFloat, uy: CGFloat) {
        let a = position(for: edge.fromName, in: size)
        let b = position(for: edge.toName, in: size)
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(1, sqrt(dx * dx + dy * dy))
        let ux = dx / length, uy = dy / length
        return (CGPoint(x: a.x + ux * 43, y: a.y + uy * 27),
                CGPoint(x: b.x - ux * 43, y: b.y - uy * 27), ux, uy)
    }

    private func drawRealEdge(context: inout GraphicsContext, size: CGSize,
                              edge: V3CooperationEdge) {
        let (start, end, ux, uy) = endpoints(edge, size: size)
        let bothWorking = isWorking(edge.fromName) && isWorking(edge.toName)
        let color = bothWorking ? Palette.green : Palette.cyan
        let weight = edge.displayWeight
        var path = Path()
        path.move(to: start); path.addLine(to: end)
        context.stroke(path, with: .color(color.opacity(bothWorking ? 0.9 : 0.55)),
                       style: StrokeStyle(lineWidth: min(3.2, 1.1 + Double(weight) * 0.35),
                                          lineCap: .round))
        drawArrow(context: &context, tip: end, ux: ux, uy: uy, color: color)
        if weight > 1 {
            let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 8)
            let text = Text("×\(weight)")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundColor(Palette.text.opacity(0.9))
            context.draw(text, at: mid, anchor: .center)
        }
    }

    /// Watch 触发边：紫色虚线 + 弧线偏移，与真实边同对时也不重叠；
    /// 下游正在工作时加亮，表示这条触发链当前活着。
    private func drawWatchEdge(context: inout GraphicsContext, size: CGSize,
                               edge: V3CooperationEdge) {
        let (start, end, ux, uy) = endpoints(edge, size: size)
        let downstreamWorking = isWorking(edge.toName)
        let color = Palette.purple
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let control = CGPoint(x: mid.x - uy * 22, y: mid.y + ux * 22)
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        context.stroke(path,
                       with: .color(color.opacity(downstreamWorking ? 0.95 : 0.55)),
                       style: StrokeStyle(lineWidth: downstreamWorking ? 2.0 : 1.4,
                                          lineCap: .round, dash: [5, 4]))
        drawArrow(context: &context, tip: end, ux: ux, uy: uy, color: color)
    }

    private func drawArrow(context: inout GraphicsContext, tip: CGPoint, ux: CGFloat, uy: CGFloat, color: Color) {
        let back = CGPoint(x: tip.x - ux * 7, y: tip.y - uy * 7)
        let px = -uy, py = ux
        var p = Path()
        p.move(to: tip)
        p.addLine(to: CGPoint(x: back.x + px * 3.5, y: back.y + py * 3.5))
        p.addLine(to: CGPoint(x: back.x - px * 3.5, y: back.y - py * 3.5))
        p.closeSubpath()
        context.fill(p, with: .color(color.opacity(0.9)))
    }
}

struct GraphNodeView: View {
    let employee: Employee

    private var color: Color {
        if employee.isWorking { return Palette.green }
        if employee.isResting { return Palette.blue }
        return Palette.amber
    }

    var body: some View {
        VStack(spacing: 3) {
            TeamAvatarView(name: employee.name, size: 38, resting: employee.isResting, ring: color)
            Text(employee.name ?? "—")
                .font(Typo.ui(11.5, .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            if employee.isWorking {
                TimelineView(.periodic(from: .now, by: 60)) { ctx in
                    Text("工作中 · \(Fmt.workDuration(since: employee.workStartTs, now: ctx.date))")
                        .font(Typo.mono(7.5, .semibold))
                        .foregroundStyle(Palette.green)
                        .lineLimit(1)
                }
            } else {
                Text(StatusPalette.teamLabel(for: employee.effectiveStatus))
                    .font(Typo.mono(7.5))
                    .foregroundStyle(employee.isResting ? Palette.blue : Palette.amber)
            }
        }
        .frame(width: 92, height: 70)
        .background(Palette.panel.opacity(0.85), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(color.opacity(employee.isWorking ? 0.95 : 0.4),
                              lineWidth: employee.isWorking ? 1.8 : 0.8)
        )
        .shadow(color: employee.isWorking ? Palette.green.opacity(0.35) : .clear, radius: 8)
    }
}
