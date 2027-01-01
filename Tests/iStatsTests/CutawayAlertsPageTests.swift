import AppKit
import Combine
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// The Alerts page and the alert sentences of the category pages (task 10.20). Preferences go to a suite of their own, and a
/// stand-in takes the place of the notifications: macOS is never asked and no banner is sent.
@MainActor
final class CutawayAlertsPageTests: XCTestCase {
    private var suite = ""
    private var store: PreferencesStore!
    private var coordinator: MetricsCoordinator!

    override func setUp() {
        super.setUp()
        suite = "test.istats.cutaway.alerts.\(UUID().uuidString)"
        store = PreferencesStore(userDefaults: UserDefaults(suiteName: suite)!)
        coordinator = MetricsCoordinator(preferencesStore: store)
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// Writes down what the pages ask of macOS.
    @MainActor
    final class StandIn {
        var asked = [String]()
        let banners: AlertBanners

        init(_ permission: AlertBanners.Permission = .allowed) {
            banners = AlertBanners(permission)
            banners.ask = { [weak self] in self?.asked.append("ask") }
            banners.askIfNeeded = { [weak self] in self?.asked.append("ask if needed") }
            banners.sendTest = { [weak self] in self?.asked.append("test") }
            banners.showPanel = { [weak self] in self?.asked.append("panel \($0.rawValue)") }
        }
    }

    private func window(
        _ standIn: StandIn, _ section: SettingsSection = .notifications, asked: CutawaySettingsTests.Asked? = nil, size: CGSize = CGSize(width: 1_000, height: 1_900)
    ) -> NSWindow {
        let navigation = SettingsNavigationModel(store: store)
        navigation.select(section)
        let view = CutawaySettings(
            store: store, coordinator: coordinator, navigation: navigation, actions: (asked ?? .init()).actions, banners: standIn.banners,
            version: CutawaySettingsTests.version)
        return SettingsWindowProbe.window(view.modifier(WithoutActivation()), size: size)
    }

    private func elements(_ window: NSWindow) throws -> [SettingsWindowProbe.Element] {
        try SettingsWindowProbe.elements(in: window, atLeast: 30)
    }

    private func element(_ window: NSWindow, _ name: String, _ role: NSAccessibility.Role? = nil) throws -> SettingsWindowProbe.Element {
        let all = try elements(window)
        return try XCTUnwrap(all.first { $0.name.hasPrefix(name) && (role == nil || $0.role == role) }, "\(name) in \(all)")
    }

    private func text(_ window: NSWindow) throws -> String { try elements(window).map { "\($0.name)|\($0.value)" }.joined(separator: "\n") }

    /// Every 5 seconds until now. CPU is past 90% for 100 seconds, half an hour ago.
    static func addHour(to coordinator: MetricsCoordinator, minutes: Double = 60, until end: Date = Date()) {
        let gigabyte = 1_073_741_824.0
        var readings = [MetricReading]()
        for second in stride(from: -minutes * 60, through: 0, by: 5) {
            let date = end.addingTimeInterval(second), wave = sin(second / 210) * 9 + sin(second / 47) * 5
            let load = (-1_800 ..< -1_700).contains(second) ? 96 : (-700 ..< -660).contains(second) ? 78 : 32 + wave
            readings.append(.cpu(Sample(value: CPUSample(
                totalUsage: load, perCore: [load, load], user: load * 0.7, system: load * 0.3, idle: 100 - load), timestamp: date)))
            let used = 0.63 + sin(second / 500) * 0.05
            readings.append(.memory(Sample(value: MemorySample(
                total: UInt64(36 * gigabyte), used: UInt64(36 * gigabyte * used), free: UInt64(36 * gigabyte * (1 - used)), wired: 0, compressed: 0, cached: 0,
                swapUsed: 0, pressure: .normal), timestamp: date)))
            let heat = 58 + wave * 0.6 + ((-1_800 ..< -1_640).contains(second) ? 36 : 0)
            readings.append(.thermal(Sample(value: ThermalSample(sensors: [SensorReading(name: "CPU Package", celsius: heat)], pressure: .nominal), timestamp: date)))
        }
        coordinator.handleReadings(readings)
    }

    /// The disks and the battery of the board.
    static func addDisksAndBattery(to coordinator: MetricsCoordinator, hasBattery: Bool = true) {
        let now = Date()
        var readings: [MetricReading] = [.disk(Sample(value: DiskSample(volumes: [
            VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 994_000_000_000, used: 616_000_000_000, free: 378_000_000_000),
            VolumeCapacity(name: "Samsung T7", mountPoint: "/Volumes/Samsung T7", total: 1_000_000_000_000, used: 930_000_000_000, free: 70_000_000_000),
        ])))]
        guard hasBattery else {
            coordinator.handleReadings(readings + [.power(Sample(value: PowerSample(hasBattery: false, charge: nil)))])
            return
        }
        for minute in stride(from: -600.0, through: 0, by: 1) {
            readings.append(.power(Sample(value: PowerSample(
                hasBattery: true, charge: 78 - minute * 0.03, state: .discharging, timeRemaining: 6 * 3_600, designCapacity: 6_250, currentMaxCapacity: 6_000,
                powerDrawWatts: 9, voltageVolts: 12), timestamp: now.addingTimeInterval(minute * 60))))
        }
        coordinator.handleReadings(readings)
    }

