import Combine
import SwiftUI
import iStatsCore

// MARK: - What already happened

/// Everything needed to try a limit, taken at one moment, so that the work can be done beside the drawing.
struct AlertQuestion: Sendable {
    let rule: AlertRule
    let criticalMemoryOnly: Bool
    let store: MetricsStore
    let date: Date
    var volumes: [VolumeCapacity] = []
    var power: PowerSample?
    var unpluggedAt: Date?
    var byteStandard = Units.ByteUnitStandard.si

    /// More disks than this would make the card a list.
    static let shownDisks = 4

    func answer() -> AlertAnswer {
        switch rule.kind {
        case .cpu, .memory, .temperature: return hour()
        case .disk: return disk()
        case .batteryLow: return battery()
        case .batteryFull: return AlertAnswer()
        }
    }

    private func hour() -> AlertAnswer {
        let replay = AlertReplay.lastHour(rule: rule, store: store, criticalMemoryOnly: criticalMemoryOnly, at: date)
        let line = AlertReplay.line(for: rule, store: store, at: date) ?? [], end = date.timeIntervalSince1970
        // The line shows the memory in use, and pressure counts too.
        let isByPressure = rule.kind == .memory && !criticalMemoryOnly && !line.contains { rule.isTriggered(by: $0.value) }
        return AlertAnswer(
            chart: .init(
                category: rule.kind.category, points: line, start: end - AlertReplay.seconds, end: end,
                maximum: rule.kind == .temperature ? rule.kind.thresholdRange.upperBound : 100),
            sentence: PanelSentences.replay(replay, isByPressure: isByPressure))
    }

    private func disk() -> AlertAnswer {
        let watched = AlertMessageBuilder.volume(in: DiskSample(volumes: volumes), target: rule.target)
        let seen = volumes.filter { $0.total > 0 && (!$0.isHidden || $0.mountPoint == watched?.mountPoint) }
        // The watched one is always among them, in its usual place.
        let others = seen.filter { $0.mountPoint != watched?.mountPoint }.prefix(Self.shownDisks - 1).map(\.mountPoint)
        return AlertAnswer(
            bars: seen.filter { $0.mountPoint == watched?.mountPoint || others.contains($0.mountPoint) }.map {
                .init(
                    id: $0.mountPoint, name: $0.name, percent: Double($0.used) / Double($0.total) * 100,
                    isWatched: $0.mountPoint == watched?.mountPoint)
            },
            sentence: PanelSentences.diskAgainst(limit: rule.threshold, volume: watched, standard: byteStandard))
    }

    private func battery() -> AlertAnswer {
        let charge = power?.hasBattery == true ? power?.charge : nil, window = ChargeWindow(now: date), now = date.timeIntervalSince1970
        let charges = store.bucketedScalarHistory(
            for: .powerChargePercent, duration: (ChargeWindow.hours + 1) * 3600, bucketWidth: 60, referenceDate: date)
            .map { ChartPoint(timestamp: $0.timestamp, value: $0.mean) }
        let draws = store.timedScalarHistory(for: .powerWatts, duration: BatteryForecast.averagingSeconds, referenceDate: date)
        let isPlugged = power?.state.map { $0 != .discharging && $0 != .unknown } ?? false
        let forecast = power.flatMap { power in
            isPlugged ? BatteryForecast.ifUnplugged(sample: power, draws: draws, at: date)
                : BatteryForecast(sample: power, draws: draws, unplugged: unpluggedAt?.addingTimeInterval(-0.5), at: date)
        }
        return AlertAnswer(
            chart: .init(
                category: .power, points: charges.filter { $0.timestamp < now } + (charge.map { [ChartPoint(timestamp: now, value: $0)] } ?? []),
                ahead: forecast?.line ?? [], start: window.start.timeIntervalSince1970, end: window.end.timeIntervalSince1970,
                longestGap: BatteryReading.longestGap, fill: 0.25, lineWidth: 2),
            sentence: PanelSentences.batteryAgainst(limit: rule.threshold, charge: charge, isPlugged: isPlugged, forecast: forecast) {
                $0.formatted(date: .omitted, time: .shortened)
            })
    }
}

/// What a card shows between its sentence and its last line.
struct AlertAnswer: Equatable, Sendable {
    var chart: AlertReplayChart.Shown?
    var bars: [AlertDiskBars.Bar] = []
    var sentence = ""
}

