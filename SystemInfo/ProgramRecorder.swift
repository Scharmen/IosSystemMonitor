//
//  ProgramRecorder.swift
//  SystemInfo
//

import Foundation
import SwiftData

/// Records which programs use the CPU and GPU the most. Owned by `HistoryRecorder`, which decides
/// when to pause and when to tidy up.
@MainActor
final class ProgramRecorder {
    let container: ModelContainer
    /// `true` while the Mac sleeps or the disk is nearly full.
    var isPaused = false

    /// Fresh entries cover 5 minutes; older ones are condensed into hours, then days.
    private static let sampleResolution = 5 * 60
    private static let compactionTiers: [(age: TimeInterval, resolution: Int)] = [
        (age: 7 * 86_400, resolution: 3_600),
        (age: 90 * 86_400, resolution: 86_400),
    ]
    /// The longest time slot an entry can have.
    nonisolated static let longestResolution = 86_400

    /// Seconds between two readings. Programs that start and quit in between are missed.
    private static let interval = 10.0
    /// The entry being recorded is saved this often, so little is lost if the app is stopped.
    private static let saveInterval: TimeInterval = 60

    private let sampler = ProcessSampler()
    private var recordingTask: Task<Void, Never>?
    /// The entry being recorded, once it was saved for the first time.
    private var current: ProgramSample?
    private var slot: Date?
    private var tally = ProgramTally()
    private var lastSave = Date.distantPast

    private var context: ModelContext { container.mainContext }

    init() {
        // A file of its own next to the main database: adding this can't affect the existing history.
        let configuration = ModelConfiguration("Programs", schema: Schema([ProgramSample.self]))
        let inMemory = ModelConfiguration("Programs", schema: Schema([ProgramSample.self]), isStoredInMemoryOnly: true)
        do {
            #if DEBUG
            container = try ModelContainer(for: ProgramSample.self, configurations: DemoData.isEnabled ? inMemory : configuration)
            if DemoData.isEnabled { try? DemoData.addPrograms(to: container.mainContext) }
            #else
            container = try ModelContainer(for: ProgramSample.self, configurations: configuration)
            #endif
        } catch {
            container = try! ModelContainer(for: ProgramSample.self, configurations: inMemory)
        }

        recordingTask = Task { [weak self, sampler] in
            while !Task.isCancelled {
                let usage = await sampler.sample()
                guard let self else { return }
                if let usage { self.record(usage) }
                try? await Task.sleep(for: .seconds(Self.interval))
            }
        }
    }

    private func record(_ usage: ProcessSampler.Usage) {
        // A much longer time than usual means the Mac was asleep in between.
        guard !isPaused, usage.seconds < 3 * Self.interval else { return }

        let now = Date.now
        let length = Double(Self.sampleResolution)
        let slot = Date(timeIntervalSinceReferenceDate: floor(now.timeIntervalSinceReferenceDate / length) * length)
        if slot != self.slot {
            save()
            startEntry(at: slot)
        }

        tally.add(usage.tally)
        if now.timeIntervalSince(lastSave) >= Self.saveInterval {
            save()
        }
    }

    private func startEntry(at slot: Date?) {
        self.slot = slot
        current = nil
        tally = ProgramTally()
    }

    /// Saves the entry being recorded, e.g. before the Mac sleeps or the app quits.
    func save() {
        guard let slot, tally.measuredSeconds > 0 else { return }
        if let current {
            current.update(with: tally)
        } else {
            let sample = ProgramSample(timestamp: slot, resolution: Self.sampleResolution, tally: tally)
            context.insert(sample)
            current = sample
        }
        try? context.save()
        lastSave = .now
    }

    // MARK: - Maintenance

    /// Deletes entries from before `cutoff` and condenses old ones.
    func performMaintenance(deletingBefore cutoff: Date?, now: Date) {
        if let cutoff {
            try? context.delete(model: ProgramSample.self, where: #Predicate { $0.timestamp < cutoff })
        }
        for tier in Self.compactionTiers {
            compact(olderThan: tier.age, into: tier.resolution, now: now)
        }
        try? context.save()
    }

    func clear() {
        startEntry(at: nil)
        try? context.delete(model: ProgramSample.self)
        try? context.save()
    }

    private func compact(olderThan age: TimeInterval, into targetResolution: Int, now: Date) {
        let length = Double(targetResolution)
        // Only complete time slots get merged.
        let cutoff = Date(timeIntervalSinceReferenceDate: floor((now.timeIntervalSinceReferenceDate - age) / length) * length)
        let descriptor = FetchDescriptor<ProgramSample>(
            predicate: #Predicate { $0.timestamp < cutoff && $0.resolution < targetResolution }
        )
        guard let samples = try? context.fetch(descriptor), !samples.isEmpty else { return }

        for (slot, group) in Dictionary(grouping: samples, by: { floor($0.timestamp.timeIntervalSinceReferenceDate / length) }) {
            var tally = ProgramTally()
            group.forEach { tally.add($0.tally) }
            context.insert(ProgramSample(
                timestamp: Date(timeIntervalSinceReferenceDate: slot * length),
                resolution: targetResolution,
                tally: tally
            ))
            group.forEach(context.delete)
        }
    }
}