    static func addLately(to coordinator: MetricsCoordinator) {
        let now = Date()
        coordinator.activateAlert(.cpu, since: now.addingTimeInterval(-7_200), isNewAlert: true, condition: "CPU above 90%", detail: "CPU usage is 96%.")
        coordinator.endAlert(.cpu, at: now.addingTimeInterval(-6_900))
        coordinator.activateAlert(.disk, since: now.addingTimeInterval(-1_500), isNewAlert: true, condition: "Samsung T7 above 90% full", detail: "Samsung T7 is 93% full.")
    }

    private func waitForAnswer(_ feed: AlertFeed, _ isDone: () -> Bool) {
        for _ in 0..<60 where !isDone() { SettingsWindowProbe.pause(0.05) }
    }

    // MARK: - Rules

    func testOpeningThePagesChangesNothing() throws {
        // Values that no menu offers, a sensor stored by name and a drive that is not connected.
        let odd: [(AlertKind, Double, TimeInterval, TimeInterval, String?)] = [
            (.cpu, 87, 45, 1_234, nil), (.memory, 71, 7, 300, nil), (.temperature, 83.4, 15, 900, "peak"), (.disk, 91, 90, 60, "/Volumes/Gone"),
            (.batteryLow, 13, 30, 3_600, nil), (.batteryFull, 100, 5, 7_200, nil),
        ]
        for (kind, limit, wait, pause, target) in odd {
            store.updateAlertRule(kind) {
                $0.threshold = limit
                $0.sustainSeconds = wait
                $0.cooldownSeconds = pause
                $0.target = target
            }
        }
        Self.addDisksAndBattery(to: coordinator)
        SettingsWindowProbe.pause(0.6)
        let rules = store.alertRules, saved = UserDefaults(suiteName: suite)!.persistentDomain(forName: suite)
        var changes = 0
        let watch = store.$alertRules.dropFirst().sink { _ in changes += 1 }
        defer { watch.cancel() }
        let standIn = StandIn(.notAsked)
        for section in [SettingsSection.notifications, .category(.cpu), .category(.memory), .category(.thermal), .category(.disk), .category(.power)] {
            let window = window(standIn, section)
            let words = try text(window)
            if section == .notifications {
                for part in [
                    "CPU stays above 87% for 45 seconds", "memory critical for 7 seconds", "hottest sensor stays above 83° for 15 seconds",
                    "Gone (not connected) is more than 91% full", "battery drops to 13%", "1234 seconds", "different times",
                ] { XCTAssertTrue(words.contains(part), "\(part) in \(words)") }
            }
            SettingsWindowProbe.close(window)
        }
        SettingsWindowProbe.pause(0.6)
        XCTAssertEqual(store.alertRules, rules)
        XCTAssertEqual(changes, 0)
        let after = UserDefaults(suiteName: suite)!.persistentDomain(forName: suite)
        for (key, value) in saved ?? [:] where key.lowercased().contains("alert") || key.lowercased().contains("notif") {
            XCTAssertEqual(after?[key] as? NSObject, value as? NSObject, key)
        }
        XCTAssertEqual(standIn.asked, [], "Looking asks for nothing")
    }

