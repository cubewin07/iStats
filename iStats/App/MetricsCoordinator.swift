import Foundation
import Combine
import AppKit
import IOKit.ps
import iStatsCore

/// A central `@MainActor` coordinator bridging background sampling from `SampleScheduler`
/// into the in-memory `MetricsStore` and publishing live updates to SwiftUI views and the menu bar
/// (Requirements 9.2, 9.4, 10.1, 10.2, 10.3, 12.1, ADR 0002).
@MainActor
public final class MetricsCoordinator: ObservableObject {
    // MARK: - Singleton

    /// Shared singleton coordinator instance for the application.
    public static let shared = MetricsCoordinator()

    // MARK: - Storage & Scheduler

    public let scheduler: SampleScheduler
    let preferencesStore: PreferencesStore
    private let lowPowerModeProvider: @Sendable () -> Bool
    private var userOverrodeLowPowerPause: Bool = false
    private var cancellables = Set<AnyCancellable>()
    private var startTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?
    nonisolated(unsafe) private var powerRunLoopSource: CFRunLoopSource?

    // MARK: - Published State

    /// In-memory ring buffer store holding live telemetry history.
    public private(set) var store: MetricsStore

    /// The latest available CPU sample.
    @Published public private(set) var latestCPU: Sample<CPUSample>?

    /// The latest available Memory sample.
    @Published public private(set) var latestMemory: Sample<MemorySample>?

    /// The latest available Network sample.
    @Published public private(set) var latestNetwork: Sample<NetworkSample>?

    /// The latest available Disk sample.
    @Published public private(set) var latestDisk: Sample<DiskSample>?

    /// The latest available Power sample.
    @Published public private(set) var latestPower: Sample<PowerSample>?

    /// The latest available Thermal sample.
    @Published public private(set) var latestThermal: Sample<ThermalSample>?

    /// The latest available Fan sample.
    @Published public private(set) var latestFan: Sample<FanSample>?

    /// The latest available GPU sample.
    @Published public private(set) var latestGPU: Sample<GPUSample>?

    /// Rolling chronological history of per-core utilization (60 samples per core, in-memory only; ADR 0006).
    @Published public private(set) var coreHistory: [Int: [Double]] = [:]

    /// The latest available top processes snapshot (demand-driven, in memory only; ADR 0006 / Task 8.9).
    @Published public private(set) var latestProcesses: Sample<ProcessSample>?

    /// Rolling chronological history of CPU percentage per process (30 samples, in-memory only; ADR 0006).
    @Published public private(set) var processCPUHistory: [Int32: [Double]] = [:]

    /// What apps used over the last hour, also while no panel was open (in-memory only; ADR 0006, ADR 0019).
    /// Not published: it changes in the background, when no view may update.
    public private(set) var appHistory = AppHistory()

    /// The order of the busiest apps, shared by the rows of the CPU panel and the sentence above them.
    private var cpuRanking = AppRanking()

    /// The ids of the apps in a chart of the CPU, the one that uses the most now first.
    func rankBusiest(_ stack: AppStack) -> [String] {
        guard let now = stack.moments.last else { return [] }
        return cpuRanking.order(zip(stack.layers, now.values).map { ($0.id, $1) }, at: now.timestamp)
    }

    /// The connected charger and the one before it (in-memory only; ADR 0006, ADR 0019).
    /// Not published: it changes only together with `latestPower`.
    public private(set) var chargerSessions = ChargerSessionTracker()

    /// Whether the charger keeps up with the Mac (in-memory only; ADR 0006, ADR 0019).
    /// Not published, for the same reason as `chargerSessions`.
    public private(set) var chargerVerdict = ChargerVerdictTracker()

    /// How the fans answer the heat, learned for as long as iStats runs (in-memory only; ADR 0006, ADR 0019).
    /// Not published: it changes only together with `latestThermal` or `latestFan`.
    public var fanCurve: FanCurve { fanCurveFeed.curve }
    /// The heat of the last minute, which the fans answer.
    public var fanHeat: SteadyHeat { fanCurveFeed.heat }
    private var fanCurveFeed = FanCurveFeed()

    /// The speed of each fan over the last quarter of an hour (in-memory only; ADR 0006).
    /// Not published: it changes only together with `latestFan`.
    public private(set) var fanSpeeds = FanSpeedLog()

