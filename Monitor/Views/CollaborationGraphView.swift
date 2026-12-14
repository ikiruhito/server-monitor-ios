import SwiftUI

// MARK: - 合作图（Canvas 固定布局）

struct CollaborationGraphView: View {
    @EnvironmentObject private var store: AppStore
    let employees: [Employee]
    let cooperation: Cooperation?
    @Binding var selected: Employee?

    private var activePriority: PriorityTask? {
        store.priority.value?.activeTask
    }

    private var hasQuotaNode: Bool {
        guard let task = activePriority else { return false }
        return !task.allocation.isEmpty || !task.quotaBefore.isEmpty
    }

    private var ordered: [Employee] {
        let fixed = ["Selene", "Rhea", "Vega", "Atlas", "Nova", "Lyra"]
        return employees.sorted {
            let a = fixed.firstIndex(of: $0.name ?? "") ?? 99
            let b = fixed.firstIndex(of: $1.name ?? "") ?? 99
            return a == b ? ($0.name ?? "") < ($1.name ?? "") : a < b
        }
    }

    private var edges: [CooperationEdge] {
        guard let edges = cooperation?.edges else { return [] }
        let resting = Set(ordered.filter { $0.isResting }.compactMap { $0.name })
        return edges.filter { e in
            guard let from = e.from, let to = e.to else { return false }
            return !resting.contains(from) && !resting.contains(to) && from != to
        }
    }

    var body: some View {
        GlassPanel(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(title: "真实协作关系", trailing: "\(edges.count) 条", symbol: "arrow.triangle.branch")
                    Spacer()
                    V22ReadonlyBadge(text: "休息节点无连线", color: Palette.dim)
                }
                .padding(.horizontal, 4)

                if ordered.isEmpty {
                    EmptyStateView(symbol: "person.3.sequence", title: "没有节点数据")
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .topLeading) {
                            Canvas { context, size in
                                drawEdges(context: &context, size: size)
                            }
                            ForEach(ordered) { employee in
                                if let name = employee.name {
                                    Button { selected = employee } label: {
                                        GraphNodeView(employee: employee)
                                    }
                                    .buttonStyle(.plain)
                                    .position(position(for: name, in: geo.size))
                                }
                            }
                            if let task = activePriority, hasQuotaNode {
                                GraphQuotaNode(task: task)
                                    .position(x: geo.size.width / 2, y: geo.size.height * 0.53)
                            }
                        }
                    }
                    .frame(height: 390)
                }

                Text("固定布局：Selene 居中分配位。边只来自任务账本/派活记录；休息成员灰显且不画线。模型额度节点只在最高优先级任务进行时出现，数据来自 Selene 分配快照。")
                    .font(Typo.mono(8.8))
                    .foregroundStyle(Palette.dim)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func position(for name: String, in size: CGSize) -> CGPoint {
        let inset: CGFloat = 54
        let w = max(1, size.width - inset * 2)
        let h = max(1, size.height - inset * 2)
        let point: CGPoint
        switch name {
        case "Selene": point = CGPoint(x: 0.50, y: 0.12)
        case "Rhea": point = CGPoint(x: 0.14, y: 0.36)
        case "Vega": point = CGPoint(x: 0.86, y: 0.36)
        case "Atlas": point = CGPoint(x: 0.14, y: 0.72)
        case "Nova": point = CGPoint(x: 0.86, y: 0.72)
        case "Lyra": point = CGPoint(x: 0.50, y: 0.92)
        default:
            let idx = ordered.firstIndex(where: { $0.name == name }) ?? 0
            point = CGPoint(x: Double(idx) / Double(max(ordered.count, 1)), y: 0.5)
        }
        return CGPoint(x: inset + w * point.x, y: inset + h * point.y)
    }

    private func drawEdges(context: inout GraphicsContext, size: CGSize) {
        var pairCount: [String: Int] = [:]
        for edge in edges {
            guard let from = edge.from, let to = edge.to else { continue }
            let a = position(for: from, in: size)
            let b = position(for: to, in: size)
            let pair = [from, to].sorted().joined(separator: "|")
            let n = pairCount[pair, default: 0]
            pairCount[pair] = n + 1

            let dx = b.x - a.x
            let dy = b.y - a.y
            let length = max(1, sqrt(dx * dx + dy * dy))
            let ux = dx / length
            let uy = dy / length
            let start = CGPoint(x: a.x + ux * 43, y: a.y + uy * 27)
            let end = CGPoint(x: b.x - ux * 43, y: b.y - uy * 27)
            let color = edgeColor(edge)
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            context.stroke(path, with: .color(color.opacity(0.75)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

            drawArrow(context: &context, tip: end, ux: ux, uy: uy, color: color)
            if edge.isBidirectional {
                drawArrow(context: &context, tip: start, ux: -ux, uy: -uy, color: color)
            }

            let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 + CGFloat(n % 2 == 0 ? -9 : 9) * CGFloat(n / 2 + 1))
            let task = (edge.task ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let label = task.isEmpty ? edge.humanKind : "\(edge.humanKind) · \(task)"
            let text = Text(label)
                .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                .foregroundColor(Palette.text.opacity(0.82))
            context.draw(text, at: mid, anchor: .center)
        }
    }

    private func drawArrow(context: inout GraphicsContext, tip: CGPoint, ux: CGFloat, uy: CGFloat, color: Color) {
        let back = CGPoint(x: tip.x - ux * 7, y: tip.y - uy * 7)
        let px = -uy
        let py = ux
        var p = Path()
        p.move(to: tip)
        p.addLine(to: CGPoint(x: back.x + px * 3.5, y: back.y + py * 3.5))
        p.addLine(to: CGPoint(x: back.x - px * 3.5, y: back.y - py * 3.5))
        p.closeSubpath()
        context.fill(p, with: .color(color.opacity(0.9)))
    }

    private func edgeColor(_ edge: CooperationEdge) -> Color {
        switch (edge.kind ?? "").lowercased() {
        case "assigns", "assign", "assigned": return Palette.amber
        case "reviews", "review", "accepts", "acceptance": return Palette.purple
        case "reports", "report": return Palette.blue
        case "watches", "watch", "progress": return Palette.cyan
        default: return Palette.green
        }
    }
}

struct GraphQuotaNode: View {
    let task: PriorityTask

    private var models: [String] {
        Array(Set(task.allocation.compactMap { $0.model }.filter { !$0.isEmpty && $0 != "未知" })).sorted()
    }

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "gauge.with.dots.needle.50percent")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.amber)
            Text("模型额度")
                .font(Typo.ui(11, .semibold))
                .foregroundStyle(Palette.text)
            Text(models.isEmpty ? "模型未下发" : "\(models.count) 个模型")
                .font(Typo.mono(8))
                .foregroundStyle(Palette.amber)
            Text(task.quotaBefore.isEmpty ? "额度未下发" : "\(task.quotaBefore.count) 个入口")
                .font(Typo.mono(7.5))
                .foregroundStyle(Palette.dim)
        }
        .frame(width: 104, height: 70)
        .background(Palette.amber.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.amber.opacity(0.45), style: StrokeStyle(lineWidth: 0.9, dash: [4, 3]))
        )
    }
}

