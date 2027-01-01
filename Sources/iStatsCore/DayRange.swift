import Foundation

/// The lowest and highest reading of today, as far as iStats was reading (`design.md` §8, "Words for time").
public struct DayRange: Sendable, Equatable {
    public private(set) var range: ClosedRange<Double>
    /// The middle of the minute with the highest reading.
    public private(set) var highestAt: Date?
    /// The minute of the first reading today, or nil if iStats has been reading since midnight.
    public let since: Date?

    /// The first reading after midnight may be this late: the display sleeps, and then iStats reads less often.
    static let latestStart: TimeInterval = 120

    public init(range: ClosedRange<Double>, since: Date? = nil) {
        self.range = range
        self.since = since
    }

    /// - Parameter latest: The reading on show, which must lie inside the range. It is enough without any minute.
    public init?(_ minutes: [BucketPoint], latest: Double?, at now: Date, calendar: Calendar = .current) {
        let latest = latest.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        guard var day = DayRange(minutes, at: now, calendar: calendar) ?? latest.map({ DayRange(range: $0...$0, since: now) }) else { return nil }
        if let latest { day.include(latest, at: now) }
        self = day
    }

    /// - Parameter minutes: One bucket per minute, oldest first. Those from before midnight do not count.
    public init?(_ minutes: [BucketPoint], at now: Date, calendar: Calendar = .current) {
        let midnight = calendar.startOfDay(for: now).timeIntervalSince1970
        let today = minutes.filter {
            $0.timestamp >= midnight && $0.timestamp <= now.timeIntervalSince1970 && $0.min.isFinite && $0.max.isFinite
        }
        guard let first = today.first, let low = today.map(\.min).min(), let highest = today.max(by: { $0.max < $1.max }) else { return nil }
        range = low...max(low, highest.max)
        highestAt = Date(timeIntervalSince1970: highest.timestamp)
        since = first.timestamp - midnight <= Self.latestStart
            ? nil : Date(timeIntervalSince1970: (first.timestamp / 60).rounded(.down) * 60)
    }

    /// Takes in a newer reading, so that the range never leaves out the one on show.
    public mutating func include(_ value: Double, at date: Date) {
        guard value.isFinite else { return }
        if value > range.upperBound { highestAt = date }
        range = min(range.lowerBound, value)...max(range.upperBound, value)
    }

    /// How long to ask the minutes for.
    public static func duration(at now: Date, calendar: Calendar = .current) -> TimeInterval {
        now.timeIntervalSince(calendar.startOfDay(for: now)) + MinuteSeries.bucketSeconds
    }

    /// "today", or "since 09:12".
    public func words(clock: (Date) -> String) -> String { since.map { "since " + clock($0) } ?? "today" }
}
