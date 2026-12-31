import Combine
import SwiftUI
import iStatsCore

/// What the Settings window needs to know about this Mac. The coordinator announces every reading; the window is told
/// only when something it shows is different.
@MainActor
final class SettingsFeed: ObservableObject {
    struct State: Equatable {
        var family = MachineFamily.unknown
        var hasBattery = true
        /// Nil if not known.
        var fanCount: Int?
        var watched = Set(MetricCategory.allCases)
        var alerts: [MetricCategory: Int] = [:]
        var isLowPower = false
        /// Why a category has no readings.
        var problems: [MetricCategory: String] = [:]

        var hasFans: Bool { fanCount != 0 }
    }

    @Published private(set) var state: State
    private let watch: PanelWatch
    /// How often the state was worked out. Tests watch it.
    private(set) var updateCount = 0

    init(coordinator: MetricsCoordinator, store: PreferencesStore) {
        state = Self.state(coordinator, store)
        watch = PanelWatch([coordinator.objectWillChange.map { _ in }.eraseToAnyPublisher(), store.changes])
        watch.update = { [weak self] in
            guard let self else { return }
            self.updateCount += 1
            let next = Self.state(coordinator, store)
            if next != self.state { self.state = next }
        }
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private static func state(_ coordinator: MetricsCoordinator, _ store: PreferencesStore) -> State {
        let family = coordinator.machine?.family ?? .unknown
        let problems = coordinator.alertLog.visible.filter { !$0.kind.severity.isQuiet }
        return State(
            family: family, hasBattery: coordinator.latestPower?.value.hasBattery ?? canHaveBattery(family),
            fanCount: coordinator.latestFan?.value.fans.count, watched: store.enabledCategories,
            alerts: Dictionary(grouping: problems, by: \.kind.category).mapValues(\.count), isLowPower: coordinator.isLowPowerModeActive,
            problems: coordinator.categoryAvailability.compactMapValues(\.unavailableReason))
    }

    /// Until the first reading, or when Battery is not watched.
    static func canHaveBattery(_ family: MachineFamily) -> Bool {
        switch family {
        case .macMini, .macStudio, .iMac, .macPro: return false
        case .macBookPro, .macBookAir, .unknown: return true
        }
    }
}

/// The opened Mac in the sidebar, with the sentence above it.
struct SettingsMap: View {
    let state: SettingsFeed.State
    @ObservedObject var navigation: SettingsNavigationModel
    var cache: PictureCache = .shared

    private var selected: MetricCategory? {
        if case .category(let category) = navigation.selection { return category }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pick a part of your Mac").cutaway(Cutaway.Typography.body).foregroundStyle(settingsColors.secondTextOnLight)
                .frame(height: 18)
                .padding(EdgeInsets(top: 16, leading: 22, bottom: 9, trailing: 22))
                .accessibilityHidden(true)
            SettingsMapPicture(
                family: state.family, hasBattery: state.hasBattery, fanCount: state.fanCount, watched: state.watched, alerts: state.alerts,
                selected: selected, cache: cache
            ) { navigation.select(.category($0)) }
                .padding(.top, -SettingsMapPlaces.origin.y)
        }
    }
}
