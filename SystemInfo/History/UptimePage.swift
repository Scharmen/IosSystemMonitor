//
//  UptimePage.swift
//  SystemInfo
//

import SwiftUI

/// Every run of the Mac in the visible time span as a sortable table, with key values on top.
struct UptimePage: View {
    let store: HistoryStore

    @State private var sortOrder = [KeyPathComparator(\UptimePeriod.start, order: .reverse)]

    var body: some View {
        let snapshot = store.snapshot

        if !store.hasLoaded {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if snapshot.uptimePeriods.isEmpty {
            ContentUnavailableView(
                "No Uptime in This Time Span",
                systemImage: "power",
                description: Text("Every time your Mac starts, it's listed here with how long it ran.")
            )
        } else {
            VStack(alignment: .leading, spacing: 16) {
                cards(snapshot)

                Table(snapshot.uptimePeriods.sorted(using: sortOrder), sortOrder: $sortOrder) {
                    TableColumn("Started", value: \.start) { period in
                        Text(period.start.formatted(date: .abbreviated, time: .shortened))
                    }
                    TableColumn("Ended", value: \.end) { period in
                        Text(period.isCurrent ? "Still running" : period.end.formatted(date: .abbreviated, time: .shortened))
                    }
                    TableColumn("Uptime", value: \.duration) { period in
                        Text(formattedUptime(period.duration))
                    }
                }
                .monospacedDigit()

                Text("Uptime counts from starting your Mac and includes sleep. A run ends when SystemInfo last saw your Mac running, so it can look shorter if you quit SystemInfo earlier.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
    }

    private func cards(_ snapshot: HistorySnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            if let current = snapshot.uptimePeriods.last(where: \.isCurrent) {
                MetricCard(
                    title: "Current Uptime",
                    systemImage: "power",
                    tint: .teal,
                    value: formattedUptime(current.duration),
                    detail: "Since \(current.start.formatted(date: .abbreviated, time: .shortened))",
                    showsAccessory: false
                ) { EmptyView() }
            }

            if let longest = snapshot.uptimePeriods.max(by: { $0.duration < $1.duration }) {
                MetricCard(
                    title: "Longest Uptime",
                    systemImage: "trophy",
                    tint: .teal,
                    value: formattedUptime(longest.duration),
                    detail: "Started \(longest.start.formatted(date: .abbreviated, time: .shortened))",
                    showsAccessory: false
                ) { EmptyView() }
            }

            MetricCard(
                title: "Starts",
                systemImage: "arrow.clockwise",
                tint: .teal,
                value: snapshot.uptimePeriods.count { snapshot.domain.contains($0.start) }.formatted(),
                detail: "In this time span",
                showsAccessory: false
            ) { EmptyView() }
        }
    }
}
