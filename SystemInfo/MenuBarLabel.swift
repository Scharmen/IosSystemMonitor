//
//  MenuBarLabel.swift
//  SystemInfo
//

import SwiftUI

/// The content shown directly in the menu bar, based on the user's selection.
struct MenuBarLabel: View {
    let monitor: SystemMonitor

    @AppStorage(MenuBarSettingsKey.showCPU) private var showCPU = true
    @AppStorage(MenuBarSettingsKey.showGPU) private var showGPU = false
    @AppStorage(MenuBarSettingsKey.showMemory) private var showMemory = true
    @AppStorage(MenuBarSettingsKey.memoryStyle) private var memoryStyle = MemoryDisplayStyle.percentage
    @AppStorage(MenuBarSettingsKey.showDisk) private var showDisk = false
    @AppStorage(MenuBarSettingsKey.showNetwork) private var showNetwork = false
    @AppStorage(MenuBarSettingsKey.showPower) private var showPower = true
    @AppStorage(MenuBarSettingsKey.compact) private var compact = false

    /// The last rendered menu bar image. It is rendered in `task(id:)` rather than in `body`:
    /// `body` runs while AppKit lays out the status item, and rendering there starts a nested
    /// layout pass ("It's not legal to call -layoutSubtreeIfNeeded on a view which is already
    /// being laid out").
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
            } else {
                Image(systemName: "gauge.with.dots.needle.33percent")
            }
        }
        .accessibilityLabel(segments.isEmpty ? "System & Power Monitor" : segments.map(\.text).joined(separator: ", "))
        .task(id: RenderKey(segments: segments, compact: compact)) {
            image = renderedImage
        }
    }

    private struct RenderKey: Hashable {
        let segments: [MenuBarSegment]
        let compact: Bool
    }

    private var segments: [MenuBarSegment] {
        var segments: [MenuBarSegment] = []
        if showCPU {
            segments.append(MenuBarSegment(symbol: "cpu", label: "CPU", text: monitor.cpuUsage.formatted(.percent.precision(.fractionLength(0)))))
        }
        if showGPU, let gpuUsage = monitor.gpuUsage {
            segments.append(MenuBarSegment(symbol: "square.3.layers.3d", label: "GPU", text: gpuUsage.formatted(.percent.precision(.fractionLength(0)))))
        }
        if showMemory {
            segments.append(MenuBarSegment(symbol: "memorychip", label: "RAM", text: memoryStyle.format(used: monitor.memoryUsed, total: monitor.memoryTotal)))
        }
        if showDisk {
            let fraction = monitor.diskTotal > 0 ? Double(monitor.diskUsed) / Double(monitor.diskTotal) : 0
            segments.append(MenuBarSegment(symbol: "internaldrive", label: "SSD", text: fraction.formatted(.percent.precision(.fractionLength(0)))))
        }
        if showNetwork, let network = monitor.recentNetwork.last {
            segments.append(MenuBarSegment(symbol: "arrow.down", label: "DOWN", text: formattedShortSpeed(network.downloadRate), widestText: "888 MB/s"))
            segments.append(MenuBarSegment(symbol: "arrow.up", label: "UP", text: formattedShortSpeed(network.uploadRate), widestText: "888 MB/s"))
        }
        if showPower, let watts = monitor.powerWatts {
            segments.append(MenuBarSegment(symbol: "bolt.fill", label: "PWR", text: formattedPower(watts)))
        }
        return segments
    }

    /// The menu bar only reliably shows a single image or text, so all segments are
    /// rendered into one template image (which macOS tints for light/dark menu bars).
    private var renderedImage: NSImage {
        let renderer = ImageRenderer(content: MenuBarSegmentsView(segments: segments, compact: compact))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = true
        return image
    }
}

private struct MenuBarSegment: Hashable {
    let symbol: String
    /// Short caption used instead of the symbol in compact mode.
    let label: String
    let text: String
    /// Keeps room for this text, so that quickly changing values don't push the other menu bar items around.
    var widestText = ""
}

private struct MenuBarSegmentsView: View {
    let segments: [MenuBarSegment]
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? 5 : 8) {
            if segments.isEmpty {
                // Keep something visible so the panel can still be opened.
                Image(systemName: "gauge.with.dots.needle.33percent")
            } else {
                ForEach(segments, id: \.self) { segment in
                    if compact {
                        // Tiny caption above the value, so each item is only as wide as its value.
                        VStack(spacing: -1) {
                            Text(segment.label)
                                .font(.system(size: 7, weight: .semibold))
                                .opacity(0.7)
                            value(segment)
                                .font(.system(size: 11, weight: .medium))
                        }
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: segment.symbol)
                            value(segment)
                        }
                    }
                }
            }
        }
        .font(compact ? nil : Font(NSFont.menuBarFont(ofSize: 0)))
        .foregroundStyle(.black)
    }

    private func value(_ segment: MenuBarSegment) -> some View {
        ZStack(alignment: compact ? .center : .leading) {
            if !segment.widestText.isEmpty {
                Text(segment.widestText).hidden()
            }
            Text(segment.text)
        }
        .monospacedDigit()
    }
}

/// Formats a wattage like "10.5 W".
nonisolated func formattedPower(_ watts: Double) -> String {
    Measurement(value: watts, unit: UnitPower.watts)
        .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
}
