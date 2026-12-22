import Foundation

/// Fixed vertical scales and problem thresholds of the timeline lanes (ADR 0014).
/// A lane never rescales to its own data, so quiet always looks quiet.
public enum LaneScale: Sendable, Equatable {
    case percent
    case celsius
    /// Bytes per second, logarithmic from 1 KB/s to 1 GB/s.
    case rate
    /// Watts, logarithmic from 1 W to 300 W.
    case watts

    public func fraction(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        let raw: Double
        switch self {
        case .percent: raw = value / 100
        case .celsius: raw = (value - 30) / 80
        case .rate: raw = value <= 1_000 ? 0 : log10(value / 1_000) / 6
        case .watts: raw = value <= 1 ? 0 : log10(value) / log10(300)
        }
        return min(1, max(0, raw))
    }
}

/// When a lane's value counts as a problem. Being busy is at most a warning.
public enum LaneStatus {
    public static func status(for category: MetricCategory, value: Double) -> StatusLevel {
        switch category {
        case .cpu, .gpu:
            return value >= 85 ? .warning : .fine
        case .thermal, .fan:
            return value >= 100 ? .critical : value >= 90 ? .warning : .fine
        case .memory, .network, .disk, .power:
            // Memory follows kernel pressure, not fill level. The rest have no per-value problem.
            return .fine
        }
    }

    public static func battery(charge: Double) -> StatusLevel {
        charge <= 10 ? .critical : charge <= 20 ? .warning : .fine
    }
}
