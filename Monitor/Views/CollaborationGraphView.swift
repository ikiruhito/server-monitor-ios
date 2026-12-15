import SwiftUI

// MARK: - 合作图（3.0.4：只画 /api/v1/v3/cooperation 真实边）
// 边 = 任务依赖 + 事件关联的真实计数（weight）。无边诚实显示「暂无协作记录」，
// 不画假边、不回退旧账本。节点彩色头像；休息保留彩色+月亮角标；工作中绿环高亮。

struct CollaborationGraphView: View {
    @EnvironmentObject private var store: AppStore
    let employees: [Employee]
    @Binding var selected: Employee?

    @State private var edges: [V3CooperationEdge] = []
    @State private var generatedTs: Int64?
    @State private var loading = true
    @State private var loadError: String?
    @State private var loadedOnce = false

    private var ordered: [Employee] {
        let fixed = ["Selene", "Rhea", "Vega", "Atlas", "Nova", "Lyra"]
        return employees.sorted {
            let a = fixed.firstIndex(of: $0.name ?? "") ?? 99
            let b = fixed.firstIndex(of: $1.name ?? "") ?? 99
            return a == b ? ($0.name ?? "") < ($1.name ?? "") : a < b
        }
    }
    private var knownNames: Set<String> { Set(ordered.compactMap { $0.name }) }
    private var drawableEdges: [V3CooperationEdge] {
        edges.filter { knownNames.contains($0.fromName) && knownNames.contains($0.toName) }
    }
    private func isWorking(_ name: String) -> Bool {
        ordered.first(where: { $0.name == name })?.isWorking == true
    }

    var body: some View {
        GlassPanel(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(title: "真实协作关系",
                                  trailing: loadedOnce && loadError == nil ? "\(drawableEdges.count) 条" : nil,
                                  symbol: "arrow.triangle.branch")
                    Spacer()
                    UpdatedStamp(ts: generatedTs)
                }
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

                if loading && !loadedOnce {
                    DataStateView(kind: .loading, text: "读取协作记录…")
                        .padding(.horizontal, 4)
                } else if let loadError {
                    DataStateView(kind: .offline,
                                  text: edges.isEmpty ? "协作记录读取失败：\(loadError)" : "协作记录刷新失败，保留上次数据",
                                  retry: { Task { await load() } })
                        .padding(.horizontal, 4)
                } else if drawableEdges.isEmpty {
                    DataStateView(kind: .empty, text: "暂无协作记录（任务依赖与事件关联里还没有成员间协作）")
                        .padding(.horizontal, 4)
                } else {
                    Text("边来自任务依赖与事件关联，数字为协作次数；点节点看成员详情。")
                        .font(Typo.mono(9))
                        .foregroundStyle(Palette.dim)
                        .padding(.horizontal, 4)
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        do {
            let resp = try await store.client.v3Cooperation(config: store.config)
            edges = resp.validEdges
            generatedTs = resp.generatedTs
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
        for edge in drawableEdges {
            let a = position(for: edge.fromName, in: size)
            let b = position(for: edge.toName, in: size)
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max(1, sqrt(dx * dx + dy * dy))
            let ux = dx / length, uy = dy / length
            let start = CGPoint(x: a.x + ux * 43, y: a.y + uy * 27)
            let end = CGPoint(x: b.x - ux * 43, y: b.y - uy * 27)
            let bothWorking = isWorking(edge.fromName) && isWorking(edge.toName)
            let color = bothWorking ? Palette.green : Palette.cyan
            let weight = max(1, edge.weight ?? 1)
            var path = Path()
            path.move(to: start); path.addLine(to: end)
            context.stroke(path, with: .color(color.opacity(bothWorking ? 0.9 : 0.55)),
                           style: StrokeStyle(lineWidth: min(3.2, 1.1 + Double(weight) * 0.35), lineCap: .round))
            drawArrow(context: &context, tip: end, ux: ux, uy: uy, color: color)
            if weight > 1 {
                let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 8)
                let text = Text("×\(weight)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(Palette.text.opacity(0.9))
                context.draw(text, at: mid, anchor: .center)
            }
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
                Text(employee.isResting ? "休息中" : StatusPalette.teamLabel(for: employee.effectiveStatus))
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
