import Combine
import SwiftUI
import iStatsCore

/// The busiest apps of the last minute. The chart, the rows and the change in them all come from here.
struct CPUMinute: Equatable {
    struct Row: Equatable, Identifiable {
        /// `AppUsage.id`; empty for everything else.
        let id: String
        let name: String
        /// "14 processes" or "part of macOS".
        let note: String?
        let path: String?
        let isSystem: Bool
        let ink: ChartInk
        /// Its place in the values of a moment.
        let layer: Int

        var isEverythingElse: Bool { id.isEmpty }
    }

    /// Largest first, and everything else last.
    let rows: [Row]
    /// From the bottom of the chart up, where an app keeps its place.
    let layers: [Row]
    /// Oldest first, with one value for each layer. A few are from just before the minute.
    let moments: [StackedCurve.Moment]
    /// The same with a moment without values wherever nothing was recorded for a while.
    let drawn: [StackedCurve.Moment]
    /// About a minute before the last moment.
    let before: [Double]?
    let maximum: Double

    static let longestGap = HistorySeries.longestGap

    /// - Parameter order: Of the ids. Left out, that of the chart.
    init?(_ stack: AppStack, order: [String] = [], apps: [AppUsage], interval: TimeInterval) {
        guard !stack.moments.isEmpty else { return nil }
        let running = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let named = stack.layers.enumerated().map { index, layer -> Row in
            let app = running[layer.id]
            let note = app.map { app in
                app.owner == .system ? "part of macOS" : app.parts.count == 1 ? "1 process" : "\(app.parts.count) processes"
            }
            return Row(
                id: layer.id, name: layer.name, note: note, path: app?.appPath, isSystem: app?.owner == .system, ink: .tone(layer.tone), layer: index)
        }
        let rest = [Row(id: "", name: "Everything else", note: nil, path: nil, isSystem: false, ink: .everythingElse, layer: named.count)]
        layers = named + rest
        rows = order.compactMap { id in named.first { $0.id == id } } + named.filter { !order.contains($0.id) } + rest
        moments = stack.moments.map { StackedCurve.Moment(timestamp: $0.timestamp, values: $0.values + [$0.everythingElse]) }
        before = stack.minuteBefore.map { $0.values + [$0.everythingElse] }

        let count = rows.count
        let gaps = HistorySeries.breaks(in: moments.map { ChartPoint(timestamp: $0.timestamp, value: 0) }, interval: interval)
        drawn = (moments + gaps.map { StackedCurve.Moment(timestamp: $0, values: Array(repeating: .nan, count: count)) })
            .sorted { $0.timestamp < $1.timestamp }
        let start = (moments.last?.timestamp ?? 0) - 60
        // Some room above the highest moment. Half a core at least, so that a Mac at rest looks like one.
        maximum = max(50, (moments.filter { $0.timestamp >= start }.map(\.total).max() ?? 0) * 1.18)
    }

    /// What a row says at a moment, or now. Nil where nothing was recorded.
    func value(_ row: Int, at moment: TimeInterval?) -> Double? {
        let row = rows[row].layer
        guard let moment else { return moments.last?.values[row] }
        return moments.min { abs($0.timestamp - moment) < abs($1.timestamp - moment) }
            .flatMap { abs($0.timestamp - moment) <= Self.longestGap / 2 ? $0.values[row] : nil }
    }

    /// The change since a minute ago, in whole percent. Nil if that is not known, or too small to say.
    func change(_ row: Int) -> Int? {
        guard let before, let now = moments.last else { return nil }
        let row = rows[row].layer
        // From the numbers as they are written, so that they add up.
        let change = Int(now.values[row].rounded()) - Int(before[row].rounded())
        return change == 0 ? nil : change
    }
}

