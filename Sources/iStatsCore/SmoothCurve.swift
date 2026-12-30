import Foundation

/// The one curve of every Cutaway chart. It goes through each reading exactly and never above or below the two
/// readings it connects, so a peak in the drawing is always a peak that was read.
///
/// For drawing only: the number under the pointer is the stored reading (`ScrubModel`).
public struct SmoothCurve: Sendable, Equatable {
    /// Readings without a gap between them. One alone has no segments: draw a dot.
    public struct Run: Sendable, Equatable {
        public let points: [ChartPoint]
        /// In seconds and the reading's own unit. Scaling and moving them to the screen keeps the curve exact.
        public let segments: [LiveChartMath.CubicSegment]
    }

    /// Oldest first. Between two runs nothing was recorded, so nothing is drawn.
    public let runs: [Run]

    /// How many intervals may pass without a reading before the line breaks. One late or lost reading is no gap.
    /// The older charts use the same number.
    public static let intervalsBeforeGap = 3.0

    public static func longestGap(interval: TimeInterval) -> TimeInterval {
        interval * intervalsBeforeGap
    }

    /// - Parameters:
    ///   - points: In any order. A value that is not a number is a gap. Of two readings at one time the later counts.
    ///   - longestGap: The longest time between two readings that belong together.
    ///   - bucketSeconds: Draws at most the lowest and the highest reading of each stretch this long, for charts with
    ///     more readings than pixels. Stretches follow the clock, so old parts keep their shape as time moves on.
    public init(points: [ChartPoint], longestGap: TimeInterval, bucketSeconds: TimeInterval? = nil) {
        let ordered = points.enumerated().filter { $0.element.timestamp.isFinite }
            .sorted { ($0.element.timestamp, $0.offset) < ($1.element.timestamp, $1.offset) }.map(\.element)

        var groups: [[ChartPoint]] = []
        var group: [ChartPoint] = []
        func close() {
            if !group.isEmpty { groups.append(group) }
            group = []
        }
        for point in ordered {
            guard point.value.isFinite else { close(); continue }
            if let last = group.last {
                if point.timestamp == last.timestamp {
                    group.removeLast()
                } else if !(point.timestamp - last.timestamp <= longestGap) {
                    close()
                }
            }
            group.append(point)
        }
        close()

        runs = groups.map { group in
            let points = Self.thinned(group, bucketSeconds: bucketSeconds)
            return Run(points: points, segments: Self.segments(points.map { .init(x: $0.timestamp, y: $0.value) }))
        }
    }

    /// The height of the drawn curve, for a dot that sits on it. Nil in a gap and outside the readings.
    public func height(at timestamp: TimeInterval) -> Double? {
        guard let run = runs.last(where: {
            $0.points[0].timestamp <= timestamp && timestamp <= $0.points[$0.points.count - 1].timestamp
        }) else { return nil }
        return run.points.last { $0.timestamp == timestamp }?.value
            ?? LiveChartMath.yPosition(atX: timestamp, on: run.segments)
    }

    /// Curves through points whose x rises, for charts that are not about time.
    ///
    /// Unlike `LiveChartMath.smoothSegments`, the slope at each point is settled once and used on both sides, so a
    /// sharp peak has no kink. This is the curve of the drawings (`mono` in `lib.js`), extended to uneven distances.
    public static func segments(_ points: [LiveChartMath.Point2D]) -> [LiveChartMath.CubicSegment] {
        guard points.count >= 2 else { return [] }
        let widths = zip(points, points.dropFirst()).map { $1.x - $0.x }
        guard widths.allSatisfy({ $0 > 0 && $0.isFinite }), points.allSatisfy({ $0.y.isFinite }) else { return [] }
        let rises = zip(points, points.dropFirst()).enumerated().map { ($1.1.y - $1.0.y) / widths[$0] }

        // Flat at every peak and dip; elsewhere at most three times the gentler side, which rules out overshoot.
        var slopes = [rises[0]]
        for index in rises.indices.dropFirst() {
            let (before, after) = (rises[index - 1], rises[index])
            guard before.sign == after.sign, before != 0, after != 0 else { slopes.append(0); continue }
            let first = 2 * widths[index] + widths[index - 1]
            let second = widths[index] + 2 * widths[index - 1]
            slopes.append((first + second) / (first / before + second / after))
        }
        slopes.append(rises[rises.count - 1])

        return widths.indices.map { index in
            let (start, end, third) = (points[index], points[index + 1], widths[index] / 3)
            let range = min(start.y, end.y)...max(start.y, end.y)
            // The clamp only removes rounding errors.
            func control(_ x: Double, _ y: Double) -> LiveChartMath.Point2D {
                .init(x: x, y: min(max(y, range.lowerBound), range.upperBound))
            }
            return .init(
                start: start,
                control1: control(start.x + third, start.y + slopes[index] * third),
                control2: control(end.x - third, end.y - slopes[index + 1] * third),
                end: end
            )
        }
    }

    /// Keeps the lowest and highest reading of each stretch, and always the first and the last.
    private static func thinned(_ points: [ChartPoint], bucketSeconds: TimeInterval?) -> [ChartPoint] {
        guard let bucketSeconds, bucketSeconds.isFinite, bucketSeconds > 0, points.count > 2 else { return points }
        var kept = [0]
        var start = 0
        func bucket(_ index: Int) -> Double { (points[index].timestamp / bucketSeconds).rounded(.down) }
        while start < points.count {
            var (end, low, high) = (start, start, start)
            while end < points.count, bucket(end) == bucket(start) {
                if points[end].value < points[low].value { low = end }
                if points[end].value > points[high].value { high = end }
                end += 1
            }
            for index in [min(low, high), max(low, high)] where index > kept[kept.count - 1] { kept.append(index) }
            start = end
        }
        if kept[kept.count - 1] != points.count - 1 { kept.append(points.count - 1) }
        return kept.map { points[$0] }
    }
}
