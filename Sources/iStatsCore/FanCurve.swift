import Foundation

/// How the fans answer the heat, learned from what this Mac did while iStats ran. In memory only (ADR 0006).
public struct FanCurve: Sendable, Equatable {
    public static let stepCelsius = 2.0
    /// Fewer steps than this, 10 degrees, are not enough to call it a curve.
    public static let stepsNeeded = 5
    /// Readings outside this are sensor errors.
    static let plausibleCelsius = 0.0...130.0

    public struct Speed: Sendable, Equatable {
        public let rpm: Double
        /// True where this Mac has not been that hot or that cool yet. Draw it dashed and say "about".
        public let isGuess: Bool
    }

    /// One place on the line.
    public struct Point: Sendable, Equatable {
        public let celsius: Double
        public let rpm: Double
        public let isGuess: Bool

        public init(celsius: Double, rpm: Double, isGuess: Bool) {
            self.celsius = celsius
            self.rpm = rpm
            self.isGuess = isGuess
        }
    }

    private struct Step: Sendable, Equatable {
        var sum = 0.0
        var count = 0
        var lastSeen: Date
        var rpm: Double { sum / Double(count) }
    }

    private var steps: [Int: Step] = [:]

    public init() {}

    /// Adds the hottest reading and the speed of the fastest fan at the same moment. A fan that stands still counts.
    public mutating func record(celsius: Double, rpm: Double, at date: Date) {
        guard Self.plausibleCelsius.contains(celsius), rpm.isFinite, rpm >= 0 else { return }
        var step = steps[Self.index(celsius)] ?? Step(lastSeen: date)
        step.sum += rpm
        step.count += 1
        step.lastSeen = max(step.lastSeen, date)
        steps[Self.index(celsius)] = step
    }

    /// Whether there is enough to draw. Until then the panel says that it is still learning.
    public var isReady: Bool { steps.count >= Self.stepsNeeded }

    /// From the coolest to the hottest step seen since iStats started.
    public var seenRange: ClosedRange<Double>? { Self.range(of: steps.keys) }

    /// The stretch used since `date`, such as in the last hour.
    public func usedRange(since date: Date) -> ClosedRange<Double>? {
        Self.range(of: steps.filter { $0.value.lastSeen >= date }.keys)
    }

    /// The usual speed at this heat.
    /// - Parameter fanRange: Slowest and fastest speed of the fan. Without it there is no answer beyond what was seen.
    public func speed(at celsius: Double, fanRange: ClosedRange<Double>? = nil) -> Speed? {
        guard isReady, Self.plausibleCelsius.contains(celsius) else { return nil }
        let seen = steps.keys.sorted()
        let index = Self.index(celsius)

        guard let below = seen.last(where: { Self.middle($0) <= celsius }) else {
            return beyond(seen.prefix(Self.stepsNeeded), end: seen[0], edge: Double(seen[0]) * Self.stepCelsius,
                          celsius: celsius, isSeen: index == seen[0], fanRange: fanRange)
        }
        guard let above = seen.first(where: { Self.middle($0) >= celsius }) else {
            return beyond(seen.suffix(Self.stepsNeeded), end: below, edge: Double(below + 1) * Self.stepCelsius,
                          celsius: celsius, isSeen: index == below, fanRange: fanRange)
        }
        guard above > below, let low = steps[below]?.rpm, let high = steps[above]?.rpm else {
            return steps[below].map { Speed(rpm: $0.rpm, isGuess: false) }
        }
        let share = (celsius - Self.middle(below)) / (Self.middle(above) - Self.middle(below))
        // Between two steps with a hole in between, nothing was measured.
        return Speed(rpm: low + (high - low) * share, isGuess: above - below > 1 && steps[index] == nil)
    }

    /// The whole line. Places without an answer are left out.
    public func line(
        over celsius: ClosedRange<Double>, every stride: Double = FanCurve.stepCelsius / 2,
        fanRange: ClosedRange<Double>? = nil
    ) -> [Point] {
        guard isReady, stride.isFinite, stride > 0,
              celsius.lowerBound.isFinite, celsius.upperBound.isFinite else { return [] }
        return Swift.stride(from: celsius.lowerBound, through: celsius.upperBound, by: stride).compactMap { heat in
            speed(at: heat, fanRange: fanRange).map { Point(celsius: heat, rpm: $0.rpm, isGuess: $0.isGuess) }
        }
    }

    /// Continues the line past its end with the slope of the nearest steps, never past what the fan can do.
    private func beyond(
        _ nearest: ArraySlice<Int>, end: Int, edge: Double, celsius: Double, isSeen: Bool, fanRange: ClosedRange<Double>?
    ) -> Speed? {
        guard let endRPM = steps[end]?.rpm else { return nil }
        if isSeen { return Speed(rpm: endRPM, isGuess: false) }
        guard let fanRange, let first = nearest.first, let last = nearest.last, last > first,
              let firstRPM = steps[first]?.rpm, let lastRPM = steps[last]?.rpm else { return nil }
        // Fans do not slow down as it gets hotter. A falling stretch is a delay in the readings.
        let slope = max(0, (lastRPM - firstRPM) / (Self.middle(last) - Self.middle(first)))
        let rpm = endRPM + slope * (celsius - edge)
        // A fan at rest is below its slowest speed, and may stay there.
        let slowest = min(fanRange.lowerBound, endRPM)
        return Speed(rpm: min(max(rpm, slowest), max(fanRange.upperBound, endRPM)), isGuess: true)
    }

    private static func index(_ celsius: Double) -> Int { Int((celsius / stepCelsius).rounded(.down)) }

    private static func middle(_ index: Int) -> Double { (Double(index) + 0.5) * stepCelsius }

    private static func range(of indices: some Collection<Int>) -> ClosedRange<Double>? {
        guard let low = indices.min(), let high = indices.max() else { return nil }
        return Double(low) * stepCelsius...Double(high + 1) * stepCelsius
    }
}

/// How loud a fan is likely to be, judged from its speed alone. iStats does not listen.
public enum FanNoiseZone: String, Sendable, CaseIterable {
    case quiet
    case audible
    case loud

    /// Share of the fan's own range where you begin to hear it, and where it is loud: 3,000 and 4,500 RPM for the fan of the
    /// boards, which runs from 1,350 to 5,900 RPM.
    static let audibleShare = 1_650.0 / 4_550
    static let loudShare = 3_150.0 / 4_550
    /// The same limits for a fan that does not report its range.
    static let usualLimits = (audible: 3_000.0, loud: 4_500.0)

    /// The speeds at which the second and third zone begin.
    public static func limits(minRPM: Int?, maxRPM: Int?) -> (audible: Double, loud: Double) {
        guard let minRPM, let maxRPM, minRPM >= 0, maxRPM > minRPM else { return usualLimits }
        let low = Double(minRPM), span = Double(maxRPM) - low
        return (low + span * audibleShare, low + span * loudShare)
    }

    public init?(rpm: Double, minRPM: Int? = nil, maxRPM: Int? = nil) {
        guard rpm.isFinite, rpm >= 0 else { return nil }
        let limits = Self.limits(minRPM: minRPM, maxRPM: maxRPM)
        self = rpm < limits.audible ? .quiet : (rpm < limits.loud ? .audible : .loud)
    }

    public var title: String {
        switch self {
        case .quiet: return "Quiet"
        case .audible: return "You can hear them"
        case .loud: return "Loud"
        }
    }
}
