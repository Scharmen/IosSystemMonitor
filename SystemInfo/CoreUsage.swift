//
//  CoreUsage.swift
//  SystemInfo
//

import Darwin
import SwiftUI

/// Cores of one kind, e.g. the efficiency cores, with how busy each of them is.
struct CoreGroup: Identifiable, Equatable {
    /// The name macOS gives this kind of core, e.g. "Performance". Empty if the Mac has only one kind.
    let name: String
    /// Number of the first core of this kind, as counted by macOS.
    let firstCore: Int
    /// One value per core, in the range 0...1.
    let usage: [Double]

    var id: Int { firstCore }
}

/// Measures how busy each CPU core was since the previous reading.
struct CoreUsageReader {
    private struct Ticks {
        let busy: UInt32
        let idle: UInt32
    }

    private let host = mach_host_self()
    private let layout = CoreUsageReader.readLayout()
    private var previous: [Ticks] = []

    /// Forgets the last reading, e.g. after sleep, so the next value isn't averaged across the sleep.
    mutating func reset() {
        previous = []
    }

    /// `nil` on the first reading, because usage is measured between two readings.
    mutating func read() -> [CoreGroup]? {
        guard let current = readTicks() else { return nil }
        defer { previous = current }
        guard previous.count == current.count else { return nil }

        let usage = zip(previous, current).map { before, now -> Double in
            // The counters have 32 bits and start over at some point, so the difference has to wrap around too.
            let busy = Double(now.busy &- before.busy)
            let idle = Double(now.idle &- before.idle)
            return busy + idle > 0 ? busy / (busy + idle) : 0
        }

        // Without a matching layout (e.g. on a Mac with only one kind of core), all cores form one group.
        guard layout.reduce(0, { $0 + $1.count }) == usage.count, layout.count > 1 else {
            return [CoreGroup(name: "", firstCore: 0, usage: usage)]
        }
        var groups: [CoreGroup] = []
        var first = 0
        for kind in layout {
            groups.append(CoreGroup(name: kind.name, firstCore: first, usage: Array(usage[first..<first + kind.count])))
            first += kind.count
        }
        // The fastest cores first.
        return groups.reversed()
    }

    private func readTicks() -> [Ticks]? {
        var coreCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &coreCount, &info, &infoCount) == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        return (0..<Int(coreCount)).map { core in
            func ticks(_ state: Int32) -> UInt32 {
                UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)])
            }
            return Ticks(busy: ticks(CPU_STATE_USER) &+ ticks(CPU_STATE_SYSTEM) &+ ticks(CPU_STATE_NICE), idle: ticks(CPU_STATE_IDLE))
        }
    }

    /// The kinds of cores in the order macOS numbers them: the slowest kind comes first.
    /// Performance level 0 is the fastest one.
    private static func readLayout() -> [(name: String, count: Int)] {
        guard let levels = integer("hw.nperflevels"), levels > 0 else { return [] }
        return (0..<levels).reversed().compactMap { level in
            guard let count = integer("hw.perflevel\(level).logicalcpu") else { return nil }
            return (string("hw.perflevel\(level).name") ?? "Level \(level + 1)", count)
        }
    }

    private static func integer(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : nil
    }

    private static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// One small upright bar per CPU core, grouped by the kind of core.
struct CoreBars: View {
    let groups: [CoreGroup]
    /// How much room there is for all bars side by side.
    let availableWidth: CGFloat

    private static let barSpacing: CGFloat = 3
    private static let groupSpacing: CGFloat = 16
    private static let barHeight: CGFloat = 24

    var body: some View {
        HStack(alignment: .top, spacing: Self.groupSpacing) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: Self.barSpacing) {
                        ForEach(Array(group.usage.enumerated()), id: \.offset) { index, usage in
                            bar(usage)
                                .help("Core \(group.firstCore + index + 1): \(Self.percent(usage))")
                        }
                    }
                    Text(group.name.isEmpty ? "\(group.usage.count) Cores" : "\(group.usage.count) \(group.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(group.name) cores")
                .accessibilityValue(group.usage.map(Self.percent).joined(separator: ", "))
            }
        }
    }

    private func bar(_ usage: Double) -> some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(.quaternary)
            Color.accentColor.frame(height: Self.barHeight * usage)
        }
        .frame(width: barWidth, height: Self.barHeight)
        .clipShape(.rect(cornerRadius: 2.5))
    }

    /// Narrower on Macs with many cores, so that all bars fit.
    private var barWidth: CGFloat {
        let count = CGFloat(groups.reduce(0) { $0 + $1.usage.count })
        guard count > 0 else { return 0 }
        let gaps = Self.groupSpacing * CGFloat(groups.count - 1) + Self.barSpacing * (count - CGFloat(groups.count))
        return min(max((availableWidth - gaps) / count, 2), 16)
    }

    private static func percent(_ usage: Double) -> String {
        usage.formatted(.percent.precision(.fractionLength(0)))
    }
}
