import CoreGraphics
import iStatsCore

/// What the pages do with the widgets in the menu bar. Everything ends in the preferences, which the menu bar follows.
struct MenuBarLayout {
    let store: PreferencesStore

    /// Those in the menu bar, also while everything is paused.
    var shown: [MenuBarItemConfig] { store.menuBarItems.filter { store.isCategoryEnabled($0.category) } }
    /// Those of categories that are not watched. They wait until the category is watched again.
    var waiting: [MenuBarItemConfig] { store.menuBarItems.filter { !store.isCategoryEnabled($0.category) } }

    // MARK: One piece

    /// macOS puts a new item to the left of the others, so it comes first here too.
    func add(_ piece: MenuBarItemConfig) {
        guard !store.menuBarItems.contains(where: { $0.id == piece.id }) else { return }
        store.menuBarItems.insert(piece, at: 0)
    }

    /// Without the last one, the menu bar shows the iStats icon.
    func remove(_ pieces: [MenuBarItemConfig]) {
        let ids = Set(pieces.map(\.id))
        store.menuBarItems.removeAll { ids.contains($0.id) }
    }

    /// Another sensor makes it another item for macOS. All are made anew, so that it keeps its place.
    func replace(_ piece: MenuBarItemConfig, with other: MenuBarItemConfig) {
        guard let index = store.menuBarItems.firstIndex(where: { $0.id == piece.id }), piece != other else { return }
        var items = store.menuBarItems
        items[index] = other
        items = MenuBarItemConfig.deduplicated(items)
        if piece.id == other.id { store.menuBarItems = items } else { arrange(items) }
    }

    func change(_ piece: MenuBarItemConfig, _ change: (inout MenuBarItemConfig) -> Void) {
        var next = piece
        change(&next)
        replace(piece, with: next)
    }

    /// Only `piece` of its category, where the first of them was.
    func keepOnly(_ piece: MenuBarItemConfig) {
        var items = store.menuBarItems
        guard let first = items.firstIndex(where: { $0.category == piece.category }) else { return add(piece) }
        items.removeAll { $0.category == piece.category }
        items.insert(piece, at: min(first, items.count))
        if store.menuBarItems.contains(where: { $0.id == piece.id }) { store.menuBarItems = items } else { arrange(items) }
    }

    // MARK: Order

    func move(_ id: String, by step: Int) {
        var ids = shown.map(\.id)
        guard let from = ids.firstIndex(of: id), ids.indices.contains(from + step) else { return }
        ids.swapAt(from, from + step)
        order(ids)
    }

    func order(_ ids: [String]) { store.setActiveMenuBarOrder(ids) }

    /// The order while `moving` is dragged to `place`. It changes when the pointer passes the middle of another piece, so that
    /// pieces of different width do not jump to and fro.
    static func order(_ ids: [String], moving: String, to place: CGPoint, frames: [String: CGRect]) -> [String] {
        guard let from = ids.firstIndex(of: moving) else { return ids }
        for (index, id) in ids.enumerated() where id != moving {
            guard let frame = frames[id], frame.insetBy(dx: -4, dy: -4).contains(place) else { continue }
            let isOnAnotherLine = abs(frame.midY - (frames[moving]?.midY ?? frame.midY)) > 1
            guard isOnAnotherLine || (index > from ? place.x > frame.midX : place.x < frame.midX) else { return ids }
            var next = ids
            next.remove(at: from)
            next.insert(moving, at: index)
            return next
        }
        return ids
    }

    // MARK: Presets

    /// The one that is in the menu bar now. The order does not matter, because macOS and the user may change it.
    func preset(hasBattery: Bool, hasFans: Bool) -> MenuBarPreset? {
        MenuBarPreset.allCases.first { Self.isSame(store.menuBarItems, $0.configs(hasBattery: hasBattery, hasFans: hasFans)) }
    }

