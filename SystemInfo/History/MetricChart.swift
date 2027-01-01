//
//  MetricChart.swift
//  SystemInfo
//

import SwiftUI
import Charts

/// What the mouse is doing over the charts. Shared by all charts, so their crosshairs line up.
@Observable
final class ChartHover {
    /// The real date under the mouse; shared by all charts so their crosshairs line up.
    var date: Date?
    /// The time span being dragged out to zoom into.
    var dragRange: ClosedRange<Date>?
    /// Width of the hovered chart's plot area, to turn scroll distances into time.
    @ObservationIgnored var plotWidth: CGFloat = 1
}

/// A line chart for one metric. Hovering shows the exact value next to the mouse;
/// dragging selects a time span to zoom into.
struct MetricChart: View {
    let metric: HistoryMetric
    let snapshot: HistorySnapshot
    /// When set, time without data is squeezed out of the chart.
    let timeline: GapTimeline?
    let hover: ChartHover
    let onZoom: (ClosedRange<Date>) -> Void
    /// A second metric in the same unit, drawn as another line. Leaves out the bands to stay readable.
    var companion: HistoryMetric?
    /// Replaces the metric's own name.
    var title: String?

    private var points: [HistoryPoint] { snapshot.points }

    /// Real date → chart position (identical unless gaps are hidden).
    private func x(_ date: Date) -> Date { timeline?.virtual(date) ?? date }
    private var chartDomain: ClosedRange<Date> { timeline?.virtualDomain ?? snapshot.domain }

    /// The band between lowest and highest value is only worth drawing if it differs from the average line.
    private var showsBand: Bool {
        companion == nil && points.contains { point in
            guard let band = metric.band(point), let value = metric.value(point) else { return false }
            return band.upperBound - band.lowerBound > max(abs(value) * 0.02, 0.0001)
        }
    }

    /// Whether to divide the memory into the CPU's and the GPU's share. Older history doesn't have the GPU's.
    private var showsMemorySplit: Bool {
        metric == .memory && points.contains { $0.gpuMemoryUsed != nil }
    }

    /// The color of the line at `point`. The top edge of divided memory is the GPU's share.
    private func lineColor(_ point: HistoryPoint) -> Color {
        metric == .memory && point.gpuMemoryUsed != nil ? .gpu : metric.color
    }

    /// A Y axis that fits the data, so small changes stay readable.
    private var yDomain: ClosedRange<Double> {
        let values = points.compactMap(metric.value)
        let highs = companion.map { points.compactMap($0.value) + values }
            ?? points.compactMap { metric.band($0)?.upperBound } + values
        let sleepPower = metric == .power ? snapshot.sleepPeriods.compactMap(\.powerWatts) : []
        let highest = (highs + sleepPower).max() ?? 1
        switch metric {
        case .cpu, .gpu:
            return 0...min(max(highest * 1.15, 0.1), 1)
        case .power:
            return 0...max(highest * 1.15, 1)
        case .download, .upload:
            // Slower traffic is background noise and stays near the bottom.
            return 0...max(highest * 1.15, 10_000)
        case .thermal:
            return 0...3.2
        case .memory where showsMemorySplit:
            // The two shares can only be compared if the axis starts at zero.
            return 0...max(highest * 1.15, 1)
        case .memory, .disk:
            // These hardly ever get near zero, so zoom in on the range that is actually used.
            let lowest = values.min() ?? 0
            let total = Double(points.map(metric == .memory ? \.memoryTotal : \.diskTotal).max() ?? 0)
            // Disk usage changes slowly, so it gets a closer look than memory.
            let padding = max((highest - lowest) * 0.25, total * (metric == .disk ? 0.005 : 0.02), 1)
            return max(lowest - padding, 0)...max(highest + padding, 1)
        }
    }

