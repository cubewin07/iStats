import CoreGraphics

/// How a Cutaway panel divides its height between the picture at the top and the cards below it.
///
/// A panel that is not as high as it should be gives up height in this order: the picture shrinks to its small
/// size, then the cards get lower and scroll, and last the picture leaves and only the headline stays.
/// A strip takes its place from the cards, as on `A-CPU-Paused`, so the picture stays as it is.
public struct StageLayout: Sendable, Equatable {
    /// The height of a picture with its header, from the boards in `reference/source`.
    public struct Picture: Sendable, Equatable {
        /// On Now, in a panel of the normal height.
        public let full: CGFloat
        /// On the other tabs, where only the headline stays.
        public let headline: CGFloat
        /// The lowest drawing below the headline, compared with the full one.
        public let smallScale: CGFloat

        init(full: CGFloat, headline: CGFloat, smallScale: CGFloat = StageLayout.smallScale) {
            self.full = full
            self.headline = headline
            self.smallScale = smallScale
        }

        public static func of(_ destination: PanelDestination, hasBattery: Bool = true, hasFans: Bool = true) -> Picture {
            switch destination {
            // Overview has no headline above its picture, only the header.
            case .overview: return Picture(full: 446, headline: 46)
            case .category(.cpu): return Picture(full: 384, headline: 116, smallScale: 0.6)
            case .category(.memory): return Picture(full: 322, headline: 116)
            case .category(.gpu): return Picture(full: 348, headline: 116)
            // The headline shares its space with the scale.
            case .category(.thermal): return Picture(full: 430, headline: 154)
            case .category(.fan): return Picture(full: hasFans ? 380 : 424, headline: 116)
            case .category(.network): return Picture(full: 372, headline: 124)
            case .category(.disk): return Picture(full: 330, headline: 116)
            case .category(.power): return Picture(full: hasBattery ? 377 : 372, headline: 116, smallScale: hasBattery ? 0.6 : StageLayout.smallScale)
            }
        }

        var small: CGFloat { (headline + (full - headline) * smallScale).rounded() }
    }

    /// The tab pill with the 8 pt above it.
    public static let tabsHeight: CGFloat = 42
    /// The floating bar with the 2 pt above and 10 pt below it.
    public static let bottomBarHeight: CGFloat = 66
    /// An alert or "Paused", with its margins. Never both at once.
    public static let stripHeight: CGFloat = 50

    // Product choices, not technical limits. No board shows a panel this low.
    /// The small size of a picture below its headline, unless the picture has its own. The CPU needs more: two rows
    /// of cells with a name, a number and a curve. So does the battery: its charge would cover the chart.
    public static let smallScale: CGFloat = 0.5
    /// The heading and the chart of the first card. With less, there is nothing to read before scrolling.
    public static let minimumCards: CGFloat = 110

    /// The lowest panel in which every picture's headline, a strip and the smallest card area fit.
    public static let minimumHeight: CGFloat = 154 + stripHeight + tabsHeight + minimumCards + bottomBarHeight

    /// The picture with its header.
    public let picture: CGFloat
    /// The area that scrolls.
    public let cards: CGFloat
    /// The height of the drawing below the headline, compared with its full size. Nil when only the headline shows.
    public let pictureScale: CGFloat?
    /// The whole panel. More than the available height if even the smallest layout does not fit.
    public let height: CGFloat

    /// Nil without a usable height.
    /// - Parameter hasStrip: An alert or "Paused" above the tabs.
    public init?(
        for destination: PanelDestination, tab: PopoverTab = .overview, availableHeight: CGFloat,
        hasStrip: Bool = false, hasBattery: Bool = true, hasFans: Bool = true
    ) {
        guard availableHeight.isFinite, availableHeight > 0 else { return nil }
        let normal = PanelMetrics.cutaway.maximumHeight
        let available = min(availableHeight.rounded(.down), normal)
        let size = Picture.of(destination, hasBattery: hasBattery, hasFans: hasFans)

        // Overview and the Fans panel of a Mac without fans are a single page.
        let hasTabs = destination != .overview && (destination != .category(.fan) || hasFans)
        let bars = (hasTabs ? Self.tabsHeight : 0) + Self.bottomBarHeight + (hasStrip ? Self.stripHeight : 0)
        // Temperature needs its map on Sensors, where a part is selected.
        let wantsPicture = !hasTabs || tab == .overview || (tab == .detail && destination == .category(.thermal))
        // What the cards get in a panel of the normal height.
        let normalCards = normal - size.full - bars

        var picture = size.headline
        if wantsPicture {
            let shrunk = min(size.full, max(size.small, available - bars - normalCards))
            if available - bars - shrunk >= Self.minimumCards { picture = shrunk }
        }
        self.picture = picture
        cards = max(Self.minimumCards, available - bars - picture)
        pictureScale = picture > size.headline ? (picture - size.headline) / (size.full - size.headline) : nil
        height = picture + bars + cards
    }
}