/// Follows the readings and the rule of one alert. A changed limit is tried at once, new readings every ten seconds: they
/// move an hour by less than a point. Only the reading of now follows each of them.
@MainActor
final class AlertFeed: ObservableObject {
    static let pause: TimeInterval = 10

    struct Now: Equatable {
        var text = ""
        var isGoingOn = false
    }

    @Published private(set) var now = Now()
    @Published private(set) var answer: AlertAnswer?
    @Published private(set) var volumes: [VolumeCapacity] = []
    /// The limit while it is being moved. It is stored at the end: the alert must not fire at a value on the way.
    @Published private(set) var draft: Double?
    /// Tests watch how often it was asked.
    private(set) var askCount = 0

    let kind: AlertKind
    private let store: PreferencesStore
    private let coordinator: MetricsCoordinator
    private let watch: PanelWatch
    private var sight: AnyCancellable?
    private var asked: Asked?
    private var askedAt = Date.distantPast
    private var isAsking = false
    private var isWaiting = false

    private struct Asked: Equatable {
        let rule: AlertRule
        let criticalMemoryOnly: Bool
        let bytes: Units.ByteUnitStandard
    }

    init(kind: AlertKind, store: PreferencesStore, coordinator: MetricsCoordinator, sight: PreviewSight) {
        self.kind = kind
        self.store = store
        self.coordinator = coordinator
        watch = PanelWatch([
            coordinator.changes(of: kind.category), store.changes, coordinator.$alertLog.dropFirst().map { _ in }.eraseToAnyPublisher(),
            coordinator.$categoryAvailability.dropFirst().map { _ in }.eraseToAnyPublisher(),
        ])
        watch.update = { [weak self] in self?.update() }
        self.sight = sight.isSeen.sink { [weak self] in self?.watch.setSeen($0) }
        update()
    }

    /// The rule as the card shows it, with the limit that is being moved.
    var rule: AlertRule {
        var rule = store.alertRule(for: kind)
        if let draft { rule.threshold = draft }
        return rule.clamped()
    }

    func move(to limit: Double) {
        guard limit != draft else { return }
        draft = limit
        update()
    }

    /// Stores the limit once, and only if it is another one.
    func letGo() {
        guard let limit = draft else { return }
        if limit != store.alertRule(for: kind).threshold { store.updateAlertRule(kind) { $0.threshold = limit } }
        draft = nil
    }

    // MARK: Now

    private func update() {
        let next = Now(text: reading.map { "\($0) right now" } ?? problem, isGoingOn: coordinator.alertLog.isActive(kind))
        if next != now { now = next }
        if kind == .disk {
            let next = coordinator.latestDisk?.value.volumes ?? []
            // Sizes change with every reading, and the menu shows only names.
            if next.map({ $0.name + $0.mountPoint }) != volumes.map({ $0.name + $0.mountPoint }) { volumes = next }
        }
        let key = Asked(rule: rule, criticalMemoryOnly: store.memoryAlertCriticalPressureOnly, bytes: store.byteUnitStandard)
        guard key != asked || Date().timeIntervalSince(askedAt) >= Self.pause else { return }
        asked = key
        ask()
    }

    private var problem: String {
        if !store.isCategoryEnabled(kind.category) { return "Not watched" }
        return coordinator.categoryAvailability[kind.category]?.unavailableReason.map { "No readings: \($0)" } ?? "No reading yet"
    }

    private var reading: String? {
        guard store.isCategoryEnabled(kind.category), coordinator.categoryAvailability[kind.category]?.isAvailable ?? true else { return nil }
        func percent(_ value: Double) -> String? { value.isFinite ? "\(Int(value.rounded()))%" : nil }
        switch kind {
        case .cpu: return coordinator.latestCPU.flatMap { percent($0.value.totalUsage) }
        case .memory:
            return coordinator.latestMemory.flatMap { $0.value.total > 0 ? percent(Double($0.value.used) / Double($0.value.total) * 100) : nil }
        case .temperature:
            let source = rule.target.flatMap(MetricSource.init(rawValue:)) ?? .peak
            return coordinator.latestThermal.flatMap { ThermalSensorClassifier.peakCelsius(in: $0.value, for: source) }
                .map { AlertWords.degrees($0, store.temperatureUnit) }
        case .disk:
            let volume = coordinator.latestDisk.flatMap { AlertMessageBuilder.volume(in: $0.value, target: rule.target) }
            return volume.flatMap { $0.total > 0 ? percent(Double($0.used) / Double($0.total) * 100) : nil }.map { "\($0) used" }
        case .batteryLow, .batteryFull:
            return coordinator.latestPower.flatMap { $0.value.hasBattery ? $0.value.charge : nil }.flatMap(percent)
        }
    }

