import Foundation

/// What the whole Mac used at one moment, and which parts of it are known.
public struct PowerMoment: Sendable, Equatable {
    public let timestamp: TimeInterval
    public let shares: PowerShares

    /// Nil without a total: nobody knows then how large the parts are compared with the whole.
    public init?(timestamp: TimeInterval, total: Double?, cpu: Double? = nil, gpu: Double? = nil) {
        guard timestamp.isFinite, let shares = PowerShares(total: total, cpu: cpu, gpu: gpu) else { return nil }
        self.timestamp = timestamp
        self.shares = shares
    }
}

/// The last hour of `PowerMoment`s as calm layers on top of each other: CPU, GPU and the rest. The upper edge is the
/// whole Mac. A part without a reading belongs to the rest, so its layer has no height there.
public struct PowerHour: Sendable, Equatable {
    public static let seconds: TimeInterval = 3_600
    static let steps = 60
    /// The board leaves this much room above the highest point.
    static let headroom = 1.12

    /// Times are shares of the hour, 0 to 1. A little of the time before it may lie below 0.
    public let runs: [StackedCurve.Run]
    /// The watts at the top.
    public let maximum: Double

    public init(moments: [PowerMoment], end: TimeInterval, longestGap: TimeInterval) {
        func calm(_ value: (PowerShares) -> Double) -> [[LiveChartMath.Point2D]] {
            CalmCurve(
                points: moments.map { ChartPoint(timestamp: $0.timestamp, value: value($0.shares)) },
                from: Date(timeIntervalSince1970: end - Self.seconds), to: Date(timeIntervalSince1970: end),
                steps: Self.steps, longestGap: longestGap, spread: 1.6).runs
        }
        // The same times and weights in each, so the sums stay in order.
        let cpu = calm { $0.cpuWatts ?? 0 }, gpu = calm { $0.gpuWatts ?? 0 }, rest = calm(\.restWatts)
        runs = zip(cpu, zip(gpu, rest)).flatMap { cpu, others in
            StackedCurve(
                moments: zip(cpu, zip(others.0, others.1)).map { .init(timestamp: $0.x, values: [$0.y, $1.0.y, $1.1.y]) },
                longestGap: .infinity).runs
        }
        let highest = runs.flatMap(\.moments).map(\.total).max() ?? 0
        maximum = highest > 0 ? highest * Self.headroom : 1
    }
}
