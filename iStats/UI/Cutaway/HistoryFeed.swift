import Combine
import SwiftUI
import iStatsCore

/// The number of a History chart in the unit chosen in Settings.
enum HistoryUnit: Hashable {
    case percent
    /// Memory is counted in units of 1024 and sold as GB.
    case memory
    case temperature(Units.TemperatureUnit)
    case speed
    case watts
    case traffic(arrow: String, Units.NetworkUnit, Units.ByteUnitStandard)
    case drive(Units.ByteUnitStandard)

    /// "12.4" and "MB/s".
    func parts(_ value: Double) -> (number: String, unit: String) {
        guard value.isFinite else { return ("—", "") }
        switch self {
        case .percent: return ("\(Int(value.rounded()))", "%")
        case .memory: return (String(format: "%.1f", value / 1_073_741_824), "GB")
        case .temperature(let unit):
            return ("\(Int((unit == .fahrenheit ? value * 9 / 5 + 32 : value).rounded()))", "°")
        case .speed: return (Units.groupedCount(Int(value.rounded())), "")
        case .watts: return (String(format: "%.1f", value), "W")
        case .traffic(let arrow, let unit, let standard):
            let parts = Units.rateComponents(value, unit: unit, standard: standard)
            let isLarge = ["M", "G", "T"].contains { parts.unit.hasPrefix($0) }
            return (arrow + " " + String(format: isLarge && parts.value < 99.95 ? "%.1f" : "%.0f", parts.value), parts.unit)
        case .drive(let standard):
            let parts = Units.rateComponents(value, unit: .bytesPerSecond, standard: standard)
            return (String(format: parts.format, parts.value), parts.unit)
        }
    }

    func text(_ value: Double, withUnit: Bool = true) -> String {
        let (number, unit) = parts(value)
        if unit.isEmpty || !withUnit && unit != "%" && unit != "°" { return number }
        return number + (unit == "%" || unit == "°" ? "" : " ") + unit
    }

    /// The top of a scale, a round number.
    func scaleText(_ value: Double) -> String { self == .watts ? "\(Int(value.rounded())) W" : fullText(value) }

    /// For the scale and for VoiceOver, where a bare number says too little.
    func fullText(_ value: Double) -> String {
        switch self {
        case .speed: return text(value) + " RPM"
        case .traffic: return String(text(value).dropFirst(2))
        default: return text(value)
        }
    }
}

/// Everything a History card shows. Equal ones draw nothing.
struct HistoryReading: Hashable {
    enum Layout: Hashable {
        /// One or two lines with one unit from the same base.
        case together
        /// The second line hangs below the middle.
        case mirrored
        /// Two units, so two charts below each other.
        case split
    }

    struct Channel: Hashable {
        let name: String
        let ink: ChartInk
        /// Oldest first, with a few from before the range that lead the line in.
        let points: [ChartPoint]
        let breaks: [TimeInterval]
        /// The value at the top of the chart.
        let maximum: Double
        let unit: HistoryUnit
    }

    let layout: Layout
    let channels: [Channel]
    let range: HistoryTimeRange
    let end: TimeInterval
    let longestGap: TimeInterval

    /// The readings of each channel within the range. Worked out once, because the pointer asks at every move.
    private let shown: [[ChartPoint]]
    /// Of the first channel, which the pins and the pointer follow. If it has no readings, there are no pins.
    let pins: HistoryPins?

    init(layout: Layout, channels: [Channel], range: HistoryTimeRange, end: TimeInterval, longestGap: TimeInterval) {
        self.layout = layout
        self.channels = channels
        self.range = range
        self.end = end
        self.longestGap = longestGap
        let start = end - range.durationSeconds
        shown = channels.map { $0.points.filter { $0.timestamp >= start && $0.timestamp <= end && $0.value.isFinite } }
        pins = shown.first.flatMap(HistoryPins.init)
    }

    var start: TimeInterval { end - range.durationSeconds }

    func points(_ index: Int) -> [ChartPoint] { shown[index] }

