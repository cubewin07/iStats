import SwiftUI
import iStatsCore

/// The GPU picture in its panel. It follows the readings of the graphics chip and nothing else.
struct GPUPanelPicture: View {
    let stage: PictureStage
    @StateObject private var feed: GPUFeed

    init(stage: PictureStage, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.stage = stage
        _feed = StateObject(wrappedValue: GPUFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        GPUPicture(reading: feed.reading, stage: stage).background(WindowSight { feed.setSeen($0) })
    }
}

/// The cards of the GPU panel on its own two tabs, Now and Details. Apps and History are the same in every panel.
struct GPUCards: View {
    static let destination = PanelDestination.category(.gpu)

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        Group {
            if tab == .detail {
                GPUDetails(coordinator: coordinator)
            } else {
                GPUNow(moment: moment, coordinator: coordinator, preferences: preferences)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
    }
}