    // MARK: The last hour

    /// One question at a time. While one is being answered only the latest of the others is kept.
    private func ask() {
        guard kind != .batteryFull else { return }
        guard !isAsking else {
            isWaiting = true
            return
        }
        isAsking = true
        askCount += 1
        askedAt = Date()
        let question = AlertQuestion(
            rule: rule, criticalMemoryOnly: store.memoryAlertCriticalPressureOnly, store: coordinator.store, date: askedAt,
            volumes: kind == .disk ? coordinator.latestDisk?.value.volumes ?? [] : [], power: kind == .batteryLow ? coordinator.latestPower?.value : nil,
            unpluggedAt: coordinator.chargerSessions.current == nil ? coordinator.chargerSessions.last?.unpluggedAt : nil,
            byteStandard: store.byteUnitStandard)
        Task { [weak self] in
            let answer = await Task.detached(priority: .userInitiated) { question.answer() }.value
            guard let self else { return }
            if answer != self.answer { self.answer = answer }
            self.isAsking = false
            if self.isWaiting {
                self.isWaiting = false
                self.ask()
            }
        }
    }
}

// MARK: - Words

@MainActor
enum AlertWords {
    /// "90°", as in every sentence. The unit is on the page The basics.
    static func degrees(_ celsius: Double, _ unit: Units.TemperatureUnit) -> String {
        "\(Int((unit == .fahrenheit ? Units.celsiusToFahrenheit(celsius) : celsius).rounded()))°"
    }

    static func limit(_ rule: AlertRule, _ unit: Units.TemperatureUnit) -> String {
        rule.kind == .temperature ? degrees(rule.threshold, unit) : "\(Int(rule.threshold.rounded()))%"
    }

    /// The usual waits and the stored one, so that a value set elsewhere is never replaced silently.
    static func waits(with stored: TimeInterval) -> [PillMenu<TimeInterval>.Option] {
        let usual = AlertRuleEditorRow.sustainOptions
        guard !usual.contains(where: { $0.seconds == stored }) else { return usual.map { .init($0.seconds, $0.label.lowercasedFirst) } }
        return (usual + [(length(stored), stored)]).sorted { $0.seconds < $1.seconds }.map { .init($0.seconds, $0.label.lowercasedFirst) }
    }

    /// The same below a sentence that has no wait: "Tell me at once", "Tell me after 30 seconds".
    static func delays(with stored: TimeInterval) -> [PillMenu<TimeInterval>.Option] {
        waits(with: stored).map { .init($0.value, $0.value == 0 ? "at once" : "after \($0.title)") }
    }

    static func repeats(with stored: TimeInterval) -> [PillMenu<TimeInterval>.Option] {
        AlertCooldownChoices.including(stored).map { .init($0.seconds, $0.seconds == stored ? length(stored) : $0.label) }
    }

    static func length(_ seconds: TimeInterval) -> String {
        let (number, unit) = seconds >= 3600 && seconds.truncatingRemainder(dividingBy: 3600) == 0 ? (seconds / 3600, "hour")
            : seconds >= 60 && seconds.truncatingRemainder(dividingBy: 60) == 0 ? (seconds / 60, "minute") : (seconds, "second")
        return "\(Int(number.rounded())) \(unit)\(number.rounded() == 1 ? "" : "s")"
    }

    /// The whole sentence, which is the name of its switch.
    static func sentence(_ rule: AlertRule, unit: Units.TemperatureUnit, criticalMemoryOnly: Bool, disk: String) -> String {
        let limit = limit(rule, unit), wait = rule.sustainSeconds > 0 ? " for \(length(rule.sustainSeconds))" : ""
        switch rule.kind {
        case .cpu: return "Tell me if CPU stays above \(limit)\(wait)"
        case .memory: return criticalMemoryOnly ? "Tell me if macOS calls memory critical\(wait)" : "Tell me if memory stays above \(limit)\(wait)"
        case .temperature:
            return "Tell me if the \((rule.target.flatMap(MetricSource.init(rawValue:)) ?? .peak).sentenceName) stays above \(limit)\(wait)"
        case .disk: return "Tell me if \(disk) is more than \(limit) full"
        case .batteryLow: return "Tell me if the battery drops to \(limit)"
        case .batteryFull: return "Tell me when the battery is full"
        }
    }
}