    func curve(_ index: Int) -> SmoothCurve {
        let channel = channels[index]
        // At most two readings for each of 60 stretches, the lowest and the highest, so that a long range stays a line.
        return HistorySeries.curve(channel.points, breaks: channel.breaks, longestGap: longestGap, bucketSeconds: range.durationSeconds / 60)
    }

    /// The stored reading of a channel nearest to a moment.
    func value(_ index: Int, at moment: TimeInterval) -> Double? {
        guard channels.indices.contains(index) else { return nil }
        let points = points(index)
        // The pointer asks at every move, so look only at the readings beside the moment. A little beyond an end counts as that end, as in `ScrubModel`.
        let near = HistorySeries.near(moment, in: points)
        return near.min { (abs($0.timestamp - moment), -$0.timestamp) < (abs($1.timestamp - moment), -$1.timestamp) }
            .flatMap { abs($0.timestamp - moment) <= longestGap / 2 ? $0.value : nil }
    }
}

/// Reads the history of one category for its History tab. The coordinator announces every change of every category;
/// this looks only when there is a new reading of its own.
@MainActor
final class HistoryFeed: ObservableObject {
    @Published private(set) var reading: HistoryReading?
    @Published private(set) var range: HistoryTimeRange

    private let category: MetricCategory
    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private var subscription: AnyCancellable?
    private var isScheduled = false
    private var isSeen = true
    private var stamp: Stamp?
    /// How often the history was read. Tests watch it.
    private(set) var updateCount = 0

    private struct Stamp: Equatable {
        let latest: [Date?]
        let range: HistoryTimeRange
        let temperature: Units.TemperatureUnit
        let network: Units.NetworkUnit
        let bytes: Units.ByteUnitStandard
        let interval: TimeInterval
    }

    /// As on the boards, until the user chooses another.
    static let defaultRange = HistoryTimeRange.fifteenMinutes

    init(category: MetricCategory, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.category = category
        self.coordinator = coordinator
        self.preferences = preferences
        range = preferences.chosenHistoryRange(for: category) ?? Self.defaultRange
        update()
        subscription = coordinator.objectWillChange.merge(with: preferences.objectWillChange).sink { [weak self] in
            MainActor.assumeIsolated { self?.schedule() }
        }
    }

    func show(_ range: HistoryTimeRange) {
        guard range != self.range else { return }
        self.range = range
        preferences.setHistoryRange(range, for: category)
        update()
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        if seen { update() }
    }