    func testEveryOptionIsThere() throws {
        store.memoryAlertCriticalPressureOnly = false
        store.updateAlertRule(.batteryFull) { $0.enabled = true }
        Self.addDisksAndBattery(to: coordinator)
        let window = window(StandIn())
        defer { SettingsWindowProbe.close(window) }
        let names = try elements(window).map(\.name)
        for kind in AlertKind.allCases {
            XCTAssertTrue(names.contains { $0.hasPrefix("\(kind.title) must last") }, "\(kind) \(names)")
            XCTAssertTrue(names.contains { $0.hasPrefix("\(kind.title), tell me again after") }, "\(kind)")
            if kind != .batteryFull { XCTAssertTrue(names.contains { $0.hasPrefix("\(kind.title) limit") }, "\(kind)") }
        }
        for name in [
            "Show alerts", "Repeat an alert after", "Send a test alert", "Only if macOS says critical", "High Temperature sensor", "Low Disk Space disk",
            "Tell me if CPU", "Tell me if memory", "Tell me if the hottest", "Tell me if the startup disk", "Tell me if the battery", "Tell me when the battery",
        ] { XCTAssertTrue(names.contains { $0.hasPrefix(name) }, "\(name) in \(names)") }
    }

    func testTheMenusOfferEveryChoiceAndKeepTheStoredOne() {
        XCTAssertEqual(AlertWords.waits(with: 30).map(\.value), AlertRuleEditorRow.sustainOptions.map(\.seconds))
        XCTAssertEqual(AlertWords.waits(with: 45).map(\.title), ["any length", "5 seconds", "10 seconds", "15 seconds", "30 seconds", "45 seconds", "1 minute"])
        XCTAssertEqual(AlertWords.repeats(with: 900).map(\.value), AlertCooldownChoices.including(900).map(\.seconds))
        XCTAssertTrue(AlertWords.repeats(with: 1_234).contains { $0.value == 1_234 })
        XCTAssertEqual(AlertWords.length(3_600), "1 hour")
    }

    func testWithoutABatteryThereAreNoBatteryAlerts() throws {
        Self.addDisksAndBattery(to: coordinator, hasBattery: false)
        let window = window(StandIn())
        defer { SettingsWindowProbe.close(window) }
        let words = try text(window)
        XCTAssertTrue(words.contains("Tell me if CPU"))
        XCTAssertFalse(words.contains("battery"), words)
    }

    /// ADR 0018: only what the enabled alerts need is followed.
    func testTurningAnAlertOnWatchesOnlyItsCategory() throws {
        for kind in AlertKind.allCases { store.updateAlertRule(kind) { $0.enabled = false } }
        store.notificationsEnabled = true
        let alerts = AlertCoordinator(preferencesStore: store, metricsCoordinator: coordinator) { _, _, _ in }
        alerts.start()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(alerts.observedCategories, [])
        let standIn = StandIn(), window = window(standIn)
        defer { SettingsWindowProbe.close(window) }
        _ = try element(window, "Tell me if CPU stays above", .checkBox).press()
        SettingsWindowProbe.pause(0.3)
        XCTAssertTrue(store.alertRule(for: .cpu).enabled)
        XCTAssertEqual(alerts.observedCategories, [.cpu])
        XCTAssertEqual(standIn.asked, ["ask if needed"])
        _ = try element(window, "Tell me if CPU stays above", .checkBox).press()
        SettingsWindowProbe.pause(0.3)
        XCTAssertEqual(alerts.observedCategories, [])
        XCTAssertEqual(standIn.asked, ["ask if needed"], "Turning it off asks for nothing")
    }

    func testAPillStoresOnlyItsValue() throws {
        let before = store.alertRules, window = window(StandIn())
        defer { SettingsWindowProbe.close(window) }
        let pill = try element(window, "High CPU Usage must last")
        // VoiceOver opens a menu with one of two actions. Which of them works depends on the macOS.
        var pressed = false
        let menu = try SettingsWindowProbe.menu(choosing: "1 minute", { pressed = pill.press() }, otherwise: { pill.perform("accessibilityPerformShowMenu") })
        XCTAssertFalse(menu.titles.isEmpty, "\(pill) pressed: \(pressed), actions: \(pill.actions)")
        XCTAssertEqual(store.alertRule(for: .cpu).sustainSeconds, 60)
        XCTAssertEqual(store.alertRules.filter { $0.kind != .cpu }, before.filter { $0.kind != .cpu })
        let shared = AlertsPage.sharedRepeat(store)
        shared.wrappedValue = 3_600
        XCTAssertTrue(store.alertRules.allSatisfy { $0.cooldownSeconds == 3_600 })
        store.updateAlertRule(.disk) { $0.cooldownSeconds = 300 }
        XCTAssertNil(shared.wrappedValue)
        shared.wrappedValue = nil
        XCTAssertEqual(store.alertRule(for: .disk).cooldownSeconds, 300, "“Different times” changes nothing")
    }