    /// Round tick values for memory and disk, which the automatic ticks can't find in raw bytes.
    private func byteTicks(in domain: ClosedRange<Double>) -> [Double]? {
        let unit: Double
        let steps: [Double]
        switch metric {
        case .memory:
            unit = 1_073_741_824
            steps = [0.25, 0.5, 1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024]
        case .disk:
            unit = 1_000_000_000
            // Terabytes are shown with two decimals, so ticks closer than 10 GB would get the same label.
            let smallest = domain.upperBound >= 1_000 * unit ? 10.0 : 0.5
            steps = [0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000, 5_000].filter { $0 >= smallest }
        case .thermal: return [0, 1, 2, 3]
        case .cpu, .gpu, .power, .download, .upload: return nil
        }
        let span = (domain.upperBound - domain.lowerBound) / unit
        guard let step = steps.first(where: { span / $0 <= 4 }) ?? steps.last else { return nil }
        let first = (domain.lowerBound / unit / step).rounded(.up)
        let last = (domain.upperBound / unit / step).rounded(.down)
        guard first <= last else { return nil }
        return stride(from: first, through: last, by: 1).map { $0 * step * unit }
    }

    /// The same width for every chart's Y axis labels, so the time axes of all charts line up.
    private static let yLabelWidth: CGFloat = 62

