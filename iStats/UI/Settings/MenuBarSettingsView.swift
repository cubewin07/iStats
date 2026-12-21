import SwiftUI
import UniformTypeIdentifiers
import iStatsCore

/// Menu Bar tab: a live preview, then one draggable row per category with its monitoring switch,
/// menu bar style and extras.
public struct MenuBarSettingsView: View {
    @ObservedObject public var store: PreferencesStore
    @ObservedObject public var coordinator: MetricsCoordinator

    @State private var expanded: Set<MetricCategory>
    @State private var dragging: MetricCategory?

    public init(
        store: PreferencesStore = .shared,
        coordinator: MetricsCoordinator = .shared,
        focus: MetricCategory? = nil
    ) {
        self.store = store
        self.coordinator = coordinator
        _expanded = State(initialValue: focus.map { [$0] } ?? [])
    }

    private var hasBattery: Bool {
        coordinator.latestPower?.value.hasBattery ?? true
    }

    private var hasFans: Bool {
        !(coordinator.latestFan?.value.isFanless ?? false)
    }

    private var widgetOptions: WidgetOptions {
        WidgetOptions(
            temperatureUnit: store.temperatureUnit,
            networkUnit: store.networkUnit,
            byteUnitStandard: store.byteUnitStandard,
            appearance: store.menuBarAppearance
        )
    }

    /// Categories in menu bar order, then the ones without a widget.
    var orderedCategories: [MetricCategory] {
        var seen: [MetricCategory] = []
        for item in store.menuBarItems where !seen.contains(item.category) {
            seen.append(item.category)
        }
        let rest = MetricCategory.allCases.filter { !seen.contains($0) }
        return (seen + rest).filter { hasFans || $0 != .fan }
    }

