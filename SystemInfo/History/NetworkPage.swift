//
//  NetworkPage.swift
//  SystemInfo
//

import SwiftUI
import Charts

/// Data received and sent in the visible time span: totals, a bar chart, and the speed over time.
struct NetworkPage: View {
    let store: HistoryStore
    let hideGaps: Bool

    @State private var hover = ChartHover()
    @State private var barHover = ChartHover()

    var body: some View {
        let snapshot = store.snapshot

        if !store.hasLoaded {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let network = snapshot.network {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    cards(network, snapshot: snapshot)
                    barChart(snapshot)
                    ForEach([HistoryMetric.download, .upload]) { metric in
                        MetricChart(
                            metric: metric,
                            snapshot: snapshot,
                            timeline: hideGaps ? snapshot.timeline : nil,
                            hover: hover,
                            onZoom: store.zoom
                        )
                    }
                    Text("This is all data over Wi-Fi and Ethernet, including your local network. macOS doesn't tell apps which program it belongs to. Recording begins with version 1.1.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
        } else if snapshot.isEmpty {
            HistoryEmptyView(hasAnyHistory: snapshot.earliest != nil)
        } else {
            ContentUnavailableView(
                "No Network Data",
                systemImage: "network.slash",
                description: Text("No network activity was recorded in this time span. Recording begins with version 1.1.")
            )
        }
    }

    private func cards(_ network: NetworkSummary, snapshot: HistorySnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            card("Received", .download, value: formattedData(network.received), detail: "Downloaded in this time span")
            card("Sent", .upload, value: formattedData(network.sent), detail: "Uploaded in this time span")
            ForEach([HistoryMetric.download, .upload]) { metric in
                if let stats = snapshot.stats[metric] {
                    card("Fastest \(metric.title)", metric, value: metric.format(stats.maximum), detail: "\(metric.format(stats.average)) on average")
                }
            }
        }
    }

    private func card(_ title: String, _ metric: HistoryMetric, value: String, detail: String) -> some View {
        MetricCard(title: title, systemImage: metric.systemImage, tint: metric.color, value: value, detail: detail, showsAccessory: false) {
            EmptyView()
        }
    }

    private func barChart(_ snapshot: HistorySnapshot) -> some View {
        let bars = snapshot.networkBars
        // The same time span as the other charts, widened so the first and last bar are fully visible.
        let domain = min(bars.first?.interval.start ?? .distantFuture, snapshot.domain.lowerBound)...max(bars.last?.interval.end ?? .distantPast, snapshot.domain.upperBound)

        return VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Data per \(snapshot.energyGranularity.unitName)")
            } icon: {
                Image(systemName: "chart.bar.fill")
                    .foregroundStyle(HistoryMetric.download.color)
            }
            .font(.headline)

            Chart {
                ForEach(bars) { bar in
                    barMarks(bar)
                }

                if let date = barHover.date, let bar = bars.first(where: { $0.interval.start <= date && date < $0.interval.end }) {
                    RuleMark(x: .value("Selected", bar.interval.start.addingTimeInterval(bar.interval.duration / 2)))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(position: .trailing, alignment: .top, spacing: 8, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                            ChartTooltip {
                                Text(snapshot.energyGranularity.label(for: bar.interval))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(formattedData(Int64(bar.received + bar.sent)))
                                    .font(.callout.weight(.semibold))
                                Text("↓ \(formattedData(Int64(bar.received))) · ↑ \(formattedData(Int64(bar.sent)))")
                                    .font(.caption)
                            }
                        }
                }
            }
            .chartForegroundStyleScale(["Received": HistoryMetric.download.color, "Sent": HistoryMetric.upload.color])
            .chartXScale(domain: domain)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(formattedData(Int64(number)))
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let anchor = proxy.plotFrame {
                        let plot = geometry[anchor]
                        MouseTrackingView(onMove: { point in
                            barHover.date = point.flatMap { proxy.value(atX: $0.x - plot.minX, as: Date.self) }
                        })
                    }
                }
            }
            .frame(height: 220)
        }
    }

    /// One bar: the received data at the bottom and the sent data stacked on top.
    @ChartContentBuilder
    private func barMarks(_ bar: NetworkBar) -> some ChartContent {
        // Leave a little air between neighbouring bars.
        let inset = bar.interval.duration * 0.1
        let start = bar.interval.start.addingTimeInterval(inset)
        let end = bar.interval.end.addingTimeInterval(-inset)

        RectangleMark(
            xStart: .value("Start", start),
            xEnd: .value("End", end),
            yStart: .value("Data", 0.0),
            yEnd: .value("Data", bar.received)
        )
        .foregroundStyle(by: .value("Direction", "Received"))

        RectangleMark(
            xStart: .value("Start", start),
            xEnd: .value("End", end),
            yStart: .value("Data", bar.received),
            yEnd: .value("Data", bar.received + bar.sent)
        )
        .foregroundStyle(by: .value("Direction", "Sent"))
    }
}
