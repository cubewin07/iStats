import CoreGraphics

/// Where the drives stand in the disk picture, inside a space of 392 × 132 points. The board `A-Disk` has one external
/// drive. Without one the startup drive gets the whole width; several share a column. A low screen gives less height,
/// and then room for fewer of them.
public struct DriveArrangement: Equatable, Hashable, Sendable {
    /// On the board.
    public static let fullSize = CGSize(width: 392, height: 132)
    /// More do not fit in a legible size. A line counts the others, and Volumes lists them all.
    public static let mostExternals = 3
    static let gap: CGFloat = 8
    private static let rowGap: CGFloat = 6
    /// A row with a name and a size.
    private static let smallestRow: CGFloat = 24

    public let size: CGSize

    public let startup: CGRect
    /// Upright when there is one, lying when there are several.
    public let externals: [CGRect]
    public let hiddenCount: Int
    /// The line that says how many are left out.
    public let countLine: CGRect?

    public init(externalCount: Int, height: CGFloat = fullSize.height) {
        size = CGSize(width: Self.fullSize.width, height: height)
        let count = max(0, externalCount)
        func rows(in height: CGFloat) -> Int {
            min(Self.mostExternals, max(1, Int((height + Self.rowGap) / (Self.smallestRow + Self.rowGap))))
        }
        let shown = count <= rows(in: height) ? count : rows(in: height - 18)
        hiddenCount = count - shown
        guard shown > 0 else {
            startup = CGRect(origin: .zero, size: size)
            externals = []
            countLine = nil
            return
        }
        let column: CGFloat = count == 1 ? 122 : 156
        startup = CGRect(x: 0, y: 0, width: size.width - column - Self.gap, height: size.height)
        let left = startup.maxX + Self.gap
        let line: CGFloat = hiddenCount > 0 ? 18 : 0
        let gap = Self.rowGap
        let height = ((size.height - line - gap * CGFloat(shown - 1)) / CGFloat(shown)).rounded(.down)
        externals = (0..<shown).map { CGRect(x: left, y: CGFloat($0) * (height + gap), width: column, height: height) }
        countLine = hiddenCount > 0 ? CGRect(x: left, y: size.height - 16, width: column, height: 16) : nil
    }
}
