//
//  TopPrograms.swift
//  SystemInfo
//

import AppKit
import Darwin
import IOKit
import UniformTypeIdentifiers

/// What the list of top programs is sorted by.
///
/// There is no memory list: the App Sandbox only reveals other programs' resident memory, which can be
/// a fraction of what they really use (e.g. 0.9 GB instead of 12.8 GB), so the ranking would be wrong.
enum TopProgramsMetric: String, CaseIterable, Identifiable {
    case cpu, gpu

    static let storageKey = "topProgramsMetric"

    var id: Self { self }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        }
    }
}

/// One row in the list of top programs. An app and its helper processes count as one program.
struct ProgramUsage: Identifiable {
    /// The path of the app or, for processes that don't belong to an app, the name of the executable.
    let id: String
    let name: String
    let icon: NSImage
    /// Share of the whole CPU (all cores) or GPU, in the range 0...1.
    let usage: Double
}

/// Finds the programs that currently use the most CPU and GPU. Only measures while `run()` is running.
@Observable
@MainActor
final class TopPrograms {
    nonisolated static let count = 5

    /// The top programs, or `nil` until two readings have been taken.
    private(set) var cpu: [ProgramUsage]?
    private(set) var gpu: [ProgramUsage]?

    func programs(for metric: TopProgramsMetric) -> [ProgramUsage]? {
        switch metric {
        case .cpu: cpu
        case .gpu: gpu
        }
    }

    /// Updates the lists until the surrounding task is cancelled.
    func run() async {
        cpu = nil
        gpu = nil
        let sampler = ProcessSampler()
        _ = await sampler.sample()
        // The first values appear quickly; after that, update as often as the other values.
        var interval = Duration.seconds(1)
        while true {
            do { try await Task.sleep(for: interval) } catch { return }
            guard let usage = await sampler.sample() else { continue }
            cpu = top(usage.cpu)
            gpu = top(usage.gpu)
            interval = .seconds(2)
        }
    }

    private func top(_ usage: [String: Double]) -> [ProgramUsage] {
        usage
            .filter { $0.value >= 0.0005 } // Would be shown as 0.0 %.
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(Self.count)
            .map { program, value in
                let appearance = ProgramAppearance.of(program)
                return ProgramUsage(id: program, name: appearance.name, icon: appearance.icon, usage: min(value, 1))
            }
    }
}

/// The name and icon of a program, looked up once.
@MainActor
struct ProgramAppearance {
    let name: String
    let icon: NSImage

    private static var known: [String: ProgramAppearance] = [:]

    /// `program` is the path of an app or the name of an executable (see `ProgramUsage.id`).
    static func of(_ program: String) -> ProgramAppearance {
        if let appearance = known[program] { return appearance }
        let appearance = if program.hasSuffix(".app") {
            ProgramAppearance(
                name: URL(filePath: program).deletingPathExtension().lastPathComponent,
                icon: NSWorkspace.shared.icon(forFile: program)
            )
        } else {
            // The processes behind web pages, e.g. "com.apple.WebKit.WebContent".
            ProgramAppearance(
                name: program.replacing("com.apple.WebKit.", with: "WebKit "),
                icon: NSWorkspace.shared.icon(for: .unixExecutable)
            )
        }
        known[program] = appearance
        return appearance
    }
}

