//
//  ProgramSample.swift
//  SystemInfo
//

import Foundation
import SwiftData

/// How long each program kept the whole CPU (all cores) and the GPU busy during some recorded time.
nonisolated struct ProgramTally: Sendable {
    /// Seconds at full load, e.g. 30 for a program that used 50 % for a minute.
    nonisolated struct BusyTime: Sendable {
        var cpu = 0.0
        var gpu = 0.0
    }

    /// Programs kept per metric when a tally is stored; more than are shown, so that programs
    /// that are only now and then among the top still add up over longer time spans.
    static let storedPrograms = 10

    /// Recorded time in seconds.
    var measuredSeconds = 0.0
    /// Busy time by program (see `ProgramUsage.id`).
    var programs: [String: BusyTime] = [:]

    /// Adds another tally; a `weight` below 1 counts only that part of it.
    mutating func add(_ other: ProgramTally, weight: Double = 1) {
        measuredSeconds += other.measuredSeconds * weight
        for (program, time) in other.programs {
            programs[program, default: BusyTime()].cpu += time.cpu * weight
            programs[program, default: BusyTime()].gpu += time.gpu * weight
        }
    }

    /// The programs that used `metric` the most, each with its average share (0...1) over the recorded time.
    func top(_ count: Int, by metric: KeyPath<BusyTime, Double>) -> [ProgramShare] {
        guard measuredSeconds > 0 else { return [] }
        return programs
            .map { ProgramShare(id: $0.key, share: min($0.value[keyPath: metric] / measuredSeconds, 1)) }
            .filter { $0.share > 0 }
            .sorted { ($0.share, $1.id) > ($1.share, $0.id) }
            .prefix(count)
            .map { $0 }
    }

    /// Only the programs that are worth storing.
    var trimmed: ProgramTally {
        let kept = Set((top(Self.storedPrograms, by: \.cpu) + top(Self.storedPrograms, by: \.gpu)).map(\.id))
        return ProgramTally(measuredSeconds: measuredSeconds, programs: programs.filter { kept.contains($0.key) })
    }
}

/// A program with its average share of the CPU or GPU.
nonisolated struct ProgramShare: Identifiable, Sendable {
    let id: String
    let share: Double
}

/// One stored entry of the program history: the busiest programs in the `resolution` seconds starting at `timestamp`.
///
/// Lives in its own database file, so the history of the other values doesn't depend on it.
@Model
nonisolated final class ProgramSample {
    #Index<ProgramSample>([\.timestamp])

    var timestamp: Date
    var resolution: Int
    /// The part of the time slot that was recorded.
    var measuredSeconds: Double
    /// JSON: CPU and GPU seconds by program. One value instead of a row per program keeps the database small.
    private var programs: Data

    init(timestamp: Date, resolution: Int, tally: ProgramTally) {
        self.timestamp = timestamp
        self.resolution = resolution
        self.measuredSeconds = 0
        self.programs = Data()
        update(with: tally)
    }

    var tally: ProgramTally {
        let stored = (try? JSONDecoder().decode([String: [Double]].self, from: programs)) ?? [:]
        return ProgramTally(measuredSeconds: measuredSeconds, programs: stored.compactMapValues {
            $0.count == 2 ? ProgramTally.BusyTime(cpu: $0[0], gpu: $0[1]) : nil
        })
    }

    func update(with tally: ProgramTally) {
        let trimmed = tally.trimmed
        measuredSeconds = trimmed.measuredSeconds
        let rounded = trimmed.programs.mapValues { [($0.cpu * 1000).rounded() / 1000, ($0.gpu * 1000).rounded() / 1000] }
        programs = (try? JSONEncoder().encode(rounded)) ?? Data()
    }
}