private extension String {
    /// "Any length" within a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

// MARK: - The card

/// One alert as a sentence, tried against what already happened. The Alerts page and the page of its category show the same.
struct AlertSentence: View {
    let kind: AlertKind
    @ObservedObject var store: PreferencesStore
    let hasBattery: Bool
    let banners: AlertBanners
    let options: [SettingsSearchIndex.Option]
    @StateObject private var feed: AlertFeed

    init(
        kind: AlertKind, store: PreferencesStore, coordinator: MetricsCoordinator, sight: PreviewSight, hasBattery: Bool, banners: AlertBanners,
        options: [SettingsSearchIndex.Option]
    ) {
        self.kind = kind
        self.store = store
        self.hasBattery = hasBattery
        self.banners = banners
        self.options = options
        _feed = StateObject(wrappedValue: AlertFeed(kind: kind, store: store, coordinator: coordinator, sight: sight))
    }

    private var rule: AlertRule { feed.rule }
    private var name: String { kind.title }
    private var isCriticalOnly: Bool { kind == .memory && store.memoryAlertCriticalPressureOnly }
    private var isWatched: Bool { store.isCategoryEnabled(kind.category) }
    /// A full battery has no limit. Its other options matter only once it is on.
    private var isShort: Bool { kind == .batteryFull && !rule.enabled }

    private func value<Value>(_ key: WritableKeyPath<AlertRule, Value> & Sendable) -> Binding<Value> {
        Binding(get: { rule[keyPath: key] }, set: { new in store.updateAlertRule(kind) { $0[keyPath: key] = new } })
    }

