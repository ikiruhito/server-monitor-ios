import SwiftUI

// MARK: - 合作图（3.0.9：减法版，默认只亮活链与强边）
// 38 条真实边若全画同等亮度必然成网：先按方向对聚合（同对多类合并计数），
// 默认只突出活链 + 最强 8 对，其余淡化；点成员只高亮他的边，再点看名片；
// 次数标签只给突出边并做避让排布，互为反向的边用曲线分开。
// 真实边 = /api/v1/v3/cooperation 的任务依赖/事件关联/账本审查计数（实线，×N）。
// Watch 触发边 = 谁的产出触发谁开工（紫色虚线，如 Seraphine Veyr 验收标准 → Isolde Thorne 实现
// → Nyx Valerius 审查 → Seraphine Veyr 验收）。优先读后端 watch_edges/Agent Card，未下发时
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
    @State private var loadGeneration = 0
    @ScaledMetric(relativeTo: .caption) private var edgeLabelFontSize: CGFloat = 10
    @SceneStorage("perf3.collab.mode") private var modeRaw: String = CooperationMode.all.rawValue
    @SceneStorage("perf3.collab.showAllWatch") private var showAllWatch = false
    @SceneStorage("perf3.collab.showAllEdges") private var showAllEdges = false
    @SceneStorage("perf3.collab.focusedName") private var focusedName: String?

    private var mode: CooperationMode { CooperationMode(rawValue: modeRaw) ?? .all }

    private var ordered: [Employee] {
        let fixed = ["Seraphine Veyr", "Isolde Thorne", "Nyx Valerius", "Aurelia Noctis", "Vesper Kade", "Odette Lumière"]
        return employees.filter { $0.name != nil }.sorted {
            let a = fixed.firstIndex(of: $0.name ?? "") ?? 99
            let b = fixed.firstIndex(of: $1.name ?? "") ?? 99
            return a == b ? ($0.name ?? "") < ($1.name ?? "") : a < b
        }
    }
    private var knownNames: Set<String> { Set(employees.compactMap { employee -> String? in employee.name }) }
    private var realEdges: [V3CooperationEdge] {
        edges.filter { !$0.isWatch && knownNames.contains($0.fromName)
            && knownNames.contains($0.toName) }
    }
    private var watchEdges: [V3CooperationEdge] {
        agentCards.watchEdges.filter { knownNames.contains($0.fromName)
            && knownNames.contains($0.toName) }
    }
    /// 同方向一对成员的多类协作（审查/分配/依赖…）合成一条，次数相加。
    private struct AggregatedEdge: Identifiable {
        let fromName: String
        let toName: String
        let weight: Int
        let active: Bool
        var id: String { "\(fromName)->\(toName)" }
        func involves(_ name: String) -> Bool { fromName == name || toName == name }
    }
    private var aggregatedReal: [AggregatedEdge] {
        var byPair: [String: AggregatedEdge] = [:]
        for e in realEdges {
            let key = "\(e.fromName)->\(e.toName)"
            if let old = byPair[key] {
                byPair[key] = AggregatedEdge(fromName: old.fromName, toName: old.toName,
                                             weight: old.weight + e.displayWeight,
                                             active: old.active || e.active == true)
            } else {
                byPair[key] = AggregatedEdge(fromName: e.fromName, toName: e.toName,
                                             weight: e.displayWeight, active: e.active == true)
            }
        }
        return byPair.values.sorted {
            if $0.weight != $1.weight { return $0.weight > $1.weight }
            return $0.id < $1.id
        }
    }
    private var dedupedWatch: [V3CooperationEdge] {
        var seen = Set<String>()
        return watchEdges.filter { seen.insert("\($0.fromName)->\($0.toName)").inserted }
    }
    /// 默认突出的真实边：最强 8 对 + 正在发生的（active 或任一端工作中）。
    private var prominentRealIDs: Set<String> {
        var ids = Set(aggregatedReal.prefix(8).map { $0.id })
        for e in aggregatedReal where e.active || isWorking(e.fromName) || isWorking(e.toName) {
            ids.insert(e.id)
        }
        return ids
    }
    private func realProminent(_ e: AggregatedEdge) -> Bool {
        if let f = focusedName { return e.involves(f) }
        if showAllEdges || mode == .real { return prominentRealIDs.contains(e.id) || showAllEdges }
        return prominentRealIDs.contains(e.id)
    }
    private func watchProminent(_ e: V3CooperationEdge) -> Bool {
        if let f = focusedName { return e.fromName == f || e.toName == f }
        if showAllEdges || mode == .watch { return true }
        return isWorking(e.toName)
    }
    private var showReal: Bool { mode != .watch }
    private var showWatch: Bool { mode != .real }
    private func isWorking(_ name: String) -> Bool {
        guard let employee = employees.first(where: { $0.name == name }), employee.isWorking else { return false }
        return !employee.isResting && !StatusPalette.teamLabel(for: employee.effectiveStatus).contains("待命")
    }

    var body: some View {
        ATCard {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    SectionHeader(title: "协作关系",
                                  trailing: loadedOnce && loadError == nil && !ordered.isEmpty
                                      ? "真实 \(realEdges.count) 条/\(aggregatedReal.count) 对" + (agentCards.watchIsBackend ? " · 触发 \(dedupedWatch.count)" : (dedupedWatch.isEmpty ? "" : " · 静态触发 \(dedupedWatch.count)")) : nil,
                                  symbol: "arrow.triangle.branch")
                    Spacer()
                    UpdatedStamp(ts: generatedTs)
                }
                .padding(.horizontal, Space.xs)

                Text(liveChainLine)
                    .font(Typo.auxText)
                    .foregroundStyle(liveChains.isEmpty ? Palette.dim : Palette.purple)
                    .padding(.horizontal, Space.xs)
                Picker("合作图模式", selection: $modeRaw) {
                    ForEach(CooperationMode.allCases) { m in
                        Text(m.rawValue).tag(m.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .padding(.horizontal, Space.xs)

                HStack(spacing: Space.sm) {
                    if let focusedName {
                        Text("已聚焦 \(focusedName)")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.accent)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if focusedName != nil {
                        Button("清除聚焦") { focusedName = nil }
                            .font(Typo.auxText).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    if mode != .watch && focusedName == nil {
                        Button(showAllEdges ? "只看强边" : "显示全部边") { showAllEdges.toggle() }
                            .font(Typo.auxText).foregroundStyle(Palette.accent)
                            .frame(minWidth: 44)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .accessibilityValue(showAllEdges ? "已显示全部边" : "只显示强边")
                    }
                }
                .padding(.horizontal, Space.xs)

                if let focusedEdgeSummary, loadedOnce, !loading, loadError == nil, !ordered.isEmpty {
                    Text(focusedEdgeSummary)
                        .font(Typo.auxText)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Space.xs)
                }

                if loading && !loadedOnce {
                    ATLoadingRow(text: "读取协作记录…")
                        .padding(.horizontal, Space.xs)
                } else if ordered.isEmpty {
                    ATEmptyState(symbol: "person.2", message: "成员数据还没拿到", actionTitle: nil, action: nil)
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .topLeading) {
                            Canvas { context, size in drawEdges(context: &context, size: size) }
                                .accessibilityRepresentation {
                                    VStack(alignment: .leading) {
                                        if showReal {
                                            ForEach(aggregatedReal.indices, id: \.self) { index in
                                                let edge = aggregatedReal[index]
                                                Text("\(edge.fromName) 到 \(edge.toName)，合作 \(edge.weight) 次" + (isWorking(edge.fromName) && isWorking(edge.toName) ? "，双方都在工作中" : ""))
                                            }
                                        }
                                    }
                                }
                            ForEach(ordered) { employee in
                                if let name = employee.name {
                                    Button {
                                        if focusedName == name { selected = employee }
                                        else { focusedName = name }
                                    } label: {
                                        let scale = nodeScale(for: name, in: geo.size)
                                        GraphNodeView(employee: employee,
                                                      dimmed: focusedName != nil && focusedName != name,
                                                      focused: focusedName == name)
                                            .scaleEffect(scale)
                                            .frame(width: 84 * scale, height: 66 * scale)
                                    }
                                    .buttonStyle(.plain)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                    .accessibilityLabel(name)
                                    .accessibilityValue(isWorking(name) ? "工作中" : StatusPalette.teamLabel(for: employee.effectiveStatus))
                                    .accessibilityHint("首次点按聚焦，再次点按查看名片")
                                    .accessibilityAddTraits(focusedName == name ? .isSelected : [])
                                    .position(position(for: name, in: geo.size))
                                }
                            }
                        }
                    }
                    .frame(height: max(424, 92 + 100 * CGFloat(max(0, ordered.count - ordered.filter { ["Seraphine Veyr", "Isolde Thorne", "Nyx Valerius", "Aurelia Noctis", "Vesper Kade", "Odette Lumière"].contains($0.name ?? "") }.count - 1))))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("协作关系图")
                    .accessibilityHint("选择成员可聚焦其合作边，再次选择可查看名片")
                }

                legend
                    .padding(.horizontal, Space.xs)

                if let loadError {
                    ATEmptyState(symbol: "wifi.exclamationmark",
                                 message: edges.isEmpty ? "协作记录读取失败：\(loadError)" : "协作记录刷新失败，保留上次数据",
                                 actionTitle: "重试",
                                 action: { Task { await load() } })
                        .padding(.horizontal, Space.xs)
                } else if loadedOnce && !loading && !ordered.isEmpty && showReal && realEdges.isEmpty && mode == .real {
                    ATEmptyState(symbol: "arrow.triangle.branch", message: "暂无真实协作记录", actionTitle: nil, action: nil)
                        .padding(.horizontal, Space.xs)
                } else if loadedOnce && !loading && !ordered.isEmpty && mode == .all && realEdges.isEmpty && dedupedWatch.isEmpty && agentCards.watchIsBackend {
                    ATEmptyState(symbol: "arrow.triangle.branch", message: "暂无协作记录", actionTitle: nil, action: nil)
                        .padding(.horizontal, Space.xs)
                } else if loadedOnce && !loading && !ordered.isEmpty && mode == .watch && dedupedWatch.isEmpty && agentCards.watchIsBackend {
                    ATEmptyState(symbol: "point.topleft.down.to.point.bottomright.curvepath", message: "暂无触发链记录", actionTitle: nil, action: nil)
                        .padding(.horizontal, Space.xs)
                }

                if showWatch && !watchEdges.isEmpty {
                    watchList
                        .padding(.horizontal, Space.xs)
                }
            }
        }
        .task(id: store.configRevision) {
            edges = []
            generatedTs = nil
            loadedOnce = false
            loadError = nil
            await load()
        }
        .onChange(of: knownNames) { _, names in
            if let f = focusedName, !names.contains(f) { focusedName = nil }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Rectangle().fill(Palette.accent).frame(width: 18, height: 2)
                Text("真实合作（实线 · 次数）")
            }
            HStack(spacing: Space.xs) {
                HStack(spacing: Space.xxs) {
                    ForEach(0..<3, id: \.self) { _ in
                        Rectangle().fill(Palette.purple).frame(width: 5, height: 2)
                    }
                }
                Text(agentCards.watchIsBackend ? "Watch 触发（虚线 · 产出触发开工）" : "Watch 触发（静态定义兜底 · 非后端记录）")
            }
            HStack(spacing: Space.xs) {
                Rectangle().fill(Palette.ok).frame(width: 18, height: 2)
                Text("绿边：双方都在工作中")
            }
        }
        .font(Typo.auxText)
        .foregroundStyle(Palette.dim)
        .accessibilityElement(children: .combine)
    }

    private var watchList: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text("触发链").font(Typo.moduleTitle).foregroundStyle(Palette.text)
                    .accessibilityAddTraits(.isHeader)

                Spacer()
                if dedupedWatch.count > 6 {
                    Button(showAllWatch ? "收起" : "全部 \(dedupedWatch.count) 条") { showAllWatch.toggle() }
                        .font(Typo.ui(12, .medium)).foregroundStyle(Palette.purple)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel(showAllWatch ? "收起触发链列表" : "显示全部触发链")
                        .accessibilityValue(showAllWatch ? "已显示全部 \(dedupedWatch.count) 条" : "当前显示前 6 条，共 \(dedupedWatch.count) 条")
                }
            }
            ForEach(visibleWatchEdges) { edge in
                HStack(spacing: Space.xs) {
                    Text(edge.fromName).font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                    if let label = edge.displayLabel, !label.isEmpty {
                        Text(label).font(Typo.auxText).foregroundStyle(Palette.dim)
                    }
                    Image(systemName: "arrow.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Palette.purple)
                        .accessibilityHidden(true)
                    Text(edge.toName).font(Typo.bodyText)
                        .foregroundStyle(Palette.text)
                    if isWorking(edge.toName) {
                        ATStatusDot(color: Palette.ok, text: "工作中")
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(edge.fromName)触发\(edge.toName)")
            }
        }
    }

    private var focusedEdgeSummary: String? {
        guard let focusedName else { return nil }
        var parts: [String] = []
        if showReal {
            parts += aggregatedReal.filter { $0.involves(focusedName) }.prefix(4).map { edge in
                edge.weight > 1
                    ? "\(edge.fromName) → \(edge.toName) ×\(edge.weight)"
                    : "\(edge.fromName) → \(edge.toName)"
            }
        }
        if showWatch {
            parts += dedupedWatch.filter { $0.fromName == focusedName || $0.toName == focusedName }
                .prefix(max(0, 4 - parts.count)).map { "\($0.fromName) → \($0.toName)（触发）" }
        }
        if parts.isEmpty && showWatch && !agentCards.watchIsBackend && dedupedWatch.isEmpty {
            return "触发链数据尚未读取，暂无法确认 \(focusedName) 的关联边"
        }
        return parts.isEmpty ? "\(focusedName) 暂无可见关联边" : "关联边：" + parts.joined(separator: " · ")
    }

    private var liveChains: [V3CooperationEdge] { dedupedWatch.filter { isWorking($0.toName) } }
    private var liveChainLine: String {
        if ordered.isEmpty { return "成员数据未知，无法判断下游成员是否工作中" }
        if loadError != nil && liveChains.isEmpty {
            return "协作记录读取失败，暂无法判断下游成员是否工作中"
        }
        if !loadedOnce || (!agentCards.watchIsBackend && dedupedWatch.isEmpty) {
            return "触发链数据尚未读取，暂无法判断下游成员是否工作中"
        }
        if liveChains.isEmpty {
            return agentCards.watchIsBackend ? "暂无下游成员工作中的触发链" : "静态触发定义中暂无下游成员工作中的触发链"
        }
        let stalePrefix: String
        if loadError != nil {
            stalePrefix = agentCards.watchIsBackend ? "上次数据（刷新失败）：" : "刷新失败，以下为静态触发定义（非后端记录）："
        } else {
            stalePrefix = agentCards.watchIsBackend ? "" : "以下为静态触发定义（非后端记录）："
        }
        return stalePrefix + "下游成员工作中的触发链（不代表触发已发生）：" + liveChains.prefix(3).map { "\($0.fromName) → \($0.toName)" }.joined(separator: " · ")
    }
    /// 仅按下游成员工作中排序，不代表触发已发生；默认只露 6 条，信息减法。
    private var visibleWatchEdges: [V3CooperationEdge] {
        let sorted = dedupedWatch.sorted { isWorking($0.toName) && !isWorking($1.toName) }
        return showAllWatch ? sorted : Array(sorted.prefix(6))
    }

    private func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        loading = true
        defer { if generation == loadGeneration { loading = false } }
        await agentCards.loadIfNeeded(store)
        guard generation == loadGeneration, !Task.isCancelled else { return }
        do {
            let resp = try await store.client.v3Cooperation(config: store.config)
            guard generation == loadGeneration, !Task.isCancelled else { return }
            edges = resp.validEdges
            generatedTs = resp.generatedTs
            await agentCards.ingest(cooperation: resp)
            guard generation == loadGeneration, !Task.isCancelled else { return }
            loadError = nil
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            let raw = ((error as? APIError)?.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            loadError = raw.isEmpty ? "加载失败" : raw
        }
        if generation == loadGeneration { loadedOnce = true }
    }

    private func position(for name: String, in size: CGSize) -> CGPoint {
        let inset: CGFloat = 46
        let w = max(1, size.width - inset * 2)
        let h = max(1, size.height - inset * 2)
        let point: CGPoint
        switch name {
        case "Seraphine Veyr": point = CGPoint(x: 0.50, y: 0.06)
        case "Isolde Thorne": point = CGPoint(x: 0.09, y: 0.33)
        case "Nyx Valerius": point = CGPoint(x: 0.91, y: 0.33)
        case "Aurelia Noctis": point = CGPoint(x: 0.09, y: 0.68)
        case "Vesper Kade": point = CGPoint(x: 0.91, y: 0.68)
        case "Odette Lumière": point = CGPoint(x: 0.50, y: 0.95)
        default:
            let fixedNames: Set<String> = ["Seraphine Veyr", "Isolde Thorne", "Nyx Valerius", "Aurelia Noctis", "Vesper Kade", "Odette Lumière"]
            let fixedCount = ordered.filter { fixedNames.contains($0.name ?? "") }.count
            let slot = max(0, (ordered.firstIndex(where: { $0.name == name }) ?? fixedCount) - fixedCount)
            let extras = max(1, ordered.count - fixedCount)
            point = CGPoint(x: 0.5, y: 0.28 + 0.44 * CGFloat(slot) / CGFloat(max(extras - 1, 1)))
        }
        return CGPoint(x: inset + w * point.x, y: inset + h * point.y)
    }

    private func nodeScale(for name: String, in size: CGSize) -> CGFloat {
        let fixedNames: Set<String> = ["Seraphine Veyr", "Isolde Thorne", "Nyx Valerius", "Aurelia Noctis", "Vesper Kade", "Odette Lumière"]
        guard !fixedNames.contains(name) else { return 1 }
        let fixedCount = ordered.filter { fixedNames.contains($0.name ?? "") }.count
        let extras = max(1, ordered.count - fixedCount)
        let h = max(1, size.height - 92)
        let spacing = h * 0.44 / CGFloat(max(extras - 1, 1))
        return min(1, spacing / 66)
    }

    private func drawEdges(context: inout GraphicsContext, size: CGSize) {
        // 淡边先画、突出边后画，标签最后统一避让排布，互不遮挡。
        var labels: [(text: String, start: CGPoint, end: CGPoint, ux: CGFloat, uy: CGFloat)] = []
        if showWatch {
            for edge in dedupedWatch where !watchProminent(edge) {
                drawWatchEdge(context: &context, size: size, edge: edge, prominent: false)
            }
        }
        if showReal {
            let aggregated = aggregatedReal
            let prominentIDs: Set<String> = (focusedName == nil && !showAllEdges) ? prominentRealIDs : []
            let isProminent: (AggregatedEdge) -> Bool = { edge in
                if let f = focusedName { return edge.involves(f) }
                return showAllEdges || prominentIDs.contains(edge.id)
            }
            for edge in aggregated where !isProminent(edge) {
                drawRealEdge(context: &context, size: size, edge: edge, prominent: false)
            }
            for edge in aggregated where isProminent(edge) {
                if let label = drawRealEdge(context: &context, size: size, edge: edge, prominent: true) {
                    labels.append(label)
                }
            }
        }
        if showWatch {
            for edge in dedupedWatch where watchProminent(edge) {
                drawWatchEdge(context: &context, size: size, edge: edge, prominent: true)
            }
        }
        drawLabels(context: &context, labels: labels)
    }

    /// 两节点间连线的起止点（避开节点卡片），附单位向量。
    private func endpoints(from: String, to: String, size: CGSize)
        -> (start: CGPoint, end: CGPoint, ux: CGFloat, uy: CGFloat) {
        let a = position(for: from, in: size)
        let b = position(for: to, in: size)
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(1, sqrt(dx * dx + dy * dy))
        let ux = dx / length, uy = dy / length
        let sa = nodeScale(for: from, in: size)
        let sb = nodeScale(for: to, in: size)
        let rate = max(abs(ux) / 42, abs(uy) / 33)
        let ta = rate > 0 ? sa / rate : 0
        let tb = rate > 0 ? sb / rate : 0
        return (CGPoint(x: a.x + ux * ta, y: a.y + uy * ta),
                CGPoint(x: b.x - ux * tb, y: b.y - uy * tb), ux, uy)
    }

    /// 真实边用轻微曲线：互为反向的一对自动分到两侧，不再重叠成一条。
    /// 突出边返回次数标签候选，淡边不带标签不带箭头。
    @discardableResult
    private func drawRealEdge(context: inout GraphicsContext, size: CGSize,
                              edge: AggregatedEdge, prominent: Bool)
        -> (text: String, start: CGPoint, end: CGPoint, ux: CGFloat, uy: CGFloat)? {
        let (start, end, ux, uy) = endpoints(from: edge.fromName, to: edge.toName, size: size)
        let bothWorking = isWorking(edge.fromName) && isWorking(edge.toName)
        let color = bothWorking && prominent ? Palette.ok : Palette.accent
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let bend: CGFloat = 13
        let control = CGPoint(x: mid.x - uy * bend, y: mid.y + ux * bend)
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        let width: CGFloat = prominent ? min(3.4, 1.4 + CGFloat(edge.weight) * 0.22) : 1.0
        context.stroke(path,
                       with: .color(color.opacity(prominent ? 0.92 : 0.10)),
                       style: StrokeStyle(lineWidth: width, lineCap: .round))
        guard prominent else { return nil }
        drawArrow(context: &context, tip: end, ux: ux, uy: uy, color: color)
        guard edge.weight > 1 else { return nil }
        return ("×\(edge.weight)", start, end, ux, uy)
    }

    /// Watch 触发边：紫色虚线，弯向与真实边相反一侧；活链加亮，弱链淡化。
    private func drawWatchEdge(context: inout GraphicsContext, size: CGSize,
                               edge: V3CooperationEdge, prominent: Bool) {
        let (start, end, ux, uy) = endpoints(from: edge.fromName, to: edge.toName, size: size)
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let control = CGPoint(x: mid.x + uy * 26, y: mid.y - ux * 26)
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        context.stroke(path,
                       with: .color(Palette.purple.opacity(prominent ? 0.95 : 0.10)),
                       style: StrokeStyle(lineWidth: prominent ? 2.0 : 1.0,
                                          lineCap: .round, dash: [5, 4]))
        if prominent {
            drawArrow(context: &context, tip: end, ux: ux, uy: uy, color: Palette.purple)
        }
    }

    /// 次数标签避让：沿边多个候选位置逐个试，与已放标签相交就换位；
    /// 带底衬，压在线上也读得清。
    private func drawLabels(context: inout GraphicsContext,
                            labels: [(text: String, start: CGPoint, end: CGPoint, ux: CGFloat, uy: CGFloat)]) {
        var placed: [CGRect] = []
        for label in labels {
            let scale = edgeLabelFontSize / 10
            let w = CGFloat(20 + label.text.count * 6) * scale
            let h: CGFloat = 15 * scale
            var chosen: CGPoint?
            for t in [CGFloat(0.50), 0.38, 0.62, 0.29, 0.71, 0.20, 0.80] {
                for side in [CGFloat(-13), 13, -24, 24] {
                    let cx = label.start.x + (label.end.x - label.start.x) * t - label.uy * side
                    let cy = label.start.y + (label.end.y - label.start.y) * t + label.ux * side
                    let rect = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
                    if !placed.contains(where: { $0.insetBy(dx: -3, dy: -3).intersects(rect) }) {
                        chosen = CGPoint(x: cx, y: cy)
                        placed.append(rect)
                        break
                    }
                }
                if chosen != nil { break }
            }
            let center = chosen ?? CGPoint(x: (label.start.x + label.end.x) / 2, y: (label.start.y + label.end.y) / 2)
            let rect = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
            if chosen == nil { placed.append(rect) }
            context.fill(Path(roundedRect: rect, cornerRadius: Radius.xs),
                         with: .color(Palette.panel.opacity(0.94)))
            context.stroke(Path(roundedRect: rect, cornerRadius: Radius.xs),
                           with: .color(Palette.accent.opacity(0.45)), lineWidth: 0.7)
            let text = Text(label.text)
                .font(Typo.mono(edgeLabelFontSize, .semibold))
                .foregroundColor(Palette.text)
            context.draw(text, at: center, anchor: .center)
        }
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
    var dimmed: Bool = false
    var focused: Bool = false

    private var isActuallyWorking: Bool {
        employee.isWorking && !employee.isResting && !StatusPalette.teamLabel(for: employee.effectiveStatus).contains("待命")
    }

    private var color: Color {
        if isActuallyWorking { return Palette.ok }
        if employee.isResting { return Palette.dim }
        return StatusPalette.color(for: employee.effectiveStatus)
    }

    var body: some View {
        VStack(spacing: Space.xxs) {
            TeamAvatarView(name: employee.name, size: 38, resting: employee.isResting, ring: color)
                .opacity(dimmed ? 0.38 : 1)
            Text(employee.name ?? "—")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if isActuallyWorking {
                TimelineView(.periodic(from: .now, by: 60)) { ctx in
                    Text("工作中 · \(Fmt.workDuration(since: employee.workStartTs, now: ctx.date))")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Palette.ok)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            } else {
                Text(StatusPalette.teamLabel(for: employee.effectiveStatus))
                    .font(Typo.auxText)
                    .foregroundStyle(Palette.text)
            }
        }
        .frame(width: 84, height: 66)
        .background(Palette.panel.opacity(0.85), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(focused ? Palette.accent : color.opacity(isActuallyWorking ? 0.95 : 0.4),
                              lineWidth: focused || isActuallyWorking ? 1.8 : 0.8)
                .opacity(dimmed ? 0.38 : 1)
        )
    }
}
