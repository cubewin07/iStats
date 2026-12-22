import SwiftUI
import iStatsCore

/// Which Settings page is selected, persisted to `PreferencesStore.lastSettingsSection`.
/// Owned by `PreferencesWindowController` so deep links can switch pages while the window is open.
@MainActor
public final class SettingsNavigationModel: ObservableObject {
    @Published public private(set) var selection: SettingsSection
    private let store: PreferencesStore

    /// Restores the saved page; a missing or stale key opens General.
    public init(store: PreferencesStore) {
        self.store = store
        self.selection = SettingsSection.resolved(storageKey: store.lastSettingsSection)
    }

    public func select(_ section: SettingsSection) {
        selection = section
        store.lastSettingsSection = section.storageKey
    }

    /// Selects the page for a storage key; unknown keys open General.
    public func select(storageKey: String?) {
        select(SettingsSection.resolved(storageKey: storageKey))
    }
}

/// The three Settings tabs. A `SettingsSection` deep link lands on one of them.
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case menuBar, alerts, general

    public var id: String { rawValue }

    public init(section: SettingsSection) {
        switch section {
        case .general, .about: self = .general
        case .menuBar, .appearance, .category: self = .menuBar
        case .notifications: self = .alerts
        }
    }

    var section: SettingsSection {
        switch self {
        case .general: return .general
        case .menuBar: return .menuBar
        case .alerts: return .notifications
        }
    }

    var title: String {
        switch self {
        case .general: return "General"
        case .menuBar: return "Menu Bar"
        case .alerts: return "Alerts"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .menuBar: return "menubar.rectangle"
        case .alerts: return "bell"
        }
    }
}

/// The Settings window content: a tab bar over one native grouped `Form` page.
public struct SettingsView: View {
    public static let windowSize = CGSize(width: 620, height: 620)

    @ObservedObject public var store: PreferencesStore
    @ObservedObject public var coordinator: MetricsCoordinator
    @ObservedObject public var navigation: SettingsNavigationModel

    public init(
        store: PreferencesStore,
        coordinator: MetricsCoordinator,
        navigation: SettingsNavigationModel
    ) {
        self.store = store
        self.coordinator = coordinator
        self.navigation = navigation
    }

    public var body: some View {
        let tab = SettingsTab(section: navigation.selection)
        VStack(spacing: 0) {
            HStack(spacing: Instrument.Space.xs) {
                ForEach(SettingsTab.allCases) { item in
                    Button {
                        navigation.select(item.section)
                    } label: {
                        VStack(spacing: Instrument.Space.xxs) {
                            Image(systemName: item.symbolName)
                                .font(.system(size: 18))
                                .frame(height: 22)
                            Text(item.title)
                                .font(.caption)
                        }
                        .foregroundStyle(item == tab ? Color.accentColor : Color.secondary)
                        .frame(width: 76, height: 48)
                        .background(
                            RoundedRectangle(cornerRadius: Instrument.Radius.control)
                                .fill(Color.primary.opacity(item == tab ? 0.07 : 0))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item == tab ? .isSelected : [])
                }
            }
            .padding(.vertical, Instrument.Space.s)

            Divider()

            page(for: tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
    }

    @ViewBuilder
    private func page(for tab: SettingsTab) -> some View {
        switch tab {
        case .general:
            GeneralPage(store: store, coordinator: coordinator)
        case .menuBar:
            MenuBarPage(store: store, coordinator: coordinator, focus: focusedCategory)
                .id(focusedCategory)
        case .alerts:
            AlertsPage(store: store, coordinator: coordinator)
        }
    }

    private var focusedCategory: MetricCategory? {
        if case .category(let category) = navigation.selection { return category }
        return nil
    }
}