    private func schedule() {
        guard isSeen, !isScheduled else { return }
        isScheduled = true
        // The change arrives after its announcement.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isScheduled = false
                if self.isSeen { self.update() }
            }
        }
    }

    private func update() {
        // Fan speed and heat are read apart from each other and shown together.
        let sources: [MetricCategory] = category == .fan ? [.fan, .thermal] : [category]
        let next = Stamp(
            latest: sources.map { coordinator.store.latest(for: $0)?.timestamp }, range: range, temperature: preferences.temperatureUnit,
            network: preferences.networkUnit, bytes: preferences.byteUnitStandard, interval: preferences.refreshInterval)
        guard next != stamp else { return }
        stamp = next
        updateCount += 1
        let reading = next.latest.compactMap { $0 }.max().map(read)
        if reading != self.reading { self.reading = reading }
    }

    // MARK: - Reading

    private func read(at date: Date) -> HistoryReading {
        let isLong = range.durationSeconds > 900
        let gap = isLong ? HistorySeries.longestMinuteGap : HistorySeries.longestGap

        func points(_ key: ScalarSeriesKey) -> [ChartPoint] {
            let duration = range.durationSeconds + gap
            guard isLong else { return coordinator.timedScalarHistory(for: key, duration: duration, referenceDate: date) }
            return HistorySeries.minutes(
                coordinator.bucketedScalarHistory(for: key, duration: duration, bucketWidth: 60, referenceDate: date),
                latest: coordinator.timedScalarHistory(for: key, duration: gap, referenceDate: date).last)
        }
        func highest(_ points: [ChartPoint]) -> Double { points.map(\.value).max() ?? 0 }
        func channel(_ name: String, _ ink: ChartInk, _ points: [ChartPoint], _ maximum: Double, _ unit: HistoryUnit) -> HistoryReading.Channel {
            .init(
                name: name, ink: ink, points: points, breaks: isLong ? [] : HistorySeries.breaks(in: points, interval: preferences.refreshInterval),
                maximum: maximum, unit: unit)
        }
        func reading(_ layout: HistoryReading.Layout, _ channels: [HistoryReading.Channel]) -> HistoryReading {
            HistoryReading(
                layout: layout, channels: channels, range: range,
                end: channels.compactMap { $0.points.last?.timestamp }.max() ?? date.timeIntervalSince1970, longestGap: gap)
        }

        let heat = HistoryUnit.temperature(preferences.temperatureUnit), hottest = 105.0
        let standard = preferences.byteUnitStandard
        switch category {
        case .cpu:
            return reading(.together, [
                channel("Apps", .accent, points(.cpuUser), 100, .percent), channel("macOS", .second, points(.cpuSystem), 100, .percent),
            ])
        case .memory:
            let total = coordinator.latestMemory.map { Double($0.value.total) } ?? 0
            let used = points(.memoryUsedPercent).map { ChartPoint(timestamp: $0.timestamp, value: $0.value / 100 * total) }
            return reading(.together, [channel("In use", .accent, used, max(total, 1), .memory)])
        case .gpu:
            return reading(.together, [channel("GPU", .accent, points(.gpuUtilization), 100, .percent)])
        case .thermal:
            let cpu = points(.thermalCPU), gpu = points(.thermalGPU)
            // Some Macs do not say which part a sensor belongs to.
            guard !cpu.isEmpty else { return reading(.together, [channel("Hottest", .accent, points(.thermalPeakCelsius), hottest, heat)]) }
            return reading(.together, [channel("CPU", .accent, cpu, hottest, heat)] + (gpu.isEmpty ? [] : [channel("GPU", .second, gpu, hottest, heat)]))
        case .fan:
            let speeds = points(.fanMaxRPM), cpu = points(.thermalCPU)
            let fastest = coordinator.latestFan?.value.fans.compactMap(\.maxRPM).max().map(Double.init) ?? 6000
            let top = (max(fastest, highest(speeds), 1) / 500).rounded(.up) * 500
            return reading(.split, [
                channel("Fans", .accent, speeds, top, .speed), channel(cpu.isEmpty ? "Heat" : "CPU heat", .second, cpu.isEmpty ? points(.thermalPeakCelsius) : cpu, hottest, heat),
            ])
        case .network:
            let down = points(.networkInBytesPerSec), up = points(.networkOutBytesPerSec)
            let unit = preferences.networkUnit, base: Double = unit == .bytesPerSecond && standard == .iec ? 1024 : 1000
            // Each side has its own scale, as on the board. An idle connection must not look busy.
            return reading(.mirrored, [
                channel("Down", .accent, down, HistorySeries.top(highest(down), least: 100_000, base: base), .traffic(arrow: "↓", unit, standard)),
                channel("Up", .upload, up, HistorySeries.top(highest(up), least: 100_000, base: base), .traffic(arrow: "↑", unit, standard)),
            ])
        case .disk:
            let read = points(.diskReadBytesPerSec), write = points(.diskWriteBytesPerSec)
            let top = HistorySeries.top(max(highest(read), highest(write)), least: 1_000_000, base: standard == .iec ? 1024 : 1000)
            return reading(.mirrored, [
                channel("Read", .accent, read, top, .drive(standard)), channel("Write", .second, write, top, .drive(standard)),
            ])
        case .power:
            let watts = points(.powerWatts)
            let power = channel("Power", .accent, watts, HistorySeries.top(highest(watts), of: [45, 60, 100, 150, 200, 300, 500]), .watts)
            guard coordinator.latestPower?.value.hasBattery ?? true else { return reading(.together, [power]) }
            return reading(.split, [power, channel("Charge", .second, points(.powerChargePercent), 100, .percent)])
        }
    }
}