    /// The highest download speed since iStats started, for `ConnectionFitness` (in-memory only; ADR 0006).
    /// Not published: it changes only together with `latestNetwork`.
    public private(set) var fastestDownload = FastestDownload()
    /// The answers of the internet in the last minutes (in-memory only; ADR 0006). Not published, as above.
    public private(set) var responses = ResponseLog()
    /// Since when the totals of the network readings count: the time of the first one. Not published, as above.
    public private(set) var networkTotalsSince: Date?

    /// Which Mac this is. Read once at launch; nil until then.
    /// Not published: it is there long before a panel opens, and closed panels publish nothing extra.
    public private(set) var machine: Machine?

    private let diskSampler = DiskSampler()
    private var purgeableDemandCount: Int = 0

    private var processSampler = ProcessSampler()
    private var processDemandCount: Int = 0
    private var isPanelOpen = false

    enum UnattendedReason { case displayAsleep, sessionInactive }
    private(set) var unattendedReasons: Set<UnattendedReason> = []
    /// Tests that render fixture apps turn this off, so real apps never replace them.
    internal var samplesProcessesOnDemand = true
    /// Replaces the real reading in tests.
    internal var processReaderForTesting: (@Sendable () -> ProcessSample)?
    internal var processIntervals = MetricsCoordinator.defaultProcessIntervals
    private var processLoop: Task<Void, Never>?
    private var processWait: Task<Void, Never>?
    private var lastProcessReading: (date: Date, instant: ContinuousClock.Instant)?
    /// The latest reading taken while no panel wanted apps; shown when one opens.
    private var unpublishedProcesses: Sample<ProcessSample>?

    /// Rolling chronological history of CPU samples queried on-demand from backing store.
    public var cpuHistory: [Sample<CPUSample>] { store.cpuHistory() }

    /// Rolling chronological history of Memory samples queried on-demand from backing store.
    public var memoryHistory: [Sample<MemorySample>] { store.memoryHistory() }

    /// Rolling chronological history of Network samples queried on-demand from backing store.
    public var networkHistory: [Sample<NetworkSample>] { store.networkHistory() }

    /// Rolling chronological history of evaluated network connection status cells (in-memory only; ADR 0006).
    public var networkConnectionHistory: [ConnectionStatusPoint] { store.networkConnectionHistory() }

    /// Rolling chronological history of Disk samples queried on-demand from backing store.
    public var diskHistory: [Sample<DiskSample>] { store.diskHistory() }

    /// Rolling chronological history of Power samples queried on-demand from backing store.
    public var powerHistory: [Sample<PowerSample>] { store.powerHistory() }

    /// Rolling chronological history of Thermal samples queried on-demand from backing store.
    public var thermalHistory: [Sample<ThermalSample>] { store.thermalHistory() }

    /// Rolling chronological history of Fan samples queried on-demand from backing store.
    public var fanHistory: [Sample<FanSample>] { store.fanHistory() }

    /// Rolling chronological history of GPU samples queried on-demand from backing store.
    public var gpuHistory: [Sample<GPUSample>] { store.gpuHistory() }

    /// Queries the in-memory scalar trend history for a specific series key (Task 7.6).
    public func scalarHistory(
        for key: ScalarSeriesKey,
        duration: TimeInterval? = nil,
        maxPoints: Int = 120
    ) -> [Double] {
        store.scalarHistory(for: key, duration: duration, maxPoints: maxPoints)
    }

    /// Elapsed time interval (in seconds) between first and last sample within window (Task 7.6).
    public func scalarTimeSpan(for key: ScalarSeriesKey, duration: TimeInterval? = nil) -> TimeInterval {
        store.scalarTimeSpan(for: key, duration: duration)
    }

    /// Queries raw timestamped scalar points within `duration` seconds ending at `referenceDate` (Task 8.5.2).
    public func timedScalarHistory(
        for key: ScalarSeriesKey,
        duration: TimeInterval,
        referenceDate: Date = Date()
    ) -> [ChartPoint] {
        store.timedScalarHistory(for: key, duration: duration, referenceDate: referenceDate)
    }

    /// Queries time-aligned `(min, max, mean)` envelope buckets within `duration` seconds ending at `referenceDate` (Task 8.5.2).
    public func bucketedScalarHistory(
        for key: ScalarSeriesKey,
        duration: TimeInterval,
        bucketWidth: TimeInterval,
        referenceDate: Date = Date()
    ) -> [BucketPoint] {
        store.bucketedScalarHistory(
            for: key,
            duration: duration,
            bucketWidth: bucketWidth,
            referenceDate: referenceDate
        )
    }

