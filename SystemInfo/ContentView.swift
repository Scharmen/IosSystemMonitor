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
    @AppStorage(MenuBarSettingsKey.showDisk) private var showDisk = false
    @AppStorage(MenuBarSettingsKey.showNetwork) private var showNetwork = false
    @AppStorage(MenuBarSettingsKey.showPower) private var showPower = true

    @AppStorage(TopProgramsMetric.storageKey) private var topProgramsMetric = TopProgramsMetric.cpu

    @State private var topPrograms = TopPrograms()
    @State private var loginItemGuide: LoginItemGuide?

    private static let panelWidth: CGFloat = 640
    private static let columnSpacing: CGFloat = 12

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

            HStack(alignment: .top, spacing: Self.columnSpacing) {
                VStack(spacing: Self.columnSpacing) {
                    PanelCard(title: "Usage", fillsHeight: false) { usage }
                        // Otherwise the disk section shrinks its text to fit a shorter card.
                        .fixedSize(horizontal: false, vertical: true)
                    PanelCard(title: "Power") { power }
                }

                VStack(spacing: Self.columnSpacing) {
                    PanelCard(title: "Network", fillsHeight: false) { NetworkPanelSection(monitor: monitor) }
                    // The guide takes its place, so that the panel still fits on small screens.
                    if loginItemGuide == nil {
                        PanelCard(title: nil, fillsHeight: false) {
                            TopProgramsList(programs: topPrograms.programs(for: topProgramsMetric), metric: $topProgramsMetric)
                                // Only measured while the panel is open.
                                .task { await topPrograms.run() }
                        }
                    }
                    PanelCard(title: "System") { system }
                }
            }
            // Both columns are as tall as the taller one, and no taller.
            .fixedSize(horizontal: false, vertical: true)

            menuBarChoice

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
        .padding(16)
        .frame(width: Self.panelWidth)
    }

    // MARK: - Cards

    @ViewBuilder
    private var usage: some View {
        UsageRow(
            title: "CPU",
            systemImage: "cpu",
            fraction: monitor.cpuUsage,
            detail: monitor.cpuUsage.formatted(.percent.precision(.fractionLength(0)))
        )
        if !monitor.coreUsage.isEmpty {
            CoreBars(cores: monitor.coreUsage)
        }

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
        if let breakdown = monitor.memoryBreakdown {
            MemoryBreakdownView(breakdown: breakdown)
        }

        DiskUsageRow(monitor: monitor)
    }

    @ViewBuilder
    private var power: some View {
        UsageRow(
            title: "Power",
            systemImage: "bolt.fill",
            fraction: nil,
            detail: monitor.powerWatts.map(formattedPower) ?? "Not available"
        )
        EnergyTodayRow()
    }

    @ViewBuilder
    private var system: some View {
        UsageRow(
            title: "Thermal State",
            systemImage: "thermometer.medium",
            fraction: nil,
            detail: monitor.thermalState.title,
            detailColor: monitor.thermalState.color
        )
        .help("macOS doesn't tell apps the temperature, only whether the Mac has to slow down because of heat.")

        UsageRow(
            title: "Uptime",
            systemImage: "power",
            fraction: nil,
            detail: monitor.uptime.map(formattedUptime) ?? "Not available"
        )
        .help(monitor.bootTime.map { "Your Mac has been running since \($0.formatted(date: .abbreviated, time: .shortened)), including sleep." } ?? "")

        LoginItemRow(guide: $loginItemGuide)
    }

    /// Which values appear in the menu bar. How they look is chosen in the settings.
    private var menuBarChoice: some View {
        HStack(spacing: 6) {
            Text("Show in Menu Bar")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.trailing, 4)
            Toggle("CPU", isOn: $showCPU)
            Toggle("GPU", isOn: $showGPU)
                .disabled(monitor.gpuUsage == nil)
            Toggle("RAM", isOn: $showMemory)
            Toggle("Disk", isOn: $showDisk)
            Toggle("Network", isOn: $showNetwork)
            Toggle("Power", isOn: $showPower)
                .disabled(monitor.powerWatts == nil)
        }
        .toggleStyle(.button)
        .buttonBorderShape(.capsule)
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

