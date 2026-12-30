import Foundation

/// An app that has taken more and more memory, and kept it. Nil for any other app.
public struct MemoryGrowth: Sendable, Equatable {
    // Product choices, not technical limits.
    /// Less than this makes no difference to a Mac.
    public static let minimumBytes = 300_000_000.0
    /// Large apps move by hundreds of megabytes all the time.
    public static let minimumShare = 0.20
    /// An app that has just opened a document is not growing.
    public static let minimumSeconds: TimeInterval = 20 * 60
    /// Further than this below its highest, the app has given memory back.
    public static let largestDrop = 0.10
    /// An app not seen for this long has quit, or uses next to nothing.
    public static let longestSilence: TimeInterval = 150

    public let bytes: Double
    /// How long it was watched. Say "in the last 40 minutes" and not "hour" if it is less.
    public let seconds: TimeInterval

    /// - Parameter points: One point per minute, oldest first (`AppHistory.App.minutePoints`).
    public init?(points: [AppHistory.Point], at date: Date) {
        self.init(memory: points.map { ChartPoint(timestamp: $0.timestamp, value: Double($0.memoryBytes)) }, at: date)
    }

    init?(memory: [ChartPoint], at date: Date) {
        let end = date.timeIntervalSince1970
        let memory = memory.filter { $0.value.isFinite && $0.value > 0 && $0.timestamp <= end }
        guard let first = memory.first, let last = memory.last, let highest = memory.map(\.value).max(),
              end - last.timestamp <= Self.longestSilence else { return nil }
        let growth = last.value - first.value
        let watched = last.timestamp - first.timestamp
        guard watched >= Self.minimumSeconds,
              growth >= Self.minimumBytes, growth >= first.value * Self.minimumShare,
              last.value >= highest * (1 - Self.largestDrop) else { return nil }
        bytes = growth
        seconds = watched
    }
}
