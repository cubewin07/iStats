import Foundation

/// The answers of the internet over the last minutes, in memory only (ADR 0006). Each check counts once, however many
/// network readings repeat it. iStats checks every few seconds while the Network panel is open, and otherwise rarely.
public struct ResponseLog: Sendable, Equatable {
    public static let seconds: TimeInterval = 300
    /// Longer without a check is a time nobody looked.
    public static let longestGap: TimeInterval = 15
    /// One check every five seconds, with room to spare.
    static let capacity = 80

    public struct Check: Sendable, Equatable {
        public let timestamp: TimeInterval
        /// Nil if no answer came.
        public let milliseconds: Double?
    }

    private var checks = RingBuffer<Check>(capacity: ResponseLog.capacity)

    public init() {}

    public mutating func record(_ sample: NetworkSample) {
        guard let probe = sample.probe, let health = sample.connectionHealth, health.isPathSatisfied else { return }
        let time = probe.timestamp.timeIntervalSince1970
        if let last = checks.elements.last, time <= last.timestamp { return }
        if probe.isReachable {
            guard let latency = probe.latencyMs, latency.isFinite, latency >= 0 else { return }
            checks.append(Check(timestamp: time, milliseconds: latency))
        } else if health.packetLossPercent > 0 {
            // Without loss, a firewall stops the checks while everything else gets through.
            checks.append(Check(timestamp: time, milliseconds: nil))
        }
    }

    public func reading(at now: Date) -> ResponseReading {
        ResponseReading(checks: checks.elements, now: now.timeIntervalSince1970)
    }
}

/// The last five minutes of a `ResponseLog`, and what they mean.
public struct ResponseReading: Sendable, Equatable {
    /// Answers that took much longer than usual, one after the other.
    public struct SlowMoment: Sendable, Equatable {
        /// Of its slowest answer.
        public let timestamp: TimeInterval
        public let milliseconds: Double
    }

    public let now: TimeInterval
    /// The answers, oldest first.
    public let points: [ChartPoint]
    public let checkCount: Int
    public let lostCount: Int
    public let slowMoments: [SlowMoment]
    /// How much of the five minutes was watched.
    public let watchedSeconds: TimeInterval

    /// From here on fast games feel late, see `ConnectionFitness.games`.
    static let slowMs = 50.0
    /// Compared with the usual answer. A connection that is always slow has no slow moments.
    static let slowFactor = 2.5

    init(checks: [ResponseLog.Check], now: TimeInterval) {
        let shown = checks.filter { $0.timestamp <= now + 1 && now - $0.timestamp <= ResponseLog.seconds }
        self.now = now
        points = shown.compactMap { check in check.milliseconds.map { ChartPoint(timestamp: check.timestamp, value: $0) } }
        checkCount = shown.count
        lostCount = shown.count - points.count
        watchedSeconds = zip(shown, shown.dropFirst()).reduce(0) { sum, pair in
            let gap = pair.1.timestamp - pair.0.timestamp
            return gap <= ResponseLog.longestGap ? sum + gap : sum
        }
        let sorted = points.map(\.value).sorted()
        guard sorted.count >= 3 else { slowMoments = []; return }
        let limit = max(Self.slowMs, sorted[(sorted.count - 1) / 2] * Self.slowFactor)
        var moments: [SlowMoment] = [], last: TimeInterval?
        for point in points where point.value >= limit {
            let next = SlowMoment(timestamp: point.timestamp, milliseconds: point.value)
            if let previous = last, point.timestamp - previous <= ResponseLog.longestGap / 2, let current = moments.last {
                if point.value > current.milliseconds { moments[moments.count - 1] = next }
            } else { moments.append(next) }
            last = point.timestamp
        }
        slowMoments = moments
    }

    /// "Nothing lost in 5 minutes. One slow moment at 14:31, 96 ms." Nil without a check.
    public func sentence(clock: (Date) -> String) -> String? {
        guard checkCount > 0 else { return nil }
        let minutes = Int((watchedSeconds / 60).rounded())
        // The first check of the five minutes can be almost one interval late.
        let span = minutes >= 1 ? "in \(minutes == 1 ? "1 minute" : "\(minutes) minutes")" : "in the last \(checkCount == 1 ? "check" : "\(checkCount) checks")"
        let lost = lostCount == 0 ? "Nothing lost \(span)."
            : minutes >= 1 ? "\(lostCount) of \(checkCount) checks lost \(span)." : "\(lostCount) of the last \(checkCount == 1 ? "check" : "\(checkCount) checks") lost."
        guard let slowest = slowMoments.max(by: { $0.milliseconds < $1.milliseconds }) else { return lost }
        let which = "\(clock(Date(timeIntervalSince1970: slowest.timestamp))), \(Int(slowest.milliseconds.rounded())) ms."
        return lost + (slowMoments.count == 1 ? " One slow moment at \(which)" : " \(slowMoments.count) slow moments, the slowest at \(which)")
    }
}