/// One area of the panel, set apart from the background.
private struct PanelCard<Content: View>: View {
    let title: String?
    /// Whether the card grows to the height of its column.
    var fillsHeight = true
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }
}

/// What the RAM is used for, in two columns below the memory bar.
private struct MemoryBreakdownView: View {
    let breakdown: MemoryBreakdown

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 3) {
            GridRow {
                entry("Apps", breakdown.apps)
                    .help("Memory used by programs")
                entry("Cached", breakdown.cached)
                    .help("Files kept in otherwise free memory. macOS gives this memory up as soon as a program needs it.")
            }
            GridRow {
                entry("System", breakdown.system)
                    .help("Memory that always has to stay in RAM (wired)")
                if let swap = breakdown.swap {
                    entry("Swap", swap)
                        .help("Memory moved to the disk because the RAM was full")
                }
            }
            GridRow {
                entry("Compressed", breakdown.compressed)
                    .help("Memory of programs that macOS compressed to save space")
            }
        }
        .font(.caption)
    }

    private func entry(_ title: String, _ bytes: Int64) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(bytes.formatted(.byteCount(style: .memory)))
                .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The energy used since midnight, with its cost if a price is set.
private struct EnergyTodayRow: View {
    /// Missing in previews.
    @Environment(HistoryRecorder.self) private var recorder: HistoryRecorder?
    @AppStorage(SettingsKey.pricePerKWh) private var pricePerKWh = 0.0
    @State private var wattHours: Double?

    var body: some View {
        UsageRow(title: "Energy Today", systemImage: "powerplug.fill", fraction: nil, detail: detail)
            .help("Energy recorded since midnight, including sleep. Time when the app wasn't running is missing.")
            // Goes up with every new recorded value.
            .task(id: recorder?.revision) {
                wattHours = recorder?.energyToday()
            }
    }

    private var detail: String {
        guard let wattHours else { return "Not available" }
        guard pricePerKWh > 0 else { return formattedEnergy(wattHours) }
        return "\(formattedEnergy(wattHours)) · \(formattedCost(wattHours: wattHours, pricePerKWh: pricePerKWh))"
    }
}

extension ProcessInfo.ThermalState {
    var title: String {
        switch self {
        case .nominal: "Normal"
        case .fair: "Elevated"
        case .serious: "High"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }

    /// Stands out once the Mac slows down noticeably.
    var color: Color {
        switch self {
        case .serious: .orange
        case .critical: .red
        default: .secondary
        }
    }
}

/// One colored section of a usage bar, e.g. the GPU's share of the memory.
struct UsagePart: Identifiable {
    let title: String
    let color: Color
    /// Share of the whole bar, in the range 0...1.
    let fraction: Double
    let detail: String
    /// `false` for what the empty part of the bar stands for, which is only listed in the legend.
    var isInBar = true

    var id: String { title }
}

struct UsageRow: View {
    let title: String
    let systemImage: String
    /// Fill level of the progress bar; pass `nil` for values without a natural maximum.
    let fraction: Double?
    let detail: String
    /// Splits the filled part of the bar into colors, with a legend below. Empty for a plain bar.
    var parts: [UsagePart] = []
    var detailColor = Color.secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label {
                    Text(title)
                } icon: {
                    // The symbols differ in width; this lines up the titles.
                    Image(systemName: systemImage)
                        .frame(width: 20)
                }
                Spacer()
                Text(detail)
                    .foregroundStyle(detailColor)
                    .monospacedDigit()
            }
            if !parts.isEmpty {
                SplitBar(parts: parts.filter(\.isInBar))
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
