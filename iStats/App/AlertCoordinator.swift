import Foundation
import Combine
import iStatsCore
import os.log

/// Builds emoji-free notification titles and bodies for metric threshold alerts.
public struct AlertMessageBuilder: Sendable {
    /// Evaluates CPU usage against user threshold.
    public static func evaluateCPU(
        sample: CPUSample,
        threshold: Double
    ) -> (triggered: Bool, title: String, body: String)? {
        guard sample.totalUsage >= threshold else { return nil }
        return (
            triggered: true,
            title: "High CPU Usage",
            body: String(format: "Total CPU load is at %.1f%% (threshold: %.0f%%).", sample.totalUsage, threshold)
        )
    }

    /// Evaluates Memory usage and pressure against user preferences.
    public static func evaluateMemory(
        sample: MemorySample,
        threshold: Double,
        criticalPressureOnly: Bool
    ) -> (triggered: Bool, title: String, body: String)? {
        let usedPct = sample.total > 0 ? (Double(sample.used) / Double(sample.total)) * 100.0 : 0.0
        let isCritical = (sample.pressure == .critical)
        let isOverUsage = (usedPct >= threshold)
        
        if criticalPressureOnly {
            guard isCritical else { return nil }
        } else {
            guard isCritical || sample.pressure == .warning || isOverUsage else { return nil }
        }

        let pressureDesc = sample.pressure.displayName
        return (
            triggered: true,
            title: "Memory Pressure Warning",
            body: String(format: "System memory pressure is %@ (%.1f%% used).", pressureDesc, usedPct)
        )
    }

    /// Evaluates Battery state for low battery and full charge alerts.
    public static func evaluateBattery(
        sample: PowerSample,
        lowThreshold: Int,
        lowAlertEnabled: Bool,
        fullAlertEnabled: Bool
    ) -> (type: AlertCoordinator.AlertType, title: String, body: String)? {
        guard sample.hasBattery, let charge = sample.charge else { return nil }

        // Low battery condition (discharging and SoC <= lowThreshold)
        if lowAlertEnabled && sample.state == .discharging && Int(charge) <= lowThreshold {
            return (
                type: .batteryLow,
                title: "Low Battery Warning",
                body: String(format: "Battery is at %.0f%% (threshold: %d%%).", charge, lowThreshold)
            )
        }

        // Full charge condition (charging/AC connected/charged and SoC >= 100%)
        if fullAlertEnabled && (sample.state == .charging || sample.state == .charged || sample.state == .acConnected) && charge >= 100.0 {
            return (
                type: .batteryFull,
                title: "Battery Fully Charged",
                body: "Battery has reached 100% and is ready to unplug."
            )
        }

        return nil
    }

    /// Evaluates Thermal temperature against user threshold (optionally scoped to a sensor source).
    public static func evaluateThermal(
        sample: ThermalSample,
        thresholdCelsius: Double,
        unit: Units.TemperatureUnit,
        source: MetricSource = .peak
    ) -> (triggered: Bool, title: String, body: String)? {
        guard let peakTemp = ThermalSensorClassifier.peakCelsius(in: sample, for: source),
              peakTemp >= thresholdCelsius else {
            return nil
        }

        let formattedPeak = Units.formatTemperature(peakTemp, unit: unit)
        let formattedThreshold = Units.formatTemperature(thresholdCelsius, unit: unit)
        let sensorLabel = source == .peak ? "Peak hardware sensor" : "\(source.displayName) sensor"

        return (
            triggered: true,
            title: "High System Temperature",
            body: "\(sensorLabel) reached \(formattedPeak) (threshold: \(formattedThreshold))."
        )
    }

    /// The volume a disk rule watches: its target, else the startup disk.
    static func volume(in sample: DiskSample, target: String?) -> VolumeCapacity? {
        if let target { return sample.volumes.first { $0.mountPoint == target } }
        return sample.volumes.first { $0.mountPoint == "/" } ?? sample.volumes.first
    }

    /// Evaluates Disk capacity usage against user threshold for the target mount point (default "/").
    public static func evaluateDisk(
        sample: DiskSample,
        threshold: Double,
        target: String? = nil
    ) -> (triggered: Bool, title: String, body: String)? {
        guard let volume = volume(in: sample, target: target) else {
            return nil
        }
        let usedPct = volume.total > 0 ? (Double(volume.used) / Double(volume.total)) * 100.0 : 0.0
        guard usedPct >= threshold else { return nil }

        let prefix = volume.mountPoint == "/" ? "Primary disk" : "Disk"
        return (
            triggered: true,
            title: "Low Disk Space Warning",
            body: String(format: "%@ '%@' is %.1f%% full (threshold: %.0f%%).", prefix, volume.mountPoint, usedPct, threshold)
        )
    }
}

