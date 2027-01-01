import Foundation

/// How often a rule would have told the user in the last hour. It asks `AlertEvaluator`, so it cannot disagree with
/// the real alerts.
public struct AlertReplay: Sendable, Equatable {
    public static let seconds: TimeInterval = 3600
    /// With less than this, a count says little. The page then says that it is still collecting.
    public static let minimumSeconds: TimeInterval = 600

    public struct Reading: Sendable, Equatable {
        public let date: Date
        public let value: Double
        /// The average of a minute, in which a short peak does not show.
        public let isAverage: Bool

        public init(date: Date, value: Double, isAverage: Bool = false) {
            self.date = date
            self.value = value
            self.isAverage = isAverage
        }
    }

    public struct Firing: Sendable, Equatable {
        public let date: Date
        /// True if it was found with minute averages, so the time is approximate.
        public let isGuess: Bool
    }

    public let firings: [Firing]
    /// Time with readings.
    public let measuredSeconds: TimeInterval
    /// True if older minutes are averages. Say "about": a short peak may be missing.
    public let isGuess: Bool

    public var hasEnoughReadings: Bool { measuredSeconds >= Self.minimumSeconds }

    /// Runs the rule as if it were turned on.
    /// - Returns: Nil without readings.
    public static func run(rule: AlertRule, readings: [Reading]) -> AlertReplay? {
        let readings = readings.filter { $0.value.isFinite }.sorted { $0.date < $1.date }
        guard !readings.isEmpty else { return nil }
        var rule = rule
        rule.enabled = true

        var evaluator = AlertEvaluator()
        var firings: [Firing] = []
        var measured: TimeInterval = 0
        var previous: Date?
        var lastAverage: Date?
        for reading in readings {
            if reading.isAverage { lastAverage = reading.date }
            if let previous {
                let gap = reading.date.timeIntervalSince(previous)
                if gap <= AlertEvaluator.maxReadingGap { measured += gap }
            }
            previous = reading.date
            guard evaluator.evaluate(rule: rule, value: reading.value, now: reading.date) == .fire else { continue }
            let began = evaluator.state(for: rule.kind).activeSince ?? reading.date
            firings.append(Firing(date: reading.date, isGuess: lastAverage.map { $0 >= began } ?? false))
        }
        return AlertReplay(firings: firings, measuredSeconds: measured, isGuess: lastAverage != nil)
    }

    /// Replays the last hour from the stored series.
    /// - Returns: Nil without readings, and for battery and disk, which change too slowly for an hour to tell anything.
    public static func lastHour(
        rule: AlertRule, store: MetricsStore, criticalMemoryOnly: Bool = false, at date: Date
    ) -> AlertReplay? {
        readings(for: rule, store: store, criticalMemoryOnly: criticalMemoryOnly, at: date)
            .flatMap { run(rule: rule, readings: $0) }
    }

    /// The values the rule looks at: as read where they are kept, and minute averages before that.
    public static func readings(
        for rule: AlertRule, store: MetricsStore, criticalMemoryOnly: Bool = false, at date: Date
    ) -> [Reading]? {
        // As in `AlertCoordinator`: pressure counts as past the limit, whatever the share in use.
        guard let series = series(for: rule, store: store, at: date, memory: { used, pressure in
            let rank = Int(pressure.rounded())
            if criticalMemoryOnly { return rank >= MemoryPressure.critical.severityRank ? 100 : 0 }
            return rank >= MemoryPressure.warning.severityRank ? max(used, rule.threshold) : used
        }) else { return nil }
        // A minute counts as two readings, at its start and end, so that a minute past the limit lasts a minute.
        let older = series.averages.flatMap { point -> [Reading] in
            let start = (point.timestamp / 60).rounded(.down) * 60
            return [start, start + 59].map { Reading(date: Date(timeIntervalSince1970: $0), value: point.value, isAverage: true) }
        }
        return older + series.raw.map { Reading(date: Date(timeIntervalSince1970: $0.timestamp), value: $0.value) }
    }

    /// The same hour as a line: what was measured, oldest first. For memory that is the share in use, without the pressure.
    /// - Returns: Nil for battery and disk.
    public static func line(for rule: AlertRule, store: MetricsStore, at date: Date) -> [ChartPoint]? {
        series(for: rule, store: store, at: date, memory: { used, _ in used }).map { $0.averages + $0.raw }
    }

    /// Readings where they are kept, and the averages of the whole minutes before that.
    private static func series(
        for rule: AlertRule, store: MetricsStore, at date: Date, memory: (Double, Double) -> Double
    ) -> (averages: [ChartPoint], raw: [ChartPoint])? {
        let raw: [ChartPoint]
        let averages: [ChartPoint]
        switch rule.kind {
        case .cpu:
            (raw, averages) = pair(.cpuUser, .cpuSystem, store, date) { min(100, $0 + $1) }
        case .memory:
            (raw, averages) = pair(.memoryUsedPercent, .memoryPressure, store, date, memory)
        case .temperature:
            let key = seriesKey(for: rule.target.flatMap(MetricSource.init(rawValue:)) ?? .peak)
            raw = store.timedScalarHistory(for: key, duration: seconds, referenceDate: date)
            averages = store.bucketedScalarHistory(for: key, duration: seconds, bucketWidth: 60, referenceDate: date)
                .map { ChartPoint(timestamp: $0.timestamp, value: $0.mean) }
        case .batteryLow, .batteryFull, .disk:
            return nil
        }
        let rawStart = raw.first?.timestamp ?? date.timeIntervalSince1970
        return (averages.filter { point in
            let start = (point.timestamp / 60).rounded(.down) * 60
            return start + 60 <= rawStart && start >= date.timeIntervalSince1970 - seconds
        }, raw)
    }

    private static func pair(
        _ first: ScalarSeriesKey, _ second: ScalarSeriesKey, _ store: MetricsStore, _ date: Date,
        _ combine: (Double, Double) -> Double
    ) -> ([ChartPoint], [ChartPoint]) {
        let raw = store.timedDualScalarHistory(primary: first, secondary: second, duration: seconds, referenceDate: date)
        let averages = store.bucketedDualScalarHistory(
            primary: first, secondary: second, duration: seconds, bucketWidth: 60, referenceDate: date
        )
        return (
            raw.map { ChartPoint(timestamp: $0.timestamp, value: combine($0.primary, $0.secondary)) },
            zip(averages.primary, averages.secondary).map {
                ChartPoint(timestamp: $0.timestamp, value: combine($0.mean, $1.mean))
            }
        )
    }

    private static func seriesKey(for source: MetricSource) -> ScalarSeriesKey {
        switch source {
        case .peak: return .thermalPeakCelsius
        case .cpu: return .thermalCPU
        case .gpu: return .thermalGPU
        case .memory: return .thermalMemory
        case .ssd: return .thermalStorage
        case .battery: return .thermalBattery
        }
    }
}
