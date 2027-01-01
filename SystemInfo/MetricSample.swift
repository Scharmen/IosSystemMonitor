//
//  MetricSample.swift
//  SystemInfo
//

import Foundation
import SwiftData

/// One stored history entry: averaged system metrics for the `resolution` seconds starting at `timestamp`.
@Model
nonisolated final class MetricSample {
    #Index<MetricSample>([\.timestamp])

    var timestamp: Date
    /// Length of this sample's time slot in seconds (30 for fresh samples, larger once condensed or for sleep periods).
    /// A condensed slot may have been recorded only in part; see `measuredSeconds`.
    var resolution: Int
    var cpuUsage: Double
    var memoryUsed: Int64
    var memoryTotal: Int64
    var diskUsed: Int64
    var diskTotal: Int64
    var powerWatts: Double?
    /// `true` if this sample covers a period the Mac was asleep. Sleep samples are never merged
    /// with regular ones; their `powerWatts` is the average draw during sleep, if it could be determined.
    var isSleep: Bool = false
    /// Lowest and highest CPU usage and power draw inside this sample's time span, so short spikes
    /// survive averaging. `nil` for sleep samples and for samples recorded before version 1.0.
    var cpuMin: Double?
    var cpuMax: Double?
    var powerMin: Double?
    var powerMax: Double?
    /// Seconds inside the slot that were actually recorded, and those with a power reading. Condensed
    /// samples need this because the Mac may have been asleep or off for part of the slot. `nil` for
    /// samples that were never condensed, and for those condensed before these values existed.
    var measuredSeconds: Int?
    var powerMeasuredSeconds: Int?
    /// GPU usage and the GPU's part of `memoryUsed`. `nil` for sleep samples, for samples recorded before
    /// version 1.0, and if the graphics driver doesn't report them. These have to stay optional, so that
    /// databases from before they existed still open.
    var gpuUsage: Double?
    var gpuMin: Double?
    var gpuMax: Double?
    var gpuMemoryUsed: Int64?
    /// Seconds inside the slot with a GPU reading; like `powerMeasuredSeconds`.
    var gpuMeasuredSeconds: Int?

    /// Data received and sent during this sample in bytes, and how many seconds of it were measured.
    /// Amounts, not averages, so condensing adds them up. `nil` for sleep samples and for samples recorded
    /// before version 1.1, like everything below.
    var networkReceived: Int64?
    var networkSent: Int64?
    var networkSeconds: Double?
    /// The highest speeds in bytes per second.
    var downloadMax: Double?
    var uploadMax: Double?
    /// The highest `ProcessInfo.ThermalState` as its raw value, from 0 (normal) to 3 (critical).
    var thermalState: Int?

    /// Average speeds in bytes per second.
    var downloadRate: Double? { rate(networkReceived) }
    var uploadRate: Double? { rate(networkSent) }

    private func rate(_ bytes: Int64?) -> Double? {
        guard let bytes, let networkSeconds, networkSeconds > 0 else { return nil }
        return Double(bytes) / networkSeconds
    }

    /// Recorded time in seconds, used to weight averages. Assumes the full slot if it isn't known.
    var coveredSeconds: Double { Double(measuredSeconds ?? resolution) }
    /// Time in seconds that `powerWatts` applies to, used to turn it into energy.
    var powerCoveredSeconds: Double { powerWatts == nil ? 0 : Double(powerMeasuredSeconds ?? measuredSeconds ?? resolution) }
    /// Time in seconds that the GPU values apply to, used to weight averages.
    var gpuCoveredSeconds: Double {
        gpuUsage == nil && gpuMemoryUsed == nil ? 0 : Double(gpuMeasuredSeconds ?? measuredSeconds ?? resolution)
    }

    init(timestamp: Date, resolution: Int, cpuUsage: Double, memoryUsed: Int64, memoryTotal: Int64, diskUsed: Int64, diskTotal: Int64, powerWatts: Double?, isSleep: Bool = false, cpuMin: Double? = nil, cpuMax: Double? = nil, powerMin: Double? = nil, powerMax: Double? = nil, measuredSeconds: Int? = nil, powerMeasuredSeconds: Int? = nil, gpuUsage: Double? = nil, gpuMin: Double? = nil, gpuMax: Double? = nil, gpuMemoryUsed: Int64? = nil, gpuMeasuredSeconds: Int? = nil, networkReceived: Int64? = nil, networkSent: Int64? = nil, networkSeconds: Double? = nil, downloadMax: Double? = nil, uploadMax: Double? = nil, thermalState: Int? = nil) {
        self.timestamp = timestamp
        self.resolution = resolution
        self.cpuUsage = cpuUsage
        self.memoryUsed = memoryUsed
        self.memoryTotal = memoryTotal
        self.diskUsed = diskUsed
        self.diskTotal = diskTotal
        self.powerWatts = powerWatts
        self.isSleep = isSleep
        self.cpuMin = cpuMin
        self.cpuMax = cpuMax
        self.powerMin = powerMin
        self.powerMax = powerMax
        self.measuredSeconds = measuredSeconds
        self.powerMeasuredSeconds = powerMeasuredSeconds
        self.gpuUsage = gpuUsage
        self.gpuMin = gpuMin
        self.gpuMax = gpuMax
        self.gpuMemoryUsed = gpuMemoryUsed
        self.gpuMeasuredSeconds = gpuMeasuredSeconds
        self.networkReceived = networkReceived
        self.networkSent = networkSent
        self.networkSeconds = networkSeconds
        self.downloadMax = downloadMax
        self.uploadMax = uploadMax
        self.thermalState = thermalState
    }

    /// Combines samples into one, weighting each by the time it actually covers. The result remembers
    /// that time, so gaps inside the new slot don't count as recorded and the energy stays the same.
    static func average(of samples: [MetricSample], timestamp: Date, resolution: Int) -> MetricSample {
        let weights = samples.map(\.coveredSeconds)
        let measured = weights.reduce(0, +)
        let totalWeight = max(measured, 1)

        func mean(_ value: (MetricSample) -> Double) -> Double {
            zip(samples, weights).reduce(0) { $0 + value($1.0) * $1.1 } / totalWeight
        }

        let powered = samples.compactMap { sample in sample.powerWatts.map { ($0, sample.powerCoveredSeconds) } }
        let powerWeight = powered.reduce(0) { $0 + $1.1 }

        /// Averages a GPU value over the samples that have it.
        func gpuMean(_ value: (MetricSample) -> Double?) -> Double? {
            var sum = 0.0, weight = 0.0
            for sample in samples {
                guard let current = value(sample) else { continue }
                sum += current * sample.gpuCoveredSeconds
                weight += sample.gpuCoveredSeconds
            }
            return weight > 0 ? sum / weight : nil
        }

        let networked = samples.filter { $0.networkSeconds != nil }

        return MetricSample(
            timestamp: timestamp,
            resolution: resolution,
            cpuUsage: mean(\.cpuUsage),
            memoryUsed: Int64(mean { Double($0.memoryUsed) }),
            memoryTotal: samples.map(\.memoryTotal).max() ?? 0,
            diskUsed: Int64(mean { Double($0.diskUsed) }),
            diskTotal: samples.map(\.diskTotal).max() ?? 0,
            powerWatts: powerWeight > 0 ? powered.reduce(0) { $0 + $1.0 * $1.1 } / powerWeight : nil,
            // Samples without recorded extremes count with their average, so the range never shrinks.
            cpuMin: samples.map { $0.cpuMin ?? $0.cpuUsage }.min(),
            cpuMax: samples.map { $0.cpuMax ?? $0.cpuUsage }.max(),
            powerMin: samples.compactMap { $0.powerMin ?? $0.powerWatts }.min(),
            powerMax: samples.compactMap { $0.powerMax ?? $0.powerWatts }.max(),
            measuredSeconds: Int(measured),
            powerMeasuredSeconds: Int(powerWeight),
            gpuUsage: gpuMean(\.gpuUsage),
            gpuMin: samples.compactMap { $0.gpuMin ?? $0.gpuUsage }.min(),
            gpuMax: samples.compactMap { $0.gpuMax ?? $0.gpuUsage }.max(),
            gpuMemoryUsed: gpuMean { $0.gpuMemoryUsed.map(Double.init) }.map { Int64($0) },
            gpuMeasuredSeconds: Int(samples.reduce(0) { $0 + $1.gpuCoveredSeconds }),
            networkReceived: networked.isEmpty ? nil : networked.reduce(0) { $0 + ($1.networkReceived ?? 0) },
            networkSent: networked.isEmpty ? nil : networked.reduce(0) { $0 + ($1.networkSent ?? 0) },
            networkSeconds: networked.isEmpty ? nil : networked.reduce(0) { $0 + ($1.networkSeconds ?? 0) },
            downloadMax: networked.compactMap { $0.downloadMax ?? $0.downloadRate }.max(),
            uploadMax: networked.compactMap { $0.uploadMax ?? $0.uploadRate }.max(),
            thermalState: samples.compactMap(\.thermalState).max()
        )
    }
}
