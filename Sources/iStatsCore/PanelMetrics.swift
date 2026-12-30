import CoreGraphics

/// The size of a panel's window in the old and the new interface.
public struct PanelMetrics: Sendable, Equatable {
    public let width: CGFloat
    public let minimumHeight: CGFloat
    public let maximumHeight: CGFloat
    public let cornerRadius: CGFloat

    /// The same values as `Instrument.Size` and `Instrument.Radius`. Goes with the old interface in 10.23.
    public static let instrument = PanelMetrics(width: 352, minimumHeight: 160, maximumHeight: 640, cornerRadius: 16)
    /// `design.md` §5.
    public static let cutaway = PanelMetrics(
        width: 420, minimumHeight: StageLayout.minimumHeight, maximumHeight: 788, cornerRadius: 18
    )

    public static func current(isCutaway: Bool) -> PanelMetrics {
        isCutaway ? cutaway : instrument
    }

    /// The panel's height for the height its content wants (old) or the screen offers (new). A height that is not a
    /// number gives the largest, because a panel needs some size.
    public func height(for wanted: CGFloat) -> CGFloat {
        guard !wanted.isNaN else { return maximumHeight }
        return min(max(wanted.rounded(.down), minimumHeight), maximumHeight)
    }
}