    static func isSame(_ a: [MenuBarItemConfig], _ b: [MenuBarItemConfig]) -> Bool {
        func kinds(_ items: [MenuBarItemConfig]) -> Set<String> {
            Set(items.map { "\($0.id) \($0.style == .throughput ? ($0.throughputLayout ?? .stacked).rawValue : "") \($0.showLabel)" })
        }
        return a.count == b.count && kinds(a) == kinds(b)
    }

    /// True if a preset would replace something the user put together.
    func needsToAsk(hasBattery: Bool, hasFans: Bool) -> Bool {
        !store.menuBarItems.isEmpty && preset(hasBattery: hasBattery, hasFans: hasFans) == nil
    }

    /// Puts `items` into the menu bar in exactly this order (ADR 0016, point 10).
    func arrange(_ items: [MenuBarItemConfig]) {
        store.startNewMenuBarLayout()
        store.menuBarItems = items
    }
}

/// The names on the new pages.
extension WidgetCatalogEntry {
    func pageTitle(hasBattery: Bool = true) -> String {
        switch (category, style) {
        case (.cpu, .gauge), (.gpu, .gauge): return "Load ring"
        case (.cpu, .bar): return "Cluster bars"
        case (.cpu, .cells): return "Core columns"
        case (.cpu, .sparkline): return "Usage history"
        case (.memory, .gauge): return "Pressure ring"
        case (.memory, .cells): return "Memory cells"
        case (.memory, .sparkline): return "Used % history"
        case (.gpu, .bar): return "Load bar"
        case (.gpu, .sparkline): return "Load history"
        case (.thermal, .sparkline): return "Peak history"
        case (.fan, .glyph): return "Fan symbol"
        case (.fan, .bar): return "Fan bars"
        case (.fan, .sparkline): return "RPM history"
        case (.network, .throughput): return "Up and down"
        case (.network, .sparkline): return "Two-way history"
        case (.network, .glyph): return "Activity arrows"
        case (.disk, .throughput): return "Read and write"
        case (.disk, .sparkline): return "Activity history"
        case (.disk, .glyph): return "Activity lights"
        case (.disk, .gauge): return "Storage ring"
        case (.disk, .text): return "Free space"
        case (.power, .text): return hasBattery ? "Charge and time" : "Power"
        case (.power, .sparkline): return "Power history"
        default: return title
        }
    }

    func pageSummary(hasBattery: Bool = true) -> String {
        switch (category, style) {
        case (.disk, .glyph): return "Light up with activity."
        case (.power, .text) where !hasBattery: return "Watts in use now."
        case (.power, .sparkline) where !hasBattery: return "Watts over time."
        default: return summary
        }
    }
}

extension MenuBarItemConfig {
    /// Such as "Load ring". A battery widget on a Mac without one keeps its old name.
    func pageTitle(hasBattery: Bool) -> String {
        WidgetCatalog.entry(for: category, style: style, hasBattery: hasBattery)?.pageTitle(hasBattery: hasBattery)
            ?? style.displayName(for: category, hasBattery: hasBattery)
    }

    /// Such as "Temperature, Thermometer, CPU".
    func spokenName(hasBattery: Bool) -> String {
        let name = category.displayName(hasBattery: hasBattery), title = pageTitle(hasBattery: hasBattery)
        let sensor = source.flatMap { $0 == .peak ? nil : $0.sentenceName }
        return ([name] + [title == name ? nil : title, sensor].compactMap { $0 }).joined(separator: ", ")
    }

    /// Whether the name beside it can be turned on and off. The others always say what they are, or never.
    var canShowName: Bool { [.gauge, .sparkline, .cells].contains(style) }
    var canChooseSensor: Bool { category == .thermal && [.text, .glyph].contains(style) }
}

extension MetricSource {
    /// In a sentence, such as "Follow the hottest sensor".
    var sentenceName: String {
        switch self {
        case .peak: return "hottest sensor"
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "memory"
        case .ssd: return "storage"
        case .battery: return "battery"
        }
    }
}
