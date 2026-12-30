import SwiftUI
import UniformTypeIdentifiers
import iStatsCore

/// Menu Bar Settings page: live preview strip, drag-to-reorder active widget list
/// (synced with `⌘`-drag via `MenuBarOrdering.observedOrder` and `PreferencesStore.menuBarItems`),
/// appearance mode selector, and catalog browser to add/remove widgets.
public struct MenuBarSettingsView: View {
    @ObservedObject public var store: PreferencesStore
    @ObservedObject public var coordinator: MetricsCoordinator

    @State private var selectedCatalogCategory: MetricCategory = .cpu
    @State private var draggingItemID: String?

    public init(
        store: PreferencesStore = .shared,
        coordinator: MetricsCoordinator = .shared
    ) {
        self.store = store
        self.coordinator = coordinator
    }

    private var hasBattery: Bool {
        coordinator.latestPower?.value.hasBattery ?? true
    }

    private var widgetOptions: WidgetOptions {
        WidgetOptions(
            temperatureUnit: store.temperatureUnit,
            networkUnit: store.networkUnit,
            byteUnitStandard: store.byteUnitStandard,
            appearance: store.menuBarAppearance
        )
    }

    public var body: some View {
        Form {
            previewSection
            activeWidgetsSection
            addWidgetsSection
        }
        .formStyle(.grouped)
    }

    // MARK: - Live Menu Bar Preview

    private var previewSection: some View {
        SwiftUI.Section {
            menuBarMock
                .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))

