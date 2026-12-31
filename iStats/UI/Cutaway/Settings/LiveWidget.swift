import Combine
import SwiftUI
import iStatsCore

/// Whether anybody can see the page. Every preview on it listens, so none of them works for nobody.
@MainActor
final class PreviewSight: ObservableObject {
    let isSeen = CurrentValueSubject<Bool, Never>(true)
}

/// One menu bar widget with its present reading, drawn by the code that draws the real one. It follows only its own
/// category, and changes only when its picture does: a new reading leaves the rest of the page alone.
struct LiveWidget: View {
    enum Look: Hashable {
        /// As in the menu bar of a light or a dark desktop, with the chosen colours.
        case menuBar(isDark: Bool)
        /// In one colour, that of the words around it (`foregroundStyle`).
        case ink
    }

    let config: MenuBarItemConfig
    var look = Look.ink
    var magnification: CGFloat = 1
    /// Until the first reading: an example in the gallery, dashes in the menu bar, as there.
    var showsExample = false
    var hasBattery = true
    let store: PreferencesStore
    let coordinator: MetricsCoordinator
    let sight: PreviewSight
    @Environment(\.displayScale) private var displayScale

    private struct Identity: Hashable {
        let config: MenuBarItemConfig
        let look: Look
        let pixels: CGFloat
        let hasBattery: Bool
    }

    var body: some View {
        // Another widget is another picture with its own feed.
        Picture(feed: WidgetFeed(
            config: config, look: look, pixels: displayScale * magnification, example: showsExample ? example : nil, store: store,
            coordinator: coordinator, sight: sight), magnification: magnification, isInk: look == .ink)
            .id(Identity(config: config, look: look, pixels: displayScale * magnification, hasBattery: hasBattery))
    }

    private var example: WidgetSnapshot? {
        WidgetCatalog.entry(for: config.category, style: config.style, hasBattery: hasBattery)?.sampleSnapshot(hasBattery: hasBattery)
    }

    private struct Picture: View {
        @StateObject private var feed: WidgetFeed
        let magnification: CGFloat
        let isInk: Bool

        init(feed: @autoclosure @escaping () -> WidgetFeed, magnification: CGFloat, isInk: Bool) {
            _feed = StateObject(wrappedValue: feed())
            self.magnification = magnification
            self.isInk = isInk
        }

        var body: some View {
            let size = feed.image.size
            Image(nsImage: feed.image)
                .renderingMode(isInk ? .template : .original)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width * magnification, height: size.height * magnification)
                .preference(key: PieceWidth.self, value: LiveWidget.barWidth(size.width))
                .accessibilityHidden(true)
        }
    }

    /// What macOS adds to the picture of an item in the menu bar. Measured by `testThePreviewIsAsWideAsTheRealItems`.
    static let barPadding: CGFloat = 16
    static func barWidth(_ picture: CGFloat) -> CGFloat { picture + barPadding }
}

/// The room the widgets below take in the menu bar.
struct PieceWidth: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}

@MainActor
final class WidgetFeed: ObservableObject {
    @Published private(set) var image: NSImage
    private(set) var drawCount = 0
    private var key: String
    private let watch: PanelWatch
    private var sight: AnyCancellable?

    init(
        config: MenuBarItemConfig, look: LiveWidget.Look, pixels: CGFloat, example: WidgetSnapshot?, store: PreferencesStore,
        coordinator: MetricsCoordinator, sight: PreviewSight
    ) {
        func model() -> WidgetModel {
            var options = MenuBarIconRenderer.options(store)
            if look == .ink { options.appearance = .monochrome }
            let example = coordinator.hasReading(config.category) ? nil : example
            return WidgetModel.make(
                config: config, snapshot: example ?? MenuBarIconRenderer.snapshot(config: config, coordinator: coordinator), options: options)
        }
        func draw(_ model: WidgetModel) -> NSImage {
            let appearance: NSAppearance.Name
            switch look {
            case .menuBar(let isDark): appearance = isDark ? .darkAqua : .aqua
            // Its black is not see-through, so the ink is not either.
            case .ink: appearance = .accessibilityHighContrastAqua
            }
            return WidgetPreviewRenderer.renderImage(model: model, scale: pixels, appearanceName: appearance)
        }
        let first = model()
        key = first.visualKey
        image = draw(first)
        watch = PanelWatch([coordinator.changes(of: config.category), store.changes])
        watch.update = { [weak self] in
            guard let self else { return }
            let next = model()
            guard next.visualKey != self.key else { return }
            self.key = next.visualKey
            self.drawCount += 1
            self.image = draw(next)
        }
        self.sight = sight.isSeen.sink { [weak self] in self?.watch.setSeen($0) }
    }
}

extension MetricsCoordinator {
    func hasReading(_ category: MetricCategory) -> Bool {
        switch category {
        case .cpu: return latestCPU != nil
        case .memory: return latestMemory != nil
        case .gpu: return latestGPU != nil
        case .thermal: return latestThermal != nil
        case .fan: return latestFan != nil
        case .network: return latestNetwork != nil
        case .disk: return latestDisk != nil
        case .power: return latestPower != nil
        }
    }

    /// New readings of one category.
    func changes(of category: MetricCategory) -> AnyPublisher<Void, Never> {
        switch category {
        case .cpu: return $latestCPU.dropFirst().map { _ in }.eraseToAnyPublisher()
        case .memory: return $latestMemory.dropFirst().map { _ in }.eraseToAnyPublisher()
        case .gpu: return $latestGPU.dropFirst().map { _ in }.eraseToAnyPublisher()
        case .thermal: return thermalChanges
        case .fan: return fanChanges
        case .network: return networkChanges
        case .disk: return diskChanges
        case .power: return $latestPower.dropFirst().map { _ in }.eraseToAnyPublisher()
        }
    }
}
