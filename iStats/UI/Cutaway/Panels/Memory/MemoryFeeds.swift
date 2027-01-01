import Combine
import SwiftUI
import iStatsCore

/// Follows the memory readings for the picture: the coordinator announces every category, and each announcement would
/// make the picture work.
@MainActor
final class MemoryFeed: ObservableObject {
    @Published private(set) var reading: MemoryReading?

    private var latest: Sample<MemorySample>?
    private var subscription: AnyCancellable?
    private var isSeen = true

    init(coordinator: MetricsCoordinator) {
        subscription = coordinator.$latestMemory.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }
    }

    /// While nobody can see the panel it keeps its last picture, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    private func update() {
        guard isSeen, let latest else { return }
        let next = MemoryReading(latest.value)
        if next != reading { reading = next }
    }
}

/// The last hour. macOS tells only whether memory is normal, tight or very tight, so the line is the memory in use, and
/// amber where macOS called it tight.
struct MemoryHour: Equatable {
    /// Percent of all memory: averages of a minute, and the last reading itself.
    let points: [ChartPoint]
    let tight: [ClosedRange<TimeInterval>]
    let end: TimeInterval
    let caption: String

    static let longestGap = HistorySeries.longestMinuteGap

    /// - Parameter levels: 0 is normal, from `ScalarSeriesKey.memoryPressure`.
    @MainActor
    init(points: [ChartPoint], levels: [ChartPoint], now: MemoryPressure, end: TimeInterval, clock: (Date) -> String = MemoryHour.clock) {
        self.points = points
        self.end = end
        tight = PressureLine.stretches(of: levels.filter { $0.timestamp > end - 3600 }, longestGap: Self.longestGap)
        let first = points.first { $0.timestamp > end - 3600 }?.timestamp ?? end
        caption = PanelSentences.pressure(
            now, tight: tight, lasted: tight.last.map { PanelSentences.tightSeconds(in: $0, levels: levels, end: end) }, watched: end - first, end: end,
            clock: clock)
    }

    /// "14:05", or "2:05 PM" where that is usual.
    static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// The apps as blocks. Their numbers are those of the app table.
struct MemoryFilling: Equatable {
    struct Block: Equatable, Identifiable {
        /// `AppUsage.id`; empty for all others.
        let id: String
        let name: String
        let value: String
        let path: String?
        let isSystem: Bool
        let frame: CGRect
        /// "+0.8" and the sentence that explains it.
        let badge: String?
        let growth: String?

        var isOthers: Bool { id.isEmpty }
        /// Name and number beside the icon instead of below it.
        var isLow: Bool { frame.height < 70 }
    }

    let blocks: [Block]
    /// All blocks together, such as "15.8 GB".
    let total: String
    /// What the largest app used over the last hour.
    let line: [ChartPoint]
    let end: TimeInterval
    let sentence: String

    static let size = CGSize(width: 368, height: 142)
    static let gap: CGFloat = 4
    /// Holds an icon beside a short name and "1.3 GB".
    private static let smallest = CGSize(width: 92, height: 40)
    /// What the smallest block of the board takes, with its gap.
    private static let preferred = CGSize(width: 102, height: 58)

    struct Grown: Equatable {
        let name: String
        let growth: MemoryGrowth
    }

