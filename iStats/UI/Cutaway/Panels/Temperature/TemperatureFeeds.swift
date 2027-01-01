import Combine
import SwiftUI
import iStatsCore

/// The lowest and highest reading of each part today. The minutes of the day are read once a minute; in between only
/// the newest reading counts.
@MainActor
struct HeatDay {
    private var minute: Int?
    private var days: [MetricSource: DayRange] = [:]

    mutating func include(_ sample: Sample<ThermalSample>, from coordinator: MetricsCoordinator) {
        let now = sample.timestamp, minute = Int((now.timeIntervalSince1970 / 60).rounded(.down))
        if minute != self.minute {
            self.minute = minute
            days = [:]
            for source in MetricSource.allCases {
                days[source] = DayRange(
                    coordinator.bucketedScalarHistory(
                        for: source.heatSeries, duration: DayRange.duration(at: now), bucketWidth: MinuteSeries.bucketSeconds, referenceDate: now),
                    at: now)
            }
        }
        for source in MetricSource.allCases {
            if let celsius = ThermalSensorClassifier.peakCelsius(in: sample.value, for: source) { days[source]?.include(celsius, at: now) }
        }
    }

    var ranges: [MetricSource: ClosedRange<Double>] { days.mapValues(\.range) }

    /// "today", or "since 09:12". One of them for all parts, because they are read together.
    var period: String { days[.peak]?.words(clock: Self.clock) ?? "today" }

    nonisolated static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

/// The Mac you own, with its heat. The Temperature picture and that of a Mac without fans show it.
@MainActor
final class TemperatureFeed: ObservableObject {
    struct Shown: Equatable {
        var reading: TemperatureReading?
        var mac = MachineLayout.of(.unknown, hasBattery: true)
        /// Only for a Mac that is drawn as another one.
        var macName: String?
        var fanCount: Int?
        var unit = Units.TemperatureUnit.celsius
        var pressure: ThermalPressure?
    }

    @Published private(set) var shown = Shown()

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch
    private var day = HeatDay()

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        watch = PanelWatch([coordinator.thermalChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        var next = Shown()
        if let sample = coordinator.latestThermal {
            day.include(sample, from: coordinator)
            next.reading = TemperatureReading(sample.value, ranges: day.ranges, period: day.period)
            next.pressure = sample.value.pressure
        }
        let machine = coordinator.machine
        next.mac = .of(machine?.family ?? .unknown, hasBattery: coordinator.latestPower?.value.hasBattery ?? true)
        next.macName = machine?.family == .macPro ? machine?.name : nil
        next.fanCount = coordinator.latestFan?.value.fans.count
        next.unit = preferences.temperatureUnit
        if next != shown { shown = next }
    }
}

/// The last 30 minutes of heat with the apps that were busy.
struct WarmUp: Equatable {
    /// "CPU", or what stands for it on a Mac that does not name its parts.
    let part: String
    let sentence: String
    let minutes: [Date]
    let celsius: [Double?]
    let lanes: [Lanes.Lane]
    let riseMinute: Int?
    let activity: AppReading

    /// The part with the busy apps: the hotter one of processor and graphics. `before` keeps its place until the other
    /// is clearly hotter, so that the card does not go back and forth.
    static func source(_ sample: ThermalSample, before: MetricSource?) -> MetricSource {
        let cpu = ThermalSensorClassifier.peakCelsius(in: sample, for: .cpu), gpu = ThermalSensorClassifier.peakCelsius(in: sample, for: .gpu)
        guard let cpu else { return gpu == nil ? .peak : .gpu }
        guard let gpu else { return .cpu }
        return gpu > cpu + (before == .gpu ? -2 : 2) ? .gpu : .cpu
    }