extension CPUMinute {
    /// The same for the rows and for the sentence above them.
    @MainActor
    static func stack(_ coordinator: MetricsCoordinator, interval: TimeInterval, tones: inout AppTones, at date: Date) -> AppStack? {
        AppStack.make(
            history: coordinator.appHistory, reading: .cpu, span: .minute, leadIn: 30,
            totals: AppStack.cpuTotals(
                coordinator.cpuHistory.filter { date.timeIntervalSince($0.timestamp) < 150 }, interval: interval,
                until: date.timeIntervalSince1970),
            tones: &tones, at: date)
    }
}

/// Follows the app readings. The readings of the processor between them only add to the total.
@MainActor
final class CPUMinuteFeed: ObservableObject {
    @Published private(set) var minute: CPUMinute?

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private var tones = AppTones()
    private var latest: Sample<ProcessSample>?
    private var subscription: AnyCancellable?
    private var isSeen = true

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        subscription = coordinator.$latestProcesses.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }
    }

    /// While nobody can see the panel it does nothing, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    private func update() {
        guard isSeen, let latest else { return }
        let stack = CPUMinute.stack(coordinator, interval: preferences.refreshInterval, tones: &tones, at: latest.timestamp)
        let next = stack.flatMap { CPUMinute($0, order: coordinator.rankBusiest($0), apps: latest.value.apps, interval: MetricsCoordinator.defaultProcessIntervals.panelOpen) }
        if next != minute { minute = next }
    }
}

/// Everything on Details, from one reading of the processor.
struct CPUDetailsReading: Equatable {
    struct Cluster: Equatable {
        let name: String
        let value: String
    }

    struct Core: Equatable, Identifiable {
        let id: Int
        let name: String
        let fullName: String
        let percent: String
        let minute: [ChartPoint]
    }

    let shares: CPUShares?
    let load: LoadAverage?
    let clusters: [Cluster]
    let cores: [Core]
    let end: TimeInterval

    init(_ sample: Sample<CPUSample>, history: [Sample<CPUSample>]) {
        let cpu = sample.value, chip = ChipReading(sample: sample, history: history)
        let end = sample.timestamp.timeIntervalSince1970
        self.end = end
        shares = CPUShares(cpu)
        load = cpu.loadAverage.flatMap { $0.oneMinute.isFinite && $0.oneMinute >= 0 ? $0 : nil }
        clusters = chip.layout.clusters.compactMap { cluster in
            let name: String, percent: Double?, clock: UInt64?
            switch cluster.group {
            case .efficiency: (name, percent, clock) = ("Efficiency", cpu.efficiencyUsage, cpu.efficiencyClockHz)
            case .performance: (name, percent, clock) = ("Performance", cpu.performanceUsage, cpu.performanceClockHz)
            // One kind of core alone is the whole processor, which the panel shows already.
            case .all: return nil
            }
            return Cluster(
                name: "\(name), \(cluster.coreCount) \(cluster.coreCount == 1 ? "core" : "cores")",
                value: (percent.map(ChipReading.whole) ?? "—") + "%" + (clock.map { " at " + ChipReading.clock($0) } ?? ""))
        }
        // The same calm line as in the picture.
        cores = chip.cores.enumerated().map { index, core in
            Core(
                id: index, name: chip.layout.shortName(ofCore: index), fullName: chip.layout.name(ofCore: index),
                percent: ChipReading.whole(core.percent) + "%",
                minute: core.minute.map { ChartPoint(timestamp: end - MinuteCurve.seconds * (1 - $0.x), value: $0.value) })
        }
    }
}

@MainActor
final class CPUDetailsFeed: ObservableObject {
    @Published private(set) var reading: CPUDetailsReading?

    private let coordinator: MetricsCoordinator
    private var latest: Sample<CPUSample>?
    private var subscription: AnyCancellable?
    private var isSeen = true

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        subscription = coordinator.$latestCPU.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    private func update() {
        guard isSeen, let latest else { return }
        let next = CPUDetailsReading(latest, history: coordinator.cpuHistory)
        if next != reading { reading = next }
    }
}
