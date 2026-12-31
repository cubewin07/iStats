import Combine
import SwiftUI
import iStatsCore

/// Everything the Battery panel shows, from one reading: the picture, all cards and the strip say the same.
struct BatteryPanelReading: Equatable {
    /// An app behind a number.
    struct App: Equatable, Identifiable {
        /// `AppUsage.key`.
        let id: String
        let name: String
        let path: String?
        let isSystem: Bool
        let watts: Double
        /// For how long it has been busier than usual.
        var busyMinutes: Int?
    }

    /// What makes a charger that is too weak enough again.
    struct Help: Equatable {
        let chargerWatts: Double?
        let app: App?
    }

    let date: Date
    let sample: PowerSample
    let battery: BatteryReading
    /// Only on a Mac without a battery.
    let power: PowerReading?
    let gains: QuitGains?
    let outlook: UnpluggedOutlook?
    let help: Help?
    let verdict: ChargerVerdict?
    let connected: ChargerSession?
    let last: ChargerSession?
    /// What the apps use together. Nil until that is known, which takes two readings.
    let appWatts: Double?
    /// The apps that use the most, on a Mac without a battery.
    let apps: [App]
    /// Nil until the apps were read.
    let blockers: [SleepBlocker]?
    let batteryCelsius: Double?

    var isTooWeak: Bool { verdict?.needsAttention ?? false }
}

/// Reads for the whole Battery panel, and remembers which apps are taken out of the forecast.
///
/// The picture and the cards are apart in the frame, but selecting an app in a card changes the line in the picture.
/// So both ask for the model of their coordinator and get the same one, which lives as long as one of them does.
@MainActor
final class BatteryPanelModel: ObservableObject {
    struct Request: Equatable, Identifiable {
        let id: String
        let name: String
        var report: AppQuitter.Report?
    }

    @Published private(set) var reading: BatteryPanelReading?
    /// `AppUsage.key` of the apps taken out of the forecast.
    @Published private(set) var selection: Set<String> = []
    /// Quit was clicked and waits for the second click, with exactly these running copies.
    @Published private(set) var asksToQuit: [AppUsage] = []
    /// What came of asking them.
    @Published private(set) var requests: [Request] = []

    private static let models = NSMapTable<MetricsCoordinator, BatteryPanelModel>.weakToWeakObjects()

    static func shared(for coordinator: MetricsCoordinator) -> BatteryPanelModel {
        if let model = models.object(forKey: coordinator) { return model }
        let model = BatteryPanelModel(coordinator: coordinator)
        models.setObject(model, forKey: coordinator)
        return model
    }

    /// Changes once a minute at most, so it is not read again for each reading.
    private struct Minute {
        let id: Int
        var charges: [ChartPoint] = []
        /// The last 24 hours, one bucket a minute.
        var totals: [BucketPoint] = []
        var hour: [PowerMoment] = []
        var peak: (watts: Double, app: String?, date: Date)?
    }

    private let coordinator: MetricsCoordinator
    private let quitter: AppQuitter
    private let ownPID: Int32
    private var minute: Minute?
    private var subscription: AnyCancellable?
    private var isScheduled = false
    private var isSeen = true
    private var tasks: [String: Task<Void, Never>] = [:]
    /// How often it was worked out. Tests watch it.
    private(set) var updateCount = 0

    init(coordinator: MetricsCoordinator, quitter: AppQuitter = .shared, ownPID: Int32 = ProcessInfo.processInfo.processIdentifier) {
        self.coordinator = coordinator
        self.quitter = quitter
        self.ownPID = ownPID
        // One set of readings announces several of these, each before its change. One look afterwards is enough.
        subscription = Publishers.Merge3(
            coordinator.$latestPower.dropFirst().map { _ in }, coordinator.$latestProcesses.dropFirst().map { _ in },
            coordinator.$latestGPU.dropFirst().map { _ in }
        ).sink { [weak self] in MainActor.assumeIsolated { self?.schedule() } }
        update()
    }

    deinit { tasks.values.forEach { $0.cancel() } }