/// Evaluates readings against the user's alert rules with the core `AlertEvaluator`, keeps
/// `MetricsCoordinator.alertLog` up to date for the panel, and posts banners via `NotificationManager`.
///
/// Evaluating does not depend on macOS allowing banners: a blocked alert still shows in the panel.
/// Only categories with an enabled rule are observed, so unused alerts cost nothing.
@MainActor
public final class AlertCoordinator: ObservableObject {
    public static let shared = AlertCoordinator()

    public enum AlertType: String, CaseIterable, Sendable {
        case cpuHigh = "cpuHigh"
        case memoryPressure = "memoryPressure"
        case batteryLow = "batteryLow"
        case batteryFull = "batteryFull"
        case thermalHigh = "thermalHigh"
        case diskLow = "diskLow"

        public static let notificationPrefix = "iStats.alert."

        public var notificationIdentifier: String { Self.notificationPrefix + rawValue }

        /// The category whose panel explains the alert with this notification identifier.
        public static func category(forNotification identifier: String) -> MetricCategory? {
            guard identifier.hasPrefix(notificationPrefix),
                  let type = AlertType(rawValue: String(identifier.dropFirst(notificationPrefix.count))) else { return nil }
            return type.kind.category
        }

        public init(kind: AlertKind) {
            switch kind {
            case .cpu: self = .cpuHigh
            case .memory: self = .memoryPressure
            case .batteryLow: self = .batteryLow
            case .batteryFull: self = .batteryFull
            case .temperature: self = .thermalHigh
            case .disk: self = .diskLow
            }
        }

        public var kind: AlertKind {
            switch self {
            case .cpuHigh: return .cpu
            case .memoryPressure: return .memory
            case .batteryLow: return .batteryLow
            case .batteryFull: return .batteryFull
            case .thermalHigh: return .temperature
            case .diskLow: return .disk
            }
        }
    }

    private let logger = Logger(subsystem: "com.istats.app", category: "AlertCoordinator")
    private let preferencesStore: PreferencesStore
    private let metricsCoordinator: MetricsCoordinator
    private let notificationManager: NotificationManager
    private let notificationHandler: ((AlertType, String, String) -> Void)?

    private var configurationObserver: AnyCancellable?
    private var observers: [MetricCategory: AnyCancellable] = [:]
    private var evaluator = AlertEvaluator()
    private var configuration: Configuration?

    public init(
        preferencesStore: PreferencesStore = .shared,
        metricsCoordinator: MetricsCoordinator = .shared,
        notificationManager: NotificationManager = .shared,
        notificationHandler: ((AlertType, String, String) -> Void)? = nil
    ) {
        self.preferencesStore = preferencesStore
        self.metricsCoordinator = metricsCoordinator
        self.notificationManager = notificationManager
        self.notificationHandler = notificationHandler
    }

    // MARK: - What to Watch

    private struct Configuration: Equatable {
        var rules: [AlertKind: AlertRule]
        var criticalMemoryOnly: Bool
        /// Kinds that can raise an alert right now.
        var watched: Set<AlertKind>

        var categories: Set<MetricCategory> { Set(watched.map(\.category)) }
    }

    /// The categories being observed.
    internal var observedCategories: Set<MetricCategory> { Set(observers.keys) }

    /// Starts watching the readings that enabled alerts need, and follows changes to the settings.
    public func start() {
        guard configurationObserver == nil else { return }
        let store = preferencesStore
        configurationObserver = Publishers.CombineLatest(
            Publishers.CombineLatest3(store.$notificationsEnabled, store.$alertRules, store.$memoryAlertCriticalPressureOnly),
            Publishers.CombineLatest(store.$enabledCategories, store.$isSamplingPaused)
        )
        .map { alerts, sampling in
            let (alertsOn, rules, criticalMemoryOnly) = alerts
            let (categories, isPaused) = sampling
            let watched = alertsOn && !isPaused
                ? rules.filter { $0.enabled && categories.contains($0.kind.category) }.map(\.kind)
                : []
            return Configuration(
                rules: Dictionary(rules.map { ($0.kind, $0) }, uniquingKeysWith: { first, _ in first }),
                criticalMemoryOnly: criticalMemoryOnly,
                watched: Set(watched)
            )
        }
        .removeDuplicates()
        .sink { [weak self] in self?.apply($0) }
        logger.info("AlertCoordinator started.")
    }

