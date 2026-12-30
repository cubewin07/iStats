import Foundation

/// The lowest, average, highest and latest reading of a stretch of history. Each is a reading of the series, so the
/// number of a pin is the number under the pointer there. Only the average is worked out.
public struct HistoryPins: Hashable, Sendable {
    public let lowest: ChartPoint
    public let highest: ChartPoint
    public let now: ChartPoint
    public let average: Double
    /// The reading nearest to the average.
    public let nearAverage: ChartPoint

    /// - Parameter points: Oldest first.
    /// - Returns: Nil without a reading.
    public init?(_ points: [ChartPoint]) {
        let points = points.filter { $0.timestamp.isFinite && $0.value.isFinite }
        guard let last = points.last else { return nil }
        // Of equal ones the first, like the drawings.
        lowest = points.reduce(last) { $1.value < $0.value || ($1.value == $0.value && $1.timestamp < $0.timestamp) ? $1 : $0 }
        highest = points.reduce(last) { $1.value > $0.value || ($1.value == $0.value && $1.timestamp < $0.timestamp) ? $1 : $0 }
        now = last
        let average = points.reduce(0) { $0 + $1.value } / Double(points.count)
        self.average = average
        nearAverage = points.reduce(last) { abs($1.value - average) < abs($0.value - average) ? $1 : $0 }
    }
}

/// What a History chart needs to know beyond its readings.
public enum HistorySeries {
    /// With nobody at the Mac iStats reads every 30 seconds, and three of those may pass before the line breaks.
    public static let longestGap: TimeInterval = 90
    /// Averages of one minute.
    public static let longestMinuteGap: TimeInterval = 180

    /// The times between two readings where nothing was recorded.
    ///
    /// iStats reads more slowly while no panel is open or nobody is there. A longer time between readings is no gap if
    /// the one before or after it is about as long.
    /// - Parameters:
    ///   - points: Oldest first.
    ///   - interval: The time between two readings while a panel is open.
    public static func breaks(in points: [ChartPoint], interval: TimeInterval) -> [TimeInterval] {
        guard points.count > 1 else { return [] }
        let steps = zip(points, points.dropFirst()).map { $1.timestamp - $0.timestamp }
        return steps.indices.compactMap { index in
            let step = steps[index]
            guard step > SmoothCurve.longestGap(interval: interval) else { return nil }
            let neighbours = [index - 1, index + 1].filter(steps.indices.contains).map { steps[$0] }
            if step <= longestGap, neighbours.contains(where: { step <= $0 * 1.5 && $0 <= step * 1.5 }) { return nil }
            return points[index].timestamp + step / 2
        }
    }

    /// The readings just before and just after a moment, or the one at the end. `ScrubModel` finds the same one
    /// in them as in the whole series, and the pointer asks at every move.
    /// - Parameter points: Oldest first, all finite.
    public static func near(_ moment: TimeInterval, in points: [ChartPoint]) -> [ChartPoint] {
        var low = 0, high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].timestamp < moment { low = middle + 1 } else { high = middle }
        }
        return Array(points[max(0, low - 1)..<min(points.count, low + 1)])
    }

    /// The curve with a gap at each of `breaks`.
    public static func curve(_ points: [ChartPoint], breaks: [TimeInterval], longestGap: TimeInterval, bucketSeconds: TimeInterval?) -> SmoothCurve {
        SmoothCurve(
            points: points + breaks.map { ChartPoint(timestamp: $0, value: .nan) }, longestGap: longestGap, bucketSeconds: bucketSeconds)
    }

    /// The minute averages of a long range, ending with the latest reading itself.
    public static func minutes(_ buckets: [BucketPoint], latest: ChartPoint?) -> [ChartPoint] {
        let minutes = buckets.map { ChartPoint(timestamp: $0.timestamp, value: $0.mean) }
        guard let latest else { return minutes }
        return minutes.filter { $0.timestamp < latest.timestamp } + [latest]
    }

    /// The top of a scale: the next round number above the highest reading, and never below `least`.
    public static func top(_ highest: Double, least: Double, base: Double = 1000) -> Double {
        TrafficScale.round(max(least, highest.isFinite ? highest : 0), base: base)
    }

    /// The first of some usual sizes that is enough, or the next round number.
    public static func top(_ highest: Double, of sizes: [Double]) -> Double {
        sizes.first { $0 >= highest } ?? top(highest, least: 1)
    }
}
