//
//  ContentView.swift
//  SystemInfo
//
//  Created by Kevin Krämer on 10/16/26.
//

import SwiftUI

extension Color {
    /// Marks GPU values: a muted turquoise that goes with the blue used for the CPU.
    nonisolated static let gpu = Color(red: 0.31, green: 0.72, blue: 0.79)
}

/// The popover shown when clicking the menu bar item.
struct ContentView: View {
    let monitor: SystemMonitor

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    @AppStorage(MenuBarSettingsKey.showCPU) private var showCPU = true
    @AppStorage(MenuBarSettingsKey.showGPU) private var showGPU = false
    @AppStorage(MenuBarSettingsKey.showMemory) private var showMemory = true
    @AppStorage(MenuBarSettingsKey.memoryStyle) private var memoryStyle = MemoryDisplayStyle.percentage
    @AppStorage(MenuBarSettingsKey.showDisk) private var showDisk = false
    @AppStorage(MenuBarSettingsKey.showPower) private var showPower = true
    @AppStorage(MenuBarSettingsKey.compact) private var compact = false

    @AppStorage(TopProgramsMetric.storageKey) private var topProgramsMetric = TopProgramsMetric.cpu

    @State private var topPrograms = TopPrograms()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("System & Power Monitor")
                    .font(.headline)
                Spacer()
                Text(Self.versionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel("Version \(Self.versionText)")
            }
            .lineLimit(1)

            UsageRow(
                title: "CPU",
                systemImage: "cpu",
                fraction: monitor.cpuUsage,
                detail: monitor.cpuUsage.formatted(.percent.precision(.fractionLength(0)))
            )

            UsageRow(
                title: "GPU",
                systemImage: "square.3.layers.3d",
                fraction: monitor.gpuUsage,
                detail: monitor.gpuUsage?.formatted(.percent.precision(.fractionLength(0))) ?? "Not available"
            )

            UsageRow(
                title: "Memory",
                systemImage: "memorychip",
                fraction: fraction(monitor.memoryUsed, of: monitor.memoryTotal),
                detail: memoryDetail,
                parts: memoryParts
            )

            UsageRow(
                title: "Disk",
                systemImage: "internaldrive",
                fraction: fraction(monitor.diskUsed, of: monitor.diskTotal),
                detail: "\(monitor.diskUsed.formatted(.byteCount(style: .file))) of \(monitor.diskTotal.formatted(.byteCount(style: .file)))"
            )

            UsageRow(
                title: "Power",
                systemImage: "bolt.fill",
                fraction: nil,
                detail: monitor.powerWatts.map(formattedPower) ?? "Not available"
            )

            UsageRow(
                title: "Uptime",
                systemImage: "power",
                fraction: nil,
                detail: monitor.uptime.map(formattedUptime) ?? "Not available"
            )
            .help(monitor.bootTime.map { "Your Mac has been running since \($0.formatted(date: .abbreviated, time: .shortened)), including sleep." } ?? "")

            Divider()

            TopProgramsList(programs: topPrograms.programs(for: topProgramsMetric), metric: $topProgramsMetric)
                // Only measured while the panel is open.
                .task { await topPrograms.run() }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Show in Menu Bar")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Toggle("CPU", isOn: $showCPU)
                Toggle("GPU", isOn: $showGPU)
                    .disabled(monitor.gpuUsage == nil)
                HStack {
                    Toggle("RAM", isOn: $showMemory)
                    Spacer()
                    Picker("RAM Display", selection: $memoryStyle) {
                        ForEach(MemoryDisplayStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!showMemory)
                }
                Toggle("Disk", isOn: $showDisk)
                Toggle("Power", isOn: $showPower)
                    .disabled(monitor.powerWatts == nil)
                Toggle("Compact Menu Bar", isOn: $compact)
                    .padding(.top, 4)
            }

            Divider()

            LoginItemRow()

            Divider()