    /// While nobody can see the panel it does nothing, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        if seen { update() }
    }

    private func schedule() {
        guard isSeen, !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isScheduled = false
                if self.isSeen { self.update() }
            }
        }
    }

    // MARK: - Reading

    /// The apps and the graphics chip are read apart from the power. Older than this, they say nothing about it.
    private static let longestDelay: TimeInterval = 75

    private func update() {
        guard let latest = coordinator.latestPower else { return }
        updateCount += 1
        let sample = latest.value, date = latest.timestamp
        func current<Value>(_ other: Sample<Value>?) -> Value? {
            other.flatMap { date.timeIntervalSince($0.timestamp) <= Self.longestDelay ? $0.value : nil }
        }
        let processes = current(coordinator.latestProcesses), apps = processes?.apps ?? []
        // An app that is gone cannot be taken out any more.
        if processes != nil {
            let kept = selection.filter { key in apps.contains { $0.key == key } }
            if kept != selection { selection = kept }
        }
        let next = Self.reading(
            sample, date: date, processes: processes, gpuWatts: current(coordinator.latestGPU)?.powerWatts,
            celsius: current(coordinator.latestThermal).flatMap { ThermalSensorClassifier.peakCelsius(in: $0, for: .battery) },
            minute: minute(of: date, hasBattery: sample.hasBattery), coordinator: coordinator, selection: selection, ownPID: ownPID)
        if next != reading { reading = next }
    }

    private func minute(of date: Date, hasBattery: Bool) -> Minute {
        let id = Int((date.timeIntervalSince1970 / 60).rounded(.down))
        if let minute, minute.id == id { return minute }
        var next = Minute(id: id)
        next.totals = coordinator.bucketedScalarHistory(for: .powerWatts, duration: 24 * 3600, bucketWidth: 60, referenceDate: date)
        let hourAgo = date.timeIntervalSince1970 - PowerHour.seconds
        let hour = next.totals.filter { $0.timestamp > hourAgo - PowerReading.longestGap }
        if hasBattery {
            next.charges = coordinator.bucketedScalarHistory(
                for: .powerChargePercent, duration: (ChargeWindow.hours + 1) * 3600, bucketWidth: 60, referenceDate: date
            ).map { ChartPoint(timestamp: $0.timestamp, value: $0.mean) }
            next.peak = hour.filter { $0.timestamp > hourAgo }.max { $0.mean < $1.mean }.map { peak in
                let history = coordinator.appHistory, nowWatts = history.averageWatts(at: date)
                let nowTotal = hour.last?.mean ?? peak.mean
                let id = UnpluggedOutlook.appBehind(
                    peak: history.watts(inMinuteOf: peak.timestamp, at: date), now: nowWatts, difference: peak.mean - nowTotal)
                return (peak.mean, id.flatMap { id in history.apps.first { $0.id == id }?.name }, Date(timeIntervalSince1970: peak.timestamp))
            }
        } else {
            next.hour = PowerMoment.hour(
                totals: hour, cpu: coordinator.appHistory.minuteWatts(at: date),
                gpu: coordinator.gpuWattMinutes(at: date), at: date)
        }
        minute = next
        return next
    }

    private static func reading(
        _ sample: PowerSample, date: Date, processes: ProcessSample?, gpuWatts: Double?, celsius: Double?, minute: Minute,
        coordinator: MetricsCoordinator, selection: Set<String>, ownPID: Int32
    ) -> BatteryPanelReading {
        let sessions = coordinator.chargerSessions, verdict = coordinator.chargerVerdict.verdict
        let apps = processes?.apps ?? [], measured = apps.reduce(0) { $0 + $1.energyWatts }
        // The first look at the apps has nothing to compare with. A Mac that is on never uses nothing.
        let appWatts = measured > 0 ? measured : nil
        let draws = coordinator.timedScalarHistory(for: .powerWatts, duration: BatteryForecast.averagingSeconds, referenceDate: date)
        let unpluggedAt = sessions.current == nil ? sessions.last?.unpluggedAt : nil
        let averages = coordinator.appHistory.averageWatts(at: date)
        func app(_ app: AppUsage, watts: Double, busy: Int? = nil) -> BatteryPanelReading.App {
            .init(id: app.key, name: app.name, path: app.appPath, isSystem: app.owner == .system, watts: watts, busyMinutes: busy)
        }

        // The first reading without the charger counts: it is already one of the battery alone.
        let forecast = sample.charger == nil ? BatteryForecast(sample: sample, draws: draws, unplugged: unpluggedAt?.addingTimeInterval(-0.5), at: date) : nil
        let gains = forecast.map { QuitGains(forecast: $0, apps: apps, averages: averages, selection: selection, ownPID: ownPID) }
        let charges = minute.charges
        let charge = sample.charge.map { [ChartPoint(timestamp: date.timeIntervalSince1970, value: $0)] } ?? []
        let battery = BatteryReading(
            sample: sample, at: date, charges: charges, forecast: gains?.without ?? forecast, verdict: verdict, cpuWatts: appWatts, gpuWatts: gpuWatts,
            unpluggedAt: unpluggedAt,
            fullSince: BatteryDay.fullSince(
                charges.filter { $0.timestamp < date.timeIntervalSince1970 } + charge, pluggedInAt: sessions.current?.pluggedInAt,
                longestGap: BatteryReading.longestGap),
            without: gains?.selected.map(\.app.name) ?? [], original: forecast)

        // Plugged in, only the charger says what the Mac itself uses; without that the other watts may be the battery's.
        var outlook: UnpluggedOutlook?, help: BatteryPanelReading.Help?
        if let charger = sample.charger, let mac = charger.macWatts, battery.flow != .unclear {
            let now = BatteryForecast.ifUnplugged(sample: sample, draws: draws, at: date) ?? BatteryForecast(sample: sample, draws: draws, at: date)
            outlook = UnpluggedOutlook(now: now, ahead: battery.ahead, peak: minute.peak)
            if verdict == .tooWeak, case .helping(_, let missing) = battery.flow {
                let candidates = apps.filter { AppQuitPolicy.refusal(for: $0, ownPID: ownPID) == nil }
                    .map { app($0, watts: averages.isEmpty ? $0.energyWatts : averages[$0.id] ?? 0) }
                help = .init(
                    chargerWatts: WeakChargerHelp.size(forMacWatts: mac, current: charger.sizeWatts),
                    app: candidates.max { $0.watts < $1.watts }.flatMap { $0.watts > missing + ChargerVerdictTracker.helpingWatts ? $0 : nil })
            }
        }

        var power: PowerReading?, busiest: [BatteryPanelReading.App] = []
        if !sample.hasBattery {
            let total = sample.powerDrawWatts ?? sample.systemWatts
            let latest = PowerMoment(timestamp: date.timeIntervalSince1970, total: total, cpu: appWatts, gpu: gpuWatts)
            power = PowerReading(
                total: total, cpu: appWatts, gpu: gpuWatts, moments: minute.hour + [latest].compactMap { $0 },
                day: PowerDay(minutes: minute.totals, latest: total, at: date), now: date)
            let largest = apps.filter { $0.energyWatts > 0 }.sorted { $0.energyWatts != $1.energyWatts ? $0.energyWatts > $1.energyWatts : $0.id < $1.id }
            busiest = largest.prefix(QuitGains.shownApps).map { usage in
                let points = coordinator.appHistory.apps.first { $0.id == usage.id }?.minutePoints(at: date) ?? []
                return app(usage, watts: usage.energyWatts, busy: PanelSentences.busyMinutes(points, at: date))
            }
        }
        return BatteryPanelReading(
            date: date, sample: sample, battery: battery, power: power, gains: gains, outlook: outlook, help: help, verdict: verdict,
            connected: sessions.current, last: sessions.last, appWatts: appWatts, apps: busiest,
            // The power manager itself keeps the Mac awake whenever anything else does.
            blockers: processes.map { $0.sleepBlockers.filter { $0.name != "powerd" } }, batteryCelsius: celsius)
    }

    // MARK: - Taking apps out

    func canSelect(_ row: QuitGains.Row) -> Bool {
        selection.contains(row.id) || reading?.gains?.canAdd(row) ?? false
    }

    func toggle(_ row: QuitGains.Row) {
        guard canSelect(row) else { return }
        if selection.remove(row.id) == nil { selection.insert(row.id) }
        asksToQuit = []
        requests = []
        update()
    }

    // MARK: - Quitting

    /// The Quit button. Only asks; `confirmQuit` is the second click.
    func askToQuit() { asksToQuit = reading?.gains?.selected.map(\.app) ?? [] }
    func cancelQuit() { asksToQuit = [] }

    /// Asks each app as its own Quit command does. It can still ask about unsaved work or stay open.
    func confirmQuit() {
        // The copies the question named, even if another one was started since.
        let apps = asksToQuit
        asksToQuit = []
        requests = apps.map { Request(id: $0.key, name: $0.name) }
        for app in apps where tasks[app.key] == nil {
            tasks[app.key] = Task { [weak self, quitter] in
                await quitter.quit(app) { self?.note($0, app.key) }
                self?.tasks[app.key] = nil
            }
        }
    }

    private func note(_ report: AppQuitter.Report, _ key: String) {
        guard let index = requests.firstIndex(where: { $0.id == key }) else { return }
        requests[index].report = report
    }
}

