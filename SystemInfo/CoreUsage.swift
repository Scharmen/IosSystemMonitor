//
//  CoreUsage.swift
//  SystemInfo
//

import Darwin
import SwiftUI

/// Measures how busy each CPU core was since the previous reading.
struct CoreUsageReader {
    private struct Ticks {
        let busy: UInt32
        let idle: UInt32
    }

    private let host = mach_host_self()
    private var previous: [Ticks] = []

    /// Forgets the last reading, e.g. after sleep, so the next value isn't averaged across the sleep.
    mutating func reset() {
        previous = []
    }

    /// One value per core in the range 0...1, in the order macOS numbers the cores.
    /// `nil` on the first reading, because usage is measured between two readings.
    mutating func read() -> [Double]? {
        guard let current = readTicks() else { return nil }
        defer { previous = current }
        guard previous.count == current.count else { return nil }

        return zip(previous, current).map { before, now in
            // The counters have 32 bits and start over at some point, so the difference has to wrap around too.
            let busy = Double(now.busy &- before.busy)
            let idle = Double(now.idle &- before.idle)
            return busy + idle > 0 ? busy / (busy + idle) : 0
        }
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
}

/// The kinds of cores this Mac has, e.g. "4 Performance · 6 Efficiency".
///
/// macOS tells how many cores of each kind there are, but not which core number belongs to which kind, and the
/// numbers don't follow a fixed order (on an M6, the fastest cores are in the middle). So the bars aren't labeled.
enum CoreKinds {
    static let summary: String = {
        guard let levels = integer("hw.nperflevels"), levels > 1 else { return "" }
        return (0..<levels).compactMap { level in
            guard let count = integer("hw.perflevel\(level).logicalcpu"),
                  let name = string("hw.perflevel\(level).name") else { return nil }
            return "\(count) \(name)"
        }
        .joined(separator: " · ")
    }()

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

/// One small upright bar per CPU core.
struct CoreBars: View {
    /// Usage per core, in the range 0...1.
    let cores: [Double]

    private static let barHeight: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // The bars share the width, so they get narrower on Macs with many cores.
            HStack(spacing: cores.count > 16 ? 2 : 4) {
                ForEach(Array(cores.enumerated()), id: \.offset) { index, usage in
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(.quaternary)
                        Color.accentColor.frame(height: Self.barHeight * usage)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.barHeight)
                    .clipShape(.rect(cornerRadius: 2.5))
                    .help("Core \(index + 1): \(Self.percent(usage))")
                }
            }
            Text(CoreKinds.summary.isEmpty ? "\(cores.count) cores" : CoreKinds.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CPU cores")
        .accessibilityValue(cores.map(Self.percent).joined(separator: ", "))
    }

    nonisolated private static func percent(_ usage: Double) -> String {
        usage.formatted(.percent.precision(.fractionLength(0)))
    }
}
