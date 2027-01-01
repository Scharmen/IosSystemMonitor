//
//  LoginItemRow.swift
//  SystemInfo
//

import ServiceManagement
import SwiftUI

/// The "Start at Login" switch, with a short guide that explains it and helps when macOS refuses.
struct LoginItemRow: View {
    @State private var isEnabled = SMAppService.mainApp.status == .enabled
    /// Kept by the panel, which makes room while the guide is open.
    @Binding var guide: LoginItemGuide?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Start at Login", isOn: Binding(get: { isEnabled }, set: setEnabled))
                Spacer()
                Button {
                    guide = guide == nil ? .overview : nil
                } label: {
                    Image(systemName: "questionmark.circle")
                }
                .buttonStyle(.borderless)
                .help("How Start at Login works")
                .accessibilityLabel("How Start at Login works")
            }
            if let guide {
                LoginItemGuideView(guide: guide) { self.guide = nil }
            }
        }
        .onAppear(perform: refresh)
        // Picks up changes made in System Settings while the panel stayed open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    /// Registers or removes the app as a login item; the switch always shows the real system state.
    private func setEnabled(_ enable: Bool) {
        var failure: Error?
        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            failure = error
        }

        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        if isEnabled == enable {
            guide = nil
        } else if !enable {
            guide = .removeManually(reason: failure?.localizedDescription)
        } else if LoginItemGuide.runsFromDiskImage {
            guide = .moveToApplications
        } else if status == .requiresApproval {
            guide = .allowInSettings
        } else {
            guide = .addManually(reason: failure?.localizedDescription)
        }
    }

    private func refresh() {
        let wasEnabled = isEnabled
        isEnabled = SMAppService.mainApp.status == .enabled
        // Whatever the guide was helping with has been settled in System Settings.
        if isEnabled != wasEnabled { guide = nil }
    }
}

/// What the guide below the "Start at Login" switch explains.
enum LoginItemGuide: Equatable {
    /// Opened with the question mark.
    case overview
    /// The app runs from the DMG, or from the temporary place macOS runs unmoved downloads from.
    case moveToApplications
    /// The login item was switched off in System Settings, so only the user can switch it on again.
    case allowInSettings
    /// macOS refused the request. Seen when the signature of an ad hoc signed build didn't match the
    /// one macOS had stored for the app. System Settings offers another way to add it.
    case addManually(reason: String?)
    case removeManually(reason: String?)

    static var runsFromDiskImage: Bool {
        let url = Bundle.main.bundleURL
        if url.path.contains("/AppTranslocation/") { return true }
        let isReadOnly = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly
        return url.path.hasPrefix("/Volumes/") && isReadOnly == true
    }

    /// Shown in red above the title when macOS refused the request.
    var warning: String? {
        switch self {
        case .addManually, .removeManually: "macOS didn't allow this."
        case .overview, .moveToApplications, .allowInSettings: nil
        }
    }

    var title: String {
        switch self {
        case .overview: "How Start at Login works"
        case .moveToApplications: "Move System & Power Monitor to Applications first"
        case .allowInSettings: "Allow System & Power Monitor in System Settings"
        case .addManually: "Add System & Power Monitor yourself:"
        case .removeManually: "Remove System & Power Monitor yourself:"
        }
    }

    var steps: [String] {
        switch self {
        case .overview:
            [
                "Tick the box, and System & Power Monitor opens by itself each time you log in to your Mac.",
                "Untick it to stop that. Nothing else changes.",
                "You can also manage it in System Settings, under General → Login Items & Extensions.",
            ]
        case .moveToApplications:
            [
                "Quit System & Power Monitor.",
                "Drag System & Power Monitor from the disk image onto the Applications folder.",
                "Open it from Applications and tick Start at Login again.",
            ]
        case .allowInSettings:
            [
                "Click Open Login Items below.",
                "Find System & Power Monitor in the list and switch it on.",
            ]
        case .addManually:
            [
                "Click Open Login Items below.",
                "Under Open at Login, click the + button.",
                "Choose System & Power Monitor in the Applications folder and click Open.",
            ]
        case .removeManually:
            [
                "Click Open Login Items below.",
                "Select System & Power Monitor under Open at Login and click the − button.",
            ]
        }
    }

    var note: String? {
        switch self {
        case .addManually(let reason):
            ["System & Power Monitor then opens at login, even if the box here stays empty.", reason.map { "Message from macOS: \($0)" }]
                .compactMap(\.self).joined(separator: "\n")
        case .removeManually(let reason):
            reason.map { "Message from macOS: \($0)" }
        case .overview, .moveToApplications, .allowInSettings:
            nil
        }
    }

    var offersSettings: Bool { self != .moveToApplications }
}

private struct LoginItemGuideView: View {
    let guide: LoginItemGuide
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let warning = guide.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .fontWeight(.bold)
                    .foregroundStyle(.red)
            }
            Text(guide.title)
                .fontWeight(.semibold)
            ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(guide == .overview ? "•" : "\(index + 1).")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text(step)
                }
            }
            if let note = guide.note {
                // One text per line: selectable text with a line break is drawn taller than it is measured,
                // which cuts off the last line.
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(note.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                }
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            HStack {
                if guide.offersSettings {
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                Spacer()
                Button("Close", action: close)
            }
            .controlSize(.small)
            .padding(.top, 2)
        }
        .font(.caption)
        // Wrap instead of cutting the text off.
        .fixedSize(horizontal: false, vertical: true)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}

#Preview("Guides") {
    VStack {
        ForEach(Array([LoginItemGuide.overview, .moveToApplications, .allowInSettings, .addManually(reason: "The operation couldn’t be completed. Operation not permitted")].enumerated()), id: \.offset) { _, guide in
            LoginItemGuideView(guide: guide) {}
        }
    }
    .padding()
    .frame(width: 320)
}
