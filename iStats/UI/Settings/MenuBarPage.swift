import SwiftUI
import iStatsCore

/// Changes to the widgets, shared by the strip, its keyboard actions and the tests.
@MainActor
struct MenuBarEditor {
    let store: PreferencesStore

    /// Widgets that show in the menu bar, left to right.
    var items: [MenuBarItemConfig] { store.menuBarItems.filter { store.isCategoryEnabled($0.category) } }

    func move(_ id: String, to index: Int) {
        var ids = items.map(\.id)
        guard let from = ids.firstIndex(of: id) else { return }
        ids.remove(at: from)
        ids.insert(id, at: min(max(0, index), ids.count))
        store.setActiveMenuBarOrder(ids)
    }

    func remove(_ id: String) {
        store.menuBarItems.removeAll { $0.id == id }
    }

    /// Adds a widget on the left, where macOS puts new items. Returns its id.
    @discardableResult
    func add(_ entry: WidgetCatalogEntry) -> String {
        let config = entry.makeConfig()
        store.setCategory(entry.category, isEnabled: true)
        if !store.menuBarItems.contains(where: { $0.id == config.id }) {
            store.menuBarItems.insert(config, at: 0)
        }
        return config.id
    }

    /// Swaps a widget's style in place. Returns the new id, or the old one if that style is already in the bar.
    func setStyle(_ entry: WidgetCatalogEntry, of id: String) -> String {
        guard let index = store.menuBarItems.firstIndex(where: { $0.id == id }) else { return id }
        let old = store.menuBarItems[index]
        let config = entry.makeConfig(source: old.source, showLabel: old.showLabel)
        guard !store.menuBarItems.contains(where: { $0.id == config.id }) else { return id }
        store.menuBarItems[index] = config
        return config.id
    }

    @discardableResult
    func update(_ id: String, _ change: (inout MenuBarItemConfig) -> Void) -> String {
        guard let index = store.menuBarItems.firstIndex(where: { $0.id == id }) else { return id }
        var copy = store.menuBarItems[index]
        change(&copy)
        guard copy.id == id || !store.menuBarItems.contains(where: { $0.id == copy.id }) else { return id }
        store.menuBarItems[index] = copy
        return copy.id
    }

    /// Where a dragged widget lands: after every other widget whose middle it has passed.
    static func dropIndex(of id: String, centerX: CGFloat, frames: [String: CGRect]) -> Int {
        frames.filter { $0.key != id && $0.value.midX < centerX }.count
    }
}

/// Menu Bar: a mock menu bar edited in place.
struct MenuBarPage: View {
    @ObservedObject var store: PreferencesStore
    @ObservedObject var coordinator: MetricsCoordinator
    @State private var selection: String?

    init(store: PreferencesStore, coordinator: MetricsCoordinator, focus: MetricCategory? = nil) {
        self.store = store
        self.coordinator = coordinator
        let items = MenuBarEditor(store: store).items
        _selection = State(initialValue: (items.first { $0.category == focus } ?? items.first)?.id)
    }

    private var editor: MenuBarEditor { MenuBarEditor(store: store) }
    private var hasBattery: Bool { coordinator.latestPower?.value.hasBattery ?? true }
    private var hasFans: Bool { !(coordinator.latestFan?.value.isFanless ?? false) }
    private var selected: MenuBarItemConfig? { editor.items.first { $0.id == selection } }

