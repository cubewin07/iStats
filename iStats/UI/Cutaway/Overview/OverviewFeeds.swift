import Combine
import SwiftUI
import iStatsCore

extension MetricsCoordinator {
    /// Every category, what macOS reports, and the alerts. For Overview only.
    var overviewChanges: [AnyPublisher<Void, Never>] {
        [
            thermalChanges, fanChanges, networkChanges, diskChanges,
            $latestCPU.dropFirst().map { _ in }.eraseToAnyPublisher(), $latestMemory.dropFirst().map { _ in }.eraseToAnyPublisher(),
            $latestGPU.dropFirst().map { _ in }.eraseToAnyPublisher(), $latestPower.dropFirst().map { _ in }.eraseToAnyPublisher(),
            $categoryAvailability.dropFirst().map { _ in }.eraseToAnyPublisher(), $alertLog.dropFirst().map { _ in }.eraseToAnyPublisher(),
        ]
    }

    /// Whether the latest reading of a category can be shown.
    func overviewState(of category: MetricCategory, _ preferences: PreferencesStore) -> OverviewFeed.State {
        guard preferences.enabledCategories.contains(category) else { return .off }
        guard let availability = categoryAvailability[category] else { return .waiting }
        return availability.isAvailable ? .there : .missing
    }

    /// Problems that go on now and were not hidden, as in the bottom bar.
    var problemCategories: Set<MetricCategory> { Set(alertLog.visible.filter { !$0.kind.severity.isQuiet }.map(\.kind.category)) }
}

/// The readings of the opened Mac. They come from the same values as the panels and the bottom bar.
///
/// One set of readings brings one update, and a part is worked out again only when its own reading is new.
@MainActor
final class OverviewFeed: ObservableObject {
    enum State { case there, waiting, missing, off }

    struct Shown: Equatable {
        /// Nil until any reading is there.
        var reading: OverviewReading?
        var family = MachineFamily.unknown
        var hasBattery = true
        var fanCount: Int?
    }

    @Published private(set) var shown = Shown()

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch
    /// Its own one: an app taken out of the forecast in the Battery panel says nothing about the battery here.
    private let battery: BatteryPanelModel
    private var batteryWatch: AnyCancellable?
    private var stamps: [MetricCategory: Stamp] = [:]
    /// How often each part was worked out. Tests watch it.
    private(set) var workCount: [MetricCategory: Int] = [:]

