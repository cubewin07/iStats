import SwiftUI
import iStatsCore

/// Per-category Settings page: monitoring header, widget gallery,
/// history range, network interface,
/// and sustained alert rule editor.
public struct CategorySettingsView: View {
    public let category: MetricCategory
    @ObservedObject public var store: PreferencesStore
    @ObservedObject public var coordinator: MetricsCoordinator
    public let hasBattery: Bool

    public init(
        category: MetricCategory,
        store: PreferencesStore = .shared,
        coordinator: MetricsCoordinator = .shared,
        hasBattery: Bool = true
    ) {
        self.category = category
        self.store = store
        self.coordinator = coordinator
        self.hasBattery = hasBattery
    }

    private var identity: CategoryIdentity {
        category.identity
    }

    private var name: String {
        identity.displayName(hasBattery: hasBattery)
    }

    private var categoryWidgets: [MenuBarItemConfig] {
        store.items(for: category)
    }

    private var isFanless: Bool {
        category == .fan && (coordinator.latestFan?.value.isFanless == true || (coordinator.latestFan != nil && (coordinator.latestFan?.value.fans.isEmpty ?? false)))
    }

    private var statusText: String {
        guard store.isCategoryEnabled(category) else { return "Off" }
        switch coordinator.categoryAvailability[category] {
        case .some(.available): return "Available"
        case .some(.unavailable(let reason)): return "Unavailable: \(reason)"
        case .none: return "Waiting for the first reading"
        }
    }

    private var alertKinds: [AlertKind] {
        switch category {
        case .cpu: return [.cpu]
        case .memory: return [.memory]
        case .thermal: return [.temperature]
        case .disk: return [.disk]
        case .power: return hasBattery ? [.batteryLow, .batteryFull] : []
        case .gpu, .fan, .network: return []
        }
    }

    public var body: some View {
        Form {
            headerSection
            widgetGallerySection
            popoverOptionsSection
            if category == .network {
                networkInterfaceSection
            }
            if !alertKinds.isEmpty {
                alertsSection
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Header & Monitoring

    private var headerSection: some View {
        SwiftUI.Section {
            HStack(spacing: Instrument.Space.m) {
                Image(systemName: identity.symbol(hasBattery: hasBattery))
                    .font(.title2)
                    .foregroundStyle(CategoryPalette.color(for: category))
                    .frame(width: 32)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.title3.weight(.semibold))
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("Monitor \(name)", isOn: Binding(
                    get: { store.isCategoryEnabled(category) },
                    set: { store.setCategory(category, isEnabled: $0) }
                ))
                .labelsHidden()
                .accessibilityLabel("Monitor \(name)")
            }
            .padding(.vertical, 2)
        } footer: {
            if category == .fan {
                Text("macOS manages fan speed automatically.")
            }
        }
    }

    // MARK: - Widget Gallery

    private var widgetGallerySection: some View {
        SwiftUI.Section {
            if category == .fan && isFanless {
                Label("This Mac has no fans.", systemImage: "fan.slash")
                    .foregroundStyle(.secondary)
            } else {
                if store.isCategoryEnabled(category) && categoryWidgets.isEmpty {
                    HStack(spacing: Instrument.Space.s) {
                        Image(systemName: "square.grid.2x2")
                            .foregroundStyle(CategoryPalette.color(for: category))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Not in the menu bar")
                                .font(.callout.weight(.medium))
                            Text("\(name) still shows in Overview. Click a widget to add it.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                } else if !store.isCategoryEnabled(category) {
                    Text("\(name) is off. Turn it on to see it in the menu bar and Overview.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                WidgetCatalogView(
                    store: store,
                    category: category,
                    hasBattery: hasBattery,
                    coordinator: coordinator,
                    showAppearanceControl: false
                )
                .padding(.vertical, Instrument.Space.xs)
            }
        } header: {
            Text("Menu Bar Widgets")
        }
    }

    // MARK: - Popover Options

    private var popoverOptionsSection: some View {
        let historyRangeBinding = Binding<HistoryTimeRange>(
            get: { store.historyRange(for: category) },
            set: { store.setHistoryRange($0, for: category) }
        )

        return SwiftUI.Section {
            Picker("History shows the last", selection: historyRangeBinding) {
                ForEach(HistoryTimeRange.allCases) { range in
                    Text(Self.rangeLabel(range)).tag(range)
                }
            }
            .accessibilityLabel("History range for \(name)")
        } header: {
            Text("Panel")
        }
    }

    private static func rangeLabel(_ range: HistoryTimeRange) -> String {
        switch range {
        case .oneMinute: return "Minute"
        case .fiveMinutes: return "5 minutes"
        case .fifteenMinutes: return "15 minutes"
        case .oneHour: return "Hour"
        case .oneDay: return "24 hours"
        }
    }

    // MARK: - Network Interface Extra

    private var networkInterfaceSection: some View {
        let interfaces = (coordinator.latestNetwork?.value.interfaces ?? [])
            .sorted { $0.interfaceName < $1.interfaceName }
        let saved = store.networkInterfaceSelection

        return SwiftUI.Section {
            Picker("Active interface", selection: $store.networkInterfaceSelection) {
                Text("Automatic").tag(String?.none)
                ForEach(interfaces, id: \.interfaceName) { iface in
                    Text("\(iface.interfaceName) (\(iface.type.displayName))").tag(Optional(iface.interfaceName))
                }
                if let saved, !interfaces.contains(where: { $0.interfaceName == saved }) {
                    Text("\(saved) (Unavailable)").tag(Optional(saved))
                }
            }
            .accessibilityLabel("Active network interface")
        } header: {
            Text("Network Interface")
        } footer: {
            Text("Select a specific interface to track in the Network panel, or keep Automatic to follow macOS routing.")
        }
    }

    // MARK: - Alerts

    private var alertsSection: some View {
        SwiftUI.Section {
            if !store.notificationsEnabled {
                HStack(spacing: Instrument.Space.s) {
                    Image(systemName: "bell.slash")
                        .foregroundStyle(.secondary)
                    Text("Alerts are turned off.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Turn On") {
                        store.notificationsEnabled = true
                        NotificationManager.shared.requestAuthorizationIfNeeded()
                    }
                    .controlSize(.small)
                }
            }

            ForEach(alertKinds) { kind in
                AlertRuleEditorRow(
                    kind: kind,
                    store: store,
                    coordinator: coordinator,
                    hasBattery: hasBattery,
                    showTargetPicker: true
                )
            }
        } header: {
            Text("Alerts")
        } footer: {
            Text("An alert appears only after the value stays past the limit for the time you choose.")
        }
    }
}
