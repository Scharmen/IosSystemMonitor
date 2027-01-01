//
//  HistoryLoader.swift
//  SystemInfo
//

import Foundation
import SwiftData

/// What the history window wants to see: a preset range ending now, or a custom time span.
nonisolated struct HistoryRequest: Sendable, Equatable {
    var range: HistoryRange
    var customRange: ClosedRange<Date>?
}

/// Reads the history database and prepares everything the history window shows.
/// Runs off the main thread with its own `ModelContext`, so long ranges don't block the UI.
nonisolated enum HistoryLoader {
    /// Charts never get more points than this; longer ranges are averaged into buckets.
    static let maxChartPoints = 500

    @concurrent
    static func load(_ request: HistoryRequest, container: ModelContainer, programContainer: ModelContainer, uptimeContainer: ModelContainer) async -> HistorySnapshot {
        let context = ModelContext(container)
        let now = Date.now

        var oldestDescriptor = FetchDescriptor<MetricSample>(sortBy: [SortDescriptor(\.timestamp)])
        oldestDescriptor.fetchLimit = 1
        let earliest = (try? context.fetch(oldestDescriptor))?.first?.timestamp

        let start: Date
        let end: Date
        if let customRange = request.customRange {
            start = customRange.lowerBound
            end = customRange.upperBound
        } else if let duration = request.range.duration {
            end = now
            start = end.addingTimeInterval(-duration)
        } else {
            end = now
            start = earliest ?? end
        }
        let domain = start...max(end, start.addingTimeInterval(60))
        var snapshot = HistorySnapshot(domain: domain, earliest: earliest)

        let descriptor = FetchDescriptor<MetricSample>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp <= end && !$0.isSleep },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        let samples = (try? context.fetch(descriptor)) ?? []

        // A sleep can begin before the visible range and still overlap it, so filter by end time in memory.
        // There are only a few sleep samples per day, so fetching all up to `end` is cheap.
        let sleepDescriptor = FetchDescriptor<MetricSample>(
            predicate: #Predicate { $0.isSleep && $0.timestamp <= end },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        snapshot.sleepPeriods = ((try? context.fetch(sleepDescriptor)) ?? [])
            .map { SleepPeriod(start: $0.timestamp, end: $0.timestamp.addingTimeInterval(Double($0.resolution)), powerWatts: $0.powerWatts) }
            .filter { $0.end >= start }

        // Older data may be stored coarser than the chart buckets, so report whichever is larger.
        let bucketLength = max(end.timeIntervalSince(start) / Double(maxChartPoints), Double(HistoryRecorder.sampleResolution))
        snapshot.pointDuration = max(bucketLength, Double(samples.map(\.resolution).max() ?? 0)).rounded()
        snapshot.points = downsample(samples, from: start, bucketLength: bucketLength)
        snapshot.timeline = GapTimeline(points: snapshot.points, pointDuration: snapshot.pointDuration)
        snapshot.stats = stats(for: samples)

        snapshot.diskUsedAtStart = samples.first?.diskUsed
        snapshot.diskUsedLatest = samples.last?.diskUsed
        snapshot.diskTotal = samples.last?.diskTotal

        addEnergy(to: &snapshot, samples: samples)
        addNetwork(to: &snapshot, samples: samples)
        snapshot.programs = programs(in: domain, container: programContainer)
        snapshot.uptimePeriods = uptimePeriods(in: domain, now: now, container: uptimeContainer)
        return snapshot
    }

    // MARK: - Programs

    /// Adds up the recorded programs. Entries that are only partly inside the time span count in part.
    private static func programs(in domain: ClosedRange<Date>, container: ModelContainer) -> ProgramHistory? {
        let start = domain.lowerBound
        let end = domain.upperBound
        // An entry can begin before the time span and still reach into it.
        let earliestStart = start.addingTimeInterval(-Double(ProgramRecorder.longestResolution))
        let descriptor = FetchDescriptor<ProgramSample>(
            predicate: #Predicate { $0.timestamp > earliestStart && $0.timestamp < end }
        )
        var tally = ProgramTally()
        for sample in (try? ModelContext(container).fetch(descriptor)) ?? [] {
            let length = Double(sample.resolution)
            let sampleEnd = sample.timestamp.addingTimeInterval(length)
            let overlap = min(sampleEnd, end).timeIntervalSince(max(sample.timestamp, start))
            guard overlap > 0 else { continue }
            // The latest entry reaches into the future, but nothing in it lies after `end`.
            let isLive = sampleEnd > .now && sample.timestamp >= start
            tally.add(sample.tally, weight: isLive ? 1 : overlap / length)
        }
        guard tally.measuredSeconds > 0 else { return nil }
        return ProgramHistory(
            cpu: tally.top(TopPrograms.count, by: \.cpu),
            gpu: tally.top(TopPrograms.count, by: \.gpu),
            recordedSeconds: tally.measuredSeconds
        )
    }

    // MARK: - Uptime

    /// The runs of the Mac that overlap the time span, oldest first.
    private static func uptimePeriods(in domain: ClosedRange<Date>, now: Date, container: ModelContainer) -> [UptimePeriod] {
        // One entry per start of the Mac, so fetching all of them is cheap.
        let sessions = (try? ModelContext(container).fetch(FetchDescriptor<UptimeSession>(sortBy: [SortDescriptor(\.start)]))) ?? []
        return sessions.enumerated()
            .map { index, session in
                // The newest entry is always the current run, because the recorder adds it at launch.
                let isCurrent = index == sessions.count - 1
                return UptimePeriod(start: session.start, end: isCurrent ? max(now, session.start) : session.lastSeen, isCurrent: isCurrent)
            }
            .filter { $0.end >= domain.lowerBound && $0.start <= domain.upperBound }
    }

    // MARK: - Chart points

    /// Reduces the (sorted) samples to one point per bucket so charts stay fast for long ranges.
    /// Each point keeps the average plus the lowest and highest value, so short spikes stay visible.
    private static func downsample(_ samples: [MetricSample], from start: Date, bucketLength: TimeInterval) -> [HistoryPoint] {
        var points: [HistoryPoint] = []

        var index = 0
        while index < samples.count {
            let bucket = floor(samples[index].timestamp.timeIntervalSince(start) / bucketLength)
            var groupEnd = index
            while groupEnd < samples.count, floor(samples[groupEnd].timestamp.timeIntervalSince(start) / bucketLength) == bucket {
                groupEnd += 1
            }
            let group = samples[index..<groupEnd]
            let first = samples[index]

            var weight = 0.0, cpu = 0.0, memory = 0.0, disk = 0.0
            var cpuMin = Double.infinity, cpuMax = -Double.infinity
            var powerWeight = 0.0, power = 0.0
            var powerMin = Double.infinity, powerMax = -Double.infinity
            var gpuWeight = 0.0, gpu = 0.0
            var gpuMin = Double.infinity, gpuMax = -Double.infinity
            var gpuMemoryWeight = 0.0, gpuMemory = 0.0
            var networkSeconds = 0.0, received = 0.0, sent = 0.0
            var downloadMax = 0.0, uploadMax = 0.0
            for sample in group {
                let seconds = max(sample.coveredSeconds, 1)
                weight += seconds
                cpu += sample.cpuUsage * seconds
                memory += Double(sample.memoryUsed) * seconds
                disk += Double(sample.diskUsed) * seconds
                cpuMin = min(cpuMin, sample.cpuMin ?? sample.cpuUsage)
                cpuMax = max(cpuMax, sample.cpuMax ?? sample.cpuUsage)
                if let watts = sample.powerWatts {
                    let powerSeconds = max(sample.powerCoveredSeconds, 1)
                    powerWeight += powerSeconds
                    power += watts * powerSeconds
                    powerMin = min(powerMin, sample.powerMin ?? watts)
                    powerMax = max(powerMax, sample.powerMax ?? watts)
                }
                let gpuSeconds = max(sample.gpuCoveredSeconds, 1)
                if let usage = sample.gpuUsage {
                    gpuWeight += gpuSeconds
                    gpu += usage * gpuSeconds
                    gpuMin = min(gpuMin, sample.gpuMin ?? usage)
                    gpuMax = max(gpuMax, sample.gpuMax ?? usage)
                }
                if let bytes = sample.gpuMemoryUsed {
                    gpuMemoryWeight += gpuSeconds
                    gpuMemory += Double(bytes) * gpuSeconds
                }
                if let seconds = sample.networkSeconds, seconds > 0 {
                    networkSeconds += seconds
                    received += Double(sample.networkReceived ?? 0)
                    sent += Double(sample.networkSent ?? 0)
                    downloadMax = max(downloadMax, sample.downloadMax ?? 0)
                    uploadMax = max(uploadMax, sample.uploadMax ?? 0)
                }
            }

            var point = HistoryPoint(
                date: first.timestamp,
                cpuUsage: cpu / weight,
                cpuMin: cpuMin,
                cpuMax: cpuMax,
                gpuUsage: gpuWeight > 0 ? gpu / gpuWeight : nil,
                gpuMin: gpuWeight > 0 ? gpuMin : nil,
                gpuMax: gpuWeight > 0 ? gpuMax : nil,
                memoryUsed: Int64(memory / weight),
                // Limited to the total, because the two can cover different parts of the bucket.
                gpuMemoryUsed: gpuMemoryWeight > 0 ? Int64(min(gpuMemory / gpuMemoryWeight, memory / weight)) : nil,
                memoryTotal: group.map(\.memoryTotal).max() ?? 0,
                diskUsed: Int64(disk / weight),
                diskTotal: group.map(\.diskTotal).max() ?? 0,
                powerWatts: powerWeight > 0 ? power / powerWeight : nil,
                powerMin: powerWeight > 0 ? powerMin : nil,
                powerMax: powerWeight > 0 ? powerMax : nil,
                downloadRate: networkSeconds > 0 ? received / networkSeconds : nil,
                downloadMax: networkSeconds > 0 ? downloadMax : nil,
                uploadRate: networkSeconds > 0 ? sent / networkSeconds : nil,
                uploadMax: networkSeconds > 0 ? uploadMax : nil,
                thermalState: group.compactMap(\.thermalState).max()
            )
            let resolution = group.map(\.resolution).max() ?? 60

            // A gap (e.g. the Mac was off) starts a new segment so no line is drawn across it.
            if let previous = points.last {
                let gap = point.date.timeIntervalSince(previous.date)
                point.segment = previous.segment + (gap > 3 * max(bucketLength, Double(resolution)) ? 1 : 0)
            }
            points.append(point)
            index = groupEnd
        }
        return points
    }

    // MARK: - Summary values

    private static func stats(for samples: [MetricSample]) -> [HistoryMetric: MetricStats] {
        var result: [HistoryMetric: MetricStats] = [:]

        func add(_ metric: HistoryMetric, seconds: (MetricSample) -> Double = { $0.coveredSeconds }, value: (MetricSample) -> Double?, low: (MetricSample) -> Double?, high: (MetricSample) -> Double?) {
            var weight = 0.0, sum = 0.0
            var minimum = Double.infinity, maximum = -Double.infinity
            var latest: Double?
            for sample in samples {
                guard let current = value(sample) else { continue }
                let covered = max(seconds(sample), 1)
                weight += covered
                sum += current * covered
                minimum = min(minimum, low(sample) ?? current)
                maximum = max(maximum, high(sample) ?? current)
                latest = current
            }
            guard weight > 0, let latest else { return }
            result[metric] = MetricStats(minimum: minimum, average: sum / weight, maximum: maximum, latest: latest)
        }

        add(.cpu, value: { $0.cpuUsage }, low: { $0.cpuMin }, high: { $0.cpuMax })
        add(.gpu, seconds: { $0.gpuCoveredSeconds }, value: { $0.gpuUsage }, low: { $0.gpuMin }, high: { $0.gpuMax })
        add(.memory, value: { Double($0.memoryUsed) }, low: { _ in nil }, high: { _ in nil })
        add(.power, seconds: { $0.powerCoveredSeconds }, value: { $0.powerWatts }, low: { $0.powerMin }, high: { $0.powerMax })
        add(.disk, value: { Double($0.diskUsed) }, low: { _ in nil }, high: { _ in nil })
        add(.download, seconds: { $0.networkSeconds ?? 0 }, value: { $0.downloadRate }, low: { _ in nil }, high: { $0.downloadMax })
        add(.upload, seconds: { $0.networkSeconds ?? 0 }, value: { $0.uploadRate }, low: { _ in nil }, high: { $0.uploadMax })
        add(.thermal, value: { $0.thermalState.map(Double.init) }, low: { _ in nil }, high: { _ in nil })
        return result
    }

    // MARK: - Network

    /// Adds up the data of all samples and divides it into the bars of the network chart.
    private static func addNetwork(to snapshot: inout HistorySnapshot, samples: [MetricSample]) {
        var splitter = BarSplitter(granularity: snapshot.energyGranularity)
        var summary: NetworkSummary?
        var bars: [Date: NetworkBar] = [:]

        for sample in samples {
            guard let received = sample.networkReceived, let sent = sample.networkSent else { continue }
            var total = summary ?? NetworkSummary()
            total.received += received
            total.sent += sent
            summary = total
            splitter.split(from: sample.timestamp, to: sample.timestamp.addingTimeInterval(Double(sample.resolution))) { interval, share in
                bars[interval.start, default: NetworkBar(interval: interval)].received += Double(received) * share
                bars[interval.start, default: NetworkBar(interval: interval)].sent += Double(sent) * share
            }
        }

        snapshot.network = summary
        snapshot.networkBars = bars.values.sorted { $0.interval.start < $1.interval.start }
    }

    /// Divides time spans among the bars of a bar chart.
    private struct BarSplitter {
        let granularity: EnergyGranularity
        private let calendar = Calendar.current
        /// Neighbouring samples mostly fall into the same bar.
        private var cached: DateInterval?

        init(granularity: EnergyGranularity) {
            self.granularity = granularity
        }

        /// Calls `body` with each bar that `start..<end` overlaps, and the share of the time span inside it.
        mutating func split(from start: Date, to end: Date, body: (DateInterval, Double) -> Void) {
            let total = end.timeIntervalSince(start)
            guard total > 0 else { return }
            var cursor = start
            while cursor < end {
                let interval: DateInterval
                if let cached, cached.start <= cursor, cursor < cached.end {
                    interval = cached
                } else {
                    interval = granularity.interval(containing: cursor, calendar: calendar)
                    cached = interval
                }
                // Guard against a zero-length interval, which would never advance.
                let sliceEnd = min(max(interval.end, cursor.addingTimeInterval(1)), end)
                body(interval, sliceEnd.timeIntervalSince(cursor) / total)
                cursor = sliceEnd
            }
        }
    }

    // MARK: - Energy

    /// Sums power into energy: each sample's watts times the seconds power was measured, split into the
    /// bars of the energy chart by the sample's time slot. Sleeps are clipped to the visible time span.
    private static func addEnergy(to snapshot: inout HistorySnapshot, samples: [MetricSample]) {
        let domain = snapshot.domain
        let granularity = EnergyGranularity.forSpan(domain.upperBound.timeIntervalSince(domain.lowerBound))
        var splitter = BarSplitter(granularity: granularity)
        var summary = EnergySummary()
        var bars: [Date: EnergyBar] = [:]

        /// Spreads `wattHours` over the bars that `start..<end` overlaps, by time.
        func distribute(from start: Date, to end: Date, wattHours: Double, asleep: Bool) {
            splitter.split(from: start, to: end) { interval, share in
                var bar = bars[interval.start] ?? EnergyBar(interval: interval)
                if asleep {
                    bar.asleepWattHours += wattHours * share
                } else {
                    bar.awakeWattHours += wattHours * share
                }
                bars[interval.start] = bar
            }
        }

        for sample in samples {
            guard let watts = sample.powerWatts else { continue }
            let seconds = sample.powerCoveredSeconds
            let wattHours = watts * seconds / 3600
            summary.awakeWattHours += wattHours
            summary.awakeSeconds += seconds
            distribute(from: sample.timestamp, to: sample.timestamp.addingTimeInterval(Double(sample.resolution)), wattHours: wattHours, asleep: false)
        }

        for period in snapshot.sleepPeriods {
            guard let watts = period.powerWatts else { continue }
            let start = max(period.start, domain.lowerBound)
            let end = min(period.end, domain.upperBound)
            let seconds = end.timeIntervalSince(start)
            guard seconds > 0 else { continue }
            let wattHours = watts * seconds / 3600
            summary.asleepWattHours += wattHours
            summary.asleepSeconds += seconds
            distribute(from: start, to: end, wattHours: wattHours, asleep: true)
        }

        snapshot.energyGranularity = granularity
        snapshot.energyBars = bars.values.sorted { $0.interval.start < $1.interval.start }
        snapshot.energy = summary.coveredSeconds > 0 ? summary : nil
    }
}
