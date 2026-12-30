import Foundation

/// Fan speed against heat as plain geometry: the calm line, what is only a guess, the stretch in use and the zones.
public struct FanPlot: Sendable, Equatable {
    /// The axis of the picture, and a little more, so that the line leaves the panel at both sides.
    public static let axis = 30.0...100.0
    static let drawn = 25.0...105.0
    /// The top without a known range.
    static let usualTop = 6_000.0

    /// Where the second and third zone begin.
    public let audible: Double
    public let loud: Double
    /// The speed at the top of the picture.
    public let top: Double
    /// Slowest and fastest speed of all fans together. Nil if no fan reports it.
    public let range: ClosedRange<Double>?
    /// The heat that the recent readings used.
    public let used: ClosedRange<Double>?

    /// A piece of the line that is either measured or guessed.
    public struct Stretch: Sendable, Equatable {
        public let celsius: ClosedRange<Double>
        public let isGuess: Bool
    }

    public let stretches: [Stretch]
    /// Celsius and RPM.
    public let line: [LiveChartMath.CubicSegment]

    /// - Parameter since: Heat seen after this is "in use".
    public init(curve: FanCurve, fans: [FanReading], since: Date) {
        let ranges = fans.compactMap { fan -> ClosedRange<Double>? in
            guard let low = fan.minRPM, let high = fan.maxRPM, low >= 0, high > low else { return nil }
            return Double(low)...Double(high)
        }
        // Of all fans, so that the zones stay where they are when another fan becomes the fastest.
        let range = ranges.dropFirst().reduce(ranges.first) { all, one in
            all.map { min($0.lowerBound, one.lowerBound)...max($0.upperBound, one.upperBound) }
        }
        let limits = FanNoiseZone.limits(minRPM: range.map { Int($0.lowerBound) }, maxRPM: range.map { Int($0.upperBound) })
        let points = curve.line(over: Self.drawn, every: FanCurve.stepCelsius, fanRange: range)
        self.init(
            points: zip(points, Self.calm(points.map(\.rpm))).map { .init(celsius: $0.celsius, rpm: $1, isGuess: $0.isGuess) }, used: curve.usedRange(since: since),
            range: range, limits: limits, fastest: Double(fans.map(\.rpm).max() ?? 0))
    }

    /// For a line that was not learned, such as those of the boards.
    public init(points: [FanCurve.Point], used: ClosedRange<Double>?, range: ClosedRange<Double>?, limits: (audible: Double, loud: Double), fastest: Double) {
        line = SmoothCurve.segments(points.map { .init(x: $0.celsius, y: $0.rpm) })
        audible = limits.audible
        loud = limits.loud
        self.range = range
        // In large steps, so that the fixed part of the picture hardly ever changes.
        let usual = range.map { ($0.upperBound / 500).rounded(.up) * 500 } ?? Self.usualTop
        let highest = max(fastest, points.map(\.rpm).max() ?? 0)
        top = highest <= usual ? usual : (highest / 1_500).rounded(.up) * 1_500

        var stretches: [Stretch] = []
        for (from, to) in zip(points, points.dropFirst()) {
            let isGuess = from.isGuess || to.isGuess
            if let last = stretches.last, last.isGuess == isGuess {
                stretches[stretches.count - 1] = Stretch(celsius: last.celsius.lowerBound...to.celsius, isGuess: isGuess)
            } else {
                stretches.append(Stretch(celsius: from.celsius...to.celsius, isGuess: isGuess))
            }
        }
        self.stretches = stretches
        if let used, let first = line.first?.start.x, let last = line.last?.end.x, used.lowerBound < last, used.upperBound > first {
            self.used = max(used.lowerBound, first)...min(used.upperBound, last)
        } else {
            self.used = nil
        }
    }

    /// Readings of neighbouring steps averaged, so that the line does not tremble. It keeps both ends.
    /// Rounded to 10 RPM, less than a pixel: a line that did not change to the eye is not drawn again.
    static func calm(_ values: [Double]) -> [Double] {
        values.indices.map { index in
            let reach = min(3, index, values.count - 1 - index)
            var sum = 0.0, weights = 0.0
            for offset in -reach...reach {
                let weight = exp(-Double(offset * offset) / (2 * 1.5 * 1.5))
                sum += values[index + offset] * weight
                weights += weight
            }
            return (sum / weights / 10).rounded() * 10
        }
    }

    /// The speed on the line. Nil where it is not known.
    public func speed(at celsius: Double) -> FanCurve.Speed? {
        LiveChartMath.yPosition(atX: celsius, on: line).map { rpm in
            FanCurve.Speed(rpm: rpm, isGuess: stretches.first { $0.celsius.contains(celsius) }?.isGuess ?? true)
        }
    }

    public func zone(rpm: Double) -> FanNoiseZone { rpm < audible ? .quiet : rpm < loud ? .audible : .loud }

    /// 0 at the bottom, 1 at the top.
    public func height(rpm: Double) -> Double { min(1, max(0, rpm / top)) }
}