    @MainActor
    init?(_ sample: Sample<ThermalSample>, source: MetricSource, coordinator: MetricsCoordinator, unit: Units.TemperatureUnit) {
        let now = sample.timestamp, history = coordinator.appHistory
        let heat = coordinator.bucketedScalarHistory(
            for: source.heatSeries, duration: Double(HeatTimeline.defaultMinutes) * 60, bucketWidth: MinuteSeries.bucketSeconds, referenceDate: now)
        guard let timeline = HeatTimeline(
            heat: heat.map { ChartPoint(timestamp: $0.timestamp, value: $0.mean) }, history: history, activity: source == .gpu ? .graphics : .cpu, at: now)
        else { return nil }
        part = source == .peak ? "Peak" : source.displayName
        sentence = PanelSentences.warmedUp(timeline, part: part, unit: unit, saysWhen: true) ?? ""
        minutes = timeline.minutes
        // The end of the line is the reading that the picture shows, not the average of a minute that is not over.
        celsius = timeline.celsius.dropLast() + [ThermalSensorClassifier.peakCelsius(in: sample.value, for: source)]
        riseMinute = timeline.rise?.minute
        let activity = source == .gpu ? AppReading.graphics : .cpu
        self.activity = activity
        let running = coordinator.latestProcesses.map { Dictionary($0.value.apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        lanes = timeline.lanes.map { lane in
            let app = history[lane.id]
            return .init(
                id: lane.id, name: lane.name, values: lane.values,
                now: running.map { running in running[lane.id].map { activity == .cpu ? $0.cpuPercent : $0.gpuPercent } ?? 0 },
                icon: .init(path: app?.appPath, isSystem: app?.owner == .system))
        }
    }
}

@MainActor
final class WarmUpFeed: ObservableObject {
    struct Shown: Equatable {
        var warmUp: WarmUp?
        var pressure: ThermalPressure?
        var unit = Units.TemperatureUnit.celsius
    }

    @Published private(set) var shown = Shown()

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch
    private var source: MetricSource?

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        watch = PanelWatch([coordinator.thermalChanges, coordinator.appChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        var next = Shown(unit: preferences.temperatureUnit)
        if let sample = coordinator.latestThermal {
            let source = WarmUp.source(sample.value, before: source)
            self.source = source
            next.warmUp = WarmUp(sample, source: source, coordinator: coordinator, unit: next.unit)
            next.pressure = sample.value.pressure
        }
        if next != shown { shown = next }
    }
}

/// Every sensor by the part it belongs to.
struct SensorGroups: Equatable {
    struct Sensor: Equatable, Identifiable {
        let id: String
        let name: String
        /// Whole degrees, as everywhere in the panel.
        let text: String
        /// With one decimal, for whoever asks.
        let exact: String
    }

    struct Group: Equatable, Identifiable {
        /// Nil for sensors of no known part.
        let source: MetricSource?
        let sensors: [Sensor]
        /// "Warm from 75°, hot from 90°."
        let limits: String
        /// Set when the part is warm or hot. Then the words say so too.
        let needsAttention: Bool
        /// The hottest sensor of the part over the last hour. The last one is now.
        let hour: [ChartPoint]

        var id: String { title }
        var title: String { source?.displayName ?? "Other sensors" }
    }

    let groups: [Group]
    let sensorCount: Int
    let end: TimeInterval
    let unit: Units.TemperatureUnit

    /// More than this, and a search field helps.
    static let searchable = 20
    static let other = "Other sensors"

    /// Groups with a match, all of them for an empty search. The name of a part finds all its sensors.
    func matching(_ query: String) -> [Group] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return groups }
        return groups.compactMap { group in
            if group.title.localizedStandardContains(query) { return group }
            let sensors = group.sensors.filter { $0.name.localizedStandardContains(query) }
            return sensors.isEmpty ? nil : Group(
                source: group.source, sensors: sensors, limits: group.limits, needsAttention: group.needsAttention, hour: group.hour)
        }
    }

    /// Where each sensor stands. Hottest first when the panel opens, and from then on every sensor keeps its place.
    struct Order {
        private var places: [String: Int] = [:]

        mutating func sorted(_ sensors: [(id: String, celsius: Double)]) -> [String] {
            for sensor in sensors.filter({ places[$0.id] == nil }).sorted(by: { ($1.celsius, $0.id) < ($0.celsius, $1.id) }) {
                places[sensor.id] = places.count
            }
            return sensors.map(\.id).sorted { (places[$0] ?? 0) < (places[$1] ?? 0) }
        }
    }

    /// - Parameter history: The last hour of a part, one value per minute and the latest reading.
    init(
        _ sample: Sample<ThermalSample>, hasBattery: Bool, unit: Units.TemperatureUnit, order: inout Order, history: (MetricSource) -> [ChartPoint]
    ) {
        var seen: [String: Int] = [:]
        // Two sensors may have one name.
        let all = sample.value.sensors.filter { $0.celsius.isFinite }.map { sensor -> (id: String, sensor: SensorReading, source: MetricSource?) in
            let count = seen[sensor.name, default: 0]
            seen[sensor.name] = count + 1
            let source = ThermalSensorClassifier.classify(sensor)
            // A Mac without a battery has no card for one, but nothing is left out.
            let isPart = source != nil && source != .peak && (source != .battery || hasBattery)
            return (count == 0 ? sensor.name : "\(sensor.name) \(count + 1)", sensor, isPart ? source : nil)
        }
        let parts: [MetricSource?] = [.cpu, .gpu, .memory, .ssd, .battery, nil]
        groups = parts.compactMap { source in
            let own = all.filter { $0.source == source }
            guard !own.isEmpty else { return nil }
            let byID = Dictionary(uniqueKeysWithValues: own.map { ($0.id, $0.sensor) })
            let limits = TemperatureReading.Limits(for: source ?? .peak)
            // Hot spots on the chip pass every limit under ordinary load (`ThermalSensorClassifier.isHotSpot`).
            let judged = own.map(\.sensor).filter { !ThermalSensorClassifier.isHotSpot($0) }.map(\.celsius).max()
            let level = judged.map { $0 >= limits.hot ? " It is hot now." : $0 >= limits.warm ? " It is warm now." : "" } ?? ""
            let hasHotSpot = own.contains { ThermalSensorClassifier.isHotSpot($0.sensor) }
            return Group(
                source: source,
                sensors: order.sorted(own.map { ($0.id, $0.sensor.celsius) }).compactMap { id in
                    byID[id].map {
                        Sensor(id: id, name: TemperatureReading.sensorName(id), text: TemperatureReading.degrees($0.celsius, unit), exact: Self.exact($0.celsius, unit))
                    }
                },
                limits: "Warm from \(TemperatureReading.degrees(limits.warm, unit)), hot from \(TemperatureReading.degrees(limits.hot, unit)).\(level)"
                    + (hasHotSpot ? " Hot spots on the chip may go higher." : ""),
                needsAttention: !level.isEmpty, hour: source.map(history) ?? [])
        }
        sensorCount = all.count
        end = sample.timestamp.timeIntervalSince1970
        self.unit = unit
    }

    static func exact(_ celsius: Double, _ unit: Units.TemperatureUnit) -> String {
        String(format: "%.1f°", unit == .fahrenheit ? Units.celsiusToFahrenheit(celsius) : celsius)
    }
}

@MainActor
final class SensorFeed: ObservableObject {
    @Published private(set) var reading: SensorGroups?

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch
    private var order = SensorGroups.Order()

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        watch = PanelWatch([coordinator.thermalChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        guard let sample = coordinator.latestThermal, !sample.value.sensors.isEmpty else {
            if reading != nil { reading = nil }
            return
        }
        let next = SensorGroups(
            sample, hasBattery: coordinator.latestPower?.value.hasBattery ?? true, unit: preferences.temperatureUnit, order: &order
        ) { source in
            HistorySeries.minutes(
                coordinator.bucketedScalarHistory(
                    for: source.heatSeries, duration: 3600 + HistorySeries.longestMinuteGap, bucketWidth: 60, referenceDate: sample.timestamp),
                latest: ThermalSensorClassifier.peakCelsius(in: sample.value, for: source)
                    .map { ChartPoint(timestamp: sample.timestamp.timeIntervalSince1970, value: $0) })
        }
        if next != reading { reading = next }
    }
}
