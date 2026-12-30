import Foundation

/// Apps, macOS and idle as whole percent that add up to 100, and the first two to the number at the top of the panel.
public struct CPUShares: Sendable, Equatable {
    public let apps: Int
    public let macOS: Int
    public let idle: Int

    /// Nil if a share is not known.
    public init?(_ sample: CPUSample) {
        guard sample.user.isFinite, sample.system.isFinite, sample.totalUsage.isFinite else { return nil }
        func whole(_ value: Double) -> Int { Int(min(100, max(0, value)).rounded()) }
        let used = whole(sample.totalUsage)
        idle = 100 - used
        // Rounding each on its own could miss the total by one.
        apps = min(used, whole(sample.user))
        macOS = used - apps
    }
}

extension PanelSentences {
    /// The load of the last minute against the number of cores.
    public static func waitingLine(_ load: Double, cores: Int) -> String? {
        guard load.isFinite, load >= 0, cores > 0 else { return nil }
        let share = load / Double(cores), all = cores == 1 ? "the one core" : "all \(cores) cores"
        if share < 0.05 { return "Almost nothing to do. Nothing has to wait." }
        if share < 0.9 {
            let busy = max(1, Int(load.rounded()))
            return "Work for about \(busy) of \(cores) \(cores == 1 ? "core" : "cores"). Nothing has to wait."
        }
        let waiting = Int((load - Double(cores)).rounded())
        if waiting < 1 { return "Work for \(all). There is no room left." }
        return "More work than \(all) can do at once. About \(waiting) \(waiting == 1 ? "task waits" : "tasks wait")."
    }
}

extension AppStack {
    /// What all cores used, in the unit of the apps, where 100 is one core.
    ///
    /// The processor may be read less often than the apps. A reading tells the average since the one before it, so it
    /// also counts for the seconds between the two, and the last one until `end`.
    public static func cpuTotals(_ readings: [Sample<CPUSample>], interval: TimeInterval, until end: TimeInterval) -> [ChartPoint] {
        let points = readings.map {
            ChartPoint(timestamp: $0.timestamp.timeIntervalSince1970, value: $0.value.totalUsage * Double($0.value.perCore.count))
        }.filter { $0.value.isFinite }
        guard let last = points.last else { return [] }
        let breaks = HistorySeries.breaks(in: points, interval: interval)
        var filled: [ChartPoint] = []
        for (index, point) in points.enumerated() {
            if index > 0 {
                let before = points[index - 1].timestamp
                if !breaks.contains(where: { $0 > before && $0 < point.timestamp }) {
                    var time = before + 1
                    while time < point.timestamp - 0.5 {
                        filled.append(ChartPoint(timestamp: time, value: point.value))
                        time += 1
                    }
                }
            }
            filled.append(point)
        }
        var time = last.timestamp + 1
        while time <= min(end, last.timestamp + interval * 1.5) {
            filled.append(ChartPoint(timestamp: time, value: last.value))
            time += 1
        }
        return filled
    }

    /// The moment about a minute before the last one, to compare with. Nil if nothing was read around then.
    public var minuteBefore: Moment? {
        guard let last = moments.last else { return nil }
        let wanted = last.timestamp - 60
        return moments.min { abs($0.timestamp - wanted) < abs($1.timestamp - wanted) }
            .flatMap { abs($0.timestamp - wanted) <= 10 ? $0 : nil }
    }
}