struct GraphNodeView: View {
    let employee: Employee

    private var color: Color {
        if employee.isResting { return Palette.dim }
        if employee.isWorking { return Palette.green }
        return Palette.amber
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().fill(color.opacity(0.16)).frame(width: 34, height: 34)
                Circle().strokeBorder(color.opacity(0.55), lineWidth: 1).frame(width: 34, height: 34)
                Text(String((employee.name ?? "?").prefix(1)))
                    .font(Typo.mono(13, .semibold))
                    .foregroundStyle(color)
            }
            Text(employee.name ?? "—")
                .font(Typo.ui(11.5, .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            if employee.isWorking {
                TimelineView(.periodic(from: .now, by: 60)) { ctx in
                    Text(Fmt.workDuration(since: employee.workStartTs, now: ctx.date))
                        .font(Typo.mono(7.5))
                        .foregroundStyle(Palette.green)
                        .lineLimit(1)
                }
            } else {
                Text(employee.isResting ? "休息中" : StatusPalette.teamLabel(for: employee.effectiveStatus))
                    .font(Typo.mono(7.5))
                    .foregroundStyle(employee.isResting ? Palette.dim : Palette.amber)
            }
        }
        .frame(width: 88, height: 68)
        .background(Palette.panel.opacity(employee.isResting ? 0.25 : 0.65), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(color.opacity(employee.isResting ? 0.22 : 0.42), lineWidth: 0.8)
        )
        .opacity(employee.isResting ? 0.58 : 1)
    }
}
