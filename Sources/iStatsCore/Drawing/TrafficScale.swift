import Foundation

/// One scale for downloads above a line and uploads below it, so that the same height is the same speed.
/// The measures are those of the board `A-Network`: 20 MB/s down and 5 up put the line at 104 of 126 points.
public struct TrafficScale: Equatable, Sendable {
    public static let height = 126.0
    /// Where the labelled speed is. Its label has the space above.
    public static let top = 24.0
    static let bottom = 2.0
    /// The curve may pass the labelled speed by this much before the next one is taken.
    static let allowance = 1.05
    /// Neither side gets less than this share of the other, so that a quiet side stays visible.
    static let smallestShare = 0.25

    /// The speed at `top`, a round number.
    public let topSpeed: Double
    /// Where both sides meet.
    public let baseline: Double
    public let pointsPerUnit: Double

    /// - Parameters:
    ///   - down: The fastest download on show, in the unit on show, such as bits per second.
    ///   - base: 1000 or 1024, so that the number is round in the unit it is written in.
    ///   - quietest: An idle connection must not look busy, so the scale never shows less than this.
    public init(down: Double, up: Double, base: Double = 1000, quietest: Double = 100_000) {
        func usable(_ value: Double) -> Double { value.isFinite ? max(0, value) : 0 }
        let (down, up) = (usable(down), usable(up))
        let least = max(quietest, 1)
        var above = Self.round(max(least, down / Self.allowance), base: base)
        let below = max(Self.round(max(least * Self.smallestShare, up), base: base), above * Self.smallestShare)
        above = max(above, Self.round(below * Self.smallestShare, base: base))
        topSpeed = above
        pointsPerUnit = (Self.height - Self.top - Self.bottom) / (above + below)
        baseline = Self.top + above * pointsPerUnit
    }

    /// The next round number, at least `value`.
    static func round(_ value: Double, base: Double) -> Double {
        guard value > 0, value.isFinite, base > 1 else { return 1 }
        var unit = 1.0
        while value / unit >= base { unit *= base }
        let inUnit = value / unit
        let power = pow(10, floor(log10(inUnit)))
        let step = [1, 1.5, 2, 3, 4, 5, 6, 8, 10].first { $0 * power >= inUnit * (1 - 1e-9) } ?? 10
        return min(step * power, base) * unit
    }

    /// Distance from the baseline.
    public func length(_ speed: Double) -> Double { max(0, speed) * pointsPerUnit }
}
