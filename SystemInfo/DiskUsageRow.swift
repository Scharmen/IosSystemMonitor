//
//  DiskUsageRow.swift
//  SystemInfo
//

import AppKit
import SwiftUI

/// How much the disk usage changed since an earlier recorded value.
struct DiskChange: Equatable {
    /// Negative if space was freed.
    let bytes: Int64
    let days: Int
}

/// The panel's disk section: what's available, what macOS can free by itself, and how the usage changed.
struct DiskUsageRow: View {
    let monitor: SystemMonitor

    /// Missing in previews, which then don't show the change.
    @Environment(HistoryRecorder.self) private var recorder: HistoryRecorder?
    @State private var baseline: HistoryRecorder.DiskBaseline?

    var body: some View {
        DiskUsageContent(
            used: monitor.diskUsed,
            purgeable: monitor.diskPurgeable,
            total: monitor.diskTotal,
            change: change
        )
        .task {
            // The starting point moves slowly, so it's only looked up now and then.
            while !Task.isCancelled {
                baseline = recorder?.diskBaseline()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private var change: DiskChange? {
        // A different size means a different or repartitioned disk, which can't be compared.
        guard let baseline, baseline.total == monitor.diskTotal else { return nil }
        return DiskChange(bytes: monitor.diskUsed - baseline.used, days: baseline.days)
    }
}

/// Draws the disk section from plain values.
struct DiskUsageContent: View {
    /// Without the purgeable space.
    let used: Int64
    let purgeable: Int64
    let total: Int64
    let change: DiskChange?

    /// Below this share of available space, the panel shows a warning.
    private static let lowSpaceFraction = 0.1

    private var available: Int64 { max(total - used, 0) }
    private var isLow: Bool { total > 0 && Double(available) / Double(total) < Self.lowSpaceFraction }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            UsageRow(
                title: "Disk",
                systemImage: "internaldrive",
                fraction: nil,
                detail: "\(Self.size(available)) available",
                parts: parts
            )
            .help("Purgeable space is used by files macOS can remove by itself when space is needed, such as caches. You don't have to clean it up.")

            if isLow {
                Label("Less than 10% of your disk is available", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
            }

            HStack {
                if let change {
                    Text(Self.text(for: change))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Button("What uses space…", action: Self.openStorageSettings)
                    .buttonStyle(.link)
                    .help("Opens the storage settings of macOS")
            }
            .font(.caption)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private var parts: [UsagePart] {
        func part(_ title: String, _ color: Color, _ bytes: Int64, isInBar: Bool = true) -> UsagePart {
            UsagePart(
                title: title,
                color: color,
                fraction: total > 0 ? min(max(Double(bytes) / Double(total), 0), 1) : 0,
                detail: Self.size(bytes),
                isInBar: isInBar
            )
        }
        var parts = [part("Used", .accentColor, used)]
        if purgeable > 0 {
            parts.append(part("Purgeable", .accentColor.opacity(0.45), purgeable))
        }
        parts.append(part("Free", .gray.opacity(0.6), max(available - purgeable, 0), isInBar: false))
        return parts
    }

    /// Short sizes that fit the panel, e.g. "217 GB" or "1.25 TB".
    static func size(_ bytes: Int64) -> String {
        let gigabytes = Double(bytes) / 1_000_000_000
        // 999.5 GB and more would be rounded to "1,000 GB".
        if gigabytes >= 999.5 {
            return (gigabytes / 1000).formatted(.number.precision(.fractionLength(0...2))) + " TB"
        }
        return gigabytes.formatted(.number.precision(.fractionLength(gigabytes < 9.95 ? 0...1 : 0...0))) + " GB"
    }

    static func text(for change: DiskChange) -> String {
        // Smaller changes are everyday noise and would be shown as "+0 GB".
        guard abs(change.bytes) >= 100_000_000 else { return "Hardly changed in \(change.days) days" }
        return "\(change.bytes > 0 ? "+" : "−")\(size(abs(change.bytes))) in the last \(change.days) days"
    }

    private static func openStorageSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") else { return }
        NSWorkspace.shared.open(url)
    }
}
