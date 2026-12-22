import Foundation

/// One timestamped value on a popover trend chart.
public struct TrendPoint: Sendable, Equatable {
    public let date: Date
    public let value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// Pure helpers behind the popover trend charts. No UI or OS dependency.
public enum TrendMath {

    /// The sample under a horizontal pointer position.
    ///
    /// Charts are right-aligned: the newest sample sits on the trailing edge and a partly
    /// filled buffer leaves blank space on the leading side.
    /// - Returns: The nearest index, or `nil` if there is no data or the pointer is over the
    ///   blank leading space (more than half a step before the oldest sample).
    public static func sampleIndex(atX x: Double, width: Double, count: Int, capacity: Int) -> Int? {
        guard count > 0, width > 0, x.isFinite else { return nil }
        let step = width / Double(max(capacity - 1, 1))
        let startX = width - Double(count - 1) * step
        let raw = ((x - startX) / step).rounded()
        guard raw >= 0 else { return nil }
        return min(Int(raw), count - 1)
    }

    /// The real time span a full chart covers.
    ///
    /// Uses the recorded timestamps once the buffer is full, so the label stays right after the
    /// refresh interval changes. Until then it is the span the buffer will cover when full.
    public static func windowDuration(points: [TrendPoint], capacity: Int, interval: TimeInterval) -> TimeInterval {
        if points.count >= capacity, let first = points.first, let last = points.last {
            let span = last.date.timeIntervalSince(first.date)
            if span > 0 { return span }
        }
        return max(0, Double(capacity) * interval)
    }

    /// Mean of the values, or `nil` when there are none.
    public static func average(_ points: [TrendPoint]) -> Double? {
        guard !points.isEmpty else { return nil }
        return points.reduce(0.0) { $0 + $1.value } / Double(points.count)
    }

    /// Change per minute between the start and end of the window, each smoothed over
    /// `smoothing` samples.
    /// - Returns: `nil` until there are two full, separate smoothing windows.
    public static func changePerMinute(_ points: [TrendPoint], smoothing: Int = 5) -> Double? {
        guard smoothing > 0, points.count >= smoothing * 2 else { return nil }
        let head = Array(points.prefix(smoothing))
        let tail = Array(points.suffix(smoothing))
        guard let from = average(head), let to = average(tail),
              let start = head.first?.date else { return nil }
        func meanOffset(_ slice: [TrendPoint]) -> TimeInterval {
            slice.reduce(0.0) { $0 + $1.date.timeIntervalSince(start) } / Double(slice.count)
        }
        let elapsed = meanOffset(tail) - meanOffset(head)
        guard elapsed > 0 else { return nil }
        return (to - from) / elapsed * 60.0
    }

    /// Compact duration such as "45s", "2 min", "2m 30s" or "1h 5m".
    public static func formatDuration(_ interval: TimeInterval) -> String {
        guard interval.isFinite, interval > 0 else { return "0s" }
        let total = Int(interval.rounded())
        if total < 60 { return "\(total)s" }
        if total < 3600 {
            let seconds = total % 60
            return seconds == 0 ? "\(total / 60) min" : "\(total / 60)m \(seconds)s"
        }
        let minutes = (total % 3600) / 60
        return minutes == 0 ? "\(total / 3600)h" : "\(total / 3600)h \(minutes)m"
    }
}
