import Combine
import SwiftUI
import iStatsCore

/// The Fans picture on real readings: speed and heat of the same moment, the learned curve, and why it is loud.
@MainActor
final class FanFeed: ObservableObject {
    @Published private(set) var reading: FanPictureReading?
    @Published private(set) var unit: Units.TemperatureUnit
    /// Whether the readings say that this Mac has no fans.
    @Published private(set) var isFanless: Bool

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        unit = preferences.temperatureUnit
        isFanless = Self.isFanless(coordinator)
        watch = PanelWatch([coordinator.fanChanges, coordinator.thermalChanges, coordinator.appChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    static func isFanless(_ coordinator: MetricsCoordinator) -> Bool { coordinator.latestFan?.value.fans.isEmpty == true }

    private func update() {
        let isFanless = Self.isFanless(coordinator)
        if isFanless != self.isFanless { self.isFanless = isFanless }
        if unit != preferences.temperatureUnit { unit = preferences.temperatureUnit }
        let next = coordinator.latestFan.flatMap { $0.value.fans.isEmpty ? nil : Self.reading($0, coordinator) }
        if next != reading { reading = next }
    }

    private static func reading(_ fan: Sample<FanSample>, _ coordinator: MetricsCoordinator) -> FanPictureReading {
        let now = fan.timestamp, curve = coordinator.fanCurve
        // Without a recent temperature the marker would stand at a heat that is long gone.
        let celsius = coordinator.latestThermal.flatMap { abs($0.timestamp.timeIntervalSince(now)) <= HistorySeries.longestGap ? $0.value.peakTemperatureCelsius : nil }
        let plot = FanPlot(curve: curve, fans: fan.value.fans, since: now.addingTimeInterval(-FanPictureReading.used))
        var sentence: (first: String, second: String)?
        if let fastest = fan.value.fans.map(\.rpm).max(), plot.zone(rpm: Double(fastest)) == .loud,
           let app = coordinator.latestProcesses?.value.apps.max(by: { $0.energyWatts < $1.energyWatts }), app.energyWatts > 0 {
            func heat(_ source: MetricSource) -> [BucketPoint] {
                coordinator.bucketedScalarHistory(for: source.heatSeries, duration: 3600, bucketWidth: 60, referenceDate: now)
            }
            // The hotter of the two in each minute. The hottest sensor of all is often a hot spot, which is always hot.
            var minutes = Dictionary((heat(.cpu) + heat(.gpu)).map { ($0.timestamp, $0.mean) }, uniquingKeysWith: max)
            if minutes.isEmpty { minutes = Dictionary(heat(.peak).map { ($0.timestamp, $0.mean) }, uniquingKeysWith: max) }
            sentence = PanelSentences.loudFans(
                heat: minutes.sorted { $0.key < $1.key }.map { ChartPoint(timestamp: $0.key, value: $0.value) }, app: coordinator.appHistory[app.id], at: now)
        }
        return FanPictureReading(fan.value, celsius: celsius, plot: plot, usual: celsius.flatMap { curve.speed(at: $0) }, sentence: sentence)
    }
}

/// Processor power by app, for "Who makes the heat". Graphics are not in it (ADR 0019).
struct HeatMakers: Equatable {
    struct Row: Equatable, Identifiable {
        /// `AppUsage.id`; empty for everything else.
        let id: String
        let name: String
        /// "busy for 13 min", only for an app that is busier than usual.
        let note: String?
        let path: String?
        let isSystem: Bool
        let ink: ChartInk
        let watts: Double

        var isEverythingElse: Bool { id.isEmpty }
        var text: String { AppText.value(watts, of: .processorPower) }
    }

    let rows: [Row]
    var isIdle: Bool { rows.allSatisfy { $0.watts <= 0 } }
}

/// The fans of this moment and what warms them up.
@MainActor
final class FanNowFeed: ObservableObject {
    @Published private(set) var fans: [FanReading] = []
    @Published private(set) var makers: HeatMakers?

    private let coordinator: MetricsCoordinator
    private let watch: PanelWatch
    private var tones = AppTones()
    private var ranking = AppRanking()

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        watch = PanelWatch([coordinator.fanChanges, coordinator.appChanges])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        let fans = coordinator.latestFan?.value.fans ?? []
        if fans != self.fans { self.fans = fans }
        guard let latest = coordinator.latestProcesses else { return }
        let next = makers(latest)
        if next != makers { makers = next }
    }

    private func makers(_ latest: Sample<ProcessSample>) -> HeatMakers? {
        let now = latest.timestamp, history = coordinator.appHistory
        guard let stack = AppStack.make(history: history, reading: .processorPower, span: .minute, tones: &tones, at: now) else { return nil }
        let running = Dictionary(latest.value.apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let found = stack.layers.map { layer -> HeatMakers.Row in
            let app = running[layer.id]
            let minutes = history[layer.id].flatMap { PanelSentences.busyMinutes($0.minutePoints(at: now), at: now) }
            return .init(
                id: layer.id, name: layer.name, note: minutes.flatMap { $0 > 1 ? "busy for \($0) min" : nil }, path: app?.appPath ?? history[layer.id]?.appPath,
                isSystem: app?.owner == .system, ink: .tone(layer.tone), watts: app?.energyWatts ?? 0)
        }
        let named = ranking.order(found.map { ($0.id, $0.watts) }, at: now.timeIntervalSince1970).compactMap { id in found.first { $0.id == id } }
        // From the same reading as the rows, so that they add up.
        let rest = latest.value.apps.reduce(0) { $0 + $1.energyWatts } - named.reduce(0) { $0 + $1.watts }
        return HeatMakers(rows: named + [
            .init(id: "", name: "Everything else", note: nil, path: nil, isSystem: false, ink: .everythingElse, watts: max(0, rest)),
        ])
    }
}

/// Everything on Details.
struct FanDetailsReading: Equatable {
    struct Fan: Equatable, Identifiable {
        let id: Int
        let name: String
        let speed: String
        /// "21% of range".
        let share: String
        /// "1,350 to 5,900 RPM".
        let range: String
        let points: [ChartPoint]
    }

    let fans: [Fan]
    /// "Fastest today" and "3,900 RPM at 11:20".
    let fastest: (name: String, value: String)?
    let zones: [(name: String, value: String)]
    /// The top of the lines, as in the picture.
    let top: Double
    let end: TimeInterval
    let isLearned: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.fans == b.fans && a.end == b.end && a.top == b.top && a.isLearned == b.isLearned && a.fastest?.name == b.fastest?.name
            && a.fastest?.value == b.fastest?.value && a.zones.map(\.value) == b.zones.map(\.value)
    }

    init(
        _ sample: Sample<FanSample>, plot: FanPlot, day: DayRange?, clock: (Date) -> String = { HeatDay.clock($0) },
        points: (Int) -> [ChartPoint]
    ) {
        func rpm(_ value: Int) -> String { FanPictureReading.rpm(Double(value)) }
        let now = sample.timestamp.timeIntervalSince1970
        fans = sample.value.fans.enumerated().map { index, fan in
            let range = fan.minRPM.flatMap { low in fan.maxRPM.map { (low, $0) } }.flatMap { $0.1 > $0.0 ? $0 : nil }
            return Fan(
                id: index, name: PanelSentences.sentenceCased(fan.name), speed: rpm(fan.rpm) + " RPM", share: FanGauge.words(fan),
                range: range.map { "\(rpm($0.0)) to \(rpm($0.1)) RPM" } ?? "Not reported",
                // The line ends with the reading beside it.
                points: points(index).filter { $0.timestamp < now } + [ChartPoint(timestamp: now, value: Double(fan.rpm))])
        }
        fastest = day.map { ("Fastest " + $0.words(clock: clock), "\(rpm(Int($0.range.upperBound.rounded()))) RPM\($0.highestAt.map { " at " + clock($0) } ?? "")") }
        let audible = FanPictureReading.limit(plot.audible), loud = FanPictureReading.limit(plot.loud)
        zones = [
            (FanNoiseZone.quiet.title, "Below \(audible)"), (FanNoiseZone.audible.title, "\(audible.replacingOccurrences(of: " RPM", with: "")) to \(loud)"),
            (FanNoiseZone.loud.title, "Above \(loud)"),
        ]
        top = plot.top
        end = now
        isLearned = plot.isLearned
    }
}

@MainActor
final class FanDetailsFeed: ObservableObject {
    @Published private(set) var reading: FanDetailsReading?

    private let coordinator: MetricsCoordinator
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        watch = PanelWatch([coordinator.fanChanges])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    private func update() {
        guard let sample = coordinator.latestFan, !sample.value.fans.isEmpty else { return }
        let now = sample.timestamp, speeds = coordinator.fanSpeeds
        let next = FanDetailsReading(
            sample, plot: FanPlot(curve: coordinator.fanCurve, fans: sample.value.fans, since: now),
            day: DayRange(
                coordinator.bucketedScalarHistory(
                    for: .fanMaxRPM, duration: DayRange.duration(at: now), bucketWidth: MinuteSeries.bucketSeconds, referenceDate: now),
                at: now)
        ) { speeds.points(ofFan: $0) }
        if next != reading { reading = next }
    }
}
