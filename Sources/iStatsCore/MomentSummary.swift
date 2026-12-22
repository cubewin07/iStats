import Foundation

/// The two lines at the top of the popover: what is or was going on, and who was busy.
public struct MomentSummary: Sendable, Equatable {
    public let title: String
    public let detail: String
    public let status: StatusLevel

    public init(title: String, detail: String, status: StatusLevel = .fine) {
        self.title = title
        self.detail = detail
        self.status = status
    }

    // MARK: - A past moment

    public static func past(
        title: String,
        lanes: [LaneModel],
        bar index: Int,
        apps: AppMoment?,
        events: [TimelineEvent]
    ) -> MomentSummary {
        let here = lanes.compactMap { lane in lane.bars.indices.contains(index) ? lane.bars[index].map { (lane.category, $0) } : nil }
        if here.isEmpty {
            return MomentSummary(title: title, detail: events.last?.kind.text ?? "Nothing was recorded")
        }
        let problems = here.filter { $0.1.status >= .warning }.sorted { $0.1.status > $1.1.status }
        guard let worst = problems.first else {
            return MomentSummary(title: title, detail: events.last?.kind.text ?? "Nothing unusual")
        }
        let words = problems.prefix(2).map { problem($0.0) }.joined(separator: ", ").capitalizedFirst
        let app = mainApp(for: worst.0, total: worst.1.value, apps: apps)
        return MomentSummary(title: title, detail: app.map { "\(words), mostly \($0.name)" } ?? words, status: worst.1.status)
    }

    // MARK: - The last time something happened

    /// "CPU was busy 23 min ago, mostly Xcode", or `nil` when nothing did. Skips the current minute.
    public static func lastNotable(
        store: MetricsStore,
        categories: [MetricCategory],
        history: AppHistory,
        now: Date = Date()
    ) -> String? {
        var latest: (category: MetricCategory, bucket: BucketPoint)?
        for category in categories {
            let key: ScalarSeriesKey
            switch category {
            case .cpu: key = .cpuTotal
            case .gpu: key = .gpuUtilization
            case .thermal, .fan: key = .thermalPeakCelsius
            case .memory: key = .memoryPressureRank
            default: continue
            }
            let buckets = store.longHistory(for: key, duration: 86_400, bucketWidth: 60, referenceDate: now)
            let found = buckets.last { bucket in
                guard bucket.timestamp < now.timeIntervalSince1970 - 60 else { return false }
                if category == .memory { return bucket.mean >= Double(StatusLevel.warning.severityRank) }
                return LaneStatus.status(for: category, value: bucket.mean) >= .warning
            }
            if let found, found.timestamp > (latest?.bucket.timestamp ?? 0) { latest = (category, found) }
        }
        guard let latest else { return nil }
        let start = Date(timeIntervalSince1970: latest.bucket.timestamp - 30)
        let moment = history.busiest(in: start..<start.addingTimeInterval(60), for: latest.category)
        let app = mainApp(for: latest.category, total: latest.bucket.mean, apps: moment)
        let text = "\(problem(latest.category).capitalizedFirst) \(ago(now.timeIntervalSince1970 - latest.bucket.timestamp))"
        return app.map { "\(text), mostly \($0.name)" } ?? text
    }

    // MARK: - Wording

    /// The app that explains a lane: only when it accounts for more than half of it.
    /// Heat and memory have no share that could be compared, so no app is named for them.
    static func mainApp(for category: MetricCategory, total: Double, apps: AppMoment?) -> AppUse? {
        guard category == .cpu || category == .gpu, total > 0,
              let top = apps?.apps(for: category).first, top.value > total / 2 else { return nil }
        return top
    }

    static func problem(_ category: MetricCategory) -> String {
        switch category {
        case .cpu: return "CPU busy"
        case .gpu: return "GPU busy"
        case .memory: return "memory under pressure"
        case .thermal, .fan: return "running hot"
        case .power: return "battery low"
        case .network: return "network problem"
        case .disk: return "disk nearly full"
        }
    }

    public static func ago(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 || hours >= 6 ? "\(hours) h ago" : "\(hours) h \(rest) min ago"
    }
}

/// Holds back a verdict until its problem has lasted, so one busy sample does not raise an alarm.
/// It reads the recorded history, so a popover opened in the middle of a problem reports it at once.
public enum VerdictGate {
    public static let sustain: TimeInterval = 10

    public static func filter(_ verdict: HealthVerdict, store: MetricsStore, now: Date = Date()) -> HealthVerdict {
        guard verdict.status >= .warning, let category = verdict.category else { return verdict }
        return isSustained(category, store: store, now: now) ? verdict : .allGood
    }

    static func isSustained(_ category: MetricCategory, store: MetricsStore, now: Date) -> Bool {
        let key: ScalarSeriesKey
        switch category {
        case .cpu: key = .cpuTotal
        case .gpu: key = .gpuUtilization
        case .memory: key = .memoryPressureRank
        // The rest change slowly or are states of their own.
        case .thermal, .fan, .network, .disk, .power: return true
        }
        let start = now.addingTimeInterval(-sustain)
        let points = store.scalarPoints(for: key)
        // The last reading before the window counts too: the problem must already be there when it starts.
        guard let first = points.lastIndex(where: { $0.timestamp <= start }) else { return false }
        return points[first...].allSatisfy { point in
            category == .memory
                ? point.value >= Double(StatusLevel.warning.severityRank)
                : LaneStatus.status(for: category, value: point.value) >= .warning
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
