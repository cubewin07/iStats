import SwiftUI
import iStatsCore

/// The widgets of one category as cards that say "Add" or "In your menu bar". On the Menu bar page and on the page of the category.
struct WidgetGallery: View {
    @ObservedObject var store: PreferencesStore
    let coordinator: MetricsCoordinator
    let sight: PreviewSight
    let category: MetricCategory
    let hasBattery: Bool
    /// For a widget that is not in the menu bar yet.
    var sensor = MetricSource.peak
    var lines = ThroughputLayout.stacked

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(WidgetCatalog.entries(for: category, hasBattery: hasBattery)) { entry in
                let pieces = store.items(for: category).filter { $0.style == entry.style }
                let new = Self.new(entry, sensor: sensor, lines: lines)
                WidgetCard(
                    title: entry.pageTitle(hasBattery: hasBattery), summary: entry.pageSummary(hasBattery: hasBattery), category: category,
                    count: pieces.count
                ) {
                    LiveWidget(
                        config: pieces.first ?? new, magnification: Cutaway.SettingsSize.galleryScale, showsExample: true,
                        hasBattery: hasBattery, store: store, coordinator: coordinator, sight: sight)
                } press: {
                    let layout = MenuBarLayout(store: store)
                    if pieces.isEmpty { layout.add(new) } else { layout.remove(pieces) }
                }
                .contextMenu {
                    if store.items(for: category).contains(where: { $0.style != entry.style }) || pieces.count > 1 {
                        Button("Use only this for \(category.sentenceName(hasBattery: hasBattery))") {
                            MenuBarLayout(store: store).keepOnly(pieces.first ?? new)
                        }
                    }
                }
            }
        }
    }

    static func new(_ entry: WidgetCatalogEntry, sensor: MetricSource, lines: ThroughputLayout) -> MenuBarItemConfig {
        let canChooseSensor = entry.category == .thermal && entry.style != .sparkline
        return entry.makeConfig(
            source: canChooseSensor ? sensor : nil, throughputLayout: entry.style == .throughput ? lines : nil,
            // Graphs look alike, so new ones start with their name.
            showLabel: entry.style == .sparkline)
    }
}

private struct WidgetCard<Picture: View>: View {
    let title: String
    let summary: String
    let category: MetricCategory
    /// More than one with different sensors.
    let count: Int
    @ViewBuilder let picture: Picture
    let press: () -> Void
    @State private var isHovered = false

    private var state: String { count == 0 ? "Add" : count == 1 ? "In your menu bar" : "\(count) in your menu bar" }

    var body: some View {
        let isOn = count > 0
        Button(action: press) {
            VStack(alignment: .leading, spacing: 0) {
                picture.frame(height: 32)
                Text(title).cutaway(Cutaway.Typography.groupTitle).padding(.top, 10)
                Text(summary).cutaway(Cutaway.Typography.body).lineSpacing(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 36, alignment: .top)
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    (isOn ? PartIcon.check.view(.pill) : PartIcon.plus.view(.addWidget)).frame(width: 14, height: 14)
                    Text(state).cutaway(Cutaway.Typography.smallStrong)
                }
                .padding(.top, 6)
            }
            .foregroundStyle(isOn ? Color(PaletteContrast.white) : settingsColors.text)
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 142, maxHeight: .infinity, alignment: .topLeading)
            .background(WidgetCardGround(category: isOn ? category : nil, isHovered: isHovered))
            .contentShape(RoundedRectangle(cornerRadius: Cutaway.Radius.widgetCard, style: .circular))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isOn ? "Take it out of the menu bar" : "Add to the menu bar")
        .accessibilityLabel("\(title). \(summary)")
        .accessibilityValue(isOn ? state : "Not in your menu bar")
        .accessibilityHint(isOn ? "Takes it out" : "Adds it")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A frosted card, or in the colour of the category.
private struct WidgetCardGround: View {
    let category: MetricCategory?
    let isHovered: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Cutaway.Radius.widgetCard, style: .circular)
        ZStack {
            // Only its shadow is seen below a colour in light mode; in dark mode it has none.
            if category == nil || colorScheme == .light { CardGround(destination: .overview, radius: Cutaway.Radius.widgetCard) }
            if let category {
                LitShape(outline: shape, fill: category.widgetFill(strength: 0.5), top: settingsColors.cardEdgeTop, ring: settingsColors.cardEdgeRing)
            }
            if isHovered { shape.fill(category == nil ? settingsColors.track : Color(CutawayPalette.stageButton)) }
        }
        .accessibilityHidden(true)
    }
}

extension MetricCategory {
    /// Under white words.
    func widgetFill(strength: Double = 0.6) -> Color {
        Cutaway.color(
            light: CutawayPalette.widgetFill(self, dark: false), dark: CutawayPalette.widgetFill(self, dark: true, strength: strength))
    }

    /// In the middle of a sentence, such as "Show memory as".
    func sentenceName(hasBattery: Bool) -> String {
        let name = displayName(hasBattery: hasBattery)
        return self == .cpu || self == .gpu ? name : name.lowercased()
    }
}
