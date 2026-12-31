//
//  UptimeRecorder.swift
//  SystemInfo
//

import Foundation
import SwiftData

/// One run of the Mac, from starting up to shutting down.
///
/// Lives in its own database file, so the history of the other values doesn't depend on it.
@Model
nonisolated final class UptimeSession {
    /// When the Mac started.
    var start: Date
    /// The last time System & Power Monitor noticed the Mac running. Once the Mac was restarted, this is the end of the run.
    var lastSeen: Date

    init(start: Date, lastSeen: Date) {
        self.start = start
        self.lastSeen = lastSeen
    }
}

/// Records when the Mac was started and how long it ran. Owned by `HistoryRecorder`, which decides
/// when to update the entry and when to tidy up.
@MainActor
final class UptimeRecorder {
    let container: ModelContainer
    /// The entry for the run that is still going on.
    private var current: UptimeSession?

    private var context: ModelContext { container.mainContext }

    init() {
        // A file of its own next to the main database: adding this can't affect the existing history.
        let configuration = ModelConfiguration("Uptime", schema: Schema([UptimeSession.self]))
        let inMemory = ModelConfiguration("Uptime", schema: Schema([UptimeSession.self]), isStoredInMemoryOnly: true)
        do {
            #if DEBUG
            container = try ModelContainer(for: UptimeSession.self, configurations: DemoData.isEnabled ? inMemory : configuration)
            if DemoData.isEnabled { try? DemoData.addUptime(to: container.mainContext) }
            #else
            container = try ModelContainer(for: UptimeSession.self, configurations: configuration)
            #endif
        } catch {
            container = try! ModelContainer(for: UptimeSession.self, configurations: inMemory)
        }
        update()
    }

    /// Notes that the Mac is still running.
    func update() {
        guard let bootTime = SystemMonitor.readBootTime() else { return }
        let now = Date.now
        if current == nil {
            current = storedSession(startedAt: bootTime)
        }
        if let current {
            // The start time moves when the clock is corrected.
            if abs(current.start.timeIntervalSince(bootTime)) > 60 { current.start = bootTime }
            current.lastSeen = now
        } else {
            let session = UptimeSession(start: bootTime, lastSeen: now)
            context.insert(session)
            current = session
        }
        try? context.save()
    }

    /// The stored entry for the current run, e.g. after System & Power Monitor was quit and opened again.
    /// If the Mac was restarted since the newest entry, it started after that entry's last update.
    private func storedSession(startedAt bootTime: Date) -> UptimeSession? {
        var newest = FetchDescriptor<UptimeSession>(sortBy: [SortDescriptor(\.start, order: .reverse)])
        newest.fetchLimit = 1
        guard let session = (try? context.fetch(newest))?.first, bootTime < session.lastSeen else { return nil }
        return session
    }

    // MARK: - Maintenance

    /// Deletes runs that ended before `cutoff`.
    func performMaintenance(deletingBefore cutoff: Date?) {
        // Brings the current run up to date first, so it's never the one deleted.
        update()
        guard let cutoff else { return }
        try? context.delete(model: UptimeSession.self, where: #Predicate { $0.lastSeen < cutoff })
        try? context.save()
    }

    /// Deletes all past runs and starts over with the current one.
    func clear() {
        current = nil
        try? context.delete(model: UptimeSession.self)
        try? context.save()
        update()
    }
}
