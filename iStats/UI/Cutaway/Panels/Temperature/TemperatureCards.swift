import SwiftUI
import iStatsCore

/// The Temperature picture on real readings, in the place the frame gives it.
struct TemperaturePanelPicture: View {
    let stage: PictureStage
    @StateObject private var feed: TemperatureFeed
    /// The part of the menu bar item that was clicked. Nil follows the hottest part, and so does a part without a reading.
    private let focus: MetricSource?
    @State private var selected: MetricSource?

    init(stage: PictureStage, focus: MetricSource? = nil, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.stage = stage
        // "Hottest" in the menu bar is what the picture follows by itself.
        self.focus = focus == .peak ? nil : focus
        _selected = State(initialValue: self.focus)
        _feed = StateObject(wrappedValue: TemperatureFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        let shown = feed.shown
        TemperaturePicture(
            reading: shown.reading, mac: shown.mac, macName: shown.macName, fanCount: shown.fanCount, unit: shown.unit, stage: stage, selected: $selected)
            // The open panel stays when another item of the same category is clicked.
            .onChange(of: focus) { selected = $0 }
            .background(WindowSight { feed.setSeen($0) })
    }
}

/// The cards of the Temperature panel on its own two tabs, Now and Sensors. History is the same in every panel.
struct TemperatureCards: View {
    static let destination = PanelDestination.category(.thermal)

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        Group {
            if tab == .detail {
                TemperatureSensors(coordinator: coordinator, preferences: preferences)
            } else {
                TemperatureNow(coordinator: coordinator, preferences: preferences)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
    }
}

/// Heat above the apps that were busy, on one time axis, as on the board `A-Temperature`.
struct TemperatureNow: View {
    private let coordinator: MetricsCoordinator
    @StateObject private var feed: WarmUpFeed
    /// Kept, not watched: only AppKit numbers and the chart's own line follow it.
    @State private var scrub = ChartScrub()
    @Environment(\.openApp) private var openApp

    static let title = "What warmed it up"

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        _feed = StateObject(wrappedValue: WarmUpFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        let shown = feed.shown, unit = shown.unit, colors = Cutaway.colors(for: TemperatureCards.destination)
        PanelCard(destination: TemperatureCards.destination, title: Self.title, term: .thermalState, note: Self.words(shown.pressure)) {
            Text(shown.warmUp?.sentence ?? "This Mac does not report how hot its parts are.")
                .cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
                .fixedSize(horizontal: false, vertical: true)
            if let warmUp = shown.warmUp {
                Lanes(
                    destination: TemperatureCards.destination, part: warmUp.part, minutes: warmUp.minutes, celsius: warmUp.celsius, lanes: warmUp.lanes,
                    riseMinute: warmUp.riseMinute, formatHeat: { TemperatureReading.degrees($0, unit) },
                    formatActivity: { AppText.value($0, of: warmUp.activity) }, select: { openApp($0) }, scrub: scrub)
                    .padding(.top, -2)
            }
        }
        .background(WindowSight { feed.setSeen($0) })
        .onAppear {
            coordinator.startProcessDemand()
            AppIconCache.shared.startDemand()
        }
        .onDisappear {
            AppIconCache.shared.stopDemand()
            coordinator.stopProcessDemand()
        }
    }

    static func words(_ pressure: ThermalPressure?) -> String {
        "Thermal pressure: " + (pressure?.displayName.lowercased() ?? "not reported")
    }
}

/// Every sensor by part (`part2.js`, Sensors).
struct TemperatureSensors: View {
    @StateObject private var feed: SensorFeed
    @State private var query = ""
    @FocusState private var isSearching: Bool

    private static let destination = TemperatureCards.destination

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        _feed = StateObject(wrappedValue: SensorFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        // Only what is on screen is built: a MacBook Pro has more than 30 sensors, and all of them change every second.
        LazyVStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                if reading.sensorCount > SensorGroups.searchable {
                    PanelSearchField(destination: Self.destination, prompt: "Find a sensor", query: $query, isSearching: $isSearching)
                        .padding(.top, 2)
                }
                let groups = reading.sensorCount > SensorGroups.searchable ? reading.matching(query) : reading.groups
                ForEach(groups) { SensorCard(group: $0).equatable() }
                if groups.isEmpty { message("No sensor has that name.") }
            } else {
                message("This Mac does not report any sensors.")
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    private func message(_ text: String) -> some View {
        PanelCard(destination: Self.destination, title: "Sensors") {
            Text(text).cutaway(Cutaway.Typography.body).foregroundStyle(Cutaway.colors(for: Self.destination).secondTextOnCard)
        }
    }
}

private struct SensorCard: View, Equatable {
    let group: SensorGroups.Group

    nonisolated static func == (a: Self, b: Self) -> Bool { a.group == b.group }

    var body: some View {
        PanelCard(destination: TemperatureCards.destination, title: group.title, note: TemperatureReading.count(group.sensors.count)) {
            LazyVStack(spacing: 0) {
                ForEach(group.sensors) { SensorRow(sensor: $0).equatable() }
            }
        }
    }
}

/// Drawn again only when its own number changes.
private struct SensorRow: View, Equatable {
    let sensor: SensorGroups.Sensor

    nonisolated static func == (a: Self, b: Self) -> Bool { a.sensor == b.sensor }

    var body: some View {
        ReadingRow(destination: TemperatureCards.destination, name: sensor.name, value: sensor.text)
            .help("\(sensor.name), \(sensor.exact)")
            .accessibilityElement(children: .combine)
    }
}
