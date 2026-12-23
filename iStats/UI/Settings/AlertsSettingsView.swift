import SwiftUI
import iStatsCore

/// The choices for how long an alert waits before it repeats, plus `current` when it is not one of them.
enum AlertCooldownChoices {
    static let standard: [(label: String, seconds: TimeInterval)] = [
        ("30 seconds", 30),
        ("1 minute", 60),
        ("5 minutes", 300),
        ("15 minutes", 900),
        ("30 minutes", 1800),
        ("1 hour", 3600)
    ]

    static func including(_ current: TimeInterval?) -> [(label: String, seconds: TimeInterval)] {
        guard let current, !standard.contains(where: { $0.seconds == current }) else { return standard }
        let label = current < 60 ? "\(Int(current)) seconds" : "\(Int(current / 60)) minutes"
        return (standard + [(label, current)]).sorted { $0.seconds < $1.seconds }
    }
}

/// The value an alert watches, as it is now. Its own view, so a new reading redraws one line, not the page.
private struct AlertLiveCaption: View {
    let kind: AlertKind
    @ObservedObject var store: PreferencesStore
    @ObservedObject var coordinator: MetricsCoordinator

    private var rule: AlertRule { store.alertRule(for: kind) }

    var body: some View {
        if let alert = coordinator.alertLog.active.first(where: { $0.kind == kind }) {
            let color = kind.severity.isQuiet ? Color.secondary : CategoryPalette.statusColor(for: kind.severity)
            Label(
                [reading, alert.statusText(now: Date())].compactMap { $0 }.joined(separator: " · "),
                systemImage: kind.severity.symbolNameFilled
            )
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(color)
        } else if let reading {
            Text(reading)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var reading: String? {
        switch kind {
        case .cpu:
            guard let cpu = coordinator.latestCPU?.value else { return nil }
            return "\(Int(round(cpu.totalUsage)))% now"
        case .memory:
            guard let mem = coordinator.latestMemory?.value, mem.total > 0 else { return nil }
            let pct = (Double(mem.used) / Double(mem.total)) * 100.0
            return "\(Int(round(pct)))% now"
        case .temperature:
            guard let th = coordinator.latestThermal?.value else { return nil }
            let source = rule.target.flatMap(MetricSource.init(rawValue:)) ?? .peak
            guard let peak = ThermalSensorClassifier.peakCelsius(in: th, for: source) else { return nil }
            return "\(Units.formatTemperature(peak, unit: store.temperatureUnit, fractionDigits: 0)) now"
        case .disk:
            guard let disk = coordinator.latestDisk?.value else { return nil }
            let vol = rule.target.flatMap { t in disk.volumes.first(where: { $0.mountPoint == t }) }
                ?? disk.volumes.first(where: { $0.mountPoint == "/" })
                ?? disk.volumes.first
            guard let vol, vol.total > 0 else { return nil }
            let pct = (Double(vol.used) / Double(vol.total)) * 100.0
            return "\(Int(round(pct)))% used now"
        case .batteryLow, .batteryFull:
            guard let pwr = coordinator.latestPower?.value, let charge = pwr.charge else { return nil }
            return "\(Int(round(charge)))% now"
        }
    }
}

/// Reusable `AlertRule` editor used by both `NotificationsSettingsPage` (all rules)
/// and `CategorySettingsView` (category-scoped rules).
public struct AlertRuleEditorRow: View {
    public let kind: AlertKind
    @ObservedObject public var store: PreferencesStore
    /// Not observed: only the live caption and the volume list follow the readings.
    public let coordinator: MetricsCoordinator
    public let hasBattery: Bool
    public let showTargetPicker: Bool

    public static let sustainOptions: [(label: String, seconds: TimeInterval)] = [
        ("Any length", 0),
        ("5 seconds", 5),
        ("10 seconds", 10),
        ("15 seconds", 15),
        ("30 seconds", 30),
        ("1 minute", 60)
    ]

    public init(
        kind: AlertKind,
        store: PreferencesStore,
        coordinator: MetricsCoordinator,
        hasBattery: Bool = true,
        showTargetPicker: Bool = true
    ) {
        self.kind = kind
        self.store = store
        self.coordinator = coordinator
        self.hasBattery = hasBattery
        self.showTargetPicker = showTargetPicker
    }

    private var rule: AlertRule {
        store.alertRule(for: kind)
    }

    private var category: MetricCategory { kind.category }
    private var title: String { kind.title }

    private var glossaryTerm: MetricTerm {
        switch kind {
        case .cpu: return .cpuUsage
        case .memory: return .memoryPressure
        case .temperature: return .thermalState
        case .disk: return .diskSpace
        case .batteryLow, .batteryFull: return .batteryCharge
        }
    }

    private var badgeSymbol: String {
        switch kind {
        case .cpu, .memory, .temperature, .disk:
            return category.identity.symbol(hasBattery: hasBattery)
        case .batteryLow:
            return category.identity.liveSymbol(LiveSymbolState(batteryChargePercent: 25), hasBattery: hasBattery)
        case .batteryFull:
            return category.identity.liveSymbol(LiveSymbolState(batteryChargePercent: 100, isCharging: true), hasBattery: hasBattery)
        }
    }

    private var sustainChoices: [(label: String, seconds: TimeInterval)] {
        var choices = Self.sustainOptions
        if !choices.contains(where: { $0.seconds == rule.sustainSeconds }) {
            choices.append(("\(Int(rule.sustainSeconds)) seconds", rule.sustainSeconds))
            choices.sort { $0.seconds < $1.seconds }
        }
        return choices
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { rule.enabled },
            set: { newValue in
                store.updateAlertRule(kind) { $0.enabled = newValue }
                if newValue { NotificationManager.shared.requestAuthorizationIfNeeded() }
            }
        )
    }

    private var thresholdBinding: Binding<Double> {
        Binding(
            get: {
                if kind == .temperature {
                    return TemperatureThresholdScale.displayValue(celsius: rule.threshold, unit: store.temperatureUnit)
                }
                return rule.threshold
            },
            set: { newVal in
                store.updateAlertRule(kind) { r in
                    if kind == .temperature {
                        r.threshold = TemperatureThresholdScale.celsius(fromDisplay: newVal, unit: store.temperatureUnit)
                    } else {
                        r.threshold = newVal
                    }
                }
            }
        )
    }

    private var thresholdRange: ClosedRange<Double> {
        kind == .temperature
            ? TemperatureThresholdScale.range(unit: store.temperatureUnit)
            : kind.thresholdRange
    }

    private var thresholdStep: Double {
        switch kind {
        case .temperature: return TemperatureThresholdScale.step(unit: store.temperatureUnit)
        case .disk: return 2.0
        default: return 5.0
        }
    }

    private var formattedThreshold: String {
        switch kind {
        case .temperature:
            return Units.formatTemperature(rule.threshold, unit: store.temperatureUnit)
        default:
            return "\(Int(rule.threshold.rounded()))%"
        }
    }

    private var sustainBinding: Binding<TimeInterval> {
        Binding(
            get: { rule.sustainSeconds },
            set: { newVal in store.updateAlertRule(kind) { $0.sustainSeconds = newVal } }
        )
    }

    private var cooldownBinding: Binding<TimeInterval> {
        Binding(
            get: { rule.cooldownSeconds },
            set: { newVal in store.updateAlertRule(kind) { $0.cooldownSeconds = newVal } }
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.m) {
            HStack(spacing: Instrument.Space.m) {
                SettingsBadge(category: category, symbol: badgeSymbol)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: Instrument.Space.xs) {
                        Text(title)
                            .font(.body.weight(.medium))
                        InfoButton(term: glossaryTerm)
                    }
                    AlertLiveCaption(kind: kind, store: store, coordinator: coordinator)
                }

                Spacer()

                Toggle("", isOn: enabledBinding)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityLabel("\(title) alert")
            }

            if rule.enabled {
                VStack(alignment: .leading, spacing: Instrument.Space.s) {
                    if kind == .memory {
                        Toggle("Critical memory pressure only", isOn: $store.memoryAlertCriticalPressureOnly)
                            .accessibilityLabel("Notify on critical memory pressure only")
                    }

                    if kind != .batteryFull && !(kind == .memory && store.memoryAlertCriticalPressureOnly) {
                        HStack(spacing: Instrument.Space.m) {
                            Text(kind == .batteryLow ? "At or below" : "Threshold")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(width: 84, alignment: .leading)
                            Slider(value: thresholdBinding, in: thresholdRange, step: thresholdStep)
                                .accessibilityLabel("\(title) threshold")
                            Text(formattedThreshold)
                                .font(.body.monospacedDigit().weight(.semibold))
                                .frame(width: 56, alignment: .trailing)
                        }
                    }

                    if showTargetPicker && kind == .disk {
                        DiskVolumePicker(store: store, coordinator: coordinator)
                    }

                    if showTargetPicker && kind == .temperature {
                        thermalSourcePicker
                    }

                    HStack(spacing: Instrument.Space.l) {
                        Picker("Lasting", selection: sustainBinding) {
                            ForEach(sustainChoices, id: \.seconds) { option in
                                Text(option.label).tag(option.seconds)
                            }
                        }
                        .accessibilityLabel("\(title) sustain duration")

                        Picker("Repeat after", selection: cooldownBinding) {
                            ForEach(AlertCooldownChoices.including(rule.cooldownSeconds), id: \.seconds) { option in
                                Text(option.label).tag(option.seconds)
                            }
                        }
                        .accessibilityLabel("\(title) repeat delay")
                    }
                }
                .padding(.leading, 38)
            }

            if !store.isCategoryEnabled(category) {
                HStack(spacing: Instrument.Space.s) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text("\(category.identity.displayName(hasBattery: hasBattery)) monitoring is off.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Enable") {
                        store.setCategory(category, isEnabled: true)
                    }
                    .controlSize(.small)
                }
                .padding(.leading, 38)
            }
        }
        .padding(.vertical, 2)
    }

    private var thermalSourcePicker: some View {
        let sources = MetricSource.allCases.filter { $0 != .battery || hasBattery }
        return Picker("Sensor source", selection: Binding<String?>(
            get: { rule.target },
            set: { newTarget in store.updateAlertRule(.temperature) { $0.target = newTarget } }
        )) {
            Text("Peak System").tag(String?.none)
            ForEach(sources.filter { $0 != .peak }) { source in
                Text(source.displayName).tag(Optional(source.rawValue))
            }
        }
        .accessibilityLabel("Temperature alert sensor source")
    }
}