    // MARK: - The last hour

    func testTheAnswerFollowsTheLimitWhileItMovesAndIsStoredOnce() throws {
        Self.addHour(to: coordinator)
        store.updateAlertRule(.cpu) {
            $0.threshold = 90
            $0.sustainSeconds = 30
        }
        SettingsWindowProbe.pause(0.1)
        let feed = AlertFeed(kind: .cpu, store: store, coordinator: coordinator, sight: PreviewSight())
        waitForAnswer(feed) { feed.answer != nil }
        XCTAssertEqual(feed.answer?.sentence, "Would have told you once in the last hour.")
        XCTAssertFalse(feed.answer?.chart?.points.isEmpty ?? true)
        var changes = 0
        let watch = store.$alertRules.dropFirst().sink { _ in changes += 1 }
        defer { watch.cancel() }
        for limit in stride(from: 91.0, through: 99, by: 1) { feed.move(to: limit) }
        waitForAnswer(feed) { feed.answer?.sentence.contains("quiet") == true }
        XCTAssertEqual(feed.answer?.sentence, "Would have stayed quiet for the last hour.")
        XCTAssertLessThan(feed.askCount, 5, "One question at a time")
        XCTAssertEqual(changes, 0, "An alert must not fire at a limit on the way")
        XCTAssertEqual(store.alertRule(for: .cpu).threshold, 90)
        feed.letGo()
        feed.letGo()
        XCTAssertEqual(store.alertRule(for: .cpu).threshold, 99)
        XCTAssertEqual(changes, 1)
        feed.move(to: 99)
        feed.letGo()
        XCTAssertEqual(changes, 1, "The same limit is not stored again")
        feed.move(to: 500)
        feed.letGo()
        XCTAssertEqual(store.alertRule(for: .cpu).threshold, AlertKind.cpu.thresholdRange.upperBound)
    }

    func testTheFeedFollowsOnlyItsReadingsAndOnlyWhenSeen() {
        let sight = PreviewSight(), feed = AlertFeed(kind: .cpu, store: store, coordinator: coordinator, sight: sight)
        var draws = 0
        let watch = feed.objectWillChange.sink { draws += 1 }
        defer { watch.cancel() }
        SettingsWindowProbe.pause(0.3)
        draws = 0
        let asked = feed.askCount
        for celsius in [50.0, 60, 70] {
            coordinator.handleReadings([.thermal(Sample(value: ThermalSample(sensors: [SensorReading(name: "CPU", celsius: celsius)])))])
            SettingsWindowProbe.pause(0.05)
        }
        XCTAssertEqual(draws, 0)
        func load(_ value: Double) {
            coordinator.handleReadings([.cpu(Sample(value: CPUSample(totalUsage: value, perCore: [value], user: value, system: 0, idle: 100 - value)))])
            SettingsWindowProbe.pause(0.1)
        }
        load(40)
        XCTAssertEqual(feed.now.text, "40% right now")
        load(41)
        XCTAssertEqual(feed.askCount, asked, "The hour is not tried again for each reading")
        sight.isSeen.send(false)
        load(80)
        XCTAssertEqual(feed.now.text, "41% right now", "Nobody can see it")
        sight.isSeen.send(true)
        XCTAssertEqual(feed.now.text, "80% right now")
    }

    func testUnderTenMinutesItSaysSo() {
        Self.addHour(to: coordinator, minutes: 6)
        let feed = AlertFeed(kind: .temperature, store: store, coordinator: coordinator, sight: PreviewSight())
        waitForAnswer(feed) { feed.answer != nil }
        XCTAssertEqual(feed.answer?.sentence, "iStats has 6 minutes of readings. After 10 minutes it can tell how often.")
    }

