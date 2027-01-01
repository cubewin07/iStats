import Foundation

/// Fan speed against heat as plain geometry: the line, what of it was measured, and the zones.
public struct FanPlot: Sendable, Equatable {
    /// The axis of the picture, and a little more, so that the line leaves the panel at both sides.
    public static let axis = 30.0...100.0
    static let drawn = 25.0...105.0
    /// The scale of the boards, and where the fan drawn there begins and ends on it.
    private static let boardTop = 6_000.0
    private static let slowest = FanCurve.usualRange.lowerBound / boardTop
    private static let fastest = FanCurve.usualRange.upperBound / boardTop

    /// Where the second and third zone begin.
    public let audible: Double
    public let loud: Double
    /// A speed that no reading passes, for a scale that begins at 0.
    public let top: Double
    /// Slowest and fastest speed of all fans together. Nil if no fan reports it.
    public let range: ClosedRange<Double>?
    /// False while there is too little to say what is usual. Then the line is an estimate that goes through the reading.
    public let isLearned: Bool

    /// A piece of the line that is either measured or guessed.
    public struct Stretch: Sendable, Equatable {
        public let celsius: ClosedRange<Double>
        public let isGuess: Bool
    }

    public let stretches: [Stretch]
    /// Celsius and RPM.
    public let line: [LiveChartMath.CubicSegment]

    /// - Parameter celsius: The heat that the fans answer now (`SteadyHeat`).
    public init(curve: FanCurve, fans: [FanReading], celsius: Double?) {
        let ranges = fans.compactMap { fan -> ClosedRange<Double>? in
            guard let low = fan.minRPM, let high = fan.maxRPM, low >= 0, high > low else { return nil }
            return Double(low)...Double(high)
        }
        // Of all fans, so that the zones stay where they are when another fan becomes the fastest.
        let range = ranges.dropFirst().reduce(ranges.first) { all, one in
            all.map { min($0.lowerBound, one.lowerBound)...max($0.upperBound, one.upperBound) }
        }
        let limits = FanNoiseZone.limits(minRPM: range.map { Int($0.lowerBound) }, maxRPM: range.map { Int($0.upperBound) })
        let fastest = fans.map(\.rpm).max().map(Double.init)
        let now = celsius.flatMap { heat in fastest.map { FanCurve.Point(celsius: heat, rpm: $0) } }
        self.init(
            points: fans.isEmpty ? [] : curve.line(over: Self.drawn, fanRange: range, now: now), measured: curve.measured,
            range: range, limits: limits, fastest: fastest ?? 0, isLearned: curve.isReady)
    }

    /// For a line that was not learned, such as those of the boards.
    public init(
        points: [FanCurve.Point], measured: [ClosedRange<Double>], range: ClosedRange<Double>?, limits: (audible: Double, loud: Double),
        fastest: Double, isLearned: Bool
    ) {
        line = SmoothCurve.segments(points.map { .init(x: $0.celsius, y: $0.rpm) })
        audible = limits.audible
        loud = limits.loud
        self.range = range
        self.isLearned = isLearned
        let scale = range ?? FanCurve.usualRange
        let usual = scale.lowerBound + (scale.upperBound - scale.lowerBound) * (1 - Self.slowest) / (Self.fastest - Self.slowest)
        // In large steps, so that the scale hardly ever changes.
        top = fastest <= usual ? usual : (fastest / 1_500).rounded(.up) * 1_500

        var stretches: [Stretch] = []
        if let first = line.first?.start.x, let last = line.last?.end.x {
            var end = first
            for part in measured where part.upperBound > end && part.lowerBound < last {
                let low = max(part.lowerBound, end), high = min(part.upperBound, last)
                if low > end { stretches.append(Stretch(celsius: end...low, isGuess: true)) }
                stretches.append(Stretch(celsius: low...high, isGuess: false))
                end = high
            }
            if end < last { stretches.append(Stretch(celsius: end...last, isGuess: true)) }
        }
        self.stretches = stretches
    }

    /// The speed on the line. Nil where there is none.
    public func speed(at celsius: Double) -> FanCurve.Speed? {
        LiveChartMath.yPosition(atX: celsius, on: line).map { rpm in
            FanCurve.Speed(rpm: rpm, isGuess: !stretches.contains { !$0.isGuess && $0.celsius.contains(celsius) })
        }
    }

    public func zone(rpm: Double) -> FanNoiseZone { rpm < audible ? .quiet : rpm < loud ? .audible : .loud }

    /// 0 at the bottom, 1 at the top. The range of every fan has the place that the board gives to its own: it begins at 1,350 and
    /// ends at 5,900 on a scale of 6,000. So the zones are at the same places too. A fan at rest is at the bottom.
    public func height(rpm: Double) -> Double {
        let scale = range ?? FanCurve.usualRange
        if rpm < scale.lowerBound { return max(0, rpm / scale.lowerBound) * Self.slowest }
        let share = (rpm - scale.lowerBound) / (scale.upperBound - scale.lowerBound)
        return min(1, Self.slowest + share * (Self.fastest - Self.slowest))
    }
}
