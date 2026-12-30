import Foundation

/// A noisy series as a calm line, in shares of a stretch of time (`gs` in `lib.js`). Neighbouring readings are averaged,
/// so the line can be lower than a short peak; the number under the pointer stays the stored reading (`ScrubModel`).
///
/// It ends exactly at the last reading. Nothing is drawn where nothing was recorded.
public struct CalmCurve: Equatable, Sendable {
    /// Points without a gap between them, `x` from 0 (start) to 1 (end). One alone is a dot.
    public let runs: [[LiveChartMath.Point2D]]

    /// - Parameters:
    ///   - points: In any order.
    ///   - steps: How many equal steps the stretch has. Steps follow the clock, so old parts keep their shape.
    ///   - spread: How far the averaging reaches, in steps.
    ///   - easing: Over how many steps the line approaches the last reading, 0 for not at all.
    public init(
        points: [ChartPoint], from start: Date, to end: Date, steps: Int, longestGap: TimeInterval,
        spread: Double = 1.5, easing: Int = 9
    ) {
        let (first, last) = (start.timeIntervalSince1970, end.timeIntervalSince1970)
        guard last > first, steps > 0, spread > 0 else { runs = []; return }
        let step = (last - first) / Double(steps)
        // One step more on the left, so that the line enters from outside.
        let known = points.filter { $0.timestamp >= first - step && $0.timestamp <= last }
        let recorded = SmoothCurve(points: known, longestGap: longestGap).runs.map(\.points)
        runs = recorded.enumerated().map { index, run in
            Self.averaged(run, step: step, spread: spread * step, easing: index == recorded.count - 1 ? easing : 0)
                .map { .init(x: ($0.timestamp - first) / (last - first), y: $0.value) }
        }
    }

    private static func averaged(_ run: [ChartPoint], step: Double, spread: Double, easing: Int) -> [ChartPoint] {
        guard let first = run.first, let last = run.last, last.timestamp > first.timestamp else { return run }
        var times = [first.timestamp]
        var next = (first.timestamp / step).rounded(.down) * step + step
        while next < last.timestamp - step / 2 {
            if next > first.timestamp + step / 2 { times.append(next) }
            next += step
        }
        var from = 0
        var line = times.map { time -> ChartPoint in
            while run[from].timestamp < time - 3 * spread { from += 1 }
            var sum = 0.0, weights = 0.0
            for reading in run[from...] {
                let distance = (reading.timestamp - time) / spread
                guard distance < 3 else { break }
                let weight = exp(-distance * distance / 2)
                sum += reading.value * weight
                weights += weight
            }
            // Readings further apart than the averaging leave no weight: the straight way between them.
            let value = weights > 0.05 ? sum / weights : between(run, time)
            guard easing > 0 else { return ChartPoint(timestamp: time, value: value) }
            let near = max(0, 1 - (last.timestamp - time) / step / Double(easing))
            let ease = near * near * (3 - 2 * near)
            return ChartPoint(timestamp: time, value: value * (1 - ease) + last.value * ease)
        }
        line.append(last)
        return line
    }

    private static func between(_ run: [ChartPoint], _ time: Double) -> Double {
        guard let after = run.firstIndex(where: { $0.timestamp >= time }) else { return run[run.count - 1].value }
        guard after > 0 else { return run[0].value }
        let (a, b) = (run[after - 1], run[after])
        return a.value + (b.value - a.value) * (time - a.timestamp) / (b.timestamp - a.timestamp)
    }

    /// The height of the drawn line. Nil in a gap and outside the readings.
    public func height(at x: Double) -> Double? {
        for run in runs {
            guard let first = run.first, let last = run.last, x >= first.x, x <= last.x else { continue }
            if run.count == 1 { return first.y }
            return LiveChartMath.yPosition(atX: x, on: SmoothCurve.segments(run))
        }
        return nil
    }
}