    public var body: some View {
        Form {
            previewSection
            SwiftUI.Section {
                ForEach(orderedCategories) { category in
                    categoryRow(category)
                        .onDrop(
                            of: [UTType.text],
                            delegate: CategoryReorderDropDelegate(target: category, dragging: $dragging) {
                                moveCategory($0, before: $1)
                            }
                        )
                }
            } header: {
                HStack {
                    Text("Widgets")
                    Spacer()
                    Text("Menu bar")
                        .frame(width: 170, alignment: .leading)
                    Text("Monitor")
                }
            } footer: {
                Text("Drag rows to reorder, or hold ⌘ and drag icons in the menu bar. Turning Monitor off also removes the category from Overview.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Preview

    private var previewSection: some View {
        SwiftUI.Section {
            HStack(spacing: Instrument.Space.m) {
                Spacer(minLength: 0)
                if store.isSamplingPaused {
                    Text("Sampling is paused")
                        .foregroundStyle(.secondary)
                    Button("Resume") { coordinator.resumeSampling() }
                        .controlSize(.small)
                } else if store.activeMenuBarItems.isEmpty {
                    Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                    Text("No widgets: the iStats icon opens Overview")
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Instrument.Space.m) {
                            ForEach(store.activeMenuBarItems) { item in
                                preview(item)
                            }
                        }
                    }
                }
            }
            .frame(minHeight: 28)

            Picker("Color", selection: $store.menuBarAppearance) {
                ForEach(MenuBarAppearance.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Combine into one menu bar item", isOn: $store.menuBarCombined)
        }
    }

    private func preview(_ item: MenuBarItemConfig) -> some View {
        WidgetPreview(config: item, snapshot: previewSnapshot(for: item), options: widgetOptions, scale: 2.0)
    }

    // MARK: - Category Row

    private func entries(for category: MetricCategory) -> [WidgetCatalogEntry] {
        WidgetCatalog.entries(for: category, hasBattery: hasBattery)
    }

    private func categoryRow(_ category: MetricCategory) -> some View {
        let name = category.identity.displayName(hasBattery: hasBattery)
        let items = store.items(for: category)
        let isOpen = expanded.contains(category)

        return VStack(alignment: .leading, spacing: Instrument.Space.m) {
            HStack(spacing: Instrument.Space.m) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .onDrag {
                        dragging = category
                        return NSItemProvider(object: category.rawValue as NSString)
                    }
                    .accessibilityHidden(true)
                Button {
                    if isOpen { expanded.remove(category) } else { expanded.insert(category) }
                } label: {
                    HStack(spacing: Instrument.Space.m) {
                        Image(systemName: category.identity.symbol(hasBattery: hasBattery))
                            .frame(width: 20)
                            .foregroundStyle(.secondary)
                        Text(name)
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) options")

                Spacer()

                styleMenu(category, items: items)
                    .frame(width: 170, alignment: .leading)

                Toggle("Monitor \(name)", isOn: Binding(
                    get: { store.isCategoryEnabled(category) },
                    set: { store.setCategory(category, isEnabled: $0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            if isOpen {
                extras(category, items: items)
                    .padding(.leading, 44)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func styleMenu(_ category: MetricCategory, items: [MenuBarItemConfig]) -> some View {
        let title: String
        switch items.count {
        case 0: title = "Hidden"
        case 1: title = items[0].style.displayName(for: category, hasBattery: hasBattery)
        default: title = "\(items.count) widgets"
        }
        return Menu {
            Button("Hidden") { setStyle(nil, for: category) }
            Divider()
            ForEach(entries(for: category)) { entry in
                Button {
                    setStyle(entry, for: category)
                } label: {
                    Label {
                        Text(entry.title)
                    } icon: {
                        Image(nsImage: thumbnail(entry))
                    }
                    .labelStyle(.titleAndIcon)
                }
            }
        } label: {
            Text(title)
        }
        .disabled(!store.isCategoryEnabled(category))
        .accessibilityLabel("Menu bar style for \(category.identity.displayName(hasBattery: hasBattery))")
    }

    private func thumbnail(_ entry: WidgetCatalogEntry) -> NSImage {
        let config = entry.makeConfig()
        let model = WidgetModel.make(config: config, snapshot: previewSnapshot(for: config), options: widgetOptions)
        return MenuBarIconRenderer.image(for: model)
    }

    @ViewBuilder
    private func extras(_ category: MetricCategory, items: [MenuBarItemConfig]) -> some View {
        ForEach(items) { item in
            HStack(spacing: Instrument.Space.m) {
                preview(item)
                Text(item.style.displayName(for: category, hasBattery: hasBattery))
                    .foregroundStyle(.secondary)
                Spacer()
                if category == .thermal, item.source != nil {
                    Picker("Sensor", selection: sourceBinding(item)) {
                        ForEach(MetricSource.allCases.filter { $0 != .battery || hasBattery }) { source in
                            Text(source.displayName).tag(source)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 130)
                }
                if item.style == .gauge || item.style == .sparkline {
                    Toggle("Label", isOn: labelBinding(item))
                        .controlSize(.small)
                }
                Button {
                    removeItem(item)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove widget")
            }
        }

        if !items.isEmpty {
            Menu("Add another widget") {
                ForEach(entries(for: category)) { entry in
                    Button(entry.title) { addItem(entry.makeConfig()) }
                }
            }
            .fixedSize()
        }

        if category == .network {
            let interfaces = (coordinator.latestNetwork?.value.interfaces ?? [])
                .sorted { $0.interfaceName < $1.interfaceName }
            Picker("Interface", selection: $store.networkInterfaceSelection) {
                Text("Automatic").tag(String?.none)
                ForEach(interfaces, id: \.interfaceName) { item in
                    Text("\(item.interfaceName) (\(item.type.displayName))").tag(Optional(item.interfaceName))
                }
                if let saved = store.networkInterfaceSelection, !interfaces.contains(where: { $0.interfaceName == saved }) {
                    Text("\(saved) (unavailable)").tag(Optional(saved))
                }
            }
        }

        if category == .fan {
            Text("macOS manages fan speed automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func sourceBinding(_ item: MenuBarItemConfig) -> Binding<MetricSource> {
        Binding(
            get: { item.source ?? .peak },
            set: { source in
                guard let index = store.menuBarItems.firstIndex(where: { $0.id == item.id }) else { return }
                store.menuBarItems[index].source = source
            }
        )
    }

    private func labelBinding(_ item: MenuBarItemConfig) -> Binding<Bool> {
        Binding(
            get: { item.showLabel },
            set: { value in
                guard let index = store.menuBarItems.firstIndex(where: { $0.id == item.id }) else { return }
                store.menuBarItems[index].showLabel = value
            }
        )
    }

    // MARK: - Actions

    /// Replaces the category's widgets with one of `entry`'s style, keeping its place in the bar.
    public func setStyle(_ entry: WidgetCatalogEntry?, for category: MetricCategory) {
        var items = store.menuBarItems
        let position = items.firstIndex { $0.category == category } ?? items.count
        items.removeAll { $0.category == category }
        if let entry {
            items.insert(entry.makeConfig(), at: min(position, items.count))
        }
        store.menuBarItems = items
    }

    /// Moves every widget of `source` to where `target`'s widgets start.
    public func moveCategory(_ source: MetricCategory, before target: MetricCategory) {
        guard source != target else { return }
        var items = store.menuBarItems
        let from = items.firstIndex { $0.category == source }
        let to = items.firstIndex { $0.category == target }
        guard let from, let to else { return }
        let moved = items.filter { $0.category == source }
        items.removeAll { $0.category == source }
        let anchor = items.firstIndex { $0.category == target } ?? items.count
        // Moving rightwards lands after the target, so a row can reach the end of the list.
        let width = items.filter { $0.category == target }.count
        items.insert(contentsOf: moved, at: from < to ? anchor + width : anchor)
        applyOrderedItems(items)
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

    private func applyOrderedItems(_ updated: [MenuBarItemConfig]) {
        let activeIds = updated.filter { store.isCategoryEnabled($0.category) }.map(\.id)
        store.menuBarItems = updated
        if !store.isSamplingPaused, activeIds.count == store.activeMenuBarItems.count {
            store.setActiveMenuBarOrder(activeIds)
        }
    }

    /// Removes `item` from the menu bar configuration.
    public func removeItem(_ item: MenuBarItemConfig) {
        store.setItemEnabled(category: item.category, style: item.style, source: item.source, isEnabled: false)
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
        let entry = WidgetCatalog.entry(for: config.category, style: config.style, hasBattery: hasBattery)
            ?? WidgetCatalog.defaultEntry(for: config.category, hasBattery: hasBattery)
        return entry.sampleSnapshot(hasBattery: hasBattery)
    }
}

private struct CategoryReorderDropDelegate: DropDelegate {
    let target: MetricCategory
    @Binding var dragging: MetricCategory?
    let onMove: (MetricCategory, MetricCategory) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target else { return }
        onMove(dragging, target)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
