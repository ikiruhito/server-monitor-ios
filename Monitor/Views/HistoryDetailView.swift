import Charts
import SwiftUI

// MARK: - 24h 四指标曲线

struct HistoryDetailView: View {
    @EnvironmentObject private var store: AppStore

    private let metrics: [(String, String, String, Color)] = [
        ("cpu", "CPU", "%", Palette.accent),
        ("mem", "内存", "%", Palette.blue),
        ("disk", "磁盘", "%", Palette.warn),
        ("swap", "Swap", "%", Palette.purple)
    ]

    private var data: HistoryBatchResponse? { store.historyBatch.value }

    var body: some View {
        V22Page(title: "24h 趋势", subtitle: "") {
            if let err = store.historyBatch.error, data == nil {
                ATCard { ErrorStateView(error: err) { Task { await store.loadHistoryBatch24h() } } }
            }

            if let err = store.historyBatch.error, data != nil {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(err.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "刷新失败，以下为上次读取的数据。"
                            : "刷新失败，以下为上次读取的数据：\(err.message)")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.warn)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isStaticText)
                        Button("重试") {
                            Task { await store.loadHistoryBatch24h() }
                        }
                        .font(Typo.ui(13, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel("重新加载 24 小时趋势")
                    }
                }
            }

            if let coverage = data?.coverage {
                ATCard {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        SectionHeader(title: "数据覆盖", trailing: coverage.stale == true ? "样本偏旧" : nil,
                                      trailingColor: coverage.stale == true ? Palette.warn : Palette.dim,
                                      symbol: "chart.bar.doc.horizontal")
                        if let covered = coverage.coveredSeconds.double, let requested = coverage.requestedSeconds.double, requested > 0 {
                            let hours = covered / 3600
                            let total = requested / 3600
                            Text("实际覆盖 \(String(format: "%.1f", hours))/\(String(format: "%.0f", total)) 小时 · 样本 \(coverage.sampleCount.display) 个")
                                .font(Typo.mono(13, .medium))
                                .monospacedDigit()
                                .foregroundStyle(Palette.text)
                        } else {
                            Text(coverage.coveredSeconds.double == nil || coverage.requestedSeconds.double == nil ? "覆盖数据未知" : "还没有覆盖数据")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.dim)
                        }
                        if coverage.partial == true || (data?.seriesMeta.values.contains(where: { !$0.gaps.isEmpty }) ?? false) {
                            Label("部分时段没有数据，曲线在缺口处断开。", systemImage: "exclamationmark.triangle.fill")
                                .font(Typo.auxText)
                                .foregroundStyle(Palette.warn)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if store.historyBatch.error == nil, let age = coverage.ageS.double, age.isFinite {
                            let clamped = max(0, age)
                            let seconds = clamped >= Double(Int.max) ? Int.max : Int(clamped)
                            Text("最新样本 \(Fmt.ago(Int64(Date().timeIntervalSince1970) - Int64(seconds)))")
                                .font(Typo.auxText)
                                .monospacedDigit()
                                .foregroundStyle(Palette.dim)
                        }
                    }
                }
            }

            if data == nil, store.historyBatch.error == nil,
               store.historyBatch.isLoading || !store.historyBatch.hasLoadedOnce {
                ATCard { ATLoadingRow(text: "读取 24h 曲线…") }
            } else if data == nil, store.historyBatch.error == nil {
                ATCard {
                    ATEmptyState(
                        symbol: "chart.line.downtrend.xyaxis",
                        message: "24h 趋势数据未知",
                        actionTitle: "重试",
                        action: {
                            Task { await store.loadHistoryBatch24h() }
                        }
                    )
                }
            } else if let data {
                if metrics.allSatisfy({ (data.series[$0.0] ?? []).allSatisfy { $0.value == nil } }) {
                    ATCard {
                        ATEmptyState(
                            symbol: "chart.line.downtrend.xyaxis",
                            message: metrics.allSatisfy { data.series[$0.0] == nil } ? "24h 内指标数据未知" : (metrics.allSatisfy { data.series[$0.0] != nil } ? (metrics.allSatisfy { (data.series[$0.0] ?? []).isEmpty } ? (store.historyBatch.error == nil ? "24h 内没有样本。" : "上次数据中没有样本。") : "24h 内指标数据未知") : "24h 内部分指标数据未知，暂无可用趋势。"),
                            actionTitle: nil,
                            action: nil
                        )
                    }
                } else {
                    ForEach(metrics, id: \.0) { key, title, unit, color in
                        MetricChartCard(
                            key: key,
                            title: title,
                            unit: unit,
                            color: color,
                            points: data.series[key] ?? [],
                            meta: data.seriesMeta[key],
                            seriesMissing: data.series[key] == nil || ((data.series[key]?.isEmpty == false) && (data.series[key]?.allSatisfy { $0.value == nil } ?? false))
                        )
                    }
                }
            }
        }
        .task { await store.loadHistoryBatch24h() }
    }
}