    /// Average watts of the graphics chip for each minute of the last hour.
    public func gpuWattMinutes(at date: Date) -> [BucketPoint] {
        store.gpuWattMinutes.buckets(duration: 62 * MinuteSeries.bucketSeconds, bucketWidth: MinuteSeries.bucketSeconds, referenceDate: date)
    }

    /// One network interface's download (primary) and upload rates within `duration` seconds ending at `referenceDate`.
    public func timedInterfaceHistory(for name: String, duration: TimeInterval, referenceDate: Date = Date()) -> [DualChartPoint] {
        store.timedInterfaceHistory(for: name, duration: duration, referenceDate: referenceDate)
    }

    /// Queries two scalar series at a single shared `referenceDate` and aligns points by sample timestamp (Task 8.5.2).
    public func timedDualScalarHistory(
        primary primaryKey: ScalarSeriesKey,
        secondary secondaryKey: ScalarSeriesKey,
        duration: TimeInterval,
        referenceDate: Date = Date()
    ) -> [DualChartPoint] {
        store.timedDualScalarHistory(
            primary: primaryKey,
            secondary: secondaryKey,
            duration: duration,
            referenceDate: referenceDate
        )
    }

    /// Queries two scalar series as time-aligned envelope buckets at a single shared `referenceDate` (Task 8.5.2).
    public func bucketedDualScalarHistory(
        primary primaryKey: ScalarSeriesKey,
        secondary secondaryKey: ScalarSeriesKey,
        duration: TimeInterval,
        bucketWidth: TimeInterval,
        referenceDate: Date = Date()
    ) -> (primary: [BucketPoint], secondary: [BucketPoint]) {
        store.bucketedDualScalarHistory(
            primary: primaryKey,
            secondary: secondaryKey,
            duration: duration,
            bucketWidth: bucketWidth,
            referenceDate: referenceDate
        )
    }

    /// Live availability status per metric category.
    @Published public private(set) var categoryAvailability: [MetricCategory: Availability] = [:]

    /// Alerts going on now and recent ones, written by `AlertCoordinator`. It changes only when an alert
    /// begins, ends or is hidden, not on every reading.
    @Published public private(set) var alertLog = AlertLog()

    /// Whether the coordinator is actively sampling.
    @Published public private(set) var isRunning: Bool = false

    /// Whether macOS Low Power Mode (Battery Saving Mode) is currently active (Issue #12).
    @Published public private(set) var isLowPowerModeActive: Bool = false

    /// Whether sampling was automatically paused due to macOS Low Power Mode (Issue #12).
    @Published public private(set) var isAutoPausedByLowPowerMode: Bool = false

    // MARK: - Performance Instrumentation (Stage 4 Energy Optimization)

    /// Count of times a batch of readings was ingested in a single pass.
    public private(set) var batchIngestionCount: Int = 0

    /// Count of times a single reading was ingested (legacy / direct path).
    public private(set) var singleIngestionCount: Int = 0

    /// Resets ingestion telemetry counters (primarily for tests).
    public func resetPerformanceCounters() {
        batchIngestionCount = 0
        singleIngestionCount = 0
    }

    // MARK: - Initialization

    /// Creates a new `MetricsCoordinator`.
    /// - Parameters:
    ///   - scheduler: The `SampleScheduler` actor instance.
    ///   - store: The initial `MetricsStore`.
    ///   - preferencesStore: The preferences store to synchronize with.
    ///   - lowPowerModeProvider: Optional closure returning whether macOS Low Power Mode is active.
    public init(
        scheduler: SampleScheduler = SampleScheduler(),
        store: MetricsStore = MetricsStore(),
        preferencesStore: PreferencesStore = .shared,
        lowPowerModeProvider: (@Sendable () -> Bool)? = nil
    ) {
        let provider = lowPowerModeProvider ?? { ProcessInfo.processInfo.isLowPowerModeEnabled }
        self.scheduler = scheduler
        self.store = store
        self.preferencesStore = preferencesStore
        self.lowPowerModeProvider = provider
        self.isLowPowerModeActive = false
        self.isAutoPausedByLowPowerMode = preferencesStore.isSamplingPaused && preferencesStore.isAutoPausedByLowPowerMode

        setupPreferencesObservation()
        setupLowPowerModeObservation()
        setupUnattendedObservation()

        if lowPowerModeProvider != nil || preferencesStore === PreferencesStore.shared {
            evaluateLowPowerModeState()
        } else {
            self.isLowPowerModeActive = provider()
        }
    }

