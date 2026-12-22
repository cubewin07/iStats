import SwiftUI
import AppKit
import UserNotifications
import iStatsCore

/// Alerts: each rule is one sentence, tried out on this Mac's own recent history.
struct AlertsPage: View {
    @ObservedObject var store: PreferencesStore
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject private var notifications = NotificationManager.shared

    private static let pauses: [TimeInterval] = [30, 60, 300, 900, 1_800, 3_600]

    private var kinds: [AlertKind] {
        let hasBattery = coordinator.latestPower?.value.hasBattery ?? true
        return [.cpu, .memory, .temperature, .disk, .batteryLow, .batteryFull].filter { hasBattery || ($0 != .batteryLow && $0 != .batteryFull) }
    }

    var body: some View {
        Form {
            SwiftUI.Section {
                Toggle("Alerts", isOn: Binding(
                    get: { store.notificationsEnabled },
                    set: { isOn in
                        store.notificationsEnabled = isOn
                        if isOn { askForPermission() }
                    }
                ))
                permission
            }

            ForEach(kinds) { kind in
                SwiftUI.Section {
                    AlertRuleRow(kind: kind, store: store, coordinator: coordinator, onEnable: askForPermission)
                }
            }
            .disabled(!store.notificationsEnabled)

            SwiftUI.Section {
                Picker("Before repeating an alert, wait", selection: $store.defaultAlertCooldownSeconds) {
                    ForEach(Set(Self.pauses + [store.defaultAlertCooldownSeconds]).sorted(), id: \.self) {
                        Text(Self.duration($0)).tag($0)
                    }
                }
                LabeledContent("See what an alert looks like") {
                    Button("Send Test Alert") { Task { await AlertCoordinator.shared.sendTestNotification() } }
                        .disabled(!notifications.isAuthorized)
                }
            }
            .disabled(!store.notificationsEnabled)
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var permission: some View {
        switch notifications.authorizationStatus {
        case .denied:
            LabeledContent("macOS is blocking notifications from iStats") {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        case .notDetermined where store.notificationsEnabled:
            LabeledContent("macOS needs your permission to show alerts") {
                Button("Allow Notifications") { askForPermission() }
            }
        default:
            EmptyView()
        }
    }

    private func askForPermission() {
        guard notifications.authorizationStatus == .notDetermined else { return }
        Task { await notifications.requestAuthorization() }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        switch seconds {
        case 0: return "a moment"
        case ..<60: return "\(Int(seconds)) seconds"
        case 60: return "1 minute"
        case ..<3_600: return "\(Int(seconds / 60)) minutes"
        case 3_600: return "1 hour"
        default: return "\(Int(seconds / 3_600)) hours"
        }
    }
}

/// "Tell me when CPU stays above 90% for 15 seconds", with the graph that shows what that means.
private struct AlertRuleRow: View {
    let kind: AlertKind
    @ObservedObject var store: PreferencesStore
    @ObservedObject var coordinator: MetricsCoordinator
    let onEnable: () -> Void

    private static let sustains: [TimeInterval] = [0, 5, 10, 15, 30, 60, 120, 300]

    private var rule: AlertRule { store.alertRule(for: kind) }
    private var isCriticalOnly: Bool { kind == .memory && store.memoryAlertCriticalPressureOnly }

    private var category: MetricCategory {
        switch kind {
        case .cpu: return .cpu
        case .memory: return .memory
        case .temperature: return .thermal
        case .disk: return .disk
        case .batteryLow, .batteryFull: return .power
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            sentence
            Spacer(minLength: Instrument.Space.m)
            Toggle("Alert", isOn: Binding(
                get: { rule.enabled },
                set: { isOn in
                    store.updateAlertRule(kind) { $0.enabled = isOn }
                    if isOn { onEnable() }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityLabel(spokenTitle)
        }

        if rule.enabled {
            if !store.isCategoryEnabled(category) {
                LabeledContent("\(LaneModel.title(for: category)) is turned off, so this cannot alert you") {
                    Button("Turn On") { store.setCategory(category, isEnabled: true) }
                }
            } else {
                evidence
            }
        }
    }

    // MARK: - The sentence

    private var spokenTitle: String {
        switch kind {
        case .cpu: return "CPU alert"
        case .memory: return "Memory alert"
        case .temperature: return "Heat alert"
        case .disk: return "Disk space alert"
        case .batteryLow: return "Low battery alert"
        case .batteryFull: return "Battery full alert"
        }
    }

    private var sentence: some View {
        HStack(alignment: .firstTextBaseline, spacing: Instrument.Space.xs) {
            switch kind {
            case .cpu:
                Text("Tell me when CPU stays above")
                thresholdMenu
                Text("for")
                sustainMenu
            case .memory:
                Text("Tell me when memory is")
                memoryMenu
                Text("for")
                sustainMenu
            case .temperature:
                Text("Tell me when")
                sensorMenu
                Text("stays above")
                thresholdMenu
                Text("for")
                sustainMenu
            case .disk:
                Text("Tell me when")
                volumeMenu
                Text("is more than")
                thresholdMenu
                Text("full")
            case .batteryLow:
                Text("Tell me when the battery drops to")
                thresholdMenu
            case .batteryFull:
                Text("Tell me when the battery is fully charged")
            }
        }
        .lineLimit(1)
    }

    /// A word of the sentence that can be changed.
    private func word<Content: View>(_ title: String, label: String, @ViewBuilder _ content: () -> Content) -> some View {
        Menu(content: content) {
            Text(title).fontWeight(.semibold).foregroundColor(.accentColor)
        }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("\(label): \(title)")
    }

    private func text(_ threshold: Double) -> String {
        kind == .temperature ? LaneReadout.degrees(threshold, store) : LaneReadout.percent(threshold)
    }

    private var thresholds: [Double] {
        let range = kind.thresholdRange
        let steps = Array(stride(from: range.lowerBound, through: range.upperBound, by: 5))
        return Set(steps + [rule.threshold]).sorted(by: >)
    }

    private var thresholdMenu: some View {
        word(text(rule.threshold), label: "Threshold") {
            ForEach(thresholds, id: \.self) { value in
                Button(text(value)) { setThreshold(value) }
            }
        }
    }

    private var memoryMenu: some View {
        word(isCriticalOnly ? "critically low" : "above \(text(rule.threshold))", label: "Condition") {
            Button("critically low") { store.memoryAlertCriticalPressureOnly = true }
            Divider()
            ForEach(thresholds, id: \.self) { value in
                Button("above \(text(value))") {
                    store.memoryAlertCriticalPressureOnly = false
                    setThreshold(value)
                }
            }
        }
    }

    private var sustainMenu: some View {
        word(AlertsPage.duration(rule.sustainSeconds), label: "For how long") {
            ForEach(Set(Self.sustains + [rule.sustainSeconds]).sorted(), id: \.self) { seconds in
                Button(AlertsPage.duration(seconds)) { store.updateAlertRule(kind) { $0.sustainSeconds = seconds } }
            }
        }
    }

    private var sensorMenu: some View {
        let hasBattery = coordinator.latestPower?.value.hasBattery ?? true
        let source = rule.target.flatMap(MetricSource.init(rawValue:)) ?? .peak
        func name(_ source: MetricSource) -> String { source == .peak ? "the hottest part" : source.displayName }
        return word(name(source), label: "Sensor") {
            ForEach(MetricSource.allCases.filter { $0 != .battery || hasBattery }) { option in
                Button(name(option)) { store.updateAlertRule(kind) { $0.target = option == .peak ? nil : option.rawValue } }
            }
        }
    }

    private var volumeMenu: some View {
        let volumes = coordinator.latestDisk?.value.volumes ?? []
        let target = rule.target ?? "/"
        let current = volumes.first { $0.mountPoint == target }
        return word(current?.name ?? (target == "/" ? "the startup disk" : "\(target) (not connected)"), label: "Disk") {
            ForEach(volumes, id: \.mountPoint) { volume in
                Button(volume.name) {
                    store.updateAlertRule(kind) { $0.target = volume.mountPoint == "/" ? nil : volume.mountPoint }
                }
            }
        }
    }

    private func setThreshold(_ value: Double) {
        store.updateAlertRule(kind) { $0.threshold = value }
    }

    // MARK: - What it means on this Mac

    @ViewBuilder
    private var evidence: some View {
        let now = Date()
        // Critical pressure has no level to drag.
        let onThreshold: ((Double) -> Void)? = isCriticalOnly ? nil : { setThreshold($0) }
        let readings = AlertReplay.readings(for: rule, criticalPressureOnly: isCriticalOnly, store: coordinator.store, now: now)
        VStack(alignment: .leading, spacing: Instrument.Space.s) {
            if let readings, readings.count >= 3 {
                AlertGraph(
                    readings: readings,
                    now: now,
                    rule: rule,
                    category: category,
                    thresholdText: text(rule.threshold),
                    onThreshold: onThreshold
                )
                Text(Self.summary(count: AlertReplay.count(rule: rule, readings: readings), since: readings[0].timestamp))
            } else if readings != nil {
                Text("Once iStats has run for a few minutes, this shows how often the alert would have appeared.")
            } else if let current {
                Text(current)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func summary(count: Int, since start: TimeInterval) -> String {
        let time = Date(timeIntervalSince1970: start).formatted(date: .omitted, time: .shortened)
        switch count {
        case 0: return "It would not have alerted you since \(time)."
        case 1: return "It would have alerted you once since \(time)."
        default: return "It would have alerted you about \(count) times since \(time)."
        }
    }

    /// The reading right now, for rules without a recorded history.
    private var current: String? {
        switch kind {
        case .disk:
            let volumes = coordinator.latestDisk?.value.volumes ?? []
            guard let volume = volumes.first(where: { $0.mountPoint == rule.target ?? "/" }), volume.total > 0 else { return nil }
            return "It is \(LaneReadout.percent(Double(volume.used) / Double(volume.total) * 100)) full now."
        case .temperature:
            guard let source = rule.target.flatMap(MetricSource.init(rawValue:)), let sample = coordinator.latestThermal?.value,
                  let celsius = ThermalSensorClassifier.peakCelsius(in: sample, for: source) else { return "This Mac has no reading for that sensor." }
            return "It is \(text(celsius)) now."
        case .batteryFull:
            return coordinator.latestPower?.value.charge.map { "It is at \(LaneReadout.percent($0)) now." }
        default:
            return nil
        }
    }
}

/// Recorded readings with the rule's level drawn across. Drag up or down to move the level.
private struct AlertGraph: View {
    let readings: [BucketPoint]
    let now: Date
    let rule: AlertRule
    let category: MetricCategory
    let thresholdText: String
    let onThreshold: ((Double) -> Void)?

    private static let height: CGFloat = 72
    private static let barCount = 120

    private var scale: LaneScale { category == .thermal ? .celsius : .percent }

    var body: some View {
        Canvas { context, size in draw(in: &context, size: size) }
            .frame(height: Self.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                onThreshold?(value(atY: drag.location.y))
            }, including: onThreshold == nil ? .subviews : .all)
            .help(onThreshold == nil ? "" : "Drag to change the level")
            .accessibilityElement()
            .accessibilityLabel("Alert level")
            .accessibilityValue(thresholdText)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onThreshold?(rule.threshold + 1)
                case .decrement: onThreshold?(rule.threshold - 1)
                @unknown default: break
                }
            }
    }

    private func value(atY y: CGFloat) -> Double {
        let fraction = Double(1 - min(max(0, y), Self.height) / Self.height)
        let raw = scale == .celsius ? 30 + fraction * 80 : fraction * 100
        let range = rule.kind.thresholdRange
        return min(range.upperBound, max(range.lowerBound, raw.rounded()))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tint = CategoryPalette.color(for: category)
        let start = readings[0].timestamp
        // An hour at least, so the first minutes do not fill the whole width.
        let end = now.timeIntervalSince1970
        let span = max(3_600, end - start)
        let bars = Int(min(Double(Self.barCount), span / MinuteSeries.bucketSeconds))
        var values = [Double?](repeating: nil, count: bars)
        for point in readings {
            let index = min(bars - 1, max(0, Int((1 - (end - point.timestamp) / span) * Double(bars))))
            // The most alarming minute decides, so the picture agrees with the count.
            values[index] = values[index].map { rule.comparison == .above ? max($0, point.mean) : min($0, point.mean) } ?? point.mean
        }
        let pitch = size.width / CGFloat(bars)
        for (index, value) in values.enumerated() {
            guard let value else { continue }
            let height = max(1.5, size.height * scale.fraction(value))
            let rect = CGRect(x: CGFloat(index) * pitch, y: size.height - height, width: pitch * 0.72, height: height)
            let color = rule.isTriggered(by: value) ? TraceColor.problem(.warning, for: category) : tint.opacity(0.55)
            context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
        }
        guard onThreshold != nil else { return }
        let y = size.height * (1 - scale.fraction(rule.threshold))
        context.fill(Path(CGRect(x: 0, y: max(0, y - 0.5), width: size.width, height: 1)), with: .color(.primary))
        let label = context.resolve(Text(thresholdText).font(Instrument.Typography.captionStrong).foregroundColor(.primary))
        let labelSize = label.measure(in: size)
        // Above the line, unless there is no room there.
        let labelY = y > labelSize.height + 3 ? y - labelSize.height - 2 : y + 2
        context.draw(label, in: CGRect(origin: CGPoint(x: 0, y: labelY), size: labelSize))
    }
}