struct MetricChartCard: View {
    let key: String
    let title: String
    let unit: String
    let color: Color
    let points: [HistoryPoint]
    let meta: HistorySeriesMeta?
    var seriesMissing: Bool = false

    private var segments: [[HistoryPoint]] {
        var out: [[HistoryPoint]] = []
        var current: [HistoryPoint] = []
        for p in points {
            if p.value == nil {
                if !current.isEmpty { out.append(current); current = [] }
            } else {
                current.append(p)
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    private var latest: HistoryPoint? {
        points.last(where: { $0.value != nil })
    }

    var body: some View {
        let segs = segments
        let latestPoint = latest
        ATCard {
            VStack(alignment: .leading, spacing: Space.itemGap) {
                HStack {
                    Text(title)
                        .font(Typo.moduleTitle)
                        .foregroundStyle(Palette.text)
                        .layoutPriority(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let latest = latestPoint, let v = latest.value {
                        VStack(alignment: .trailing, spacing: Space.xxs) {
                            Text("\(String(format: "%.1f", v))\(unit)")
                                .font(Typo.coreNumber)
                                .monospacedDigit()
                                .foregroundStyle(Palette.text)
                                .lineLimit(1)
                            Text(latest.date.formatted(.dateTime.month().day().hour().minute()))
                                .font(Typo.auxText)
                                .monospacedDigit()
                                .foregroundStyle(Palette.dim)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("最新值 \(String(format: "%.1f", v))\(unit)，最新样本时间 \(latest.date.formatted(.dateTime.month().day().hour().minute()))")
                    } else {
                        Text(seriesMissing ? "数据未知" : "无样本")
                            .font(Typo.auxText)
                            .foregroundStyle(Palette.dim)
                    }
                }

                if segs.isEmpty {
                    ATEmptyState(
                        symbol: "chart.line.downtrend.xyaxis",
                        message: seriesMissing ? "该指标数据未知" : "该指标暂无样本",
                        actionTitle: nil,
                        action: nil
                    )
                    .frame(minHeight: 100)
                } else {
                    Chart {
                        ForEach(Array(segs.enumerated()), id: \.offset) { idx, segment in
                            if segment.count == 1, let p = segment.first, let v = p.value {
                                PointMark(
                                    x: .value("时间", p.date),
                                    y: .value("值", v)
                                )
                                .foregroundStyle(color)
                            }
                            ForEach(segment) { p in
                                if let v = p.value {
                                    LineMark(
                                        x: .value("时间", p.date),
                                        y: .value("值", v),
                                        series: .value("连续段", idx)
                                    )
                                    .foregroundStyle(color)
                                    .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                                }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.5))
                            AxisValueLabel().font(Typo.mono(10)).foregroundStyle(Palette.dim)
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { value in
                            AxisGridLine().foregroundStyle(Palette.stroke.opacity(0.35))
                            AxisValueLabel(format: .dateTime.hour().minute())
                                .font(Typo.mono(10))
                                .foregroundStyle(Palette.dim)
                        }
                    }
                    .frame(height: 160)
                    .accessibilityLabel("\(title) 24 小时趋势图")
                    .accessibilityValue(latestPoint?.value.map { "最新值 \(String(format: "%.1f", $0))\(unit)" } ?? (seriesMissing ? "数据未知" : "无样本"))
                }

                if let meta {
                    HStack(spacing: Space.sm) {
                        Text("\(meta.bucketsWithData.display)/\(meta.buckets.display) 个时段有数据")
                        if !meta.gaps.isEmpty {
                            let counts: [Int] = meta.gaps.compactMap { (gap) -> Int? in
                                gap.missingBuckets.int
                            }
                            Text(counts.count == meta.gaps.count ? "缺口 \(counts.reduce(0, +)) 个时段" : "缺口时段未知")
                        }
                    }
                    .font(Typo.mono(11))
                    .monospacedDigit()
                    .foregroundStyle(Palette.dim)
                }
            }
        }
    }
}
