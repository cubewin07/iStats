import Combine
import SwiftUI
import iStatsCore

/// The line above the tabs. Paused and an alert never show together: what is no longer measured cannot go on.
enum PanelStrip: Equatable {
    case paused(String)
    case alert(Alert)
    /// The battery has been helping for a while (`design.md` §8). Not an alert: nothing to hide, and it ends by itself.
    case weakCharger(String)

    struct Alert: Equatable {
        enum Action: Equatable {
            case show(PanelDestination)
            case open(PanelQuickAction)
        }

        let text: String
        let kinds: [AlertKind]
        let action: Action?
        /// False for good news, such as a full battery. Only problems are orange.
        let isProblem: Bool
    }

    /// The drive that the disk alert watches.
    struct Drive: Equatable {
        let name: String
        let path: String
        let usedPercent: Int

        init?(_ sample: DiskSample?, target: String?) {
            guard let volume = sample.flatMap({ AlertMessageBuilder.volume(in: $0, target: target) }), volume.total > 0 else { return nil }
            name = volume.name
            path = volume.mountPoint
            usedPercent = Int((Double(volume.used) / Double(volume.total) * 100).rounded())
        }
    }

    /// Nil when there is nothing to say.
    static func resolve(isPaused: Bool, pausedText: String, alerts: [AlertRecord], destination: PanelDestination, now: Date, isChargerTooWeak: Bool = false, drive: Drive? = nil) -> PanelStrip? {
        if isPaused { return .paused(pausedText) }
        let shown = destination.category.map { category in alerts.filter { $0.kind.category == category } } ?? alerts
        guard let first = shown.first else {
            return isChargerTooWeak && destination == .category(.power) ? .weakCharger("Charger too weak. The battery is helping.") : nil
        }
        let isProblem = !first.kind.severity.isQuiet
        guard destination == .overview else {
            if first.kind == .disk, let drive {
                return .alert(Alert(
                    text: "\(drive.name) is \(drive.usedPercent)% full", kinds: [first.kind], action: .open(.showInFinder(drive.path)), isProblem: isProblem))
            }
            return .alert(Alert(
                text: first.statusText(now: now), kinds: [first.kind],
                action: .open(PanelQuickAction.ribbon(for: first.kind.category)), isProblem: isProblem))
        }
        if shown.count == 1 {
            return .alert(Alert(
                text: first.statusText(now: now), kinds: [first.kind], action: .show(.category(first.kind.category)), isProblem: isProblem))
        }
        return .alert(Alert(
            text: "\(shown.count) alerts: " + shown.map(\.kind.title).joined(separator: ", "), kinds: shown.map(\.kind), action: nil,
            isProblem: isProblem))
    }
}

/// Everything the frame shows apart from the readings in the bottom bar.
struct PanelFrameState: Equatable {
    var name: String
    var moment: PictureStage.Moment
    /// Set when there are no readings to show, with the reason.
    var empty: PanelEmptyState?
    var strip: PanelStrip?
    var isPaused = false
    var hasBattery = true
    var hasFans = true
    var isLowPower = false
    var enabled = Set(MetricCategory.allCases)

    /// In the order of the bottom bar, which is also that of ⌘1 to ⌘9.
    var destinations: [PanelDestination] { BottomBarReading.destinations(enabled: enabled, hasBattery: hasBattery) }
}

/// Watches the readings for the frame. The coordinator announces every change of every category; the frame is told only
/// when something it shows is different, and the bottom bar is told apart from it.
@MainActor
final class PanelFeed: ObservableObject {
    @MainActor
    final class Bar: ObservableObject {
        @Published fileprivate(set) var items: [BottomBarReading] = []
    }

    @Published private(set) var state: PanelFrameState
    let bar = Bar()

    private let destination: PanelDestination
    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private var subscription: AnyCancellable?
    private var isScheduled = false
    private var isSeen = true
    /// How often the state was worked out. Tests watch it.
    private(set) var updateCount = 0

    init(destination: PanelDestination, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.destination = destination
        self.coordinator = coordinator
        self.preferences = preferences
        state = Self.state(destination, coordinator, preferences)
        bar.items = Self.items(state, coordinator, preferences)
        // Several announcements arrive with one set of readings, each before its change. One look afterwards is enough.
        subscription = coordinator.objectWillChange.merge(with: preferences.objectWillChange).sink { [weak self] in
            MainActor.assumeIsolated { self?.schedule() }
        }
    }