    /// - Parameters:
    ///   - total: What all apps use together. Nil if macOS does not say.
    ///   - grown: By `AppUsage.id`.
    ///   - line: The last hour of the app with this id.
    init?(apps: [AppUsage], total: UInt64?, grown: [String: Grown], watched: TimeInterval, end: TimeInterval, line: (String) -> [ChartPoint]) {
        let known = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sum = known.values.reduce(0) { $0 + Double($1.memoryBytes) }, all = total.map { Double($0) } ?? sum
        // One gap more, which every block leaves at its right and its lower edge.
        let room = CGRect(x: 0, y: 0, width: Self.size.width + Self.gap, height: Self.size.height + Self.gap)
        let found = Treemap.blocks(
            items: known.values.map { .init(id: $0.id, value: Double($0.memoryBytes)) }, other: max(0, all - sum), in: room,
            smallest: Self.smallest, preferred: Self.preferred, gap: Self.gap)
        guard !known.isEmpty, !found.isEmpty else { return nil }
        self.total = AppText.value(max(sum, all), of: .memory)
        blocks = found.map { block in
            let app = block.id.flatMap { known[$0] }, growth = app.flatMap { grown[$0.id] }
            let x = block.frame.minX.rounded(), y = block.frame.minY.rounded()
            return Block(
                id: app?.id ?? "", name: app?.name ?? "Others", value: AppText.value(block.value, of: .memory), path: app?.appPath,
                isSystem: app?.owner == .system,
                frame: CGRect(x: x, y: y, width: block.frame.maxX.rounded() - x - Self.gap, height: block.frame.maxY.rounded() - y - Self.gap),
                badge: growth.map { PanelSentences.growthBadge($0.growth) }, growth: growth.map { PanelSentences.growth(of: $0.name, $0.growth) })
        }
        self.line = blocks.first.flatMap { $0.isOthers || $0.frame.height < 120 ? nil : line($0.id) } ?? []
        self.end = end
        let words = PanelSentences.growth(grown.values.sorted { $0.name < $1.name }.map { ($0.name, $0.growth) }, watched: watched)
        // macOS counts what an app has compressed or moved to the SSD as its own, but not as memory of the apps. So the
        // blocks can hold more than "Apps" in the picture says.
        sentence = sum > all * 1.05 ? words + " The \(self.total) include what is compressed or on the SSD." : words
    }
}

/// Follows the memory and the app readings for the cards on Now.
@MainActor
final class MemoryNowFeed: ObservableObject {
    @Published private(set) var hour: MemoryHour?
    @Published private(set) var filling: MemoryFilling?

    private let coordinator: MetricsCoordinator
    private var memory: Sample<MemorySample>?
    private var processes: Sample<ProcessSample>?
    private var subscriptions: Set<AnyCancellable> = []
    private var isSeen = true
    /// Worked out once for each reading of the apps.
    private var grown: (at: Date, apps: [String: MemoryFilling.Grown], watched: TimeInterval)?

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        coordinator.$latestMemory.sink { [weak self] in
            self?.memory = $0
            self?.update(isMemory: true)
        }.store(in: &subscriptions)
        coordinator.$latestProcesses.sink { [weak self] in
            self?.processes = $0
            self?.update(isMemory: false)
        }.store(in: &subscriptions)
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update(isMemory: true)
    }

    private func update(isMemory: Bool) {
        guard isSeen else { return }
        let total = memory.flatMap { MemoryReading($0.value).cells?[.apps]?.bytes }
        if isMemory, let memory {
            let next = readHour(memory)
            if next != hour { hour = next }
        }
        guard let processes else { return }
        let next = fill(processes, total: total)
        if next != filling { filling = next }
    }

    private func readHour(_ memory: Sample<MemorySample>) -> MemoryHour {
        let date = memory.timestamp, gap = MemoryHour.longestGap
        func points(_ key: ScalarSeriesKey) -> [ChartPoint] {
            HistorySeries.minutes(
                coordinator.bucketedScalarHistory(for: key, duration: 3600 + gap, bucketWidth: 60, referenceDate: date),
                latest: coordinator.timedScalarHistory(for: key, duration: gap, referenceDate: date).last)
        }
        return MemoryHour(
            points: points(.memoryUsedPercent), levels: points(.memoryPressure), now: memory.value.pressure, end: date.timeIntervalSince1970)
    }

