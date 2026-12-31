import Combine
import SwiftUI
import iStatsCore

/// Everything about one category: whether it is watched, its widgets, its options and its alerts.
struct CategoryPage: View {
    let category: MetricCategory
    @ObservedObject var store: PreferencesStore
    let coordinator: MetricsCoordinator
    let state: SettingsFeed.State
    @ObservedObject var navigation: SettingsNavigationModel
    var cache: PictureCache = .shared

    @StateObject private var sight = PreviewSight()
    /// For the next widget, while none is in the menu bar.
    @State private var sensor = MetricSource.peak
    @State private var lines = ThroughputLayout.stacked

    private var layout: MenuBarLayout { MenuBarLayout(store: store) }
    private var pieces: [MenuBarItemConfig] { store.items(for: category) }
    private var name: String { category.displayName(hasBattery: state.hasBattery) }
    private var sentenceName: String { category.sentenceName(hasBattery: state.hasBattery) }
    private var isMissing: Bool { category == .fan && !state.hasFans }

    var body: some View {
        SettingsPage(navigation: navigation) {
            hero.padding(EdgeInsets(top: -12, leading: -16, bottom: 0, trailing: -16))
            // Search and the map lead here only on a Mac with fans. A link or the last visit may do so on others.
            if isMissing {
                SettingsCard {
                    SentenceRow(note: "It cools itself without them. Widgets for fans can be taken out on the Menu bar page.") {
                        SentenceText("This Mac has no fans")
                    } control: {
                        SettingsButton("Menu bar") { navigation.select(.menuBar) }
                    }
                }
                .padding(.top, 20)
            } else {
                GroupTitle("Show \(sentenceName) as", top: 20, remark: "Pick as many as you like")
                    .background { OptionLight(options: [.widgets(category)]) }
                WidgetGallery(
                    store: store, coordinator: coordinator, sight: sight, category: category, hasBattery: state.hasBattery, sensor: sensor, lines: lines)
                widgetOptions.padding(.top, 10)
                panelOptions
                CategoryAlerts(category: category, store: store, coordinator: coordinator, hasBattery: state.hasBattery)
            }
            Color.clear.frame(height: 10)
        }
        .settingsTint(category)
        .background(WindowSight { sight.isSeen.send($0) })
    }

    // MARK: - The card at the top

    private var hero: some View {
        let colors = Cutaway.colors(for: .category(category)), isWatched = store.isCategoryEnabled(category)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                PageTitle(name)
                Spacer(minLength: 0)
                if !isMissing {
                    Text("Watch this").cutaway(Cutaway.Typography.groupTitle).accessibilityHidden(true)
                    PillToggle("Watch \(name)", isOn: Binding(get: { isWatched }, set: { store.setCategory(category, isEnabled: $0) }))
                }
            }
            SentenceFlow(gap: CGSize(width: 8, height: 6), line: Cutaway.SettingsSize.piece) {
                Text(isWatched ? "In your menu bar" : "Off. Turn it on to see it in the menu bar and Overview.")
                    .cutaway(Cutaway.Typography.bodyMedium).padding(.trailing, 4)
                if pieces.isEmpty, isWatched {
                    Text(isMissing ? "Nothing" : "Nothing yet. Pick one below.").cutaway(Cutaway.Typography.bodyStrong)
                } else if !pieces.isEmpty {
                    if !isWatched { Text("These return with it:").cutaway(Cutaway.Typography.bodyStrong) }
                    ForEach(pieces) { piece in
                        LiveWidget(config: piece, hasBattery: state.hasBattery, store: store, coordinator: coordinator, sight: sight)
                            .accessibilityRepresentation { Text(piece.spokenName(hasBattery: state.hasBattery)) }
                            .padding(.horizontal, 14)
                            .frame(height: Cutaway.SettingsSize.piece)
                            .background(Capsule(style: .circular).fill(
                                Cutaway.color(light: CutawayPalette.heroPiece(dark: false), dark: CutawayPalette.heroPiece(dark: true))))
                            .opacity(isWatched ? 1 : 0.5)
                    }
                }
            }
            if let problem {
                HStack(spacing: 7) {
                    PartIcon.info.view(.info)
                    Text(problem).cutaway(Cutaway.Typography.bodyMedium).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(colors.text)
        .padding(EdgeInsets(top: 22, leading: 24, bottom: 20, trailing: 24))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroGround(category: category, cache: cache))
        .background { OptionLight(options: [.monitor(category)], radius: Cutaway.Radius.settingsHero) }
    }

