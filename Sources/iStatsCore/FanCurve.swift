import Foundation

/// How the fans answer the heat, learned from what this Mac did while iStats ran. In memory only (ADR 0006).
/// Where nothing was measured, the curve of the board goes on from the nearest measurement.
public struct FanCurve: Sendable, Equatable {
    public static let stepCelsius = 2.0
    /// So many steps, 10 degrees, are enough to call it learned. So are a few minutes on a Mac that stays at one heat.
    public static let stepsNeeded = 5
    static let secondsNeeded: TimeInterval = 300
    /// Readings outside this are sensor errors.
    static let plausibleCelsius = 0.0...130.0
    /// The fan of the boards, for a fan that does not report its range.
    public static let usualRange = 1_350.0...5_900.0

    public struct Speed: Sendable, Equatable {
        public let rpm: Double
        /// True where this Mac has not been that hot or that cool yet. Draw it dashed and say "about".
        public let isGuess: Bool
    }

    /// One place on the line.
    public struct Point: Sendable, Equatable {
        public let celsius: Double
        public let rpm: Double

        public init(celsius: Double, rpm: Double) {
            self.celsius = celsius
            self.rpm = rpm
        }
    }

    /// A heat and how the fans answered it. Fans can take minutes to speed up, and keep turning for a while when it gets cooler. So a step
    /// follows its last two minutes: then the late answer counts, not the time before it.
    private struct Step: Sendable, Equatable {
        static let memory: TimeInterval = 120
        private(set) var rpm = 0.0
        private(set) var seconds: TimeInterval = 0

        mutating func add(_ value: Double, for time: TimeInterval) {
            seconds = min(seconds + time, Self.memory)
            rpm += (value - rpm) * min(1, time / seconds)
        }
    }

    private var steps: [Int: Step] = [:]
    private var lastSeen: Date?
    private var learnedSeconds: TimeInterval = 0

    public init() {}

    /// Adds a heat and the speed of the fastest fan that answers it. A fan that stands still counts.
    public mutating func record(celsius: Double, rpm: Double, at date: Date) {
        guard Self.plausibleCelsius.contains(celsius), rpm.isFinite, rpm >= 0 else { return }
        let time = lastSeen.map { min(SteadyHeat.seconds, max(0, date.timeIntervalSince($0))) } ?? 0
        steps[Self.index(celsius), default: Step()].add(rpm, for: max(1, time))
        learnedSeconds += time
        lastSeen = date
    }

    /// Whether there is enough to say what is usual. Until then the panel says that it is still learning.
    public var isReady: Bool { steps.count >= Self.stepsNeeded || learnedSeconds >= Self.secondsNeeded }

    /// The heat that was measured, without the holes in it.
    public var measured: [ClosedRange<Double>] {
        steps.keys.sorted().reduce(into: []) { ranges, index in
            let low = Double(index) * Self.stepCelsius, high = low + Self.stepCelsius
            if let last = ranges.last, last.upperBound == low {
                ranges[ranges.count - 1] = last.lowerBound...high
            } else {
                ranges.append(low...high)
            }
        }
    }

    /// The whole line, hotter never slower.
    /// - Parameters:
    ///   - fanRange: Slowest and fastest speed of the fan. Without it, those of the board's fan.
    ///   - now: The reading of this moment. The line goes through it as long as nothing was measured.
    public func line(
        over celsius: ClosedRange<Double>, every stride: Double = FanCurve.stepCelsius, fanRange: ClosedRange<Double>? = nil, now: Point? = nil
    ) -> [Point] {
        guard stride.isFinite, stride > 0, celsius.lowerBound.isFinite, celsius.upperBound.isFinite else { return [] }
        let known = steps.isEmpty ? [now].compactMap { $0 } : settled, range = fanRange ?? Self.usualRange
        return Swift.stride(from: celsius.lowerBound, through: celsius.upperBound, by: stride).map { heat in
            Point(celsius: heat, rpm: Self.speed(at: heat, through: known, range))
        }
    }

    /// What was measured, in the middle of each step. Fans do not slow down as it gets hotter: where the readings fall, the fans were
    /// late, and the steps share their average. Neighbours are averaged, so that the line does not tremble.
    private var settled: [Point] {
        var groups: [(indices: [Int], rpm: Double, seconds: Double)] = []
        for (index, step) in steps.sorted(by: { $0.key < $1.key }) {
            groups.append(([index], step.rpm, step.seconds))
            while groups.count > 1, let last = groups.last, case let before = groups[groups.count - 2],
                  before.rpm > last.rpm {
                let seconds = before.seconds + last.seconds
                groups.removeLast(2)
                groups.append((before.indices + last.indices, (before.rpm * before.seconds + last.rpm * last.seconds) / seconds, seconds))
            }
        }
        var runs: [[(index: Int, rpm: Double)]] = []
        for group in groups {
            for index in group.indices {
                let one = (index: index, rpm: group.rpm)
                if let last = runs.last?.last, last.index == index - 1 { runs[runs.count - 1].append(one) } else { runs.append([one]) }
            }
        }
        return runs.flatMap { run in
            zip(run, Self.calm(run.map(\.rpm))).map { Point(celsius: (Double($0.index) + 0.5) * Self.stepCelsius, rpm: $1) }
        }
    }

