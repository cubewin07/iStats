import SwiftUI
import iStatsCore

/// Builds popover content for a destination or a menu bar item.
@MainActor
public enum PanelFactory {
    public static func makePanelView(
        destination: PanelDestination,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) -> some View {
        PopoverRootView(destination: destination, coordinator: coordinator, preferences: preferences)
    }

    public static func makePanelView(
        config: MenuBarItemConfig,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) -> some View {
        makePanelView(destination: .category(config.category), coordinator: coordinator, preferences: preferences)
    }
}