    private func apply(_ new: Configuration) {
        let old = configuration
        configuration = new

        for kind in AlertKind.allCases {
            let rule = new.rules[kind] ?? .default(for: kind)
            if !rule.enabled {
                // Turning an alert off and on again makes it ready to fire.
                _ = evaluator.evaluate(rule: rule, value: nil, now: Date())
                metricsCoordinator.endAlert(kind)
            } else if !new.watched.contains(kind) || hasNewCondition(kind, rule: rule, old: old, new: new) {
                evaluator.suspend(kind: kind)
                metricsCoordinator.endAlert(kind)
            }
        }

        for category in observers.keys where !new.categories.contains(category) {
            observers[category] = nil
        }
        for category in new.categories where observers[category] == nil {
            observers[category] = observe(category)
        }
    }

    private func hasNewCondition(_ kind: AlertKind, rule: AlertRule, old: Configuration?, new: Configuration) -> Bool {
        guard let old, let oldRule = old.rules[kind] else { return false }
        return !rule.hasSameCondition(as: oldRule)
            || (kind == .memory && old.criticalMemoryOnly != new.criticalMemoryOnly)
    }

    private func observe(_ category: MetricCategory) -> AnyCancellable? {
        switch category {
        case .cpu: return watch(metricsCoordinator.$latestCPU, category) { $0.handleCPUSample($1) }
        case .memory: return watch(metricsCoordinator.$latestMemory, category) { $0.handleMemorySample($1) }
        case .power: return watch(metricsCoordinator.$latestPower, category) { $0.handlePowerSample($1) }
        case .thermal: return watch(metricsCoordinator.$latestThermal, category) { $0.handleThermalSample($1) }
        case .disk: return watch(metricsCoordinator.$latestDisk, category) { $0.handleDiskSample($1) }
        case .network, .fan, .gpu: return nil
        }
    }

    /// Skips the reading taken before watching began: it can be hours old.
    private func watch<Value: Sendable>(
        _ publisher: Published<Sample<Value>?>.Publisher,
        _ category: MetricCategory,
        handle: @escaping @MainActor (AlertCoordinator, Value) -> Void
    ) -> AnyCancellable {
        publisher.dropFirst().sink { [weak self] sample in
            guard let self else { return }
            // After a failed reading the coordinator publishes the previous value again.
            guard let sample, self.metricsCoordinator.categoryAvailability[category]?.isAvailable ?? true else {
                for kind in AlertKind.allCases where kind.category == category {
                    self.evaluator.suspend(kind: kind)
                    self.metricsCoordinator.endAlert(kind)
                }
                return
            }
            handle(self, sample.value)
        }
    }

    // MARK: - Evaluating Readings

    public func handleCPUSample(_ sample: CPUSample, now: Date = Date()) {
        evaluate(.cpu, value: sample.totalUsage, now: now) { rule in
            AlertMessageBuilder.evaluateCPU(sample: sample, threshold: rule.threshold).map { ($0.title, $0.body) }
        }
    }

    public func handleMemorySample(_ sample: MemorySample, now: Date = Date()) {
        let criticalOnly = preferencesStore.memoryAlertCriticalPressureOnly
        let usedPct = sample.total > 0 ? (Double(sample.used) / Double(sample.total)) * 100.0 : 0.0
        let value: Double
        if criticalOnly {
            value = sample.pressure == .critical ? 100.0 : 0.0
        } else if sample.pressure == .critical || sample.pressure == .warning {
            value = max(usedPct, preferencesStore.alertRule(for: .memory).threshold)
        } else {
            value = usedPct
        }
        evaluate(.memory, value: value, now: now) { rule in
            AlertMessageBuilder.evaluateMemory(sample: sample, threshold: rule.threshold, criticalPressureOnly: criticalOnly)
                .map { ($0.title, $0.body) }
        }
    }

    public func handlePowerSample(_ sample: PowerSample, now: Date = Date()) {
        let charge = sample.hasBattery ? sample.charge : nil

        evaluate(.batteryLow, value: charge.map { sample.state == .discharging ? $0 : 100.0 }, now: now) { rule in
            AlertMessageBuilder.evaluateBattery(
                sample: sample, lowThreshold: Int(rule.threshold.rounded()), lowAlertEnabled: true, fullAlertEnabled: false
            ).map { ($0.title, $0.body) }
        }

        // Unplugging ends "fully charged" at once, but it is only announced again after real use.
        let isPlugged = sample.state == .charging || sample.state == .charged || sample.state == .acConnected
        let fullRule = preferencesStore.alertRule(for: .batteryFull)
        let fullValue = charge.flatMap { isPlugged || AlertEvaluator.isRearmed(rule: fullRule, value: $0) ? $0 : nil }
        evaluate(.batteryFull, value: fullValue, now: now) { _ in
            AlertMessageBuilder.evaluateBattery(
                sample: sample, lowThreshold: 0, lowAlertEnabled: false, fullAlertEnabled: true
            ).map { ($0.title, $0.body) }
        }
    }

