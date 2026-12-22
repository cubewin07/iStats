import Foundation

/// How far back the timeline reaches. Every range has the same number of bars.
public enum TimelineRange: String, CaseIterable, Sendable, Codable, Identifiable {
    case tenMinutes
    case hour
    case day

    public static let barCount = 60

    public var id: String { rawValue }

    public var duration: TimeInterval {
        switch self {
        case .tenMinutes: return 600
        case .hour: return 3_600
        case .day: return 86_400
        }
    }

    public var barDuration: TimeInterval { duration / Double(Self.barCount) }

    public var title: String {
        switch self {
        case .tenMinutes: return "10 min"
        case .hour: return "1 h"
        case .day: return "24 h"
        }
    }

    /// End of the newest bar. Aligned to the bar width so bars keep their contents and step left.
    public func end(now: Date) -> Date {
        let width = barDuration
        return Date(timeIntervalSince1970: (now.timeIntervalSince1970 / width).rounded(.down) * width + width)
    }

    /// The time covered by bar `index` (0 is the oldest).
    public func interval(ofBar index: Int, now: Date) -> Range<Date> {
        let end = end(now: now)
        let start = end.addingTimeInterval(-Double(Self.barCount - index) * barDuration)
        return start..<start.addingTimeInterval(barDuration)
    }
}

/// One bar of a lane.
public struct LaneBar: Sendable, Equatable {
    public let value: Double
    /// Highest reading inside the bar.
    public let peak: Double
    /// The mirrored series (upload, disk writes).
    public let secondary: Double?
    public let status: StatusLevel

    public init(value: Double, peak: Double, secondary: Double? = nil, status: StatusLevel = .fine) {
        self.value = value
        self.peak = peak
        self.secondary = secondary
        self.status = status
    }
}

/// One metric on the shared timeline. A `nil` bar means nothing was recorded then.
public struct LaneModel: Sendable, Equatable, Identifiable {
    public let category: MetricCategory
    public let scale: LaneScale
    public let bars: [LaneBar?]

    public var id: MetricCategory { category }

    public init(category: MetricCategory, scale: LaneScale, bars: [LaneBar?]) {
        self.category = category
        self.scale = scale
        self.bars = bars
    }

    /// Lanes from top to bottom. Desktops show power only when the Mac reports its draw.
    public static func categories(enabled: Set<MetricCategory>, hasBattery: Bool = true, hasSystemPower: Bool = false) -> [MetricCategory] {
        let shown = Set(enabled.map(\.page))
        return [.cpu, .memory, .gpu, .thermal, .network, .disk, .power].filter {
            shown.contains($0) && ($0 != .power || hasBattery || hasSystemPower)
        }
    }

    public static func title(for category: MetricCategory, hasBattery: Bool = true) -> String {
        category.page == .thermal ? "Heat" : category.displayName(hasBattery: hasBattery)
    }

    public static func make(
        category: MetricCategory,
        store: MetricsStore,
        range: TimelineRange,
        hasBattery: Bool = true,
        now: Date = Date()
    ) -> LaneModel {
        let primary: ScalarSeriesKey
        var secondary: ScalarSeriesKey?
        let scale: LaneScale
        switch category {
        case .cpu: (primary, scale) = (.cpuTotal, .percent)
        case .memory: (primary, secondary, scale) = (.memoryUsedPercent, .memoryPressureRank, .percent)
        case .gpu: (primary, scale) = (.gpuUtilization, .percent)
        case .thermal, .fan: (primary, scale) = (.thermalPeakCelsius, .celsius)
        case .network: (primary, secondary, scale) = (.networkInBytesPerSec, .networkOutBytesPerSec, .rate)
        case .disk: (primary, secondary, scale) = (.diskReadBytesPerSec, .diskWriteBytesPerSec, .rate)
        case .power: (primary, scale) = hasBattery ? (.powerChargePercent, .percent) : (.powerWatts, .watts)
        }

        let main = group(store.timelineBuckets(for: primary, range: range, now: now), range: range, now: now)
        let other = secondary.map { group(store.timelineBuckets(for: $0, range: range, now: now), range: range, now: now) }

        let bars: [LaneBar?] = main.enumerated().map { index, buckets in
            guard !buckets.isEmpty else { return nil }
            let mean = buckets.reduce(0) { $0 + $1.mean } / Double(buckets.count)
            let others = other?[index] ?? []
            let status: StatusLevel
            switch category {
            case .memory:
                status = StatusLevel(rank: Int((others.map(\.max).max() ?? 0).rounded()))
            case .power:
                status = hasBattery ? LaneStatus.battery(charge: buckets.map(\.min).min() ?? 100) : .fine
            default:
                // The worst minute decides, so a short problem still shows on the day view.
                status = buckets.map { LaneStatus.status(for: category, value: $0.mean) }.max() ?? .fine
            }
            let mirrored = category == .network || category == .disk
            return LaneBar(
                value: mean,
                peak: buckets.map(\.max).max() ?? mean,
                secondary: mirrored && !others.isEmpty ? others.reduce(0) { $0 + $1.mean } / Double(others.count) : nil,
                status: status
            )
        }
        return LaneModel(category: category, scale: scale, bars: bars)
    }

    private static func group(_ buckets: [BucketPoint], range: TimelineRange, now: Date) -> [[BucketPoint]] {
        var result = [[BucketPoint]](repeating: [], count: TimelineRange.barCount)
        let start = range.end(now: now).timeIntervalSince1970 - range.duration
        for bucket in buckets {
            let index = Int(((bucket.timestamp - start) / range.barDuration).rounded(.down))
            if result.indices.contains(index) { result[index].append(bucket) }
        }
        return result
    }
}

extension StatusLevel {
    public init(rank: Int) {
        self = StatusLevel.allCases.first { $0.severityRank == rank } ?? (rank > 3 ? .critical : .fine)
    }
}

extension MetricsStore {
    /// Raw samples for the short range, one-minute buckets for the long ones.
    func timelineBuckets(for key: ScalarSeriesKey, range: TimelineRange, now: Date) -> [BucketPoint] {
        switch range {
        case .tenMinutes:
            let start = range.end(now: now).addingTimeInterval(-range.duration)
            return scalarPoints(for: key).compactMap { point in
                guard point.timestamp >= start, point.value.isFinite else { return nil }
                return BucketPoint(timestamp: point.timestamp.timeIntervalSince1970, min: point.value, max: point.value, mean: point.value)
            }
        case .hour, .day:
            return longHistory(for: key, duration: range.duration + MinuteSeries.bucketSeconds, bucketWidth: MinuteSeries.bucketSeconds, referenceDate: now)
        }
    }
}
