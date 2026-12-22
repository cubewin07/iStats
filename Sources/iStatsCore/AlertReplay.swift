import Foundation

/// Answers "how often would this rule have alerted me?" from the recorded one-minute history (ADR 0015).
public enum AlertReplay {
    /// Readings further apart than this are not one continuous stretch: the Mac slept or sampling was paused.
    private static let longestGap = MinuteSeries.bucketSeconds * 2.5

    /// The recorded readings a rule looks at, or `nil` when that reading is not recorded.
    public static func readings(
        for rule: AlertRule,
        criticalPressureOnly: Bool = false,
        store: MetricsStore,
        now: Date = Date()
    ) -> [BucketPoint]? {
        func history(_ key: ScalarSeriesKey) -> [BucketPoint] {
            store.longHistory(for: key, duration: 86_400, bucketWidth: MinuteSeries.bucketSeconds, referenceDate: now)
        }
        switch rule.kind {
        case .cpu:
            return history(.cpuTotal)
        case .temperature:
            // Only the hottest sensor is recorded.
            let source = rule.target.flatMap(MetricSource.init(rawValue:)) ?? .peak
            return source == .peak ? history(.thermalPeakCelsius) : nil
        case .batteryLow:
            return history(.powerChargePercent)
        case .memory:
            let used = history(.memoryUsedPercent)
            let ranks = Dictionary(history(.memoryPressureRank).map { ($0.timestamp, $0.max) }, uniquingKeysWith: max)
            return used.map { point in
                let status = StatusLevel(rank: Int((ranks[point.timestamp] ?? 0).rounded()))
                let value: Double
                if criticalPressureOnly {
                    value = status == .critical ? 100 : 0
                } else {
                    value = status >= .warning ? max(point.mean, rule.threshold) : point.mean
                }
                return BucketPoint(timestamp: point.timestamp, min: value, max: value, mean: value)
            }
        case .batteryFull, .disk:
            return nil
        }
    }

    /// Runs the real evaluator over one-minute averages. A minute counts as sixty seconds of its average.
    public static func count(rule: AlertRule, readings: [BucketPoint]) -> Int {
        var rule = rule
        rule.enabled = true
        rule.sustainSeconds = max(0, rule.sustainSeconds - MinuteSeries.bucketSeconds)
        var evaluator = AlertEvaluator()
        var previous: TimeInterval?
        var alerts = 0
        for point in readings {
            let time = Date(timeIntervalSince1970: point.timestamp)
            if let previous, point.timestamp - previous > longestGap {
                _ = evaluator.evaluate(rule: rule, value: nil, now: time)
            }
            if evaluator.evaluate(rule: rule, value: point.mean, now: time) == .fire { alerts += 1 }
            previous = point.timestamp
        }
        return alerts
    }
}
