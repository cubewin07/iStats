import Foundation

/// Curves of values that lie on top of each other, such as the apps of a stacked chart.
///
/// Each curve is a sum: the first layer, the first two, and so on. The highest one is therefore exactly the total.
/// Two curves never cross, also not between two readings, so no layer covers another.
public struct StackedCurve: Sendable, Equatable {
    public struct Moment: Sendable, Hashable {
        public let timestamp: TimeInterval
        /// The lowest layer first. The same number in every moment.
        public let values: [Double]

        public init(timestamp: TimeInterval, values: [Double]) {
            self.timestamp = timestamp
            self.values = values
        }

        public var total: Double { values.reduce(0, +) }
        /// The upper edge of every layer.
        var sums: [Double] {
            var sum = 0.0
            return values.map { sum += $0; return sum }
        }
    }

    /// Moments without a gap between them. One alone has no segments.
    public struct Run: Sendable, Equatable {
        public let moments: [Moment]
        /// The upper edge of every layer, the lowest first.
        public let edges: [[LiveChartMath.CubicSegment]]
    }

    public let runs: [Run]

    /// - Parameters:
    ///   - moments: Oldest first. One with a value that is not a number, or with another number of layers, is a gap.
    ///     Below 0 counts as 0.
    ///   - longestGap: As for `SmoothCurve`.
    public init(moments: [Moment], longestGap: TimeInterval) {
        let layers = moments.last?.values.count ?? 0
        var groups: [[Moment]] = []
        var isOpen = false
        for moment in moments {
            guard moment.timestamp.isFinite, moment.values.count == layers, moment.values.allSatisfy(\.isFinite) else { isOpen = false; continue }
            let clean = Moment(timestamp: moment.timestamp, values: moment.values.map { max(0, $0) })
            if isOpen, let last = groups.last?.last {
                guard clean.timestamp > last.timestamp else { continue }
                if clean.timestamp - last.timestamp <= longestGap {
                    groups[groups.count - 1].append(clean)
                    continue
                }
            }
            groups.append([clean])
            isOpen = true
        }
        runs = groups.map { group in
            let sums = group.map(\.sums)
            var edges: [[LiveChartMath.CubicSegment]] = []
            for layer in 0..<layers {
                let edge = SmoothCurve.segments(group.indices.map { .init(x: group[$0].timestamp, y: sums[$0][layer]) })
                edges.append(edges.last.map { Self.raised(edge, above: $0) } ?? edge)
            }
            return Run(moments: group, edges: edges)
        }
    }

    /// Both curves have their four points at the same times. If none of the upper ones is below its lower one, the
    /// curves cannot cross anywhere.
    private static func raised(_ edge: [LiveChartMath.CubicSegment], above lower: [LiveChartMath.CubicSegment]) -> [LiveChartMath.CubicSegment] {
        zip(edge, lower).map { upper, lower in
            .init(
                start: upper.start,
                control1: .init(x: upper.control1.x, y: max(upper.control1.y, lower.control1.y)),
                control2: .init(x: upper.control2.x, y: max(upper.control2.y, lower.control2.y)),
                end: upper.end)
        }
    }
}
