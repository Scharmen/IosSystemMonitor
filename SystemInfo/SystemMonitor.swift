//
//  SystemMonitor.swift
//  SystemInfo
//

import Foundation
import Darwin
import IOKit

/// What the RAM is used for. Apps, system and compressed together are the used memory.
struct MemoryBreakdown: Equatable {
    /// Memory of programs, which macOS may compress or move to the disk.
    let apps: Int64
    /// Memory that always has to stay in RAM ("wired").
    let system: Int64
    let compressed: Int64
    /// Files kept in otherwise free memory. macOS gives it up as soon as a program needs it.
    let cached: Int64
    /// Memory moved to the disk, or `nil` if macOS doesn't report it. Not part of the RAM.
    let swap: Int64?
}

/// Periodically samples CPU, GPU, memory, disk, network, and power usage from the system.
@Observable
@MainActor
final class SystemMonitor {
    /// CPU usage across all cores, in the range 0...1.
    private(set) var cpuUsage: Double = 0
    /// Usage of each CPU core, in the range 0...1. Empty until it can be measured.
    private(set) var coreUsage: [Double] = []
    /// GPU usage in the range 0...1, or `nil` if the graphics driver doesn't report it.
    private(set) var gpuUsage: Double?
    private(set) var memoryUsed: Int64 = 0
    private(set) var memoryBreakdown: MemoryBreakdown?
    /// The part of `memoryUsed` the GPU is using, or `nil` if the graphics driver doesn't report it.
    /// Apple silicon has no separate graphics memory: CPU and GPU share the same RAM.
    private(set) var gpuMemoryUsed: Int64?
    /// Everything in `memoryUsed` that isn't used by the GPU, i.e. apps and the system.
    var cpuMemoryUsed: Int64? { gpuMemoryUsed.map { memoryUsed - $0 } }
    let memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)
    /// Used disk space without `diskPurgeable`.
    private(set) var diskUsed: Int64 = 0
    /// Roughly how much space macOS would free by itself when it's needed, e.g. caches.
    private(set) var diskPurgeable: Int64 = 0
    private(set) var diskTotal: Int64 = 0
    /// Total system power draw in watts, or `nil` if the Mac doesn't report it (e.g. desktops without a battery).
    private(set) var powerWatts: Double?
    /// The network traffic of the last minutes, oldest first. Empty until it can be measured.
    private(set) var recentNetwork: [NetworkReading] = []
    /// Three minutes at one reading every two seconds.
    static let recentNetworkCapacity = 90
    /// Whether the Mac has to slow down because of heat.
    private(set) var thermalState = ProcessInfo.ThermalState.nominal
    /// When the Mac was started, or `nil` if macOS doesn't report it.
    private(set) var bootTime: Date?
    /// Seconds since the Mac was started, including sleep.
    private(set) var uptime: TimeInterval?

    /// A point-in-time copy of all metrics.
    struct Snapshot {
        let cpuUsage: Double
        let gpuUsage: Double?
        let memoryUsed: Int64
        let gpuMemoryUsed: Int64?
        let memoryTotal: Int64
        let diskUsed: Int64
        let diskTotal: Int64
        let powerWatts: Double?
        /// The traffic since the previous snapshot.
        let network: NetworkReading?
        let thermalState: ProcessInfo.ThermalState
    }

    /// Called after each update once CPU usage can be measured (i.e. from the second sample on).
    @ObservationIgnored var onUpdate: ((Snapshot) -> Void)?

    private let host = mach_host_self()
    private let pageSize = Int64(getpagesize())
    @ObservationIgnored private var networkReader = NetworkReader()
    @ObservationIgnored private var coreReader = CoreUsageReader()
    private var previousTicks: (busy: UInt64, total: UInt64)?
    private var updateTask: Task<Void, Never>?

    init(interval: Duration = .seconds(2)) {
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.update()
                try? await Task.sleep(for: interval)
            }
        }
    }

    private func update() {
        let hasCPUBaseline = previousTicks != nil
        updateCPU()
        if let cores = coreReader.read() { coreUsage = cores }
        updateMemory()
        updateGPU()
        updateDisk()
        updatePower()
        thermalState = ProcessInfo.processInfo.thermalState
        updateUptime()
        let network = networkReader.read()
        if let network {
            recentNetwork = (recentNetwork + [network]).suffix(Self.recentNetworkCapacity)
        }

        guard hasCPUBaseline else { return }
        onUpdate?(Snapshot(
            cpuUsage: cpuUsage,
            gpuUsage: gpuUsage,
            memoryUsed: memoryUsed,
            gpuMemoryUsed: gpuMemoryUsed,
            memoryTotal: memoryTotal,
            diskUsed: diskUsed,
            diskTotal: diskTotal,
            powerWatts: powerWatts,
            network: network,
            thermalState: thermalState
        ))
    }

    // MARK: - CPU

    private func updateCPU() {
        guard let ticks = readCPUTicks() else { return }
        // CPU ticks are cumulative counters, so usage is the busy share of the delta since the last sample.
        if let previous = previousTicks, ticks.total > previous.total {
            cpuUsage = Double(ticks.busy - previous.busy) / Double(ticks.total - previous.total)
        }
        previousTicks = ticks
    }

    private func readCPUTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        // Tuple order: CPU_STATE_USER, CPU_STATE_SYSTEM, CPU_STATE_IDLE, CPU_STATE_NICE
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        return (busy, busy + UInt64(idle))
    }

    // MARK: - Memory

    private func updateMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }

        // Mirrors Activity Monitor's "Memory Used": app memory + wired + compressed.
        let appPages = Int64(stats.internal_page_count) - Int64(stats.purgeable_count)
        let usedPages = appPages + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        memoryUsed = usedPages * pageSize
        memoryBreakdown = MemoryBreakdown(
            apps: appPages * pageSize,
            system: Int64(stats.wire_count) * pageSize,
            compressed: Int64(stats.compressor_page_count) * pageSize,
            cached: (Int64(stats.external_page_count) + Int64(stats.purgeable_count)) * pageSize,
            swap: readSwapUsed()
        )
    }

    private func readSwapUsed() -> Int64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.stride
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return Int64(usage.xsu_used)
    }

    // MARK: - GPU

    /// Reads the graphics driver's own statistics. Must run after `updateMemory()`, because the
    /// GPU's share is limited to the total measured there (the two are read at slightly different times).
    private func updateGPU() {
        let statistics = readGPUStatistics()
        gpuUsage = (statistics?["Device Utilization %"] as? NSNumber)
            .map { min(max($0.doubleValue / 100, 0), 1) }
        gpuMemoryUsed = (statistics?["In use system memory"] as? NSNumber)
            .map { min(max($0.int64Value, 0), memoryUsed) }
    }

    /// The key names aren't documented by Apple, so callers must handle missing values.
    private func readGPUStatistics() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        return IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
    }

    // MARK: - Disk

    private func updateDisk() {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(filePath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage
        else { return }
        diskTotal = Int64(total)
        diskUsed = Int64(total) - available
        // `available` counts purgeable space as available, the plain capacity doesn't.
        diskPurgeable = values.volumeAvailableCapacity.map { max(available - Int64($0), 0) } ?? 0
    }

    // MARK: - Uptime

    private func updateUptime() {
        bootTime = Self.readBootTime()
        uptime = bootTime.map { max(Date.now.timeIntervalSince($0), 0) }
    }

    /// The kernel's start time. macOS adjusts it when the clock is corrected.
    static func readBootTime() -> Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000)
    }

    // MARK: - Power

    /// Running totals kept by the battery controller. Dividing the change in `accumulatedLoad`
    /// by the change in `sampleCount` gives the average power (in milliwatts) between two readings.
    struct PowerTelemetry {
        let accumulatedLoad: Double
        let sampleCount: Double
    }

    /// Discards the last CPU and network counters, e.g. after sleep, so the next values don't include the sleep.
    func resetBaselines() {
        previousTicks = nil
        coreReader.reset()
        networkReader.reset()
    }

    func readPowerTelemetry() -> PowerTelemetry? {
        guard let telemetry = readTelemetryData(),
              let load = telemetry["AccumulatedSystemLoad"] as? NSNumber,
              let count = telemetry["SystemLoadAccumulatorCount"] as? NSNumber
        else { return nil }
        return PowerTelemetry(accumulatedLoad: load.doubleValue, sampleCount: count.doubleValue)
    }

    private func updatePower() {
        // "SystemLoad" is the whole system's power draw in milliwatts, whether it's
        // supplied by the power adapter, the battery, or both.
        guard let milliwatts = readTelemetryData()?["SystemLoad"] as? NSNumber else {
            powerWatts = nil
            return
        }
        powerWatts = milliwatts.doubleValue / 1000
    }

    private func readTelemetryData() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        return IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
    }
}