/// Follows the readings, so a drive that is plugged in appears in the list.
private struct DiskVolumePicker: View {
    @ObservedObject var store: PreferencesStore
    @ObservedObject var coordinator: MetricsCoordinator

    var body: some View {
        let volumes = coordinator.latestDisk?.value.volumes ?? []
        let savedTarget = store.alertRule(for: .disk).target

        return Picker("Target volume", selection: Binding<String?>(
            get: { store.alertRule(for: .disk).target },
            set: { newTarget in store.updateAlertRule(.disk) { $0.target = newTarget } }
        )) {
            Text("Primary (/)").tag(String?.none)
            ForEach(volumes, id: \.mountPoint) { vol in
                if vol.mountPoint != "/" {
                    Text("\(vol.name) (\(vol.mountPoint))").tag(Optional(vol.mountPoint))
                }
            }
            if let savedTarget,
               savedTarget != "/",
               !volumes.contains(where: { $0.mountPoint == savedTarget }) {
                Text("\(savedTarget) (Unmounted)").tag(Optional(savedTarget))
            }
        }
        .accessibilityLabel("Disk alert volume")
    }
}

/// Lists all configurable `AlertRule`s cleanly. Embedded in `NotificationsSettingsPage`,
/// or usable standalone in a `Form`.
public struct AlertsSettingsView: View {
    @ObservedObject public var store: PreferencesStore
    @ObservedObject public var coordinator: MetricsCoordinator
    public let embedded: Bool

    public init(
        store: PreferencesStore = .shared,
        coordinator: MetricsCoordinator = .shared,
        embedded: Bool = true
    ) {
        self.store = store
        self.coordinator = coordinator
        self.embedded = embedded
    }

    private var hasBattery: Bool {
        coordinator.latestPower?.value.hasBattery ?? true
    }

    private var visibleKinds: [AlertKind] {
        AlertKind.allCases.filter { kind in
            if !hasBattery && (kind == .batteryLow || kind == .batteryFull) {
                return false
            }
            return true
        }
    }

    public var body: some View {
        if embedded {
            rows
                .disabled(!store.notificationsEnabled)
                .opacity(store.notificationsEnabled ? 1.0 : 0.5)
        } else {
            Form {
                SwiftUI.Section("Alert Rules") {
                    rows
                }
                .disabled(!store.notificationsEnabled)
                .opacity(store.notificationsEnabled ? 1.0 : 0.5)
            }
            .formStyle(.grouped)
        }
    }

    private var rows: some View {
        ForEach(visibleKinds) { kind in
            AlertRuleEditorRow(
                kind: kind,
                store: store,
                coordinator: coordinator,
                hasBattery: hasBattery,
                showTargetPicker: true
            )
        }
    }
}