    /// The speed at a heat. Between two measurements it follows the board's curve, stretched to meet both.
    private static func speed(at celsius: Double, through known: [Point], _ range: ClosedRange<Double>) -> Double {
        guard let first = known.first, let last = known.last else {
            return range.lowerBound + (range.upperBound - range.lowerBound) * boardShare(celsius)
        }
        // A fan at rest is below its slowest speed, and may stay there.
        if celsius <= first.celsius { return beyond(first, to: min(range.lowerBound, first.rpm), at: celsius, range) }
        if celsius >= last.celsius { return beyond(last, to: max(range.upperBound, last.rpm), at: celsius, range) }
        guard let low = known.last(where: { $0.celsius <= celsius }), let high = known.first(where: { $0.celsius > celsius }) else { return last.rpm }
        let start = boardShare(low.celsius), end = boardShare(high.celsius)
        return low.rpm + (high.rpm - low.rpm) * (boardShare(celsius) - start) / (end - start)
    }

    /// The estimate beyond the coolest or hottest measurement. It begins there as the board's curve does at that speed, and is that
    /// curve again `returnCelsius` further on. If the fans are already past it, it goes on from them without a detour.
    /// - Parameter goal: The slowest or fastest speed, which the line approaches.
    private static func beyond(_ edge: Point, to goal: Double, at celsius: Double, _ range: ClosedRange<Double>) -> Double {
        let isHotter = celsius > edge.celsius
        let share = min(0.99, max(0.01, (edge.rpm - range.lowerBound) / (range.upperBound - range.lowerBound)))
        /// How many degrees the fans are behind the board's curve (below 0), or ahead of it.
        let away = 70 + 10 * log(share / (1 - share)) - edge.celsius, shift = isHotter ? min(0, away) : max(0, away)
        let way = min(1, abs(celsius - edge.celsius) / returnCelsius), left = 1 - way * way * (3 - 2 * way)
        let start = boardShare(edge.celsius + shift), now = boardShare(celsius + shift * left)
        return edge.rpm + (goal - edge.rpm) * (isHotter ? (now - start) / (1 - start) : (start - now) / start)
    }
    private static let returnCelsius = 20.0

    /// The share of its range that the fan of the boards uses at a heat (`cv` in `part3.js`).
    public static func boardShare(_ celsius: Double) -> Double { 1 / (1 + exp(-(celsius - 70) / 10)) }

    /// Readings of neighbouring steps averaged. It keeps both ends, and a line that never falls still never falls.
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

    private static func index(_ celsius: Double) -> Int { Int((celsius / stepCelsius).rounded(.down)) }
}

/// The heat of the last minute. The hottest sensor jumps by 10 or 20 degrees within seconds, and fans do not answer that.
public struct SteadyHeat: Sendable, Equatable {
    public static let seconds: TimeInterval = 60
    /// After a longer silence, such as sleep, it starts again.
    static let longestGap: TimeInterval = 150

    private struct Reading: Sendable, Equatable {
        let date: Date
        let celsius: Double
    }

    /// Of the last minute, and the one before it.
    private var readings: [Reading] = []

    public init() {}

    public mutating func record(_ celsius: Double, at date: Date) {
        guard FanCurve.plausibleCelsius.contains(celsius), date != readings.last?.date else { return }
        if let last = readings.last, date < last.date || date.timeIntervalSince(last.date) > Self.longestGap { readings = [] }
        readings.append(Reading(date: date, celsius: celsius))
        while readings.count > 2, date.timeIntervalSince(readings[1].date) >= Self.seconds { readings.removeFirst() }
    }

    public var date: Date? { readings.last?.date }

    /// The average, each reading for as long as it lasted. Of less than a minute at the start.
    public var celsius: Double? {
        guard let first = readings.first, let last = readings.last else { return nil }
        let whole = last.date.timeIntervalSince(first.date)
        guard whole > 0 else { return last.celsius }
        var sum = 0.0
        for (from, to) in zip(readings, readings.dropFirst()) {
            sum += (from.celsius + to.celsius) / 2 * to.date.timeIntervalSince(from.date)
        }
        return sum / whole
    }

    /// Whether it is that of a whole minute, long enough for the fans to answer.
    public var isSettled: Bool {
        guard let first = readings.first, let last = readings.last else { return false }
        return last.date.timeIntervalSince(first.date) >= Self.seconds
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
