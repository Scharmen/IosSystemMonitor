//
//  ContentView.swift
//  SystemInfo
//
//  Created by Kevin Krämer on 10/16/26.
//

import ServiceManagement
import SwiftUI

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
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("System Info")
                .font(.headline)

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
                detail: "\(monitor.memoryUsed.formatted(.byteCount(style: .memory))) of \(monitor.memoryTotal.formatted(.byteCount(style: .memory))) · \(MemoryDisplayStyle.available.format(used: monitor.memoryUsed, total: monitor.memoryTotal))",
                footnote: memorySplit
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

            VStack(alignment: .leading, spacing: 4) {
                Toggle("Start at Login", isOn: launchAtLoginBinding)
                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }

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

    private func showHistory() {
        openWindow(id: HistoryView.windowID)
        AppWindows.bringToFront(HistoryView.windowID)
    }

    private func showSettings() {
        openSettings()
        AppWindows.bringToFront(AppWindows.settingsIdentifier)
    }

    /// Registers or removes the app as a login item; the toggle always reflects the real system state.
    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { enable in
                do {
                    if enable {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    launchAtLoginError = nil
                } catch {
                    launchAtLoginError = error.localizedDescription
                }
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        )
    }

    /// How the used memory is divided between the CPU (apps and system) and the GPU.
    private var memorySplit: String? {
        guard let cpu = monitor.cpuMemoryUsed, let gpu = monitor.gpuMemoryUsed else { return nil }
        return "CPU \(cpu.formatted(.byteCount(style: .memory))) · GPU \(gpu.formatted(.byteCount(style: .memory)))"
    }

    private func fraction(_ value: Int64, of total: Int64) -> Double {
        total > 0 ? min(max(Double(value) / Double(total), 0), 1) : 0
    }
}

private struct UsageRow: View {
    let title: String
    let systemImage: String
    /// Fill level of the progress bar; pass `nil` for values without a natural maximum.
    let fraction: Double?
    let detail: String
    /// Extra line below the progress bar.
    var footnote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Text(detail)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if let fraction {
                ProgressView(value: fraction)
            }
            if let footnote {
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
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
