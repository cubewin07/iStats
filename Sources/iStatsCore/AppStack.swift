import Foundation

/// The five readings kept for each app.
public enum AppReading: String, CaseIterable, Sendable {
    /// 100 is one core.
    case cpu
    /// Bytes.
    case memory
    /// Bytes read and written per second.
    case disk
    /// Watts, without graphics (ADR 0019).
    case processorPower
    /// Percent.
    case graphics

    public func value(of point: AppHistory.Point) -> Double {
        switch self {
        case .cpu: return Double(point.cpuPercent)
        case .memory: return Double(point.memoryBytes)
        case .disk: return Double(point.diskBytesPerSec)
        case .processorPower: return Double(point.energyWatts)
        case .graphics: return Double(point.gpuPercent)
        }
    }
}

/// The tone of each app in a chart. Keep one per open panel: an app on show never changes its tone, and one that
/// comes back gets its old tone if that is free.
public struct AppTones: Sendable, Equatable {
    /// The palette has three app tones; everything else has its own.
    public static let count = 3

    private var shown: [String: Int] = [:]
    private var remembered: [String: Int] = [:]

    public init() {}

    /// Tones for the apps on show now, at most `count`.
    public mutating func assign(_ ids: [String]) -> [String: Int] {
        let ids = ids.prefix(Self.count)
        var result = shown.filter { ids.contains($0.key) }
        // Apps that were here before choose first.
        for id in ids.filter({ remembered[$0] != nil }) + ids.filter({ remembered[$0] == nil }) where result[id] == nil {
            let free = (0..<Self.count).filter { !result.values.contains($0) }
            guard let tone = remembered[id].flatMap({ free.contains($0) ? $0 : nil }) ?? free.first else { continue }
            result[id] = tone
        }
        shown = result
        remembered.merge(result) { _, new in new }
        return result
    }
}

/// The places of the apps in a list beside a chart: largest first, but not another order with every reading.
/// Keep one per open panel.
public struct AppRanking: Sendable, Equatable {
    /// Seconds between two changes of the order, so that a row can be read and clicked.
    public static let pause: TimeInterval = 6

    private var places: [String] = []
    private var sortedAt = -TimeInterval.infinity
    private var askedAt = -TimeInterval.infinity

    public init() {}

    /// The ids in order. Asking twice at the same moment gives the same answer, so two views can share one ranking.
    public mutating func order(_ values: [(id: String, value: Double)], at time: TimeInterval) -> [String] {
        let sizes = Dictionary(values.map { ($0.id, $0.value) }, uniquingKeysWith: { first, _ in first })
        guard time != askedAt || Set(places) != Set(sizes.keys) else { return places }
        askedAt = time
        func isLarger(_ one: String, _ other: String) -> Bool { (sizes[one] ?? 0) > (sizes[other] ?? 0) }
        places = places.filter { sizes[$0] != nil }
        if zip(places, places.dropFirst()).contains(where: { isLarger($1, $0) }), time - sortedAt >= Self.pause || time < sortedAt {
            // Equal ones keep their places.
            places = places.enumerated().sorted {
                let one = sizes[$0.element] ?? 0, other = sizes[$1.element] ?? 0
                return one != other ? one > other : $0.offset < $1.offset
            }.map(\.element)
            sortedAt = time
        }
        // A newcomer goes where its size belongs.
        for (id, _) in values where !places.contains(id) {
            places.insert(id, at: places.firstIndex { isLarger(id, $0) } ?? places.count)
        }
        return places
    }
}

/// The top three apps and everything else, for each moment that was read.
public struct AppStack: Sendable, Equatable {
    public enum Span: Sendable, Equatable {
        /// The last minute, as read. A reading over a long time counts for all of it.
        case minute
        /// The last hour, one average per minute.
        case hour
    }