    var body: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 18) {
                    SentenceFlow { words }.frame(maxWidth: .infinity, alignment: .leading)
                    PillToggle(
                        AlertWords.sentence(
                            rule, unit: store.temperatureUnit, criticalMemoryOnly: isCriticalOnly,
                            disk: disks.first { $0.value == rule.target }?.title ?? "the disk"),
                        isOn: Binding(get: { rule.enabled }, set: { isOn in
                            store.updateAlertRule(kind) { $0.enabled = isOn }
                            if isOn { banners.askIfNeeded() }
                        }))
                        .accessibilitySortPriority(1)
                }
                if kind != .batteryFull {
                    picture
                    HStack(spacing: 16) {
                        if !isCriticalOnly { slider.padding(.bottom, 4) }
                        Text(feed.answer?.sentence ?? " ").cutaway(Cutaway.Typography.bodyStrong).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 28)
                }
                if !isShort { lastLine }
                if !isWatched { notWatched }
            }
            .foregroundStyle(settingsColors.text)
            .padding(EdgeInsets(top: 12, leading: 0, bottom: isShort && isWatched ? 12 : 14, trailing: 0))
            .background { OptionLight(options: options) }
            .padding(.top, 1)
            .accessibilityElement(children: .contain)
        }
        .settingsTint(kind.category)
    }

    // MARK: The sentence

    @ViewBuilder
    private var words: some View {
        switch kind {
        case .cpu:
            SentenceText("Tell me if CPU stays above", isSpoken: false)
            limit
            wait
        case .memory:
            if isCriticalOnly {
                SentenceText("Tell me if macOS calls memory critical", isSpoken: false)
            } else {
                SentenceText("Tell me if memory stays above", isSpoken: false)
                limit
            }
            wait
        case .temperature:
            SentenceText("Tell me if the", isSpoken: false)
            PillMenu("\(name) sensor", selection: value(\.target), options: sensors)
            SentenceText("stays above", isSpoken: false)
            limit
            wait
        case .disk:
            SentenceText("Tell me if", isSpoken: false)
            PillMenu("\(name) disk", selection: value(\.target), options: disks)
            SentenceText("is more than", isSpoken: false)
            limit
            SentenceText("full", isSpoken: false)
        case .batteryLow:
            SentenceText("Tell me if the battery drops to", isSpoken: false)
            limit
        case .batteryFull:
            SentenceText("Tell me when the battery is full.", isSpoken: false)
        }
    }

    private var limit: some View {
        Text(AlertWords.limit(rule, store.temperatureUnit)).cutaway(Cutaway.Typography.limit).foregroundStyle(SettingsTint(category: kind.category).text)
            .padding(.horizontal, 2)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var wait: some View {
        SentenceText("for", isSpoken: false)
        PillMenu("\(name) must last", selection: value(\.sustainSeconds), options: AlertWords.waits(with: rule.sustainSeconds))
    }

    private var sensors: [PillMenu<String?>.Option] {
        // "Hottest" is stored as nothing. A stored name for it stays as it is.
        let hottest = rule.target == MetricSource.peak.rawValue ? rule.target : nil
        return MetricSource.allCases.filter { $0 != .battery || hasBattery || rule.target == $0.rawValue }.map {
            .init($0 == .peak ? hottest : $0.rawValue, $0.sentenceName)
        }
    }

    private var disks: [PillMenu<String?>.Option] {
        let startup = rule.target == "/" ? "/" : nil, target = rule.target
        let others = feed.volumes.filter { $0.mountPoint != "/" && (!$0.isHidden || $0.mountPoint == target) }
        var options: [PillMenu<String?>.Option] = [.init(startup, "the startup disk")]
        for volume in others {
            let isTwice = others.filter { $0.name == volume.name }.count > 1
            options.append(.init(volume.mountPoint, isTwice ? "\(volume.name) (\(volume.mountPoint))" : volume.name))
        }
        if let target, target != "/", !others.contains(where: { $0.mountPoint == target }) {
            options.append(.init(target, "\((target as NSString).lastPathComponent) (not connected)"))
        }
        return options
    }

    // MARK: What happened

    @ViewBuilder
    private var picture: some View {
        if kind == .disk {
            if let bars = feed.answer?.bars, !bars.isEmpty { AlertDiskBars(bars: bars, limit: rule.threshold) }
        } else {
            let shown = feed.answer?.chart ?? .init(category: kind.category)
            AlertReplayChart(shown: shown, limit: isCriticalOnly ? nil : rule.threshold, spoken: spoken(shown))
        }
    }

    private func spoken(_ shown: AlertReplayChart.Shown) -> String {
        let title = kind == .batteryLow ? "Charge" : kind.category.displayName(hasBattery: hasBattery)
        guard let low = shown.points.map(\.value).min(), let high = shown.points.map(\.value).max() else { return "\(title), nothing recorded yet" }
        func text(_ value: Double) -> String { kind == .temperature ? AlertWords.degrees(value, store.temperatureUnit) : "\(Int(value.rounded()))%" }
        return "\(title) \(kind == .batteryLow ? "today" : "over the last hour"), from \(text(low)) to \(text(high))"
    }

    private var slider: some View {
        let unit = store.temperatureUnit, isHeat = kind == .temperature
        return LimitSlider(
            label: "\(name) limit", value: isHeat ? TemperatureThresholdScale.displayValue(celsius: rule.threshold, unit: unit) : rule.threshold,
            range: isHeat ? TemperatureThresholdScale.range(unit: unit) : kind.thresholdRange, format: { "\(Int($0.rounded()))\(isHeat ? "°" : "%")" },
            onMove: { feed.move(to: isHeat ? TemperatureThresholdScale.celsius(fromDisplay: $0, unit: unit) : $0) }, onEnd: { feed.letGo() })
    }

    // MARK: The last line

    /// In one line where there is room, else in two.
    private var lastLine: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                now.lineLimit(1).fixedSize()
                Spacer(minLength: 16)
                quietOptions
            }
            VStack(alignment: .leading, spacing: 6) {
                now
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    quietOptions
                }
            }
        }
        .font(Cutaway.Typography.body.font)
        .foregroundStyle(settingsColors.secondTextOnCard)
        .frame(minHeight: Cutaway.SettingsSize.quietPill)
    }

    private var now: some View {
        HStack(spacing: 6) {
            Text(feed.now.text).monospacedDigit()
            if feed.now.isGoingOn { GoingOn(isGood: kind.severity.isQuiet) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var quietOptions: some View {
        if kind == .memory {
            Toggle("Only if macOS says critical", isOn: $store.memoryAlertCriticalPressureOnly)
                .toggleStyle(.checkbox).tint(Cutaway.colors(for: .category(.memory)).accent).fixedSize().padding(.trailing, 12)
                .help("Otherwise iStats also tells you when macOS calls memory tight, whatever the share in use.")
        }
        // Disk and battery change slowly, so their sentences have no wait.
        let hasDelay = [.disk, .batteryLow, .batteryFull].contains(kind)
        if hasDelay {
            Text("Tell me").fixedSize().accessibilityHidden(true)
            PillMenu("\(name) must last", selection: value(\.sustainSeconds), options: AlertWords.delays(with: rule.sustainSeconds), look: .quiet)
        }
        Text(hasDelay ? "and again after" : "Tell me again after").fixedSize().accessibilityHidden(true)
        PillMenu("\(name), tell me again after", selection: value(\.cooldownSeconds), options: AlertWords.repeats(with: rule.cooldownSeconds), look: .quiet)
    }

    private var notWatched: some View {
        let category = kind.category.displayName(hasBattery: hasBattery)
        return HStack(spacing: 7) {
            PartIcon.info.view(.info)
            Text("\(category) is not watched, so this alert stays quiet.").cutaway(Cutaway.Typography.bodyMedium)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            SettingsButton("Watch \(category)") { store.setCategory(kind.category, isEnabled: true) }
        }
    }
}

/// "Still going on", in the colour of an alert.
struct GoingOn: View {
    /// A full battery is good news.
    var isGood = false

    var body: some View {
        Text("Still going on").cutaway(Cutaway.Typography.bodyStrong).fixedSize()
            .foregroundStyle(isGood ? settingsColors.secondTextOnCard
                : Cutaway.color(light: CutawayPalette.goingOnText(dark: false), dark: CutawayPalette.goingOnText(dark: true)))
    }
}

// MARK: - The limit

/// Moves a limit in whole steps. It says where it is while it is moved, and when it is let go. The arrow keys and VoiceOver
/// change it too, and VoiceOver sees one adjustable value.
struct LimitSlider: View {
    let label: String
    let value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String
    let onMove: (Double) -> Void
    let onEnd: () -> Void

    /// VoiceOver would need fifty steps of one.
    static let spokenStep = 5.0

    @Environment(\.settingsTint) private var tint
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var isFocused: Bool
    @GestureState private var isHeld = false

    private static var travel: CGFloat { Cutaway.SettingsSize.limitSlider - Cutaway.SettingsSize.sliderKnob }

    /// The middle of the knob, from the left.
    static func place(of value: Double, in range: ClosedRange<Double>) -> CGFloat {
        let share = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return Cutaway.SettingsSize.sliderKnob / 2 + min(1, max(0, share)) * travel
    }

    static func value(at x: CGFloat, in range: ClosedRange<Double>) -> Double {
        let share = min(1, max(0, (x - Cutaway.SettingsSize.sliderKnob / 2) / travel))
        return (range.lowerBound + share * (range.upperBound - range.lowerBound)).rounded()
    }

    private func change(up: Bool, step: Double) {
        onMove(PillStepper.next(after: value, up: up, in: range, step: step))
        onEnd()
    }

    var body: some View {
        let color = tint.category.map { Cutaway.colors(for: .category($0)).accent } ?? tint.text
        let x = Self.place(of: value, in: range), knob = Cutaway.SettingsSize.sliderKnob
        ZStack(alignment: .leading) {
            Capsule().fill(Cutaway.color(light: CutawayPalette.sliderTrack(dark: false), dark: CutawayPalette.sliderTrack(dark: true)))
                .overlay(alignment: .leading) { color.frame(width: x) }
                .clipShape(Capsule())
                .overlay {
                    Capsule().strokeBorder(contrast == .increased ? settingsColors.text
                        : Cutaway.color(light: CutawayPalette.sliderEdge(dark: false), dark: CutawayPalette.sliderEdge(dark: true)), lineWidth: 1)
                        .mask(alignment: .trailing) { Rectangle().frame(width: max(0, Cutaway.SettingsSize.limitSlider - x)) }
                }
                .frame(height: Cutaway.SettingsSize.sliderTrack)
            Circle().fill(color).frame(width: knob, height: knob).offset(x: x - knob / 2)
                .overlay(alignment: .leading) {
                    if isFocused { Circle().inset(by: -3).stroke(tint.text, lineWidth: 2).frame(width: knob, height: knob).offset(x: x - knob / 2) }
                }
        }
        .frame(width: Cutaway.SettingsSize.limitSlider, height: 24)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged {
                isFocused = true
                onMove(Self.value(at: $0.location.x, in: range))
            }
            .onEnded { _ in onEnd() })
        // Also when the gesture is taken away, such as by a window that comes to the front.
        .onChange(of: isHeld) { if !$0 { onEnd() } }
        .focusable()
        .focused($isFocused)
        .modifier(WithoutFocusEffect())
        .onMoveCommand { direction in
            switch direction {
            case .up, .right: change(up: true, step: 1)
            case .down, .left: change(up: false, step: 1)
            @unknown default: break
            }
        }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { onMove($0.rounded()); onEnd() }), in: range) { Text(label) }
                .accessibilityValue(format(value))
                .accessibilityAdjustableAction { change(up: $0 == .increment, step: Self.spokenStep) }
        }
    }
}
