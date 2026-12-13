import SwiftUI

// MARK: - 公司栏：Selene / Luna 只读汇总

struct CompanyView: View {
    @EnvironmentObject private var store: AppStore

    private var company: CompanyResponse? { store.company.value }

    private var employees: [Employee] {
        // 固定顺序：Selene（产品经理）在前，Luna（工程师）在后，其余按后端顺序补上。
        let order = ["Selene", "Luna"]
        let known = order.compactMap { name in
            company?.employees.first { $0.name == name }
        }
        let rest = (company?.employees ?? []).filter { !order.contains($0.name ?? "") }
        return known + rest
    }

    var body: some View {
        ScreenScaffold(title: "公司") {
            await store.loadCompany()
            await store.refreshAll()
        } content: {
            if !store.isConfigured {
                NotConfiguredView()
            } else {
                CompanySummaryCard(summary: company?.summary, available: company?.available)

                if let err = store.company.error, employees.isEmpty {
                    GlassPanel { ErrorStateView(error: err) { Task { await store.loadCompany() } } }
                }

                if employees.isEmpty && store.company.isLoading {
                    GlassPanel { LoadingRow(text: "读取员工活动…") }
                }

                ForEach(employees) { employee in
                    EmployeeCard(employee: employee)
                }

                if !(company?.unknown.isEmpty ?? true) {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader(title: "数据缺口", symbol: "questionmark.circle")
                            ForEach(company?.unknown ?? [], id: \.self) { u in
                                Text("· \(u)")
                                    .font(Typo.mono(10.5))
                                    .foregroundStyle(Palette.amber.opacity(0.9))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text("读不到的项标 unknown，不推测。")
                                .font(Typo.mono(9.5))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }

                PrivacyNote()
            }
        }
    }
}

struct CompanySummaryCard: View {
    let summary: CompanySummary?
    let available: Bool?

    var body: some View {
        GlassPanel(tint: Palette.purple) {
            VStack(alignment: .leading, spacing: 11) {
                SectionHeader(
                    title: "OPC 汇总",
                    trailing: available == true ? "ccam 在线" : "ccam 不可读",
                    trailingColor: available == true ? Palette.green : Palette.amber,
                    symbol: "building.2.fill"
                )
                HStack(spacing: 0) {
                    StatCell(title: "总会话", value: summary?.totalSessions.display ?? "—", accent: Palette.purple)
                    StatCell(title: "活跃", value: summary?.activeSessions.display ?? "—", accent: Palette.green)
                    StatCell(title: "今日事件", value: summary?.eventsToday.display ?? "—", accent: Palette.cyan)
                }
                if let byStatus = summary?.agentsByStatus, !byStatus.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(byStatus.sorted { $0.key < $1.key }, id: \.key) { pair in
                            TagChip(text: "\(pair.key) \(pair.value.display)", color: StatusPalette.color(for: pair.key))
                        }
                    }
                }
            }
        }
    }
}

struct EmployeeCard: View {
    let employee: Employee

    private var accent: Color {
        switch employee.name {
        case "Selene": return Palette.purple
        case "Luna": return Palette.cyan
        default: return Palette.blue
        }
    }

    private var statusRaw: String {
        employee.status ?? "unknown"
    }

    var body: some View {
        GlassPanel(tint: accent, padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(accent.opacity(0.14))
                            .frame(width: 38, height: 38)
                        Circle()
                            .strokeBorder(accent.opacity(0.35), lineWidth: 1)
                            .frame(width: 38, height: 38)
                        Text(String((employee.name ?? "?").prefix(1)))
                            .font(Typo.mono(16, .semibold))
                            .foregroundStyle(accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(employee.name ?? "—")
                            .font(Typo.ui(15, .semibold))
                            .foregroundStyle(Palette.text)
                        Text(employee.role ?? "—")
                            .font(Typo.mono(10))
                            .foregroundStyle(Palette.dim)
                    }
                    Spacer()
                    HStack(spacing: 5) {
                        StatusDot(status: statusRaw, size: 7, pulse: statusRaw == "working")
                        Text(StatusPalette.label(for: statusRaw))
                            .font(Typo.mono(10.5, .medium))
                            .foregroundStyle(StatusPalette.color(for: statusRaw))
                    }
                }

                HStack(spacing: 0) {
                    StatCell(title: "活跃会话", value: employee.activeSessions.display, accent: accent)
                    StatCell(title: "会话总数", value: employee.sessionsSeen.display, accent: Palette.text)
                    StatCell(title: "最近活动", value: Fmt.ago(employee.lastActivityTs), accent: Palette.text)
                }

                if let task = employee.task, !task.isEmpty, task != "unknown" {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("当前任务")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                        Text(task)
                            .font(Typo.mono(10.5))
                            .foregroundStyle(Palette.text.opacity(0.9))
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.bgRaised.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                if !employee.outputs.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("产出")
                            .font(Typo.mono(9.5))
                            .foregroundStyle(Palette.dim)
                        ForEach(employee.outputs) { out in
                            HStack(spacing: 6) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 9))
                                    .foregroundStyle(accent.opacity(0.8))
                                Text(out.name ?? "—")
                                    .font(Typo.mono(10.5))
                                    .foregroundStyle(Palette.text.opacity(0.88))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(Fmt.bytes(out.sizeBytes))
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(Palette.dim)
                                Text(Fmt.ago(out.mtimeTs))
                                    .font(Typo.mono(9.5))
                                    .foregroundStyle(Palette.dim)
                                    .frame(width: 62, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct PrivacyNote: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "eye.slash")
                .font(.system(size: 11))
                .foregroundStyle(Palette.dim)
            Text("只展示谁在跑什么、状态与产出。不读取对话内容、不做隐私深挖。")
                .font(Typo.mono(9.5))
                .foregroundStyle(Palette.dim.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}