    /// Why there are no readings, or that the first is on its way.
    private var problem: String? {
        guard store.isCategoryEnabled(category), !store.isSamplingPaused, !isMissing else { return nil }
        switch state.availability[category] {
        case .some(.available): return nil
        case .some(.unavailable(let reason)): return "No readings: \(reason)"
        case .none: return "Waiting for the first reading"
        }
    }

    // MARK: - Options of the widgets

    private var widgetOptions: some View {
        SettingsCard {
            if category == .thermal { sensorRows }
            if category == .network || category == .disk { linesRow }
            nameRows
            SentenceRow(options: [.onlyOneWidget(category)]) {
                SentenceText("Keep only the first widget")
            } control: {
                SettingsButton("Keep one", spoken: "Keep only the first widget") { if let first = pieces.first { layout.keepOnly(first) } }
                    .disabled(pieces.count < 2)
            }
        }
    }

    @ViewBuilder
    private var sensorRows: some View {
        let widgets = pieces.filter(\.canChooseSensor)
        if widgets.isEmpty {
            SentenceRow(options: [.widgetSensor]) {
                SentenceText("Follow the", isSpoken: false)
                PillMenu("Sensor", selection: $sensor, options: sensors(besides: nil))
            }
        }
        ForEach(widgets) { widget in
            let title = widget.pageTitle(hasBattery: state.hasBattery)
            SentenceRow(options: widget == widgets.first ? [.widgetSensor] : []) {
                SentenceText(widgets.count == 1 ? "Follow the" : "\(title) follows the", isSpoken: false)
                PillMenu(widgets.count == 1 ? "Sensor" : "Sensor for \(title)", selection: Binding(
                    get: { widget.source ?? .peak }, set: { sensor in layout.change(widget) { $0.source = sensor } }
                ), options: sensors(besides: widget))
            } control: {
                if widgets.count > 1 {
                    SettingsButton("Take out", spoken: "Take out \(widget.spokenName(hasBattery: state.hasBattery))") { layout.remove([widget]) }
                }
            }
        }
        if let first = widgets.first, let free = sensors(besides: nil).map(\.value).first(where: { sensor in
            !widgets.contains { $0.style == first.style && ($0.source ?? .peak) == sensor }
        }) {
            SentenceRow {
                SentenceText("Show another sensor as well")
            } control: {
                SettingsButton("Add one", spoken: "Show another sensor as well") {
                    var next = first
                    next.source = free
                    layout.add(next)
                }
            }
        }
    }

    /// Without those that another widget of the same kind follows.
    private func sensors(besides widget: MenuBarItemConfig?) -> [PillMenu<MetricSource>.Option] {
        let taken = widget.map { widget in pieces.filter { $0.style == widget.style && $0.id != widget.id }.map { $0.source ?? .peak } } ?? []
        return MetricSource.allCases
            .filter { ($0 != .battery || state.hasBattery || widget?.source == .battery) && !taken.contains($0) }
            .map { .init($0, $0.sentenceName) }
    }

    private var linesRow: some View {
        let widget = pieces.first { $0.style == .throughput }
        return SentenceRow(options: [.widgetLayout(category)]) {
            SentenceText("Put both speeds on", isSpoken: false)
            PillMenu("Put both speeds on", selection: Binding(get: { widget?.throughputLayout ?? lines }, set: { new in
                lines = new
                if let widget { layout.change(widget) { $0.throughputLayout = new } }
            }), options: [.init(.stacked, "two lines"), .init(.singleLine, "one line")])
        }
    }