    public func handleThermalSample(_ sample: ThermalSample, now: Date = Date()) {
        let source = preferencesStore.alertRule(for: .temperature).target.flatMap(MetricSource.init(rawValue:)) ?? .peak
        let unit = preferencesStore.temperatureUnit
        evaluate(.temperature, value: ThermalSensorClassifier.peakCelsius(in: sample, for: source), now: now) { rule in
            AlertMessageBuilder.evaluateThermal(sample: sample, thresholdCelsius: rule.threshold, unit: unit, source: source)
                .map { ($0.title, $0.body) }
        }
    }

    public func handleDiskSample(_ sample: DiskSample, now: Date = Date()) {
        let volume = AlertMessageBuilder.volume(in: sample, target: preferencesStore.alertRule(for: .disk).target)
        let usedPct = volume.flatMap { $0.total > 0 ? Double($0.used) / Double($0.total) * 100.0 : nil }
        evaluate(.disk, value: usedPct, now: now) { rule in
            AlertMessageBuilder.evaluateDisk(sample: sample, threshold: rule.threshold, target: rule.target)
                .map { ($0.title, $0.body) }
        }
    }

    /// Runs one rule. `message` is only built when an alert begins or fires, never on an ordinary reading.
    private func evaluate(
        _ kind: AlertKind,
        value: Double?,
        now: Date,
        message: (AlertRule) -> (title: String, body: String)?
    ) {
        guard preferencesStore.notificationsEnabled else { return }
        let rule = preferencesStore.alertRule(for: kind)
        guard rule.enabled else { return }

        let isFiring = evaluator.evaluate(rule: rule, value: value, now: now) == .fire
        guard let since = evaluator.state(for: kind).activeSince else {
            metricsCoordinator.endAlert(kind, at: now)
            return
        }
        guard isFiring || !metricsCoordinator.alertLog.isActive(kind), let message = message(rule) else { return }

        metricsCoordinator.activateAlert(
            kind,
            since: since,
            isNewAlert: isFiring,
            condition: rule.conditionText(
                temperatureUnit: preferencesStore.temperatureUnit,
                criticalMemoryOnly: preferencesStore.memoryAlertCriticalPressureOnly
            ),
            detail: message.body
        )
        if isFiring {
            dispatchAlert(type: AlertType(kind: kind), title: message.title, body: message.body)
        }
    }

    // MARK: - Cooldown & Dispatching

    /// Verifies if enough time has passed since the last alert of this type.
    public func canTrigger(type: AlertType, now: Date = Date()) -> Bool {
        guard let lastTime = evaluator.state(for: type.kind).lastFired else { return true }
        if now < lastTime { return false }
        let cooldown = preferencesStore.alertRule(for: type.kind).cooldownSeconds
        return now.timeIntervalSince(lastTime) >= cooldown
    }

    /// Records the trigger timestamp for anti-spam debounce.
    public func recordAlertTrigger(type: AlertType, now: Date = Date()) {
        evaluator.recordFired(kind: type.kind, now: now)
    }

    /// Clears cooldown history for all alert types.
    public func resetCooldowns() {
        evaluator.resetCooldowns()
    }

    private func dispatchAlert(type: AlertType, title: String, body: String) {
        if let notificationHandler {
            notificationHandler(type, title, body)
            return
        }
        Task {
            // Alerts are rare, so ask macOS again: permission may have changed in System Settings.
            await notificationManager.refreshAuthorizationStatus()
            guard notificationManager.isAuthorized else {
                logger.debug("Banners are not allowed. [\(type.rawValue)] shows only in the panel.")
                return
            }
            do {
                try await notificationManager.postNotification(
                    identifier: type.notificationIdentifier,
                    title: title,
                    body: body,
                    threadIdentifier: "iStats.alerts"
                )
                logger.info("Dispatched alert notification [\(type.rawValue)]: \(title)")
            } catch {
                logger.warning("Failed to post alert notification: \(error.localizedDescription)")
            }
        }
    }

    /// Sends an immediate test notification to verify system notification delivery.
    public func sendTestNotification() async {
        do {
            try await notificationManager.postNotification(
                identifier: "iStats.alert.test",
                title: "iStats Test Notification",
                subtitle: "System Monitor",
                body: "Notification permissions and alert channels are working properly!"
            )
        } catch {
            logger.warning("Failed to post test notification: \(error.localizedDescription)")
        }
    }
}