    var body: some View {
        Form {
            SwiftUI.Section {
                Picker("Menu bar", selection: $store.menuBarIsQuiet) {
                    Text("Quiet").tag(true)
                    Text("Widgets").tag(false)
                }
                .pickerStyle(.segmented)

                if store.menuBarIsQuiet {
                    quietPreview
                } else {
                    MenuBarStrip(
                        items: editor.items,
                        editor: editor,
                        selection: $selection,
                        preview: { AnyView(preview($0)) },
                        addMenu: { AnyView(addMenu) }
                    )
                }
            } footer: {
                Text(store.menuBarIsQuiet
                    ? "A small CPU graph while all is well. When something is wrong, it says what, and a click opens it."
                    : "Drag to reorder. Drag a widget out of the bar to remove it. You can also hold ⌘ and drag in the real menu bar.")
            }

            if !store.menuBarIsQuiet, let selected {
                SwiftUI.Section(selected.category.identity.displayName(hasBattery: hasBattery)) {
                    styles(selected)
                    options(selected)
                }
            }

            SwiftUI.Section {
                Picker("Color", selection: $store.menuBarAppearance) {
                    ForEach(MenuBarAppearance.allCases) { Text($0.displayName).tag($0) }
                }
                if !store.menuBarIsQuiet {
                    Toggle("Combine into one item", isOn: $store.menuBarCombined)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Quiet

    private var quietPreview: some View {
        VStack(spacing: Instrument.Space.m) {
            quietExample("Most of the time", .example)
            quietExample("When something is wrong", QuietItem(problem: .memory, status: .warning, title: "Memory 92%"))
        }
    }

    private func quietExample(_ title: String, _ item: QuietItem) -> some View {
        let image = item.image(appearance: store.menuBarAppearance)
        return HStack {
            Text(title)
            Spacer()
            HStack(spacing: Instrument.Space.xs) {
                Image(nsImage: image)
                    .renderingMode(image.isTemplate ? .template : .original)
                if !item.title.isEmpty { Text(item.title) }
            }
            .padding(.horizontal, Instrument.Space.l)
            .frame(height: 28)
            .background(Instrument.Surface.module, in: RoundedRectangle(cornerRadius: Instrument.Radius.chip))
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Widgets

    private var widgetOptions: WidgetOptions { MenuBarIconRenderer.options(store) }

    private func preview(_ item: MenuBarItemConfig) -> some View {
        WidgetPreview(config: item, snapshot: snapshot(for: item), options: widgetOptions, showBackdrop: false)
    }

    /// Live readings where there are some, sample values otherwise.
    private func snapshot(for config: MenuBarItemConfig) -> WidgetSnapshot {
        if LaneReadout.value(for: config.category, coordinator: coordinator, preferences: store) != nil {
            return MenuBarIconRenderer.snapshot(config: config, coordinator: coordinator)
        }
        let entry = WidgetCatalog.entry(for: config.category, style: config.style, hasBattery: hasBattery)
            ?? WidgetCatalog.defaultEntry(for: config.category, hasBattery: hasBattery)
        return entry.sampleSnapshot(hasBattery: hasBattery)
    }

    private var addMenu: some View {
        Menu {
            ForEach(MetricCategory.allCases.filter { hasFans || $0 != .fan }) { category in
                Menu(category.identity.displayName(hasBattery: hasBattery)) {
                    ForEach(WidgetCatalog.entries(for: category, hasBattery: hasBattery)) { entry in
                        Button(entry.title) { selection = editor.add(entry) }
                            .disabled(store.menuBarItems.contains { $0.id == entry.makeConfig().id && store.isCategoryEnabled(category) })
                    }
                }
            }
        } label: {
            Image(systemName: "plus")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Add a widget")
        .accessibilityLabel("Add a widget")
    }

    private func styles(_ item: MenuBarItemConfig) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Instrument.Space.m)], spacing: Instrument.Space.m) {
            ForEach(WidgetCatalog.entries(for: item.category, hasBattery: hasBattery)) { entry in
                let isSelected = entry.style == item.style
                Button { selection = editor.setStyle(entry, of: item.id) } label: {
                    VStack(spacing: Instrument.Space.s) {
                        preview(entry.makeConfig(source: item.source, showLabel: item.showLabel))
                            .frame(height: 24)
                        Text(entry.title)
                            .font(.caption)
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(Instrument.Surface.module, in: RoundedRectangle(cornerRadius: Instrument.Radius.control))
                    .overlay {
                        RoundedRectangle(cornerRadius: Instrument.Radius.control)
                            .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, Instrument.Space.xs)
    }

    @ViewBuilder
    private func options(_ item: MenuBarItemConfig) -> some View {
        if item.category == .thermal, let source = item.source {
            Picker("Sensor", selection: Binding(
                get: { source },
                set: { new in selection = editor.update(item.id) { $0.source = new } }
            )) {
                ForEach(MetricSource.allCases.filter { $0 != .battery || hasBattery }) { Text($0.displayName).tag($0) }
            }
        }
        if item.style == .gauge || item.style == .sparkline {
            Toggle("Show label", isOn: Binding(get: { item.showLabel }, set: { new in editor.update(item.id) { $0.showLabel = new } }))
        }
        if item.style == .throughput {
            Toggle("On one line", isOn: Binding(
                get: { item.throughputLayout == .singleLine },
                set: { new in editor.update(item.id) { $0.throughputLayout = new ? .singleLine : .stacked } }
            ))
        }
        Button("Remove Widget", role: .destructive) { remove(item) }
    }

    private func remove(_ item: MenuBarItemConfig) {
        editor.remove(item.id)
        selection = editor.items.first?.id
    }
}

/// The mock menu bar: click to select, drag sideways to reorder, drag out to remove.
private struct MenuBarStrip: View {
    let items: [MenuBarItemConfig]
    let editor: MenuBarEditor
    @Binding var selection: String?
    let preview: (MenuBarItemConfig) -> AnyView
    let addMenu: () -> AnyView

    @State private var frames: [String: CGRect] = [:]
    @State private var dragged: (id: String, offset: CGSize)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 40
    /// How far out of the bar a widget must be dragged to be removed.
    private static let removalDistance: CGFloat = 36

    var body: some View {
        HStack(spacing: Instrument.Space.m) {
            addMenu()
            Spacer(minLength: 0)
            if items.isEmpty {
                Text("Add a widget with +").foregroundStyle(.secondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    row
                    ScrollView(.horizontal, showsIndicators: false) { row }
                }
            }
        }
        .padding(.horizontal, Instrument.Space.l)
        .frame(height: Self.height)
        .background(Instrument.Surface.module, in: RoundedRectangle(cornerRadius: Instrument.Radius.control))
        .zIndex(1)
    }

    private var row: some View {
        HStack(spacing: Instrument.Space.xs) {
            ForEach(items) { item in cell(item) }
        }
        .coordinateSpace(name: "strip")
        .onPreferenceChange(WidgetFrameKey.self) { value in
            MainActor.assumeIsolated { frames = value }
        }
    }

    private func cell(_ item: MenuBarItemConfig) -> some View {
        let offset = dragged?.id == item.id ? dragged?.offset ?? .zero : .zero
        let name = "\(item.category.identity.displayName()), \(item.style.displayName(for: item.category))"
        return preview(item)
            .padding(.horizontal, Instrument.Space.s)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: Instrument.Radius.chip)
                    .fill(Color.accentColor.opacity(selection == item.id ? 0.22 : 0))
            )
            .contentShape(Rectangle())
            .background(GeometryReader { proxy in
                Color.clear.preference(key: WidgetFrameKey.self, value: [item.id: proxy.frame(in: .named("strip"))])
            })
            .opacity(abs(offset.height) > Self.removalDistance ? 0.35 : 1)
            .offset(offset)
            .zIndex(offset == .zero ? 0 : 1)
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { dragged = (item.id, $0.translation); selection = item.id }
                    .onEnded { drop(item.id, $0.translation) }
            )
            .onTapGesture { selection = item.id }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(selection == item.id ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection = item.id }
            .accessibilityAction(named: "Move left") { step(item.id, by: -1) }
            .accessibilityAction(named: "Move right") { step(item.id, by: 1) }
            .accessibilityAction(named: "Remove") { remove(item.id) }
    }

    private func drop(_ id: String, _ translation: CGSize) {
        let frame = frames[id] ?? .zero
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            dragged = nil
            if abs(translation.height) > Self.removalDistance {
                remove(id)
            } else {
                editor.move(id, to: MenuBarEditor.dropIndex(of: id, centerX: frame.midX + translation.width, frames: frames))
            }
        }
    }

    private func step(_ id: String, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        editor.move(id, to: index + offset)
    }

    private func remove(_ id: String) {
        editor.remove(id)
        selection = editor.items.first?.id
    }
}

private struct WidgetFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