    func testDiskAndBatterySayWhereTheyStand() {
        Self.addDisksAndBattery(to: coordinator)
        store.updateAlertRule(.disk) {
            $0.threshold = 90
            $0.target = "/Volumes/Samsung T7"
        }
        SettingsWindowProbe.pause(0.1)
        let disk = AlertFeed(kind: .disk, store: store, coordinator: coordinator, sight: PreviewSight())
        waitForAnswer(disk) { disk.answer != nil }
        XCTAssertEqual(disk.answer?.sentence, "Samsung T7 is past it now.")
        XCTAssertEqual(disk.answer?.bars.map(\.text), ["Macintosh HD, 62%", "Samsung T7, 93%"])
        XCTAssertEqual(disk.answer?.bars.map(\.isWatched), [false, true])
        XCTAssertEqual(disk.now.text, "93% used right now")
        let battery = AlertFeed(kind: .batteryLow, store: store, coordinator: coordinator, sight: PreviewSight())
        waitForAnswer(battery) { battery.answer != nil }
        XCTAssertTrue(battery.answer?.sentence.hasPrefix("At this pace, that is around ") == true, "\(battery.answer?.sentence ?? "")")
        XCTAssertGreaterThan(battery.answer?.chart?.ahead.count ?? 0, 1)
        XCTAssertGreaterThan(battery.answer?.chart?.points.count ?? 0, 400, "Today's charge")
        XCTAssertEqual(battery.now.text, "78% right now")
    }

    // MARK: - The slider

    func testTheSliderCoversItsRangeInWholeSteps() {
        let range = AlertKind.cpu.thresholdRange
        XCTAssertEqual(LimitSlider.value(at: -40, in: range), range.lowerBound)
        XCTAssertEqual(LimitSlider.value(at: 900, in: range), range.upperBound)
        for value in stride(from: range.lowerBound, through: range.upperBound, by: 1) {
            XCTAssertEqual(LimitSlider.value(at: LimitSlider.place(of: value, in: range), in: range), value)
        }
    }