    @ViewBuilder
    private var nameRows: some View {
        let widgets = pieces.filter(\.canShowName)
        if widgets.isEmpty {
            SentenceRow(
                note: Self.nameNote(category, hasBattery: state.hasBattery), options: [.widgetName(category)]
            ) { SentenceText("Show the name beside it", isSpoken: false) } control: {
                PillToggle("Show the name beside it", isOn: .constant(false)).disabled(true)
            }
        }
        ForEach(widgets) { widget in
            let title = widget.pageTitle(hasBattery: state.hasBattery)
            let sentence = pieces.count == 1 ? "Show the name beside it" : "Show the name beside “\(title)”"
            SentenceRow(options: widget == widgets.first ? [.widgetName(category)] : []) { SentenceText(sentence, isSpoken: false) } control: {
                PillToggle(sentence, isOn: Binding(get: { widget.showLabel }, set: { shows in layout.change(widget) { $0.showLabel = shows } }))
            }
        }
    }

    /// Which widgets could show their name, while none of them is in the menu bar.
    static func nameNote(_ category: MetricCategory, hasBattery: Bool) -> String {
        let titles = WidgetCatalog.entries(for: category, hasBattery: hasBattery)
            .filter { [.gauge, .sparkline, .cells].contains($0.style) }.map { "“\($0.pageTitle(hasBattery: hasBattery))”" }
        return titles.count < 2 ? "Only for \(titles.joined())." : "Only for \(titles.dropLast().joined(separator: ", ")) and \(titles.last ?? "")."
    }

    // MARK: - Options of the panel

    @ViewBuilder
    private var panelOptions: some View {
        GroupTitle("In the panel")
        SettingsCard {
            SentenceRow(options: [.historyRange(category)]) {
                SentenceText("Open history on the last", isSpoken: false)
                PillMenu("Open history on the last", selection: Binding(
                    get: { store.historyRange(for: category) }, set: { store.setHistoryRange($0, for: category) }
                ), options: HistoryTimeRange.allCases.map { .init($0, HistoryRangePicker.span($0)) })
            }
            if category == .network { NetworkToWatch(store: store, coordinator: coordinator, sight: sight) }
            if category == .fan {
                SentenceRow(note: "macOS decides how fast your fans spin. iStats never changes it.", options: [.fanControl]) {
                    SentenceText("Fan speed is read only")
                }
            }
        }
    }
}

/// The light of the category, drawn once and stretched.
private struct HeroGround: View {
    let category: MetricCategory
    let cache: PictureCache
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @StateObject private var layers = KeptLayers()

    private struct Art: PictureArt {
        let category: MetricCategory
        var id: String { "settings-hero-\(category.rawValue)" }
        func drawBack(_ painter: Painter) { painter.wideLight(of: .category(category), size: painter.size) }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Cutaway.Radius.settingsHero, style: .circular)
        let key = PictureCache.Key(art: Art(category: category).id, size: CGSize(width: 660, height: 144), isDark: colorScheme == .dark, scale: displayScale)
        ZStack {
            // Its shadow, in the colour of the category.
            CardGround(destination: .category(category), radius: Cutaway.Radius.settingsHero)
            ZStack {
                Cutaway.colors(for: .category(category)).base
                if let image = layers.pictures?.back { KeptImage(image: image, scale: displayScale) }
            }
            .clipShape(shape)
            shape.strokeBorder(Cutaway.color(light: CutawayPalette.heroRing(dark: false), dark: CutawayPalette.heroRing(dark: true)), lineWidth: 1)
        }
        .onAppear { layers.show(Art(category: category), key, in: cache) }
        .onChange(of: key) { layers.show(Art(category: category), $0, in: cache) }
        .onDisappear { layers.hide() }
        .accessibilityHidden(true)
    }
}

// MARK: - Network

