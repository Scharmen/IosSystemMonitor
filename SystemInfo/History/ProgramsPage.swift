//
//  ProgramsPage.swift
//  SystemInfo
//

import SwiftUI

/// The programs that used the most CPU and GPU in the visible time span.
struct ProgramsPage: View {
    let store: HistoryStore

    var body: some View {
        let snapshot = store.snapshot

        if !store.hasLoaded {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let programs = snapshot.programs {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .top, spacing: 16) {
                        list("CPU", systemImage: "cpu", tint: .blue, programs: programs.cpu)
                        list("GPU", systemImage: "square.3.layers.3d", tint: .gpu, programs: programs.gpu)
                    }
                    notes(snapshot, recordedSeconds: programs.recordedSeconds)
                }
                .padding(20)
            }
        } else {
            ContentUnavailableView(
                "No Programs Recorded Here",
                systemImage: "square.stack.3d.up",
                description: Text("System & Power Monitor records which programs use the most CPU and GPU since this feature was added. The first values appear after about a minute.")
            )
        }
    }

    private func list(_ title: String, systemImage: String, tint: Color, programs: [ProgramShare]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label {
                Text("Top \(TopPrograms.count) by \(title)")
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
            }
            .font(.headline)

            if programs.isEmpty {
                Text("No activity")
                    .foregroundStyle(.secondary)
            }
            ForEach(programs) { program in
                row(program, highest: programs[0].share, tint: tint)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    /// The bar is relative to the top program, because averages over a long time are often only a few percent.
    private func row(_ program: ProgramShare, highest: Double, tint: Color) -> some View {
        let appearance = ProgramAppearance.of(program.id)

        return HStack(spacing: 10) {
            Image(nsImage: appearance.icon)
                .resizable()
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(appearance.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(program.share < 0.001 ? "< 0.1%" : program.share.formatted(.percent.precision(.fractionLength(1))))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                ProgressView(value: program.share / highest)
                    .tint(tint)
                    .accessibilityHidden(true)
            }
        }
        .help(program.id)
    }

    private func notes(_ snapshot: HistorySnapshot, recordedSeconds: TimeInterval) -> some View {
        let span = snapshot.domain.upperBound.timeIntervalSince(snapshot.domain.lowerBound)

        return VStack(alignment: .leading, spacing: 6) {
            if recordedSeconds < span * 0.95 {
                Text("Programs were recorded for \(formattedSpan(recordedSeconds)) out of the \(formattedSpan(span)) shown. The values are averages over the recorded time.")
            } else {
                Text("The values are averages over the time span shown.")
            }
            Text("100% means all CPU cores together, or the whole GPU. macOS doesn't reveal the CPU usage of system processes, so they aren't listed under CPU.")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
