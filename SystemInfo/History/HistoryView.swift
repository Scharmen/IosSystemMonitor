//
//  HistoryView.swift
//  SystemInfo
//

import SwiftUI
import SwiftData

/// The history window: a sidebar with pages, and a toolbar that sets the time span for all of them.
struct HistoryView: View {
    static let windowID = "history"

    enum Page: String, CaseIterable, Identifiable {
        case overview, programs, network, energy, sleep, uptime

        var id: Self { self }

        var title: String {
            switch self {
            case .overview: "Overview"
            case .programs: "Programs"
            case .network: "Network"
            case .energy: "Energy"
            case .sleep: "Sleep"
            case .uptime: "Uptime"
            }
        }

        var systemImage: String {
            switch self {
            case .overview: "chart.xyaxis.line"
            case .programs: "square.stack.3d.up"
            case .network: "network"
            case .energy: "powerplug"
            case .sleep: "moon.zzz"
            case .uptime: "power"
            }
        }

        var color: Color {
            switch self {
            case .overview: .blue
            case .programs: .gpu
            case .network: .green
            case .energy: .orange
            case .sleep: .indigo
            case .uptime: .teal
            }
        }
    }

    @Environment(HistoryRecorder.self) private var recorder
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsKey.hideGaps) private var hideGaps = false
    @State private var store: HistoryStore
    @State private var page: Page? = .overview

    init(container: ModelContainer, programContainer: ModelContainer, uptimeContainer: ModelContainer) {
        let store = HistoryStore(container: container, programContainer: programContainer, uptimeContainer: uptimeContainer)
        #if DEBUG
        if let range = DemoData.initialRange {
            store.range = range
        }
        _page = State(initialValue: DemoData.initialPage ?? .overview)
        #endif
        _store = State(initialValue: store)
    }

    var body: some View {
        @Bindable var store = store

        NavigationSplitView {
            List(Page.allCases, selection: $page) { page in
                Label {
                    Text(page.title)
                } icon: {
                    // A colored tile like in System Settings, so the pages are easy to tell apart.
                    Image(systemName: page.systemImage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(page.color.gradient, in: .rect(cornerRadius: 5))
                }
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 220)
        } detail: {
            switch page ?? .overview {
            case .overview: OverviewPage(store: store, hideGaps: hideGaps)
            case .programs: ProgramsPage(store: store)
            case .network: NetworkPage(store: store, hideGaps: hideGaps)
            case .energy: EnergyPage(store: store)
            case .sleep: SleepPage(store: store)
            case .uptime: UptimePage(store: store)
            }
        }
        .navigationTitle("History")
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Earlier", systemImage: "chevron.left") {
                    store.page(-1)
                }
                .disabled(!store.canPageBack)
                .help("Show the time before this")

                Button("Later", systemImage: "chevron.right") {
                    store.page(1)
                }
                .disabled(!store.canPageForward)
                .help("Show the time after this")
            }

            ToolbarItem(placement: .principal) {
                Picker("Range", selection: $store.range) {
                    ForEach(HistoryRange.allCases) { range in
                        Text(range.title).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .help("How much time to show")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") {
                    store.zoomOut()
                }
                .disabled(!store.isZoomed)
                .help("Go back to the time span shown before zooming in")

                Toggle("Hide Gaps", systemImage: "arrow.right.and.line.vertical.and.arrow.left", isOn: $hideGaps)
                    .help("Squeeze out the time your Mac was asleep or off")

                Button("Settings", systemImage: "gearshape") {
                    openSettings()
                    AppWindows.bringToFront(AppWindows.settingsIdentifier)
                }
                .help("Electricity price and history storage")
            }
        }
        .frame(minWidth: 860, minHeight: 600)
        .task {
            store.reload()
            #if DEBUG
            DemoData.saveSnapshotIfRequested()
            #endif
        }
        // The recorder bumps its revision whenever the database changes, so the window follows new samples.
        .onChange(of: recorder.revision) {
            store.reload()
        }
    }

    /// The visible time span, shown under the window title.
    private var subtitle: String {
        guard store.hasLoaded else { return "" }
        let domain = store.snapshot.domain
        let span = (domain.lowerBound..<domain.upperBound).formatted(date: .abbreviated, time: .shortened)
        return store.customRange == nil ? "\(span) · Live" : span
    }
}
