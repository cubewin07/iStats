import Foundation

/// Heat and app activity on one time axis, one value per minute.
///
/// It can show that an app got busy shortly before the heat rose. That is two things around the same time, not proof
/// that one caused the other.
public struct HeatTimeline: Sendable, Equatable {
    public static let defaultMinutes = 30
    /// Smaller changes are ordinary ups and downs.
    public static let minimumRiseCelsius = 5.0
    /// A rise takes at most this long. Slower warming has no single beginning.
    static let longestRiseMinutes = 15
    /// The heat has begun to rise once it passes this share of the whole rise.
    static let beginningShare = 0.2
    /// How long before the heat an app may have become busy.
    public static let leadMinutes = 2
    /// The minutes before that, with which the app is compared.
    static let comparedMinutes = 3

    /// The readings that make heat.
    public enum Activity: Sendable, Equatable {
        case cpu
        case graphics

        var reading: AppReading { self == .cpu ? .cpu : .graphics }
        /// An app got busy if it rose by this: a quarter of a core, or a tenth of the graphics chip.
        var minimumRise: Double { self == .cpu ? 25 : 10 }
    }

    public struct Lane: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        /// One per minute. Nil if no app was read in that minute; 0 if this one was not running.
        public let values: [Double?]
    }

    public struct Rise: Sendable, Equatable {
        /// Index of the minute in which the heat began to rise.
        public let minute: Int
        public let date: Date
        /// How much hotter it got.
        public let celsius: Double
        /// The app that got busy at most two minutes earlier, by the most. Nil if none did, or nothing is known.
        public let app: Lane?
    }

    /// Start of each minute, oldest first. The last one is still running.
    public let minutes: [Date]
    /// Average heat of each minute. Nil where nothing was read.
    public let celsius: [Double?]
    /// The busiest apps, and the app from `rise` if it is not one of them.
    public let lanes: [Lane]
    /// The largest rise in this time.
    public let rise: Rise?

    /// - Parameter heat: Readings or averages of one part, such as the `thermalCPU` series.
    /// - Returns: Nil if there was no heat reading in this time.
    public init?(
        heat: [ChartPoint], history: AppHistory, activity: Activity = .cpu,
        minutes count: Int = HeatTimeline.defaultMinutes, laneCount: Int = 3, at date: Date
    ) {
        guard count > 0, count <= 60 else { return nil }
        let first = Int((date.timeIntervalSince1970 / 60).rounded(.down)) - count + 1
        func slot(_ timestamp: TimeInterval) -> Int? {
            guard timestamp.isFinite, timestamp <= date.timeIntervalSince1970 else { return nil }
            let index = (timestamp / 60).rounded(.down) - Double(first)
            return index >= 0 && index < Double(count) ? Int(index) : nil
        }

        var sums = [(sum: Double, count: Int)](repeating: (0, 0), count: count)
        for point in heat where point.value.isFinite {
            guard let index = slot(point.timestamp) else { continue }
            sums[index].sum += point.value
            sums[index].count += 1
        }
        let celsius = sums.map { $0.count > 0 ? $0.sum / Double($0.count) : nil }
        guard celsius.contains(where: { $0 != nil }) else { return nil }

        var activityByMinute = [[String: Double]?](repeating: nil, count: count)
        for moment in AppGrid(apps: history.apps, reading: activity.reading, span: .hour, at: date).moments {
            if let index = slot(moment.start) { activityByMinute[index] = moment.values }
        }
        func lane(_ id: String) -> Lane {
            Lane(id: id, name: history[id]?.name ?? id, values: activityByMinute.map { $0.map { $0[id] ?? 0 } })
        }

        var totals: [String: Double] = [:]
        for (id, value) in activityByMinute.compactMap({ $0 }).joined() { totals[id, default: 0] += value }
        let ranked = totals.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)

        let dates = (0..<count).map { Date(timeIntervalSince1970: Double(first + $0) * 60) }
        let rise = Self.largestRise(celsius).map { found in
            Rise(
                minute: found.minute, date: dates[found.minute], celsius: found.celsius,
                app: Self.newlyBusy(ranked, activityByMinute, before: found.minute, minimumRise: activity.minimumRise)
                    .map(lane)
            )
        }

        self.minutes = dates
        self.celsius = celsius
        self.rise = rise
        var shown = Array(ranked.prefix(max(0, laneCount)))
        if let id = rise?.app?.id, !shown.contains(id) {
            if !shown.isEmpty { shown.removeLast() }
            shown.append(id)
        }
        lanes = shown.map(lane)
    }

    /// The largest rise without a gap in the readings, and the minute it began.
    static func largestRise(_ celsius: [Double?]) -> (minute: Int, celsius: Double)? {
        var best: (from: Int, to: Int, celsius: Double)?
        for from in celsius.indices {
            guard let low = celsius[from] else { continue }
            for to in (from + 1)..<max(from + 1, min(celsius.count, from + longestRiseMinutes + 1)) {
                guard let high = celsius[to] else { break }
                if high - low >= minimumRiseCelsius, high - low > best?.celsius ?? 0 { best = (from, to, high - low) }
            }
        }
        guard let best, let low = celsius[best.from] else { return nil }
        // The lowest minute can lie well before the climb.
        let limit = low + best.celsius * beginningShare
        guard let last = (best.from..<best.to).last(where: { (celsius[$0] ?? .infinity) <= limit }) else { return nil }
        return (last + 1, best.celsius)
    }

    private static func newlyBusy(
        _ ids: [String], _ activity: [[String: Double]?], before minute: Int, minimumRise: Double
    ) -> String? {
        func measured(_ range: Range<Int>) -> [[String: Double]] {
            range.clamped(to: activity.indices).compactMap { activity[$0] }
        }
        let start = minute - leadMinutes
        let earlier = measured((start - comparedMinutes)..<start)
        let during = measured(start..<(minute + 1))
        // Without the time before, a busy app may have been busy all along.
        guard !earlier.isEmpty, !during.isEmpty else { return nil }

        func highest(_ id: String, _ minutes: [[String: Double]]) -> Double { minutes.map { $0[id] ?? 0 }.max() ?? 0 }
        var best: (id: String, rise: Double)?
        // `ids` has the busiest first, which decides between equals.
        for id in ids {
            let rise = highest(id, during) - highest(id, earlier)
            if rise >= minimumRise, rise > best?.rise ?? 0 { best = (id, rise) }
        }
        return best?.id
    }
}