    private func fill(_ processes: Sample<ProcessSample>, total: UInt64?) -> MemoryFilling? {
        let date = processes.timestamp, history = coordinator.appHistory
        if grown?.at != date {
            let running = Dictionary(processes.value.apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var apps: [String: MemoryFilling.Grown] = [:], first = date.timeIntervalSince1970
            for app in history.apps {
                let points = app.minutePoints(at: date)
                first = min(first, points.first?.timestamp ?? first)
                guard let now = running[app.id], let growth = MemoryGrowth(points: points, openedAt: now.startDate, at: date) else { continue }
                apps[app.id] = .init(name: now.name, growth: growth)
            }
            grown = (date, apps, date.timeIntervalSince1970 - first)
        }
        return MemoryFilling(
            apps: processes.value.apps, total: total, grown: grown?.apps ?? [:], watched: grown?.watched ?? 0, end: date.timeIntervalSince1970,
            line: { id in
                (history[id]?.minutePoints(at: date) ?? []).map { ChartPoint(timestamp: $0.timestamp, value: Double($0.memoryBytes)) }
            })
    }
}

/// Everything on Details, from one reading of the memory.
struct MemoryDetailsReading: Equatable {
    struct Row: Equatable {
        let name: String
        let value: String
        let term: MetricTerm?
    }

    /// "0.6 of 2.0 GB".
    let swap: String
    /// How full the space on the SSD is, from 0 to 1.
    let swapShare: Double
    /// "12 KB/s". Nil until there are two readings to compare.
    let out: String?
    let back: String?
    let rows: [Row]

    init(_ sample: MemorySample, standard: Units.ByteUnitStandard) {
        let total = sample.swapTotal ?? 0
        swap = Self.swap(sample.swapUsed, of: sample.swapTotal)
        swapShare = total > 0 ? min(1, Double(sample.swapUsed) / Double(total)) : 0
        func rate(_ value: Double?) -> String? {
            value.flatMap { value in
                guard value.isFinite, value >= 0 else { return nil }
                // Bytes would be a unit of their own for next to nothing.
                let base = standard == .si ? 1000.0 : 1024.0, unit = standard == .si ? "KB/s" : "KiB/s"
                return value < base / 2 ? (value > 0 ? "<1 \(unit)" : "0 \(unit)")
                    : Units.formatCompactRate(max(value, base), unit: .bytesPerSecond, standard: standard)
            }
        }
        out = rate(sample.swapOutBytesPerSec)
        back = rate(sample.swapInBytesPerSec)
        rows = [
            ("Wired", sample.wired, .wired), ("Compressed", sample.compressed, .compressed), ("Active pages", sample.active, nil),
            ("Inactive pages", sample.inactive, nil),
        ].compactMap { (row: (name: String, bytes: UInt64?, term: MetricTerm?)) in
            row.bytes.map { Row(name: row.name, value: MemoryReading.text($0), term: row.term) }
        }
    }

    static func swap(_ used: UInt64, of total: UInt64?) -> String {
        guard used > 0 else { return "Not in use" }
        guard let total, total > 0 else { return MemoryReading.text(used) }
        // One unit for both, unless that would leave nothing of a small amount.
        let gigabytes = Double(used) / 1_073_741_824
        return (total >= 1 << 30 && gigabytes >= 0.1 ? String(format: "%.1f", gigabytes) : MemoryReading.text(used)) + " of \(MemoryReading.text(total))"
    }
}

@MainActor
final class MemoryDetailsFeed: ObservableObject {
    @Published private(set) var reading: MemoryDetailsReading?

    private var latest: Sample<MemorySample>?
    private var standard: Units.ByteUnitStandard
    private var subscriptions: Set<AnyCancellable> = []
    private var isSeen = true

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        standard = preferences.byteUnitStandard
        coordinator.$latestMemory.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }.store(in: &subscriptions)
        preferences.$byteUnitStandard.sink { [weak self] in
            self?.standard = $0
            self?.update()
        }.store(in: &subscriptions)
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    private func update() {
        guard isSeen, let latest else { return }
        let next = MemoryDetailsReading(latest.value, standard: standard)
        if next != reading { reading = next }
    }
}