    var body: some View {
        let yDomain = yDomain
        let showsBand = showsBand
        let yTicks = byteTicks(in: yDomain)
        // The crosshair, tooltip and drag selection are drawn by the chart itself (as marks),
        // so they are always placed with exactly the same scale as the data.
        let hoverDate = hover.date
        let hoveredSleep = hoverDate.flatMap { date in snapshot.sleepPeriods.first { $0.contains(date) } }
        let hoveredPoint = hoveredSleep == nil ? hoverDate.flatMap(snapshot.point(near:)) : nil

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(title ?? metric.title)
                } icon: {
                    Image(systemName: metric.systemImage)
                        .foregroundStyle(metric.color)
                }
                .font(.headline)
                if showsMemorySplit {
                    legend([.cpu, .gpu])
                } else if let companion {
                    legend([metric, companion])
                }
                Spacer()
                if metric == .thermal, let stats = snapshot.stats[metric] {
                    Text("Highest: \(metric.format(stats.maximum))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if let companion, let stats = snapshot.stats[metric], let other = snapshot.stats[companion] {
                    Text("Average ↓ \(metric.format(stats.average)) · ↑ \(companion.format(other.average))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else if let stats = snapshot.stats[metric] {
                    Text("Average \(metric.format(stats.average)) · highest \(metric.format(stats.maximum))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            Chart {
                if let timeline {
                    ForEach(Array(timeline.gapBands.enumerated()), id: \.offset) { _, band in
                        RectangleMark(xStart: .value("Gap Start", band.lowerBound), xEnd: .value("Gap End", band.upperBound))
                            .foregroundStyle(.gray.opacity(0.15))
                    }
                }

                // Shade sleep periods behind the data, clipped to the visible range.
                ForEach(snapshot.sleepPeriods) { period in
                    let start = x(max(period.start, snapshot.domain.lowerBound))
                    let end = x(min(period.end, snapshot.domain.upperBound))
                    RectangleMark(xStart: .value("Sleep Start", start), xEnd: .value("Sleep End", end))
                        .foregroundStyle(.indigo.opacity(0.1))

                    if metric == .power, let watts = period.powerWatts {
                        RuleMark(xStart: .value("Sleep Start", start), xEnd: .value("Sleep End", end), y: .value("Sleep Power", watts))
                            .foregroundStyle(.indigo)
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                }

                ForEach(points) { point in
                    if metric == .memory, let gpuMemory = point.gpuMemoryUsed {
                        memoryMarks(point, gpuMemory: gpuMemory)
                    } else if let value = metric.value(point) {
                        if showsBand, let band = metric.band(point) {
                            AreaMark(
                                x: .value("Time", x(point.date)),
                                yStart: .value("Lowest", band.lowerBound),
                                yEnd: .value("Highest", band.upperBound),
                                series: .value("Segment", "Total \(point.segment)")
                            )
                            .foregroundStyle(metric.color.opacity(0.22))
                        } else if !showsBand {
                            AreaMark(
                                x: .value("Time", x(point.date)),
                                yStart: .value("Baseline", yDomain.lowerBound),
                                yEnd: .value(metric.title, value),
                                series: .value("Segment", "Total \(point.segment)")
                            )
                            .foregroundStyle(LinearGradient(
                                colors: [metric.color.opacity(0.28), metric.color.opacity(0.03)],
                                startPoint: .top,
                                endPoint: .bottom
                            ))
                            .interpolationMethod(interpolation)
                        }

                        LineMark(
                            x: .value("Time", x(point.date)),
                            y: .value(metric.title, value),
                            series: .value("Segment", "Total \(point.segment)")
                        )
                        .foregroundStyle(metric.color)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                        .interpolationMethod(interpolation)

                        if let companion, let other = companion.value(point) {
                            LineMark(
                                x: .value("Time", x(point.date)),
                                y: .value(metric.title, other),
                                series: .value("Segment", "Companion \(point.segment)")
                            )
                            .foregroundStyle(companion.color)
                            .lineStyle(StrokeStyle(lineWidth: 1.5))
                        }
                    }
                }

                if let dragRange = hover.dragRange {
                    RectangleMark(xStart: .value("Start", x(dragRange.lowerBound)), xEnd: .value("End", x(dragRange.upperBound)))
                        .foregroundStyle(.gray.opacity(0.2))
                }

                if let hoverDate, let hoveredSleep {
                    RuleMark(x: .value("Selected", x(hoverDate)))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(position: .trailing, alignment: .top, spacing: 8, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                            ChartTooltip {
                                sleepDescription(hoveredSleep)
                            }
                        }
                } else if let hoveredPoint, let value = metric.value(hoveredPoint) {
                    RuleMark(x: .value("Selected", x(hoveredPoint.date)))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(position: .trailing, alignment: .top, spacing: 8, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                            ChartTooltip {
                                Text(hoveredPoint.date.formatted(date: .abbreviated, time: snapshot.pointDuration < 60 ? .standard : .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let companion, let other = companion.value(hoveredPoint) {
                                    Text("↓ \(metric.format(value)) · ↑ \(companion.format(other))")
                                        .font(.callout.weight(.semibold))
                                } else {
                                    Text(metric.format(value))
                                        .font(.callout.weight(.semibold))
                                }
                                if metric == .memory, let gpuMemory = hoveredPoint.gpuMemoryUsed {
                                    Text("CPU \(metric.format(Double(hoveredPoint.memoryUsed - gpuMemory))) · GPU \(metric.format(Double(gpuMemory)))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if companion == nil, let band = metric.band(hoveredPoint), band.upperBound - band.lowerBound > 0 {
                                    Text("\(metric.format(band.lowerBound)) – \(metric.format(band.upperBound))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    PointMark(x: .value("Time", x(hoveredPoint.date)), y: .value(metric.title, value))
                        .foregroundStyle(lineColor(hoveredPoint))
                        .symbolSize(40)
                }
            }
            .chartXScale(domain: chartDomain)
            .chartXAxis {
                if let timeline {
                    AxisMarks(values: timeline.tickDates) { value in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(timeline.real(date).formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                            }
                        }
                    }
                } else {
                    AxisMarks()
                }
            }
            .chartYScale(domain: yDomain)
            .chartYAxis {
                if let yTicks {
                    AxisMarks(values: yTicks) { value in
                        AxisGridLine()
                        yLabel(value)
                    }
                } else {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        yLabel(value)
                    }
                }
            }
            .chartOverlay { proxy in
                ChartInteractionLayer(timeline: timeline, proxy: proxy, hover: hover, onZoom: onZoom)
            }
            .frame(height: metric == .thermal ? 90 : 150)
        }
    }

    /// The thermal state jumps from one level to the next and stays there.
    private var interpolation: InterpolationMethod { metric == .thermal ? .stepStart : .linear }
}

extension MetricChart {
    /// The CPU's share of the memory with the GPU's share on top, in the colors of the bar in the panel.
    @ChartContentBuilder
    private func memoryMarks(_ point: HistoryPoint, gpuMemory: Int64) -> some ChartContent {
        let total = Double(point.memoryUsed)
        let cpu = Double(point.memoryUsed - gpuMemory)

        AreaMark(
            x: .value("Time", x(point.date)),
            yStart: .value("Baseline", 0.0),
            yEnd: .value("CPU", cpu),
            series: .value("Segment", "CPU \(point.segment)")
        )
        .foregroundStyle(HistoryMetric.cpu.color.opacity(0.35))

        AreaMark(
            x: .value("Time", x(point.date)),
            yStart: .value("CPU", cpu),
            yEnd: .value("Memory", total),
            series: .value("Segment", "GPU \(point.segment)")
        )
        .foregroundStyle(HistoryMetric.gpu.color.opacity(0.45))

        LineMark(
            x: .value("Time", x(point.date)),
            y: .value("CPU", cpu),
            series: .value("Segment", "CPU \(point.segment)")
        )
        .foregroundStyle(HistoryMetric.cpu.color)
        .lineStyle(StrokeStyle(lineWidth: 1.5))

        LineMark(
            x: .value("Time", x(point.date)),
            y: .value("Memory", total),
            series: .value("Segment", "GPU \(point.segment)")
        )
        .foregroundStyle(HistoryMetric.gpu.color)
        .lineStyle(StrokeStyle(lineWidth: 1.5))
    }

    private func legend(_ parts: [HistoryMetric]) -> some View {
        HStack(spacing: 12) {
            ForEach(parts) { part in
                HStack(spacing: 4) {
                    Circle()
                        .fill(part.color)
                        .frame(width: 7, height: 7)
                    Text(part.title)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption)
        .padding(.leading, 8)
    }

    @ViewBuilder
    private func sleepDescription(_ period: SleepPeriod) -> some View {
        Label("Asleep", systemImage: "moon.zzz.fill")
            .font(.callout.weight(.semibold))
            .foregroundStyle(.indigo)
        Text("\(period.start.formatted(date: .abbreviated, time: .shortened)) – \(period.end.formatted(date: .omitted, time: .shortened))")
            .font(.caption)
            .foregroundStyle(.secondary)
        Text(SleepPeriod.format(period.duration))
            .font(.caption)
        if metric == .power {
            if let watts = period.powerWatts, let energy = period.energyWattHours {
                Text("\(formattedEnergy(energy)) used · \(formattedPower(watts)) on average")
                    .font(.caption)
            } else {
                Text("Power during sleep unknown")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func yLabel(_ value: AxisValue) -> some AxisMark {
        AxisValueLabel {
            if let number = value.as(Double.self) {
                // Zero bytes would be spelled out as "Zero kB".
                Text(metric == .memory && number == 0 ? "0 GB" : metric.format(number))
                    .frame(width: Self.yLabelWidth, alignment: .leading)
            }
        }
    }
}

/// Tracks hovering and dragging over a chart and turns mouse positions into dates.
private struct ChartInteractionLayer: View {
    let timeline: GapTimeline?
    let proxy: ChartProxy
    let hover: ChartHover
    let onZoom: (ClosedRange<Date>) -> Void

    private func real(_ chartDate: Date) -> Date { timeline?.real(chartDate) ?? chartDate }

    var body: some View {
        GeometryReader { geometry in
            if let anchor = proxy.plotFrame {
                // Mouse positions are relative to the overlay; the proxy expects plot-area coordinates.
                let plot = geometry[anchor]

                MouseTrackingView(
                    onMove: { point in
                        guard let point else {
                            hover.date = nil
                            return
                        }
                        hover.plotWidth = plot.width
                        hover.date = proxy.value(atX: point.x - plot.minX, as: Date.self).map(real)
                    },
                    onDrag: { start, current in
                        if let from = proxy.value(atX: start.x - plot.minX, as: Date.self),
                           let to = proxy.value(atX: current.x - plot.minX, as: Date.self) {
                            hover.dragRange = real(min(from, to))...real(max(from, to))
                        }
                    },
                    onDragEnd: {
                        if let dragRange = hover.dragRange {
                            onZoom(dragRange)
                        }
                        hover.dragRange = nil
                    }
                )
            }
        }
    }
}

/// The small box shown next to the crosshair.
struct ChartTooltip<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            content
        }
        .monospacedDigit()
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
        .fixedSize()
    }
}
