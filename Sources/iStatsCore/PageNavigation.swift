import Foundation

// Pure navigation rules for the one-page-per-category popover (ADR 0013).

extension MetricCategory {
    /// The page that presents this category. Fans are shown on the Thermals page.
    public var page: MetricCategory {
        self == .fan ? .thermal : self
    }

    public func pageTitle(hasBattery: Bool = true) -> String {
        self.page == .thermal ? "Thermals" : displayName(hasBattery: hasBattery)
    }
}

extension PanelDestination {
    /// The destination that actually has a page (`fan` becomes `thermal`).
    public var page: PanelDestination {
        guard let category else { return .overview }
        return .category(category.page)
    }

    /// Category pages listed on Overview, in order. Power is hidden on Macs without a battery.
    public static func pageCategories(enabled: Set<MetricCategory>, hasBattery: Bool = true) -> [MetricCategory] {
        let pages = Set(enabled.map(\.page))
        return MetricCategory.allCases.filter { pages.contains($0) && (hasBattery || $0 != .power) }
    }

    /// Overview followed by every category page; the order for number keys and arrows.
    public static func pages(enabled: Set<MetricCategory>, hasBattery: Bool = true) -> [PanelDestination] {
        [.overview] + pageCategories(enabled: enabled, hasBattery: hasBattery).map { .category($0) }
    }

    /// The neighbouring page, wrapping around.
    public func stepped(by offset: Int, in pages: [PanelDestination]) -> PanelDestination {
        guard !pages.isEmpty else { return self }
        guard let index = pages.firstIndex(of: page) else { return pages[0] }
        let count = pages.count
        return pages[((index + offset) % count + count) % count]
    }
}