            if store.isSamplingPaused {
                HStack {
                    Label("Monitoring is paused", systemImage: "pause.circle.fill")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Resume") {
                        coordinator.resumeSampling()
                    }
                }
            }

            Picker("Color", selection: $store.menuBarAppearance) {
                ForEach(MenuBarAppearance.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Menu bar widget color")
        } footer: {
            Text(store.menuBarAppearance.summary)
        }
    }

    /// The right end of a menu bar with your widgets in it, at their real size.
    private var menuBarMock: some View {
        HStack(spacing: 14) {
            Spacer(minLength: 0)
            if store.isSamplingPaused {
                Image(systemName: "gauge.with.dots.needle.bottom.50percent")
            } else if store.activeMenuBarItems.isEmpty {
                Image(systemName: "square.grid.2x2")
                    .accessibilityLabel("Overview icon")
            } else {
                ForEach(store.activeMenuBarItems) { item in
                    WidgetPreview(
                        config: item,
                        snapshot: previewSnapshot(for: item),
                        options: widgetOptions,
                        scale: 2.0,
                        showBackdrop: false
                    )
                }
            }
            HStack(spacing: 14) {
                Image(systemName: "wifi")
                Image(systemName: "switch.2")
                Text(Date(), format: .dateTime.weekday(.abbreviated).hour().minute())
                    .monospacedDigit()
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .trailing)
        .clipped()
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Instrument.Surface.inset))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Menu bar preview")
    }

    // MARK: - Active Widgets (Drag Reorder + Remove)

    private var activeWidgetsSection: some View {
        SwiftUI.Section {
            if store.menuBarItems.isEmpty {
                Text("No widgets yet. Add one below.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.menuBarItems) { item in
                    activeWidgetRow(item)
                        .onDrag {
                            draggingItemID = item.id
                            return NSItemProvider(object: item.id as NSString)
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: WidgetReorderDropDelegate(
                                targetItemID: item.id,
                                draggingItemID: $draggingItemID,
                                onMove: { fromID, toID in
                                    moveItem(id: fromID, beforeItemWithID: toID)
                                }
                            )
                        )
                }
                .onMove(perform: moveItems)
            }
        } header: {
            Text("Your Widgets")
        } footer: {
            Text("Drag to reorder, here or in the menu bar while holding ⌘. Without widgets, iStats shows one Overview icon.")
        }
    }

    private func activeWidgetRow(_ item: MenuBarItemConfig) -> some View {
        let isCategoryEnabled = store.isCategoryEnabled(item.category)
        let title = item.category.identity.displayName(hasBattery: hasBattery)
        let styleName = item.style.displayName(for: item.category, hasBattery: hasBattery)

        return HStack(spacing: Instrument.Space.m) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)

            WidgetPreview(
                config: item,
                snapshot: previewSnapshot(for: item),
                options: widgetOptions,
                scale: 2.0
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Instrument.Space.s) {
                    Text(title)
                        .font(.body.weight(.medium))
                    Text(styleName)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if let source = item.source, item.category == .thermal {
                        MetricSourceBadge(source: source)
                    }
                }

                if !isCategoryEnabled {
                    Text("Hidden, because \(title) is turned off")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Spacer()

            Button(role: .destructive) {
                removeItem(item)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(title) \(styleName)")
            .help("Remove from the menu bar")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Move Left") { moveItem(id: item.id, offset: -1) }
                .disabled(store.menuBarItems.first?.id == item.id)
            Button("Move Right") { moveItem(id: item.id, offset: 1) }
                .disabled(store.menuBarItems.last?.id == item.id)
            Divider()
            Button("Settings for \(title)…") { openSettings(for: item.category) }
        }
        .accessibilityAction(named: "Move left") { moveItem(id: item.id, offset: -1) }
        .accessibilityAction(named: "Move right") { moveItem(id: item.id, offset: 1) }
    }

    // MARK: - Add Widgets via Catalog

    private var addWidgetsSection: some View {
        SwiftUI.Section {
            Picker("Category", selection: $selectedCatalogCategory) {
                ForEach(MetricCategory.allCases) { cat in
                    Label(
                        cat.identity.displayName(hasBattery: hasBattery),
                        systemImage: cat.identity.symbol(hasBattery: hasBattery)
                    )
                    .tag(cat)
                }
            }
            .accessibilityLabel("Catalog category")

            WidgetCatalogView(
                store: store,
                category: selectedCatalogCategory,
                hasBattery: hasBattery,
                coordinator: coordinator,
                showAppearanceControl: false
            )
            .padding(.vertical, Instrument.Space.xs)
        } header: {
            Text("Add Widgets")
        }
    }

    // MARK: - Actions & Reordering

    private func openSettings(for category: MetricCategory) {
        NotificationCenter.default.post(
            name: SettingsSection.openNotificationName,
            object: nil,
            userInfo: [SettingsSection.deepLinkUserInfoKey: SettingsSection.category(category).storageKey]
        )
    }

    /// Moves items in `store.menuBarItems` and syncs active ordering cleanly.
    public func moveItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        var updated = store.menuBarItems
        updated.move(fromOffsets: source, toOffset: destination)
        applyOrderedItems(updated)
    }

    /// Moves a single item before `targetID`.
    public func moveItem(id sourceID: String, beforeItemWithID targetID: String) {
        guard sourceID != targetID,
              let fromIndex = store.menuBarItems.firstIndex(where: { $0.id == sourceID }),
              let toIndex = store.menuBarItems.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        var updated = store.menuBarItems
        let moved = updated.remove(at: fromIndex)
        updated.insert(moved, at: min(toIndex, updated.count))
        applyOrderedItems(updated)
    }

    /// Moves a single item by `offset` (-1 or +1) in the menu bar order.
    public func moveItem(id: String, offset: Int) {
        guard let idx = store.menuBarItems.firstIndex(where: { $0.id == id }) else { return }
        let target = idx + offset
        guard target >= 0 && target < store.menuBarItems.count else { return }
        var updated = store.menuBarItems
        let moved = updated.remove(at: idx)
        updated.insert(moved, at: target)
        applyOrderedItems(updated)
    }

    private func applyOrderedItems(_ updated: [MenuBarItemConfig]) {
        let activeIds = updated.filter { store.isCategoryEnabled($0.category) }.map(\.id)
        if !store.isSamplingPaused, activeIds.count == store.activeMenuBarItems.count {
            store.menuBarItems = updated
            store.setActiveMenuBarOrder(activeIds)
        } else {
            store.menuBarItems = updated
        }
    }

    /// Removes `item` from the menu bar configuration.
    public func removeItem(_ item: MenuBarItemConfig) {
        store.setItemEnabled(
            category: item.category,
            style: item.style,
            source: item.source,
            isEnabled: false
        )
    }

    /// Adds a catalog widget configuration to the menu bar.
    public func addItem(_ config: MenuBarItemConfig) {
        store.setItemEnabled(
            category: config.category,
            style: config.style,
            source: config.source,
            throughputLayout: config.throughputLayout,
            showLabel: config.showLabel,
            isEnabled: true
        )
    }

    private func previewSnapshot(for config: MenuBarItemConfig) -> WidgetSnapshot {
        let hasLive: Bool
        switch config.category {
        case .cpu: hasLive = coordinator.latestCPU != nil
        case .memory: hasLive = coordinator.latestMemory != nil
        case .gpu: hasLive = coordinator.latestGPU != nil
        case .thermal: hasLive = coordinator.latestThermal != nil
        case .fan: hasLive = coordinator.latestFan != nil
        case .network: hasLive = coordinator.latestNetwork != nil
        case .disk: hasLive = coordinator.latestDisk != nil
        case .power: hasLive = coordinator.latestPower != nil
        }
        if hasLive {
            return MenuBarIconRenderer.snapshot(config: config, coordinator: coordinator)
        }
        if let entry = WidgetCatalog.entry(for: config.category, style: config.style, hasBattery: hasBattery) {
            return entry.sampleSnapshot(hasBattery: hasBattery)
        }
        return WidgetCatalog.defaultEntry(for: config.category, hasBattery: hasBattery).sampleSnapshot(hasBattery: hasBattery)
    }
}

private struct WidgetReorderDropDelegate: DropDelegate {
    let targetItemID: String
    @Binding var draggingItemID: String?
    let onMove: (String, String) -> Void

    func dropEntered(info: DropInfo) {
        guard let draggingItemID, draggingItemID != targetItemID else { return }
        onMove(draggingItemID, targetItemID)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingItemID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