/// Reads the CPU and GPU time of all processes and turns the change between two readings into usage.
///
/// CPU time is only available for processes of the current user; macOS doesn't reveal it for
/// system processes such as WindowServer. GPU time is available for all processes.
actor ProcessSampler {
    /// Usage per program (see `ProgramUsage.id`), in the range 0...1 (all CPU cores together are 1).
    struct Usage: Sendable {
        /// The time between the two readings.
        var seconds: TimeInterval
        var cpu: [String: Double] = [:]
        var gpu: [String: Double] = [:]

        /// The same as busy seconds, to add up over time.
        var tally: ProgramTally {
            var tally = ProgramTally(measuredSeconds: seconds)
            for (program, share) in cpu { tally.programs[program, default: .init()].cpu = share * seconds }
            for (program, share) in gpu { tally.programs[program, default: .init()].gpu = share * seconds }
            return tally
        }
    }

    /// Process IDs are reused, so the start time is needed to recognize a process.
    private struct ProcessKey: Hashable {
        let pid: pid_t
        let startSeconds: Int
        let startMicroseconds: Int32
    }

    private struct Reading {
        let time: ContinuousClock.Instant
        /// CPU time in nanoseconds.
        var cpu: [ProcessKey: UInt64] = [:]
        /// GPU time in nanoseconds per connection to the graphics driver; a process can have several.
        var gpu: [UInt64: (pid: pid_t, time: UInt64)] = [:]
    }

    private var previous: Reading?
    private let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// Usage since the last call, or `nil` on the first call.
    func sample() -> Usage? {
        let processes = runningProcesses()
        var reading = Reading(time: .now)
        for process in processes {
            reading.cpu[process] = cpuTime(of: process.pid)
        }
        reading.gpu = gpuTimes()
        defer { previous = reading }

        guard let previous else { return nil }
        let elapsed = Double((reading.time - previous.time) / .nanoseconds(1))
        guard elapsed > 0 else { return nil }

        // A process or connection that wasn't there before has used all of its time since then.
        var usage = Usage(seconds: elapsed / 1_000_000_000)
        let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
        for (process, time) in reading.cpu {
            let before = previous.cpu[process] ?? 0
            guard time > before, let program = self.program(of: process.pid) else { continue }
            usage.cpu[program, default: 0] += Double(time - before) / elapsed / cores
        }
        for (connection, current) in reading.gpu {
            let before = previous.gpu[connection]?.time ?? 0
            guard current.time > before, let program = self.program(of: current.pid) else { continue }
            usage.gpu[program, default: 0] += Double(current.time - before) / elapsed
        }
        return usage
    }

    /// All processes. The simpler `proc_listallpids` isn't allowed in the App Sandbox.
    private func runningProcesses() -> [ProcessKey] {
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&name, u_int(name.count), nil, &size, nil, 0) == 0 else { return [] }

        // Leave some room for processes that start between the two calls.
        let stride = MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = list.count * stride
        guard sysctl(&name, u_int(name.count), &list, &size, nil, 0) == 0 else { return [] }

        return list.prefix(size / stride).map {
            let start = $0.kp_proc.p_un.__p_starttime
            return ProcessKey(pid: $0.kp_proc.p_pid, startSeconds: start.tv_sec, startMicroseconds: start.tv_usec)
        }
    }

    private func cpuTime(of pid: pid_t) -> UInt64? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        // The times are in Mach ticks, not nanoseconds.
        return (info.pti_total_user + info.pti_total_system) * UInt64(timebase.numer) / UInt64(timebase.denom)
    }

    /// Reads the GPU time the graphics driver counts for each connection. The property names aren't
    /// documented by Apple; if they are missing, the list stays empty.
    private func gpuTimes() -> [UInt64: (pid: pid_t, time: UInt64)] {
        let accelerator = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard accelerator != IO_OBJECT_NULL else { return [:] }
        defer { IOObjectRelease(accelerator) }

        var iterator = io_iterator_t()
        guard IORegistryEntryCreateIterator(
            accelerator, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator
        ) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }

        var times: [UInt64: (pid: pid_t, time: UInt64)] = [:]
        while case let entry = IOIteratorNext(iterator), entry != IO_OBJECT_NULL {
            defer { IOObjectRelease(entry) }
            var id: UInt64 = 0
            guard let creator = property("IOUserClientCreator", of: entry) as? String,
                  let pid = Self.pid(fromCreator: creator),
                  let appUsage = property("AppUsage", of: entry) as? [[String: Any]],
                  IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS
            else { continue }
            let time = appUsage.reduce(UInt64(0)) {
                $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0)
            }
            times[id] = (pid, time)
        }
        return times
    }

    private func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// The creator looks like "pid 123, Name".
    private static func pid(fromCreator creator: String) -> pid_t? {
        guard creator.hasPrefix("pid ") else { return nil }
        return pid_t(creator.dropFirst(4).prefix { $0.isNumber })
    }

    /// The path of the app a process belongs to, so that helper processes count towards their app.
    /// Otherwise the name of the executable, because macOS runs some of them from more than one path.
    private func program(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        let path = String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
        guard let app = path.range(of: ".app/") else { return URL(filePath: path).lastPathComponent }
        return String(path[..<app.lowerBound]) + ".app"
    }
}