    /// While nobody can see the panel it does nothing, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        if seen { update() }
    }

    /// The main reading as text, for ⌘C.
    func readingToCopy() -> String? {
        guard let category = destination.category else { return nil }
        let tile = OverviewTileModel.make(
            category: category, snapshot: coordinator.store.latest(for: category), history: [],
            availability: coordinator.categoryAvailability[category], hasBattery: state.hasBattery, units: Self.units(preferences))
        guard tile.hasData else { return nil }
        let space = tile.unit.isEmpty || tile.unit == "%" || tile.unit.hasPrefix("°") ? "" : " "
        return "\(tile.displayName) \(tile.headline)\(space)\(tile.unit)"
    }

    private func schedule() {
        guard isSeen, !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isScheduled = false
                if self.isSeen { self.update() }
            }
        }
    }

    private func update() {
        updateCount += 1
        let next = Self.state(destination, coordinator, preferences)
        if next != state { state = next }
        let items = Self.items(next, coordinator, preferences)
        if items != bar.items { bar.items = items }
    }

    // MARK: - Working it out

    private static func units(_ preferences: PreferencesStore) -> OverviewUnitPreferences {
        OverviewUnitPreferences(
            temperatureUnit: preferences.temperatureUnit, networkUnit: preferences.networkUnit, byteUnitStandard: preferences.byteUnitStandard)
    }

    private static func state(
        _ destination: PanelDestination, _ coordinator: MetricsCoordinator, _ preferences: PreferencesStore
    ) -> PanelFrameState {
        let hasBattery = coordinator.latestPower?.value.hasBattery ?? true
        let name = destination.category?.identity.displayName(hasBattery: hasBattery) ?? "Overview"
        let isPaused = coordinator.isSamplingPaused
        // Overview has readings as soon as one category has.
        let availability = destination.category.map { coordinator.categoryAvailability[$0] }
            ?? (coordinator.categoryAvailability.isEmpty ? nil : .available)
        let empty = PanelEmptyState.resolve(
            displayName: name, isCategoryEnabled: destination.category.map(preferences.enabledCategories.contains) ?? true,
            availability: availability, isPaused: isPaused)

        let moment: PictureStage.Moment
        if let empty, empty.offersSettings {
            moment = .missing("\(name) is turned off. You can turn it on in Settings.")
        } else if empty != nil, availability != nil {
            moment = .missing("No \(name) reading. macOS is not reporting it right now.")
        } else if isPaused {
            moment = .paused
        } else {
            moment = availability == nil ? .first : .live
        }

        let strip = PanelStrip.resolve(
            isPaused: isPaused, pausedText: pausedText(coordinator), alerts: coordinator.alertLog.visible, destination: destination, now: Date(),
            isChargerTooWeak: coordinator.chargerVerdict.verdict == .tooWeak,
            drive: PanelStrip.Drive(coordinator.latestDisk?.value, target: preferences.alertRule(for: .disk).target))
        return PanelFrameState(
            name: name, moment: moment, empty: empty, strip: strip, isPaused: isPaused, hasBattery: hasBattery,
            hasFans: coordinator.latestFan.map { !$0.value.fans.isEmpty } ?? true, isLowPower: coordinator.isLowPowerModeActive,
            enabled: preferences.enabledCategories)
    }

    /// The time of the last reading: from then on nothing was measured.
    private static func pausedText(_ coordinator: MetricsCoordinator) -> String {
        if coordinator.isAutoPausedByLowPowerMode { return PanelPauseCopy.message(isAutoPausedByLowPowerMode: true) }
        guard let last = MetricCategory.allCases.compactMap({ coordinator.store.latest(for: $0)?.timestamp }).max() else { return "Paused" }
        return "Paused at \(last.formatted(date: .omitted, time: .shortened))"
    }

    private static func items(
        _ state: PanelFrameState, _ coordinator: MetricsCoordinator, _ preferences: PreferencesStore
    ) -> [BottomBarReading] {
        let units = units(preferences)
        let problems = coordinator.alertLog.visible.filter { !$0.kind.severity.isQuiet }
        return state.destinations.map { destination in
            guard let category = destination.category else {
                return BottomBarReading(destination: .overview, name: "Overview", text: "All")
            }
            return BottomBarReading(
                destination: destination, name: category.identity.displayName(hasBattery: state.hasBattery),
                text: BottomBarReading.text(
                    for: category, reading: coordinator.store.latest(for: category),
                    availability: coordinator.categoryAvailability[category], hasBattery: state.hasBattery, units: units),
                alertCount: problems.filter { $0.kind.category == category }.count)
        }
    }
}