    deinit {
        startTask?.cancel()
        streamTask?.cancel()
        processWait?.cancel()
        teardownPowerNotifications()
    }

    // MARK: - Lifecycle

    /// Whether background sampling is currently paused in preferences (Issue #12).
    public var isSamplingPaused: Bool {
        preferencesStore.isSamplingPaused
    }

    /// Pauses background sampling and updates the persisted preference (Issue #12).
    public func pauseSampling() {
        setSamplingPaused(true)
    }

    /// Resumes background sampling and updates the persisted preference (Issue #12).
    public func resumeSampling() {
        setSamplingPaused(false)
    }

    /// Updates the sampling pause state in preferences and synchronizes the scheduler lifecycle (Issue #12).
    public func setSamplingPaused(_ paused: Bool) {
        isAutoPausedByLowPowerMode = false
        if preferencesStore.isAutoPausedByLowPowerMode {
            preferencesStore.isAutoPausedByLowPowerMode = false
        }
        if !paused && lowPowerModeProvider() {
            userOverrodeLowPowerPause = true
        }
        if preferencesStore.isSamplingPaused != paused {
            preferencesStore.isSamplingPaused = paused
        }
        if paused {
            stop()
        } else {
            performStart()
        }
    }

    /// Toggles the sampling pause state (Issue #12).
    public func toggleSamplingPaused() {
        setSamplingPaused(!preferencesStore.isSamplingPaused)
    }

    /// Evaluates the current macOS Low Power Mode state and auto-pauses sampling if enabled
    /// and the user has not manually resumed sampling during the active Low Power Mode session (Issue #12).
    public func evaluateLowPowerModeState() {
        let currentLowPower = lowPowerModeProvider()
        let previousLowPower = isLowPowerModeActive
        if isLowPowerModeActive != currentLowPower {
            isLowPowerModeActive = currentLowPower
        }

        if currentLowPower {
            if !previousLowPower {
                userOverrodeLowPowerPause = false
            }
            if preferencesStore.autoPauseOnLowPowerMode && !userOverrodeLowPowerPause {
                pauseSamplingForLowPowerMode()
            }
        } else {
            userOverrodeLowPowerPause = false
        }
    }

    private func pauseSamplingForLowPowerMode() {
        isAutoPausedByLowPowerMode = true
        if !preferencesStore.isAutoPausedByLowPowerMode {
            preferencesStore.isAutoPausedByLowPowerMode = true
        }
        if !preferencesStore.isSamplingPaused {
            preferencesStore.isSamplingPaused = true
        }
        stop()
    }

    /// Registers standard samplers and begins periodic background sampling unless paused.
    public func start() {
        readMachineOnce()
        guard !preferencesStore.isSamplingPaused else { return }
        performStart()
    }

    /// Also while paused: the drawing of the Mac needs it, and it is not telemetry.
    private func readMachineOnce() {
        guard machine == nil else { return }
        Task { [weak self] in
            let machine = await Task.detached(priority: .utility) { MachineReader.read() }.value
            self?.machine = machine
        }
    }

    private func performStart() {
        guard !isRunning else { return }
        isRunning = true

        startListeningToStream()
        setupPowerNotifications()
        updateProcessLoop()

        let interval = preferencesStore.refreshInterval
        let enabledCategories = preferencesStore.enabledCategories
        let scheduler = self.scheduler
        let diskSampler = self.diskSampler

        startTask?.cancel()
        startTask = Task { [weak self] in
            if !(await scheduler.isRegistered(category: .cpu)) {
                await scheduler.register(CPUSampler())
            }
            if !(await scheduler.isRegistered(category: .memory)) {
                await scheduler.register(MemorySampler())
            }
            if !(await scheduler.isRegistered(category: .network)) {
                await scheduler.register(NetworkSampler())
            }
            if !(await scheduler.isRegistered(category: .disk)) {
                await scheduler.register(diskSampler)
            }
            if !(await scheduler.isRegistered(category: .power)) {
                await scheduler.register(PowerSampler())
            }
            if !(await scheduler.isRegistered(category: .thermal)) {
                await scheduler.register(ThermalSampler())
            }
            if !(await scheduler.isRegistered(category: .fan)) {
                await scheduler.register(FanSampler())
            }
            if !(await scheduler.isRegistered(category: .gpu)) {
                await scheduler.register(GPUSampler())
            }
            await scheduler.setDefaultInterval(interval)
            await self?.applyCadence()

            for category in MetricCategory.allCases {
                let enabled = enabledCategories.contains(category)
                await scheduler.setEnabled(category: category, isEnabled: enabled)
            }

            guard !Task.isCancelled, let self = self, self.isRunning else {
                await scheduler.stop()
                return
            }
            await scheduler.start()
        }
    }

