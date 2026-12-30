import CoreGraphics

/// Where the drives stand in the disk picture, inside a space of 392 × 132 points. The board `A-Disk` has one external
/// drive. Without one the startup drive gets the whole width; several share a column.
public struct DriveArrangement: Equatable, Hashable, Sendable {
    public static let size = CGSize(width: 392, height: 132)
    /// More do not fit in a legible size. A line counts the others, and Volumes lists them all.
    public static let mostExternals = 3
    static let gap: CGFloat = 8

    public let startup: CGRect
    /// Upright when there is one, lying when there are several.
    public let externals: [CGRect]
    public let hiddenCount: Int
    /// The line that says how many are left out.
    public let countLine: CGRect?

    public init(externalCount: Int) {
        let count = max(0, externalCount), shown = min(count, Self.mostExternals)
        hiddenCount = count - shown
        guard shown > 0 else {
            startup = CGRect(origin: .zero, size: Self.size)
            externals = []
            countLine = nil
            return
        }
        let column: CGFloat = shown == 1 ? 122 : 156
        startup = CGRect(x: 0, y: 0, width: Self.size.width - column - Self.gap, height: Self.size.height)
        let left = startup.maxX + Self.gap
        let line: CGFloat = hiddenCount > 0 ? 18 : 0
        let gap: CGFloat = 6
        let height = ((Self.size.height - line - gap * CGFloat(shown - 1)) / CGFloat(shown)).rounded(.down)
        externals = (0..<shown).map { CGRect(x: left, y: CGFloat($0) * (height + gap), width: column, height: height) }
        countLine = hiddenCount > 0 ? CGRect(x: left, y: Self.size.height - 16, width: column, height: 16) : nil
    }
}
