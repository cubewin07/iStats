import Foundation

/// The moment a panel shows. Pointing at one chart sets it, and every number and picture of the panel follows.
/// Keep one per open panel.
public struct ScrubModel: Sendable, Equatable {
    /// Nil is now.
    public private(set) var moment: TimeInterval?
    /// The chart under the pointer. Moving straight from one chart to another can report the new one before the old
    /// one is left, and that must not return the panel to now.
    public private(set) var chart: String?

    public var isNow: Bool { moment == nil }

    public init() {}

    /// Snaps to the nearest reading. In a gap the moment is the time pointed at, which has no reading. Beyond either
    /// end it is the first or the last reading. A chart without readings changes nothing.
    /// - Parameters:
    ///   - points: Oldest first.
    ///   - longestGap: As for `SmoothCurve`.
    public mutating func point(
        at timestamp: TimeInterval, on chart: String, points: [ChartPoint], longestGap: TimeInterval
    ) {
        let points = points.filter(Self.isUsable)
        guard timestamp.isFinite, let first = points.first, let last = points.last else { return }
        let time = min(max(timestamp, first.timestamp), last.timestamp)
        moment = Self.nearest(to: time, in: points, longestGap: longestGap)?.timestamp ?? time
        self.chart = chart
    }

    /// Moves by readings, for the arrow keys. Stops at the first one; past the last one is now.
    public mutating func step(by count: Int, on chart: String, points: [ChartPoint]) {
        let points = points.filter(Self.isUsable)
        guard count != 0, !points.isEmpty else { return }
        // From now, one step back is the reading before the last, which is already on show.
        var index = points.count - 1
        if let moment {
            index = count > 0
                ? points.lastIndex { $0.timestamp <= moment } ?? -1
                : points.firstIndex { $0.timestamp >= moment } ?? points.count
        } else if count > 0 {
            return
        }
        // Bounded first, so that no count can overflow.
        let target = index + min(max(count, -points.count - 1), points.count + 1)
        guard target < points.count else { return reset() }
        moment = points[max(0, target)].timestamp
        self.chart = chart
    }

    /// Returns to now, unless the pointer is already on another chart.
    public mutating func leave(_ chart: String) {
        if self.chart == chart { reset() }
    }

    /// Returns to now, for example when the tab changes or the panel closes.
    public mutating func reset() {
        moment = nil
        chart = nil
    }

    /// The stored reading at the moment, from any series of the panel. Nil if nothing was recorded then, also when
    /// the moment has become older than the series.
    /// - Parameters:
    ///   - points: Oldest first.
    ///   - longestGap: That of this series, which may be read less often than the chart under the pointer.
    public func reading(in points: [ChartPoint], longestGap: TimeInterval) -> ChartPoint? {
        guard let moment else { return points.last(where: Self.isUsable) }
        return Self.nearest(to: moment, in: points.filter(Self.isUsable), longestGap: longestGap)
    }

    private static func isUsable(_ point: ChartPoint) -> Bool {
        point.timestamp.isFinite && point.value.isFinite
    }

    /// Half the longest gap on either side, so every moment on a drawn line has a reading. Halfway between two, the
    /// later one counts.
    private static func nearest(to time: TimeInterval, in points: [ChartPoint], longestGap: TimeInterval) -> ChartPoint? {
        let after = points.first { $0.timestamp >= time }
        let before = points.last { $0.timestamp < time }
        let nearest = [after, before].compactMap { $0 }.min { abs($0.timestamp - time) < abs($1.timestamp - time) }
        return nearest.flatMap { abs($0.timestamp - time) <= longestGap / 2 ? $0 : nil }
    }
}