/// Times in the way of the interface, with the day if it is not today.
struct PanelClock {
    var locale: Locale
    var timeZone: TimeZone

    func time(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    func moment(_ date: Date, now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if calendar.isDate(date, inSameDayAs: now) { return time(date) }
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated)
        style.timeZone = timeZone
        return "\(date.formatted(style)) \(time(date))"
    }
}

// MARK: - Pictures

/// The Battery picture on real readings, or the Power picture of a Mac without a battery.
struct BatteryPanelPicture: View {
    let stage: PictureStage
    @StateObject private var model: BatteryPanelModel
    @State private var selected: PowerPart?
    /// Kept, not watched: only AppKit numbers and the pointer's own line follow it.
    @State private var scrub = ChartScrub()
    private let coordinator: MetricsCoordinator

    init(stage: PictureStage, coordinator: MetricsCoordinator) {
        self.stage = stage
        self.coordinator = coordinator
        _model = StateObject(wrappedValue: .shared(for: coordinator))
    }

    var body: some View {
        // Before the first reading the frame takes this for a Mac with a battery, and so does the picture.
        let reading = model.reading
        Group {
            if reading?.sample.hasBattery ?? true {
                BatteryPicture(reading: reading?.battery, stage: stage, scrub: scrub)
            } else {
                PowerPicture(reading: reading?.power, stage: stage, selected: $selected, scrub: scrub)
            }
        }
        .background(WindowSight { model.setSeen($0) })
        // What the apps use is a part of the bar in every state.
        .onAppear { coordinator.startProcessDemand() }
        .onDisappear { coordinator.stopProcessDemand() }
    }
}