    public struct Layer: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        /// 0, 1 or 2.
        public let tone: Int
    }

    public struct Moment: Sendable, Equatable {
        public let timestamp: TimeInterval
        /// One per layer, in the same order. 0 if the app was not running or used next to nothing.
        public let values: [Double]
        public let everythingElse: Double
        /// True if the total for this moment is not known. Everything else then counts only the apps iStats may
        /// read, so it is the least it can be.
        public let isElsePartial: Bool

        public var total: Double { values.reduce(everythingElse, +) }
    }

    /// Ordered by tone, so layers do not change places when the ranking does.
    public let layers: [Layer]
    /// Oldest first. A moment in which no app was read is missing, not 0.
    public let moments: [Moment]

    /// - Parameters:
    ///   - leadIn: Seconds before the last minute to include as well, so that a line can begin at the edge of its
    ///     chart. The top three are still those of the minute.
    ///   - totals: What the whole Mac used, in the unit of `reading`. For CPU: usage times the number of cores.
    /// - Returns: Nil if no app was read in this time.
    public static func make(
        history: AppHistory, reading: AppReading, span: Span, leadIn: TimeInterval = 0, totals: [ChartPoint] = [],
        tones: inout AppTones, at date: Date
    ) -> AppStack? {
        let grid = AppGrid(apps: history.apps, reading: reading, span: span, leadIn: leadIn, at: date)
        let start = span == .minute ? date.timeIntervalSince1970 - AppGrid.minuteSeconds : -.infinity
        guard grid.moments.contains(where: { $0.timestamp > start }) else { return nil }

        let top = grid.busiest(AppTones.count, after: start)
        let assigned = tones.assign(top)
        let layers = top
            .compactMap { id in assigned[id].map { Layer(id: id, name: history[id]?.name ?? id, tone: $0) } }
            .sorted { $0.tone < $1.tone }

        let moments = grid.moments.flatMap { moment -> [Moment] in
            let values = layers.map { moment.values[$0.id] ?? 0 }
            let named = values.reduce(0, +)
            let inside = totals.filter {
                $0.timestamp > moment.start && $0.timestamp <= moment.end && $0.value.isFinite && $0.value >= 0
            }
            let total = inside.isEmpty ? nil : inside.reduce(0) { $0 + $1.value } / Double(inside.count)
            // The two are not read at the same instant, so the apps can add up to a little more than the total.
            let rest = (total ?? moment.values.values.reduce(0, +)) - named
            return (span == .minute ? Self.times(moment) : [moment.timestamp]).map {
                Moment(timestamp: $0, values: values, everythingElse: max(0, rest), isElsePartial: total == nil)
            }
        }
        return AppStack(layers: layers, moments: moments)
    }

    /// Seconds between two readings while a panel shows apps.
    private static let step: TimeInterval = 2

    /// With every panel closed one reading covers 30 seconds. It is their average, so it is shown for each of them, not as
    /// one moment at their end with nothing before it.
    private static func times(_ moment: AppGrid.Moment) -> [TimeInterval] {
        let length = moment.end - moment.start
        guard length.isFinite, length > step * 2 else { return [moment.timestamp] }
        let count = Int((length / step).rounded())
        return (0..<count).map { moment.timestamp - Double(count - 1 - $0) * step }
    }
}

/// Points of all apps lined up by the moment they were read.
struct AppGrid {
    struct Moment {
        var timestamp: TimeInterval
        /// The time it covers.
        var start: TimeInterval
        var end: TimeInterval
        /// Time measured, which is less than its length if iStats was paused or the minute is not over.
        var seconds = 0.0
        /// By app: the average over the measured time. An app without a value used next to nothing.
        var values: [String: Double] = [:]
    }

    static let minuteSeconds: TimeInterval = 60

    /// Oldest first.
    let moments: [Moment]

    init(apps: [AppHistory.App], reading: AppReading, span: AppStack.Span, leadIn: TimeInterval = 0, at date: Date) {
        let end = date.timeIntervalSince1970
        var found: [TimeInterval: Moment] = [:]
        for app in apps {
            let points = span == .minute
                ? app.recentPoints(at: date).filter { $0.timestamp > end - Self.minuteSeconds - leadIn }
                : app.minutePoints(at: date).filter { $0.timestamp <= end }
            for point in points {
                let value = reading.value(of: point)
                let seconds = Double(point.seconds)
                guard value.isFinite, seconds > 0 else { continue }
                // Apps last seen at different times give the open minute different timestamps.
                let start = span == .minute
                    ? point.timestamp - seconds
                    : (point.timestamp / Self.minuteSeconds).rounded(.down) * Self.minuteSeconds
                let key = span == .minute ? point.timestamp : start
                var moment = found[key] ?? Moment(
                    timestamp: point.timestamp, start: start,
                    end: span == .minute ? point.timestamp : min(end, start + Self.minuteSeconds)
                )
                moment.timestamp = max(moment.timestamp, point.timestamp)
                moment.seconds = max(moment.seconds, seconds)
                moment.values[app.id] = value * seconds
                found[key] = moment
            }
        }
        moments = found.values.sorted { $0.timestamp < $1.timestamp }.map { moment in
            var moment = moment
            moment.values = moment.values.mapValues { $0 / moment.seconds }
            return moment
        }
    }

    /// The apps that used the most over the whole time, without those that used nothing.
    func busiest(_ count: Int, after start: TimeInterval = -.infinity) -> [String] {
        var sums: [String: Double] = [:]
        for moment in moments where moment.timestamp > start {
            for (id, value) in moment.values { sums[id, default: 0] += value * moment.seconds }
        }
        return sums.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(count).map(\.key)
    }
}