            HStack {
                Button("Show History…", action: showHistory)
                Button("Settings…", action: showSettings)
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
            }
        }
        .padding()
        .frame(width: 320)
    }

    /// The app's version and build, e.g. "1.0 (20261230.2145)". Without the word "Version", so it fits next to the name.
    /// Builds by scripts/build-release.sh have their date and time as the build number.
    private static let versionText: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }()

    private func showHistory() {
        openWindow(id: HistoryView.windowID)
        AppWindows.bringToFront(HistoryView.windowID)
    }

    private func showSettings() {
        openSettings()
        AppWindows.bringToFront(AppWindows.settingsIdentifier)
    }

    /// Used, installed and free memory, e.g. "12.4 of 24 GB · 11.6 GB free". Limited to one decimal place
    /// and with the unit named only once for the first two, so the line fits the panel on every Mac.
    private var memoryDetail: String {
        func gigabytes(_ bytes: Int64) -> String {
            (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(0...1)))
        }
        let free = max(monitor.memoryTotal - monitor.memoryUsed, 0)
        return "\(gigabytes(monitor.memoryUsed)) of \(gigabytes(monitor.memoryTotal)) GB · \(gigabytes(free)) GB free"
    }

    /// How the used memory is divided between the CPU (apps and system) and the GPU.
    /// The CPU's part has the accent color, like the plain bars around it.
    private var memoryParts: [UsagePart] {
        guard let cpu = monitor.cpuMemoryUsed, let gpu = monitor.gpuMemoryUsed else { return [] }
        return [
            UsagePart(title: "CPU", color: .accentColor, fraction: fraction(cpu, of: monitor.memoryTotal), detail: cpu.formatted(.byteCount(style: .memory))),
            UsagePart(title: "GPU", color: .gpu, fraction: fraction(gpu, of: monitor.memoryTotal), detail: gpu.formatted(.byteCount(style: .memory))),
        ]
    }

    private func fraction(_ value: Int64, of total: Int64) -> Double {
        total > 0 ? min(max(Double(value) / Double(total), 0), 1) : 0
    }
}

/// One colored section of a usage bar, e.g. the GPU's share of the memory.
private struct UsagePart: Identifiable {
    let title: String
    let color: Color
    /// Share of the whole bar, in the range 0...1.
    let fraction: Double
    let detail: String

    var id: String { title }
}

private struct UsageRow: View {
    let title: String
    let systemImage: String
    /// Fill level of the progress bar; pass `nil` for values without a natural maximum.
    let fraction: Double?
    let detail: String
    /// Splits the filled part of the bar into colors, with a legend below. Empty for a plain bar.
    var parts: [UsagePart] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Text(detail)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if !parts.isEmpty {
                SplitBar(parts: parts)
                legend
            } else if let fraction {
                ProgressView(value: fraction)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach(parts) { part in
                HStack(spacing: 4) {
                    Circle()
                        .fill(part.color)
                        .frame(width: 7, height: 7)
                    Text("\(part.title) \(part.detail)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.caption)
    }
}

/// A progress bar whose filled part consists of several colors.
private struct SplitBar: View {
    let parts: [UsagePart]

    /// Keeps very small parts visible.
    private static let minimumPartWidth: CGFloat = 3

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(parts) { part in
                    part.color
                        .frame(width: part.fraction > 0 ? max(geometry.size.width * part.fraction, Self.minimumPartWidth) : 0)
                }
            }
            // Rounds the end of the filled part, like the other bars.
            .clipShape(.capsule)
            .frame(width: geometry.size.width, alignment: .leading)
            .background(.quaternary)
            .clipShape(.capsule)
        }
        .frame(height: 8)
        // The legend below says the same in words.
        .accessibilityHidden(true)
    }
}

/// The programs that currently use the most CPU or GPU.
private struct TopProgramsList: View {
    /// `nil` while the first measurement is running.
    let programs: [ProgramUsage]?
    @Binding var metric: TopProgramsMetric

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Top \(TopPrograms.count) Programs")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Sort Programs By", selection: $metric) {
                    ForEach(TopProgramsMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            // Always as tall as a full list, so the panel doesn't jump.
            ForEach(0..<TopPrograms.count, id: \.self) { index in
                if let programs, index < programs.count {
                    row(programs[index])
                } else {
                    Text(index == 0 ? (programs == nil ? "Measuring…" : "No activity") : " ")
                        .foregroundStyle(.secondary)
                        .frame(height: 16)
                }
            }
        }
        .help(metric == .cpu
            ? "Share of all CPU cores. macOS doesn't reveal the CPU usage of system processes, so they aren't listed."
            : "Share of the GPU's time.")
    }

    private func row(_ program: ProgramUsage) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: program.icon)
                .resizable()
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(program.name)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(program.usage.formatted(.percent.precision(.fractionLength(1))))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(height: 16)
    }
}

#Preview {
    ContentView(monitor: SystemMonitor())
}