    func testDraggingTheSliderInTheWindowStoresOnce() throws {
        struct Host: View {
            @State var value = 70.0
            let moved: (Double) -> Void
            let ended: () -> Void
            var body: some View {
                LimitSlider(label: "Limit", value: value, range: 50...100, format: { "\($0)" }, onMove: { value = $0; moved($0) }, onEnd: ended)
                    .settingsTint(.cpu).padding(40)
            }
        }
        var moves = [Double](), ends = 0
        let window = SettingsWindowProbe.window(Host(moved: { moves.append($0) }, ended: { ends += 1 }).modifier(WithoutActivation()), size: CGSize(width: 300, height: 104))
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.3)
        func send(_ type: NSEvent.EventType, _ x: CGFloat) throws {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: 52), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            SettingsWindowProbe.pause(0.03)
        }
        try send(.leftMouseDown, 40 + LimitSlider.place(of: 70, in: 50...100))
        for x in stride(from: 140.0, through: 290, by: 15) { try send(.leftMouseDragged, x) }
        XCTAssertEqual(ends, 0)
        XCTAssertEqual(moves.last, 100, "It stops at the end of its range")
        try send(.leftMouseUp, 290)
        XCTAssertGreaterThanOrEqual(ends, 1)
        moves = []
        SettingsWindowProbe.press(window, "\u{F702}", 123)
        XCTAssertEqual(moves, [99], "The arrow keys change it by one")
    }

    // MARK: - Banners

    func testTheCardAboutBanners() throws {
        let standIn = StandIn(.notAsked), asked = CutawaySettingsTests.Asked(), window = window(standIn, asked: asked)
        defer { SettingsWindowProbe.close(window) }
        XCTAssertTrue(try text(window).contains("has not allowed banners yet"))
        _ = try element(window, "Allow banners").press()
        XCTAssertEqual(standIn.asked, ["ask"])
        _ = try element(window, "Send a test alert").press()
        SettingsWindowProbe.pause(0.1)
        XCTAssertEqual(standIn.asked, ["ask", "test"], "The first test asks for permission")
        standIn.banners.permission = .blocked
        XCTAssertTrue(try text(window).contains("macOS blocks banners"))
        _ = try element(window, "Allow banners in System Settings").press()
        XCTAssertEqual(asked.all, ["open \(AlertsPage.notificationsURL.absoluteString)"])
        standIn.banners.permission = .allowed
        XCTAssertFalse(try text(window).contains("banners"))
        _ = try element(window, "Send a test alert").press()
        SettingsWindowProbe.pause(0.1)
        XCTAssertEqual(standIn.asked, ["ask", "test", "test"])
    }

    func testPermissions() {
        XCTAssertEqual(AlertBanners.permission(.notDetermined), .notAsked)
        XCTAssertEqual(AlertBanners.permission(.denied), .blocked)
        XCTAssertEqual(AlertBanners.permission(.authorized), .allowed)
        XCTAssertEqual(AlertBanners.permission(.provisional), .allowed)
    }

    // MARK: - Lately

    func testLatelyOpensThePanelAndClears() throws {
        Self.addLately(to: coordinator)
        let standIn = StandIn(), window = window(standIn)
        defer { SettingsWindowProbe.close(window) }
        XCTAssertTrue(try element(window, "Samsung T7 above 90% full").name.contains("still going on"))
        let cpu = try element(window, "CPU above 90%")
        XCTAssertTrue(cpu.name.contains("lasted 5 min"), cpu.name)
        _ = cpu.press()
        XCTAssertEqual(standIn.asked, ["panel cpu"])
        _ = try element(window, "Clear finished alerts").press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(coordinator.alertLog.records.map(\.kind), [.disk])
        XCTAssertFalse(try text(window).contains("CPU above 90%"))
    }

    func testTheDayOfAnAlert() throws {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 5, day: 14, hour: 12)))
        func text(_ hours: Double) -> String { AlertsPage.time(of: now.addingTimeInterval(-hours * 3_600), now: now, calendar: calendar) }
        XCTAssertFalse(text(2).contains(","))
        XCTAssertTrue(text(20).hasPrefix("Yesterday, "))
        XCTAssertTrue(text(60).contains(",") && !text(60).hasPrefix("Yesterday"))
    }

    // MARK: - Watched or not

    func testACategoryThatIsNotWatchedSaysSo() throws {
        store.setCategory(.memory, isEnabled: false)
        SettingsWindowProbe.pause(0.1)
        let window = window(StandIn())
        defer { SettingsWindowProbe.close(window) }
        XCTAssertTrue(try text(window).contains("Memory is not watched, so this alert stays quiet."))
        _ = try element(window, "Watch Memory").press()
        XCTAssertTrue(store.isCategoryEnabled(.memory))
    }

    // MARK: - Colours

    func testWordsHaveEnoughContrast() {
        for isDark in [false, true] {
            let card = CutawayPalette.bannerCard(dark: isDark), text = CutawayPalette.bannerText(dark: isDark)
            // The first card of the page: it starts near the top and only scrolls up, and the button is at its right end.
            for x in stride(from: 0.33, through: 0.8, by: 0.02) {
                for y in stride(from: 0.0, through: 0.25, by: 0.05) {
                    let light = CutawayPalette.lightColor(for: .overview, dark: isDark, wide: true, x: x, y: y), share = (x - 0.33) / 0.63
                    let alpha = card[0].alpha + (card[1].alpha - card[0].alpha) * share
                    let ratios = card.map { text.contrastRatio(with: $0.withAlpha(alpha).composited(over: light)) }
                    XCTAssertGreaterThanOrEqual(ratios.min() ?? 0, 4.5, "\(isDark) \(x) \(y)")
                }
            }
            // The track is see-through, on the card and the light. White is its lightest ground, and dark mode only gets darker.
            let track = CutawayPalette.Skin(for: .overview, dark: isDark).track.composited(over: isDark ? CutawayPalette.lightColor(for: .overview, dark: true, wide: true, x: 0.6, y: 0.5) : PaletteContrast.white)
            let other = CutawayPalette.SettingsTint(.disk, dark: isDark).fill.withAlpha(CutawayPalette.otherDisk).composited(over: track)
            XCTAssertGreaterThanOrEqual(PaletteContrast.white.contrastRatio(with: other), 4.5)
            XCTAssertGreaterThanOrEqual(CutawayPalette.bannerButtonText(dark: isDark).contrastRatio(with: CutawayPalette.bannerButton(dark: isDark)), 4.5)
        }
    }
}