    /// What a part is made from. The same one gives the same part.
    private struct Stamp: Equatable {
        let state: State
        let date: Date?
        var app: String?
        var interface: String?
    }

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        battery = BatteryPanelModel(coordinator: coordinator)
        watch = PanelWatch(coordinator.overviewChanges + [coordinator.appChanges, preferences.changes])
        watch.update = { [weak self] in self?.update() }
        // It works on the power itself, and tells when that is done.
        batteryWatch = battery.$reading.dropFirst().sink { [weak self] reading in
            MainActor.assumeIsolated { self?.updatePower(reading) }
        }
        update()
    }

    func setSeen(_ seen: Bool) {
        battery.setSeen(seen)
        watch.setSeen(seen)
    }

    private func update() {
        var next = shown.reading ?? OverviewReading()
        next.temperatureUnit = preferences.temperatureUnit
        next.networkUnit = preferences.networkUnit
        next.byteStandard = preferences.byteUnitStandard
        next.alerts = coordinator.problemCategories
        let apps = coordinator.latestProcesses?.value.apps ?? []
        let mac = MachineLayout.of(coordinator.machine?.family ?? .unknown, hasBattery: hasBattery)

        part(.cpu, coordinator.latestCPU, app: Self.busiest(apps, .cpu), &next.cpu) { sample, app in
            .init(
                percent: sample.value.totalUsage, minute: Self.minute(coordinator.cpuHistory, until: sample.timestamp) { $0.totalUsage }, app: app)
        }
        part(.gpu, coordinator.latestGPU, app: Self.busiest(apps, .graphics), &next.gpu) { sample, app in
            guard let percent = sample.value.utilization, percent.isFinite else { return nil }
            return .init(
                percent: percent, minute: Self.minute(coordinator.gpuHistory, until: sample.timestamp) { $0.utilization }, app: app,
                watts: sample.value.powerWatts.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil })
        }
        part(.memory, coordinator.latestMemory, &next.memory) { sample, _ in
            sample.value.total > 0 ? .init(used: sample.value.used, total: sample.value.total) : nil
        }
        part(.disk, coordinator.latestDisk, &next.disk) { sample, _ in
            // The drive and the share of the bottom bar.
            let volumes = sample.value.volumes
            guard let volume = volumes.first(where: { $0.mountPoint == "/" }) ?? volumes.max(by: { $0.total < $1.total }), volume.total > 0 else { return nil }
            return .init(freeBytes: volume.free, usedShare: Double(volume.used) / Double(volume.total))
        }
        part(.thermal, coordinator.latestThermal, &next.thermal) { sample, _ in Self.heat(sample.value, on: mac) }
        part(.fan, coordinator.latestFan, &next.fans) { sample, _ in
            mac.drawnFans(sample.value.fans).map { .init(rpm: $0.rpm, share: FanGauge.share($0).map { Double($0) / 100 }) }
        }
        part(.network, coordinator.latestNetwork, interface: preferences.networkInterfaceSelection, &next.network) { sample, _ in traffic(sample) }
        next.power = power(battery.reading)
        publish(next)
    }

    private func updatePower(_ reading: BatteryPanelReading?) {
        guard var next = shown.reading else { return }
        next.power = power(reading)
        publish(next)
    }

    private func publish(_ reading: OverviewReading) {
        let next = Shown(
            reading: reading, family: coordinator.machine?.family ?? .unknown, hasBattery: hasBattery, fanCount: coordinator.latestFan?.value.fans.count)
        if next != shown { shown = next }
    }

    private var hasBattery: Bool { coordinator.latestPower?.value.hasBattery ?? true }

    // MARK: - Parts

    /// - Parameter make: Gives nil if the reading came without the value of this part.
    private func part<Sampled, Value>(
        _ category: MetricCategory, _ sample: Sample<Sampled>?, app: String? = nil, interface: String? = nil,
        _ part: inout OverviewReading.Part<Value>, make: (Sample<Sampled>, String?) -> Value?
    ) {
        let state = coordinator.overviewState(of: category, preferences)
        let stamp = Stamp(state: state, date: sample?.timestamp, app: app, interface: interface)
        guard stamp != stamps[category] else { return }
        stamps[category] = stamp
        workCount[category, default: 0] += 1
        switch state {
        case .off: part = .off
        case .missing: part = .missing
        case .waiting: part = .waiting
        case .there: part = sample.map { make($0, app).map { .reading($0) } ?? .missing } ?? .waiting
        }
    }

    private func power(_ reading: BatteryPanelReading?) -> OverviewReading.Part<OverviewReading.Power> {
        switch coordinator.overviewState(of: .power, preferences) {
        case .off: return .off
        case .missing: return .missing
        case .waiting: return .waiting
        case .there: break
        }
        guard let reading else { return .waiting }
        if reading.sample.hasBattery { return reading.battery.charge == nil ? .missing : .reading(.battery(reading.battery)) }
        let watts = reading.power?.current
        return PowerShares(total: watts?.total, cpu: watts?.parts[.cpu], gpu: watts?.parts[.gpu]).map { .reading(.watts($0, day: reading.power?.day)) } ?? .missing
    }

    private static func busiest(_ apps: [AppUsage], _ reading: AppReading) -> String? {
        apps.max { reading.value(of: $0) < reading.value(of: $1) }.flatMap { reading.value(of: $0) > 0 ? $0.name : nil }
    }

    private static func minute<Sampled>(_ history: [Sample<Sampled>], until end: Date, value: (Sampled) -> Double?) -> [MinuteCurve.Point] {
        MinuteCurve.points(history.compactMap { sample in
            let age = end.timeIntervalSince(sample.timestamp)
            guard age >= 0, age <= MinuteCurve.seconds, let value = value(sample.value), value.isFinite else { return nil }
            return (secondsAgo: age, value: value)
        })
    }

    /// The hottest sensor of all, as in the bottom bar. It may belong to none of the parts.
    static func heat(_ sample: ThermalSample, on mac: MachineLayout) -> OverviewReading.Heat? {
        let reading = TemperatureReading(sample)
        guard let peak = reading.peak else { return nil }
        if let source = reading.shown(nil, on: mac) { return .init(celsius: peak.celsius, part: source.displayName) }
        // A part that this Mac's drawing leaves out still has a name.
        let source = reading.parts.filter { $0.value.celsius >= peak.celsius }.keys.min { $0.rawValue < $1.rawValue }
        let isHotSpot = sample.sensors.contains { $0.celsius == peak.celsius && ThermalSensorClassifier.isHotSpot($0) }
        return .init(celsius: peak.celsius, part: source?.displayName ?? (isHotSpot ? "chip" : "other part"))
    }

    private func traffic(_ sample: Sample<NetworkSample>) -> OverviewReading.Traffic {
        let net = sample.value, chosen = net.chosen(preferences.networkInterfaceSelection), end = sample.timestamp
        let history = chosen.map { coordinator.timedInterfaceHistory(for: $0.interfaceName, duration: MinuteCurve.seconds, referenceDate: end) }
            ?? coordinator.timedDualScalarHistory(
                primary: .networkInBytesPerSec, secondary: .networkOutBytesPerSec, duration: MinuteCurve.seconds, referenceDate: end)
        let kind = chosen?.type ?? net.primaryType ?? (net.wifiDetails != nil ? .wifi : .other)
        return .init(
            kind: kind.displayName, name: kind == .wifi ? net.wifiDetails?.ssid : nil,
            down: chosen?.bytesInPerSec ?? net.totalBytesInPerSec, up: chosen?.bytesOutPerSec ?? net.totalBytesOutPerSec,
            minute: MinuteCurve.points(history.compactMap { point in
                let age = end.timeIntervalSince1970 - point.timestamp
                return age >= 0 && age <= MinuteCurve.seconds && point.primary.isFinite ? (secondsAgo: age, value: point.primary) : nil
            }))
    }
}