    /// Stops background sampling and stream observation.
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        startTask?.cancel()
        startTask = nil
        streamTask?.cancel()
        streamTask = nil
        teardownPowerNotifications()
        updateProcessLoop()

        let scheduler = self.scheduler
        Task {
            await scheduler.stop()
        }
    }

    // MARK: - Stream & Reading Processing

    private func startListeningToStream() {
        streamTask?.cancel()
        let batchStream = scheduler.batchStream

        streamTask = Task { [weak self] in
            for await batch in batchStream {
                guard !Task.isCancelled else { break }
                self?.handleReadings(batch)
            }
        }
    }

    /// Handles a batch of readings in a single atomic `@MainActor` pass, minimizing `@Published` churn.
    public func handleReadings(_ readings: [MetricReading]) {
        guard !readings.isEmpty else { return }
        batchIngestionCount += 1

        store.append(readings)

        var updatedAvailability = self.categoryAvailability
        var availabilityChanged = false
        var updatedCategories = Set<MetricCategory>()

        for reading in readings {
            if updatedAvailability[reading.category] != reading.availability {
                updatedAvailability[reading.category] = reading.availability
                availabilityChanged = true
            }
            updatedCategories.insert(reading.category)
        }

        if availabilityChanged {
            self.categoryAvailability = updatedAvailability
        }

        for category in updatedCategories {
            updateLatest(for: category)
        }
        learnFanCurve(from: updatedCategories)
    }

    /// Handles a single reading from the sampling layer (backward compatibility).
    public func handleReading(_ reading: MetricReading) {
        singleIngestionCount += 1
        store.append(reading)
        if self.categoryAvailability[reading.category] != reading.availability {
            self.categoryAvailability[reading.category] = reading.availability
        }
        updateLatest(for: reading.category)
        learnFanCurve(from: [reading.category])
    }

    /// Only once the whole batch is in, so temperature and fans of the same round meet.
    private func learnFanCurve(from categories: Set<MetricCategory>) {
        guard categories.contains(.thermal) || categories.contains(.fan) else { return }
        fanCurveFeed.record(thermal: latestThermal, fan: latestFan)
    }

    private func updateLatest(for category: MetricCategory) {
        switch category {
        case .cpu:
            self.latestCPU = store.latestCPU()
            if let perCore = self.latestCPU?.value.perCore, !perCore.isEmpty {
                var updatedCoreHistory = self.coreHistory
                for (idx, val) in perCore.enumerated() {
                    var ring = updatedCoreHistory[idx] ?? []
                    ring.append(val)
                    if ring.count > 60 {
                        ring.removeFirst(ring.count - 60)
                    }
                    updatedCoreHistory[idx] = ring
                }
                self.coreHistory = updatedCoreHistory
            }
        case .memory:
            self.latestMemory = store.latestMemory()
        case .network:
            let network = store.latestNetwork()
            if let network, network.availability.isAvailable {
                fastestDownload.record(network.value, at: network.timestamp)
                responses.record(network.value)
                if networkTotalsSince == nil { networkTotalsSince = network.timestamp }
            }
            self.latestNetwork = network
        case .disk:
            self.latestDisk = store.latestDisk()
        case .power:
            let power = store.latestPower()
            if let power, power.availability.isAvailable {
                chargerSessions.record(power.value, at: power.timestamp)
                chargerVerdict.record(power.value, at: power.timestamp)
            }
            self.latestPower = power
        case .thermal:
            self.latestThermal = store.latestThermal()
        case .fan:
            let fan = store.latestFan()
            if let fan, fan.availability.isAvailable { fanSpeeds.record(fan.value, at: fan.timestamp) }
            self.latestFan = fan
        case .gpu:
            self.latestGPU = store.latestGPU()
        }
    }

    // MARK: - Alerts

    func activateAlert(_ kind: AlertKind, since: Date, isNewAlert: Bool, condition: String, detail: String) {
        alertLog.activate(kind, since: since, isNewAlert: isNewAlert, condition: condition, detail: detail)
    }

    func endAlert(_ kind: AlertKind, at date: Date = Date()) {
        guard alertLog.isActive(kind) else { return }
        alertLog.end(kind, at: date)
    }

    /// Hides an alert from the panel until it is raised again.
    public func dismissAlert(_ kind: AlertKind) {
        alertLog.dismiss(kind)
    }

    public func clearEndedAlerts() {
        alertLog.removeEnded()
    }

    // MARK: - Preferences Synchronization

    private func setupPreferencesObservation() {
        preferencesStore.$refreshInterval
            .dropFirst()
            .sink { [weak self] newInterval in
                guard let self = self else { return }
                Task {
                    await self.scheduler.setDefaultInterval(newInterval)
                    await self.applyCadence()
                }
            }
            .store(in: &cancellables)

        preferencesStore.$enabledCategories
            .dropFirst()
            .sink { [weak self] enabledSet in
                guard let self = self else { return }
                Task {
                    for category in MetricCategory.allCases {
                        let isEnabled = enabledSet.contains(category)
                        await self.scheduler.setEnabled(category: category, isEnabled: isEnabled)
                    }
                }
            }
            .store(in: &cancellables)

        preferencesStore.$isSamplingPaused
            .dropFirst()
            .sink { [weak self] isPaused in
                guard let self = self else { return }
                if isPaused {
                    self.stop()
                } else {
                    self.isAutoPausedByLowPowerMode = false
                    if self.preferencesStore.isAutoPausedByLowPowerMode {
                        self.preferencesStore.isAutoPausedByLowPowerMode = false
                    }
                    if self.lowPowerModeProvider() {
                        self.userOverrodeLowPowerPause = true
                    }
                    self.performStart()
                }
            }
            .store(in: &cancellables)

        preferencesStore.$autoPauseOnLowPowerMode
            .dropFirst()
            .sink { [weak self] autoPauseEnabled in
                guard let self = self else { return }
                if autoPauseEnabled {
                    self.userOverrodeLowPowerPause = false
                    self.evaluateLowPowerModeState()
                } else {
                    let wasAutoPaused = self.isAutoPausedByLowPowerMode || self.preferencesStore.isAutoPausedByLowPowerMode
                    self.isAutoPausedByLowPowerMode = false
                    if self.preferencesStore.isAutoPausedByLowPowerMode {
                        self.preferencesStore.isAutoPausedByLowPowerMode = false
                    }
                    if wasAutoPaused && self.preferencesStore.isSamplingPaused {
                        self.resumeSampling()
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func setupLowPowerModeObservation() {
        NotificationCenter.default
            .publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.evaluateLowPowerModeState()
            }
            .store(in: &cancellables)
    }

    // MARK: - Cadence

    /// These change slowly and reading the temperature sensors is the most expensive reading of all,
    /// so with every panel closed they are read less often than the refresh setting asks.
    nonisolated static let slowCategories: [MetricCategory] = [.thermal, .fan, .power]
    nonisolated static let slowInterval: TimeInterval = 6

    /// With nobody looking (display asleep, or another user logged in) readings only feed history and alerts.
    nonisolated static let unattendedInterval: TimeInterval = 30

    static func interval(
        for category: MetricCategory,
        refresh: TimeInterval,
        isPanelOpen: Bool,
        isUnattended: Bool = false
    ) -> TimeInterval {
        if isUnattended { return max(refresh, unattendedInterval) }
        return !isPanelOpen && slowCategories.contains(category) ? max(refresh, slowInterval) : refresh
    }

    /// Called when the display sleeps or wakes, or the user session goes to or from the background.
    /// Waking changes every interval, which makes the scheduler read at once.
    func setUnattended(_ reason: UnattendedReason, active: Bool) {
        let before = unattendedReasons.isEmpty
        if active { unattendedReasons.insert(reason) } else { unattendedReasons.remove(reason) }
        guard unattendedReasons.isEmpty != before else { return }
        updateProcessLoop()
        updatePurgeableReading()
        guard isRunning else { return }
        Task { await applyCadence() }
    }

    private func setupUnattendedObservation() {
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, UnattendedReason, Bool)] = [
            (NSWorkspace.screensDidSleepNotification, .displayAsleep, true),
            (NSWorkspace.screensDidWakeNotification, .displayAsleep, false),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionInactive, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionInactive, false)
        ]
        for (name, reason, active) in events {
            center.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.setUnattended(reason, active: active) }
                .store(in: &cancellables)
        }
    }

    /// Called whenever a panel opens or closes. Opening one returns to full speed and reads at once.
    func setPanelOpen(_ isOpen: Bool) {
        guard isOpen != isPanelOpen else { return }
        isPanelOpen = isOpen
        guard isRunning else { return }
        Task { await applyCadence() }
        if isOpen {
            for category in Self.slowCategories where preferencesStore.enabledCategories.contains(category) {
                triggerImmediateSample(for: category)
            }
        }
    }

    private func applyCadence() async {
        for category in MetricCategory.allCases {
            await scheduler.setInterval(
                category: category,
                interval: Self.interval(
                    for: category,
                    refresh: preferencesStore.refreshInterval,
                    isPanelOpen: isPanelOpen,
                    isUnattended: !unattendedReasons.isEmpty
                )
            )
        }
    }

    // MARK: - On-Demand & Event-Driven Sampling

    /// Triggers an immediate background sample for a specific category and updates published state.
    public func triggerImmediateSample(for category: MetricCategory) {
        guard !preferencesStore.isSamplingPaused else { return }
        Task { [weak self] in
            guard let self = self else { return }
            if let reading = await self.scheduler.sampleOnce(category: category) {
                self.handleReading(reading)
            }
        }
    }

    // MARK: - Purgeable Space (ADR 0019)

    /// A panel that shows purgeable space opened. Until then it is never read.
    public func startPurgeableDemand() {
        purgeableDemandCount += 1
        if purgeableDemandCount == 1 { updatePurgeableReading() }
    }

    public func stopPurgeableDemand() {
        purgeableDemandCount = max(0, purgeableDemandCount - 1)
        if purgeableDemandCount == 0 { updatePurgeableReading() }
    }

    private func updatePurgeableReading() {
        let isWanted = purgeableDemandCount > 0 && unattendedReasons.isEmpty
        diskSampler.setReadsPurgeableSpace(isWanted)
        // While stopped nothing is looked up; the first disk reading after a start does it.
        guard isWanted, isRunning, preferencesStore.enabledCategories.contains(.disk) else { return }
        diskSampler.refreshPurgeableSpace { [weak self] in
            Task { @MainActor in self?.triggerImmediateSample(for: .disk) }
        }
    }

    // MARK: - Reading Apps (Task 8.9, ADR 0019)

    typealias ProcessIntervals = (panelOpen: TimeInterval, background: TimeInterval)
    nonisolated static let defaultProcessIntervals: ProcessIntervals = (panelOpen: 2, background: 30)

    /// A panel that shows apps opened.
    public func startProcessDemand() {
        processDemandCount += 1
        guard processDemandCount == 1 else { return }
        if let sample = unpublishedProcesses {
            unpublishedProcesses = nil
            latestProcesses = sample
        }
        updateProcessLoop()
    }

    public func stopProcessDemand() {
        processDemandCount = max(0, processDemandCount - 1)
        guard processDemandCount == 0 else { return }
        updateProcessLoop()
    }

    public func updateProcessesForTesting(_ sample: ProcessSample) {
        self.latestProcesses = Sample(value: sample)
    }

    /// So that a test shows another Mac than the one it runs on.
    func setMachineForTesting(_ machine: Machine) { self.machine = machine }

    /// Oldest first; one reading a minute unless `seconds` says otherwise.
    func recordAppsForTesting(_ readings: [(date: Date, apps: [AppUsage])], seconds: TimeInterval = 60) {
        for reading in readings { appHistory.record(reading.apps, at: reading.date, seconds: seconds) }
    }

    private var readsProcesses: Bool {
        (isRunning || processDemandCount > 0) && samplesProcessesOnDemand && !preferencesStore.isSamplingPaused
    }

    /// Slow while no panel needs apps, or while nobody can see one (ADR 0017).
    private var processInterval: TimeInterval {
        processDemandCount > 0 && unattendedReasons.isEmpty ? processIntervals.panelOpen : processIntervals.background
    }

    /// Call after anything that starts, stops or changes the speed of the readings.
    ///
    /// There is never a second loop: a running one is only woken, and ends itself when nothing wants apps.
    /// A new one looks at the state after the caller has finished, because the pause preference
    /// announces its new value before it holds it.
    private func updateProcessLoop() {
        if processLoop != nil {
            processWait?.cancel()
            return
        }
        // Utility priority also applies to the reading, which would otherwise run as urgently as its caller.
        processLoop = Task(priority: .utility) { [weak self] in
            while let wait = await self?.readProcessesIfDue() {
                await wait.value
            }
        }
    }

    /// Reads apps if it is time to. Returns the wait before the next look, or nil when the loop is over.
    private func readProcessesIfDue() async -> Task<Void, Never>? {
        if readsProcesses, untilNextProcessReading <= .zero {
            await readProcesses()
        }
        guard readsProcesses else {
            processLoop = nil
            processWait = nil
            return nil
        }
        let wait = untilNextProcessReading
        let tolerance = Duration.seconds(processInterval / 20)
        let task = Task<Void, Never>(priority: .utility) {
            try? await Task.sleep(for: wait, tolerance: tolerance, clock: .continuous)
        }
        processWait = task
        return task
    }

    private var untilNextProcessReading: Duration {
        guard let last = lastProcessReading else { return .zero }
        return .seconds(processInterval) - last.instant.duration(to: .now)
    }

    private func readProcesses() async {
        let date = Date()
        let elapsed = lastProcessReading.map { date.timeIntervalSince($0.date) } ?? 0
        // After sleep, a pause or a clock change, the old counters say nothing about now. A fresh sampler
        // forgets them, so this reading only sets the starting point.
        let isStartingPoint = elapsed <= 0 || elapsed > 2 * processIntervals.background
        if isStartingPoint { processSampler = ProcessSampler() }
        lastProcessReading = (date, .now)

        let sample = await Self.readProcesses(
            with: processSampler,
            appMap: processReaderForTesting == nil ? Self.runningApps() : [:],
            replacement: processReaderForTesting
        )
        guard readsProcesses else { return }

        if !isStartingPoint {
            appHistory.record(sample.apps, at: date, seconds: elapsed)
        }
        if processDemandCount > 0 {
            unpublishedProcesses = nil
            applyProcessSample(sample)
        } else {
            unpublishedProcesses = Sample(value: sample, timestamp: date)
        }
    }

    nonisolated private static func readProcesses(
        with sampler: ProcessSampler,
        appMap: [pid_t: (name: String, bundleID: String?)],
        replacement: (@Sendable () -> ProcessSample)?
    ) async -> ProcessSample {
        await Task.detached(priority: .utility) {
            autoreleasepool { replacement?() ?? sampler.sample(appMap: appMap) }
        }.value
    }

    private static func runningApps() -> [pid_t: (name: String, bundleID: String?)] {
        var map: [pid_t: (name: String, bundleID: String?)] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let name = app.localizedName {
                map[app.processIdentifier] = (name, app.bundleIdentifier)
            }
        }
        return map
    }

    internal func applyProcessSample(_ sample: ProcessSample) {
        self.latestProcesses = Sample(value: sample)

        // Track rolling 30-sample history for top processes in a single @Published assignment
        var updatedProcessHistory = self.processCPUHistory
        let currentTopPIDs = Set(sample.topCPU.map(\.pid))
        for item in sample.topCPU {
            var history = updatedProcessHistory[item.pid] ?? []
            history.append(item.cpuPercent)
            if history.count > 30 {
                history.removeFirst(history.count - 30)
            }
            updatedProcessHistory[item.pid] = history
        }

        // Prune old PIDs if dictionary exceeds 32 items to bound memory
        if updatedProcessHistory.count > 32 {
            updatedProcessHistory = updatedProcessHistory.filter { currentTopPIDs.contains($0.key) }
        }
        self.processCPUHistory = updatedProcessHistory
    }

    // MARK: - Power Source Notifications

    private func setupPowerNotifications() {
        guard powerRunLoopSource == nil else { return }

        let callback: IOPowerSourceCallbackType = { context in
            guard let context = context else { return }
            let coordinator = Unmanaged<MetricsCoordinator>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                coordinator.triggerImmediateSample(for: .power)
            }
        }

        let unmanagedSelf = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(callback, unmanagedSelf)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            self.powerRunLoopSource = source
        }
    }

    nonisolated private func teardownPowerNotifications() {
        if let source = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            CFRunLoopSourceInvalidate(source)
            self.powerRunLoopSource = nil
        }
    }
}
