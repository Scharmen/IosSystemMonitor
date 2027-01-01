//
//  NetworkUsage.swift
//  SystemInfo
//

import Darwin
import SwiftUI

/// The data received and sent during a short time.
struct NetworkReading {
    let received: Int64
    let sent: Int64
    let seconds: TimeInterval

    var downloadRate: Double { Double(received) / seconds }
    var uploadRate: Double { Double(sent) / seconds }
}

/// Measures how much data the Mac received and sent since the previous reading.
///
/// This only reads the counters macOS keeps anyway. The app itself makes no connections and can't
/// see what is transferred, or with whom.
struct NetworkReader {
    struct Counters {
        let received: UInt64
        let sent: UInt64
    }

    /// The last counters by interface number.
    private var previous: [UInt32: Counters] = [:]
    private var previousTime: TimeInterval?

    /// Forgets the last reading, e.g. after sleep, so that the next value doesn't include the sleep.
    mutating func reset() {
        previous = [:]
        previousTime = nil
    }

    /// `nil` on the first reading, because traffic is measured between two readings.
    mutating func read() -> NetworkReading? {
        // Doesn't run on during sleep and isn't affected by clock corrections.
        let time = ProcessInfo.processInfo.systemUptime
        let current = Self.readCounters()
        defer {
            previous = current
            previousTime = time
        }
        guard let previousTime, time > previousTime else { return nil }

        var received: UInt64 = 0
        var sent: UInt64 = 0
        for (index, now) in current {
            // An interface that just appeared has nothing to compare with yet.
            guard let before = previous[index] else { continue }
            received += Self.difference(from: before.received, to: now.received)
            sent += Self.difference(from: before.sent, to: now.sent)
        }
        return NetworkReading(received: Int64(received), sent: Int64(sent), seconds: time - previousTime)
    }

    /// How much a counter grew. A lower value than before means that it started over: either because
    /// it reached 4 GiB (seen on some versions of macOS), or because the interface was reset.
    static func difference(from before: UInt64, to now: UInt64) -> UInt64 {
        if now >= before { return now - before }
        let limit: UInt64 = 1 << 32
        guard before < limit else { return 0 }
        let wrapped = now + (limit - before)
        // Far too much for a few seconds, so it wasn't the 4 GiB limit.
        return wrapped < limit / 2 ? wrapped : 0
    }

    /// The counters of all Wi-Fi and Ethernet interfaces, which macOS names "en0", "en1" and so on.
    /// Others are left out: VPN tunnels and bridges pass their traffic on to these, so it would count twice.
    private static func readCounters() -> [UInt32: Counters] {
        guard let list = if_nameindex() else { return [:] }
        defer { if_freenameindex(list) }

        var result: [UInt32: Counters] = [:]
        var entry = list
        while entry.pointee.if_index != 0, let name = entry.pointee.if_name {
            if String(cString: name).hasPrefix("en") {
                result[entry.pointee.if_index] = counters(of: entry.pointee.if_index)
            }
            entry += 1
        }
        return result
    }

    private static func counters(of index: UInt32) -> Counters? {
        var query: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata()
        var size = MemoryLayout<ifmibdata>.size
        guard sysctl(&query, UInt32(query.count), &data, &size, nil, 0) == 0 else { return nil }
        return Counters(received: data.ifmd_data.ifi_ibytes, sent: data.ifmd_data.ifi_obytes)
    }
}

/// The panel's network section: current speed, the last minutes, and today's amount of data.
struct NetworkPanelSection: View {
    let monitor: SystemMonitor

    /// Missing in previews.
    @Environment(HistoryRecorder.self) private var recorder: HistoryRecorder?
    @State private var today: HistoryRecorder.NetworkTotal?

    var body: some View {
        HStack {
            speed("Download", systemImage: "arrow.down", color: .accentColor, rate: monitor.recentNetwork.last?.downloadRate)
            Spacer()
            speed("Upload", systemImage: "arrow.up", color: .gpu, rate: monitor.recentNetwork.last?.uploadRate)
        }

        NetworkSparkline(readings: monitor.recentNetwork, capacity: SystemMonitor.recentNetworkCapacity)
            .frame(height: 30)
            .accessibilityHidden(true)

        HStack {
            Text("Today")
            Spacer()
            Text(today.map { "↓ \(formattedData($0.received)) · ↑ \(formattedData($0.sent))" } ?? "Nothing recorded yet")
                .monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help("All data over Wi-Fi and Ethernet since midnight, including your local network. Time when the app wasn't running is missing.")
        .accessibilityElement(children: .combine)
        // Goes up with every new recorded value.
        .task(id: recorder?.revision) {
            today = recorder?.networkToday()
        }
    }

    private func speed(_ title: String, systemImage: String, color: Color, rate: Double?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
                .fontWeight(.semibold)
            Text(rate.map(formattedSpeed) ?? "–")
                .monospacedDigit()
        }
        .help(title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(rate.map(formattedSpeed) ?? "Not available")
    }
}

/// Download and upload of the last minutes as two lines with a common scale. The newest value is at the right edge.
private struct NetworkSparkline: View {
    let readings: [NetworkReading]
    let capacity: Int

    /// Slower traffic than this stays near the bottom, so that background noise doesn't look like a download.
    private static let minimumScale = 50_000.0

    var body: some View {
        let highest = max(readings.map { max($0.downloadRate, $0.uploadRate) }.max() ?? 0, Self.minimumScale)
        ZStack {
            line(\.downloadRate, highest: highest)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            line(\.uploadRate, highest: highest)
                .stroke(Color.gpu, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
    }

    private func line(_ value: KeyPath<NetworkReading, Double>, highest: Double) -> SparklineShape {
        SparklineShape(values: readings.map { $0[keyPath: value] / highest }, capacity: capacity)
    }
}

/// A line through values in the range 0...1, aligned to the right edge.
private nonisolated struct SparklineShape: Shape {
    let values: [Double]
    let capacity: Int

    func path(in rect: CGRect) -> Path {
        let step = rect.width / CGFloat(max(capacity - 1, 1))
        let points = values.enumerated().map { index, value in
            CGPoint(
                x: rect.maxX - CGFloat(values.count - 1 - index) * step,
                y: rect.maxY - 1 - (rect.height - 2) * value
            )
        }
        var path = Path()
        path.addLines(points)
        return path
    }
}

/// Formats an amount of data like "3.2 GB".
nonisolated func formattedData(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file, allowedUnits: [.kb, .mb, .gb, .tb], spellsOutZero: false))
}

/// Formats a speed like "12.4 MB/s".
nonisolated func formattedSpeed(_ bytesPerSecond: Double) -> String {
    "\(formattedData(Int64(bytesPerSecond)))/s"
}
