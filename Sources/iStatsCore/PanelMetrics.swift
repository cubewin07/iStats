import CoreGraphics

/// The size of a panel's window in the old and the new interface.
public struct PanelMetrics: Sendable, Equatable {
    public let width: CGFloat
    public let minimumHeight: CGFloat
    public let maximumHeight: CGFloat
    public let cornerRadius: CGFloat
    /// Cutaway panels are solid (ADR 0019): glass would be blended again even below an opaque picture.
    public let isSolid: Bool
    /// The large panel is taller than a small screen. The old one keeps its height as before.
    public let fitsScreen: Bool

    /// The same values as `Instrument.Size` and `Instrument.Radius`. Goes with the old interface in 10.23.
    public static let instrument = PanelMetrics(width: 352, minimumHeight: 160, maximumHeight: 640, cornerRadius: 16, isSolid: false, fitsScreen: false)
    /// `design.md` §5.
    public static let cutaway = PanelMetrics(
        width: 420, minimumHeight: StageLayout.minimumHeight, maximumHeight: 788, cornerRadius: 18,
        isSolid: true, fitsScreen: true
    )

    public static func current(isCutaway: Bool) -> PanelMetrics {
        isCutaway ? cutaway : instrument
    }

    /// 6 pt below the menu bar and 8 at the bottom.
    public static let screenMargins: CGFloat = 14

    /// The panel's height for the height its content wants (old) or the screen offers (new). A height that is not a
    /// number gives the largest, because a panel needs some size.
    /// - Parameter visible: The part of the screen without menu bar and Dock.
    public func height(for wanted: CGFloat, on visible: CGRect? = nil) -> CGFloat {
        guard !wanted.isNaN else { return maximumHeight }
        guard fitsScreen else { return min(max(wanted, minimumHeight), maximumHeight) }
        let room = visible.map { min(maximumHeight, $0.height - Self.screenMargins) } ?? maximumHeight
        return max(min(wanted, room).rounded(.down), minimumHeight)
    }
}