/// The sentence below the opened Mac.
@MainActor
final class OverviewSentenceFeed: ObservableObject {
    @Published private(set) var sentence: PanelSentences.Overview

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        sentence = Self.sentence(coordinator, preferences)
        watch = PanelWatch(coordinator.overviewChanges + [preferences.changes])
        watch.update = { [weak self] in
            guard let self else { return }
            let next = Self.sentence(self.coordinator, self.preferences)
            if next != sentence { sentence = next }
        }
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    static func sentence(_ coordinator: MetricsCoordinator, _ preferences: PreferencesStore) -> PanelSentences.Overview {
        func there<Value>(_ category: MetricCategory, _ sample: Sample<Value>?) -> Value? {
            coordinator.overviewState(of: category, preferences) == .there ? sample?.value : nil
        }
        return PanelSentences.overview(
            .init(
                cpu: there(.cpu, coordinator.latestCPU), memory: there(.memory, coordinator.latestMemory),
                thermal: there(.thermal, coordinator.latestThermal), fan: there(.fan, coordinator.latestFan), gpu: there(.gpu, coordinator.latestGPU),
                network: there(.network, coordinator.latestNetwork), disk: there(.disk, coordinator.latestDisk),
                power: there(.power, coordinator.latestPower)),
            watching: preferences.enabledCategories,
            waiting: Set(MetricCategory.allCases.filter { coordinator.overviewState(of: $0, preferences) == .waiting }),
            // Also those that were hidden: hiding one does not make all well.
            alerts: coordinator.alertLog.active, isChargerTooWeak: coordinator.chargerVerdict.verdict == .tooWeak,
            isPaused: coordinator.isSamplingPaused)
    }
}

/// The five apps of the table.
@MainActor
final class OverviewAppsFeed: ObservableObject {
    struct Row: Equatable, Identifiable {
        /// `AppUsage.key`.
        let id: String
        let name: String
        let path: String?
        let isSystem: Bool
        let isGone: Bool
        /// In the order of `OverviewApps.columns`.
        let cells: [OverviewApps.Cell]
    }

    /// Nil until the apps were read.
    @Published private(set) var rows: [Row]?

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let watch: PanelWatch
    private var table = OverviewApps()
    private var latest: Date?

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        watch = PanelWatch([
            coordinator.appChanges, coordinator.$categoryAvailability.dropFirst().map { _ in }.eraseToAnyPublisher(), preferences.changes,
        ])
        watch.update = { [weak self] in self?.update() }
        update()
    }

    func setSeen(_ seen: Bool) { watch.setSeen(seen) }

    func hold(_ isHeld: Bool) {
        guard isHeld != table.isHeld else { return }
        table.hold(isHeld)
        publish()
    }

    private func update() {
        guard let processes = coordinator.latestProcesses else { return }
        if latest != processes.timestamp { table.show(processes.value.apps) }
        latest = processes.timestamp
        publish()
    }

    private func publish() {
        guard let apps = coordinator.latestProcesses?.value.apps else { return }
        // The first look at the apps has nothing to compare with, and a Mac that is on never uses nothing.
        var missing: Set<AppReading> = []
        for reading in [AppReading.cpu, .processorPower] where !apps.contains(where: { reading.value(of: $0) > 0 }) { missing.insert(reading) }
        if coordinator.overviewState(of: .gpu, preferences) == .missing, !apps.contains(where: { $0.gpuPercent > 0 }) { missing.insert(.graphics) }
        let next = table.rows.map { row in
            Row(
                id: row.id, name: row.app.name, path: row.app.appPath, isSystem: row.app.owner == .system, isGone: row.isGone,
                cells: table.cells(of: row, missing: missing, standard: preferences.byteUnitStandard))
        }
        if next != rows { rows = next }
    }
}