/// Which connection the Network panel follows. The list follows the readings, but changes only with the connections.
private struct NetworkToWatch: View {
    @ObservedObject var store: PreferencesStore
    @StateObject private var feed: Feed

    init(store: PreferencesStore, coordinator: MetricsCoordinator, sight: PreviewSight) {
        self.store = store
        _feed = StateObject(wrappedValue: Feed(coordinator, sight))
    }

    @MainActor
    final class Feed: ObservableObject {
        struct Connection: Equatable {
            let id: String
            let title: String
        }

        @Published private(set) var connections: [Connection]
        private let watch: PanelWatch
        private var sight: AnyCancellable?

        init(_ coordinator: MetricsCoordinator, _ sight: PreviewSight) {
            func read() -> [Connection] {
                (coordinator.latestNetwork?.value.interfaces ?? []).sorted { $0.interfaceName < $1.interfaceName }
                    .map { Connection(id: $0.interfaceName, title: "\($0.interfaceName) (\($0.type.displayName))") }
            }
            connections = read()
            watch = PanelWatch([coordinator.networkChanges])
            watch.update = { [weak self] in
                let next = read()
                if let self, next != self.connections { self.connections = next }
            }
            self.sight = sight.isSeen.sink { [weak self] in self?.watch.setSeen($0) }
        }
    }

    var body: some View {
        SentenceRow(
            note: "Choose one to follow only that connection in the Network panel.", options: [.networkInterface]
        ) {
            SentenceText("Watch", isSpoken: false)
            PillMenu("Network connection to watch", selection: $store.networkInterfaceSelection, options: options)
        }
    }

    private var options: [PillMenu<String?>.Option] {
        let all: [PillMenu<String?>.Option] = [.init(nil, "whichever macOS uses")] + feed.connections.map { .init($0.id, $0.title) }
        guard let saved = store.networkInterfaceSelection, !feed.connections.contains(where: { $0.id == saved }) else { return all }
        return all + [.init(saved, "\(saved) (not connected)")]
    }
}

// MARK: - Alerts

/// The place of the alert sentences. Task 10.20 replaces the older rows in here by its own; the headings, the row about alerts
/// being off and the options that search leads to can stay.
struct CategoryAlerts: View {
    let category: MetricCategory
    @ObservedObject var store: PreferencesStore
    let coordinator: MetricsCoordinator
    let hasBattery: Bool

    static func kinds(_ category: MetricCategory, hasBattery: Bool) -> [AlertKind] {
        AlertKind.allCases.filter { $0.category == category && (hasBattery || category != .power) }
    }

    var body: some View {
        let kinds = Self.kinds(category, hasBattery: hasBattery)
        if !kinds.isEmpty {
            GroupTitle(kinds.count > 1 ? "Alerts" : "Alert")
            SettingsCard {
                if !store.notificationsEnabled {
                    SentenceRow("Alerts are off", option: .showAlerts, button: "Turn on", spoken: "Turn alerts on") {
                        store.notificationsEnabled = true
                        NotificationManager.shared.requestAuthorizationIfNeeded()
                    }
                }
                ForEach(kinds) { kind in
                    AlertRuleEditorRow(kind: kind, store: store, coordinator: coordinator, hasBattery: hasBattery, showTargetPicker: true)
                        .padding(.vertical, 12)
                        .background { OptionLight(options: Self.target(kind)) }
                        .padding(.top, 1)
                        .overlay(alignment: .top) { settingsColors.hairline.frame(height: 1) }
                }
            }
            SettingsNote("An alert appears only after the value stays past the limit for the time you choose.")
                .padding(EdgeInsets(top: 10, leading: 4, bottom: 0, trailing: 4))
        }
    }

    private static func target(_ kind: AlertKind) -> [SettingsSearchIndex.Option] {
        switch kind {
        case .temperature: return [.temperatureAlertSensor]
        case .disk: return [.diskAlertVolume]
        default: return []
        }
    }
}
