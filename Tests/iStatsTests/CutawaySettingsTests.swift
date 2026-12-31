import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// The new Settings window, its search, The basics and About (task 10.18). Nothing here touches the real preferences, the login
/// item, the Dock, other apps or the network.
@MainActor
final class CutawaySettingsTests: XCTestCase {
    private var suite = ""
    private var store: PreferencesStore!
    private var coordinator: MetricsCoordinator!

    override func setUp() {
        super.setUp()
        suite = "test.istats.cutaway.settings.\(UUID().uuidString)"
        store = PreferencesStore(userDefaults: UserDefaults(suiteName: suite)!)
        coordinator = MetricsCoordinator(preferencesStore: store)
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// What the pages asked the rest of the Mac to do.
    @MainActor
    final class Asked {
        var all = [String]()
        var actions: SettingsActions {
            SettingsActions(
                setLaunchAtLogin: { self.all.append("login \($0)") }, setDockIcon: { self.all.append("dock \($0)") },
                open: { self.all.append("open \($0.absoluteString)") }, showInFinder: { self.all.append("finder \($0.path)") },
                copy: { self.all.append("copy \($0.prefix(40))") }, showWelcome: { self.all.append("welcome") })
        }
    }

    struct NoFeed: ReleaseFeedFetching {
        var release: GitHubRelease?
        func fetchLatestRelease(etag: String?) async throws -> FeedFetchResult {
            guard let release else { throw URLError(.notConnectedToInternet) }
            return .updated(release, etag: nil)
        }
    }

    /// Never asks GitHub.
    private func updates(_ release: GitHubRelease? = nil) -> UpdateManager {
        UpdateManager(preferencesStore: store, currentVersionProvider: { Self.version }, feedFetcher: NoFeed(release: release))
    }

    static let version = AppVersion(major: 1, minor: 4, patch: 2, build: 212)
    static let release: GitHubRelease = {
        let page = URL(string: "https://github.com/cubewin07/iStats/releases/tag/v1.5.0")!
        return GitHubRelease(
            tagName: "v1.5.0", name: "iStats 1.5", body: "New panels.", htmlURL: page, isDraft: false, isPrerelease: false, publishedAt: nil,
            assets: ["", ".sha256", ".sig"].map { GitHubReleaseAsset(name: "iStats-v1.5.0.zip\($0)", browserDownloadURL: page, size: 90) })
    }()
    private static func update() throws -> AvailableUpdate {
        guard case .available(let update) = UpdateCheckPolicy.evaluateUpdate(current: version, release: release, skippedVersion: nil, includeSkipped: true)
        else { throw DrawingGallery.Problem(errorDescription: "No update") }
        return update
    }

    private func view(_ navigation: SettingsNavigationModel, _ asked: Asked, updates: UpdateManager? = nil) -> CutawaySettings {
        CutawaySettings(
            store: store, coordinator: coordinator, navigation: navigation, actions: asked.actions,
            banners: CutawayAlertsPageTests.StandIn().banners, updates: updates ?? self.updates(), version: Self.version)
    }

    // MARK: - Window

    func testLinksLandOnTheirPageAndTheLastPageComesBack() throws {
        let center = NotificationCenter()
        let controller = PreferencesWindowController(
            store: store, coordinator: coordinator, notificationCenter: center, frameAutosaveName: nil, usesCutaway: true)
        defer { controller.close() }
        let raw = MetricCategory.allCases.map { ($0.rawValue, SettingsSection.category($0)) } + [
            ("general", .general), ("appearance", .menuBar), ("alerts", .notifications), ("about", .about), ("nonsense", .general),
        ]
        for (raw, section) in raw {
            center.post(name: SettingsSection.openNotificationName, object: nil, userInfo: ["section": raw])
            XCTAssertEqual(controller.currentSection, section, raw)
            XCTAssertEqual(store.lastSettingsSection, section.storageKey)
        }
        controller.show(section: .category(.disk))
        controller.close()
        controller.showPreferences()
        XCTAssertEqual(controller.currentSection, .category(.disk))
        XCTAssertTrue(controller.window?.contentViewController is NSHostingController<CutawaySettings>)
    }

    func testItsSizesAndItsButtonsOnTheLight() throws {
        let controller = PreferencesWindowController(
            store: store, coordinator: coordinator, notificationCenter: NotificationCenter(), frameAutosaveName: nil, usesCutaway: true)
        defer { controller.close() }
        controller.show(section: .general)
        let window = try XCTUnwrap(controller.window)
        PictureCostTests.pause(0.3)
        let room = NSScreen.main?.visibleFrame.size ?? CGSize(width: 5_000, height: 5_000)
        XCTAssertEqual(window.frame.width, min(1_000, room.width), accuracy: 1)
        XCTAssertEqual(window.frame.height, min(740, room.height), accuracy: 1)
        let smallest = window.delegate?.windowWillResize?(window, to: CGSize(width: 300, height: 200))
        XCTAssertEqual(smallest, Cutaway.SettingsSize.smallestWindow)
        window.setFrame(CGRect(origin: window.frame.origin, size: Cutaway.SettingsSize.smallestWindow), display: true)
        PictureCostTests.pause(0.1)
        XCTAssertEqual(window.frame.size, Cutaway.SettingsSize.smallestWindow, "The content must not hold the window open")
        // The three buttons lie above the search field.
        let close = try XCTUnwrap(window.standardWindowButton(.closeButton)), frame = close.convert(close.bounds, to: nil)
        XCTAssertLessThan(window.frame.height - frame.minY, Cutaway.SettingsSize.windowButtons)
        XCTAssertLessThan(frame.minX, 26)
    }

    func testTheWindowIsFreedWhenItCloses() async throws {
        let controller = PreferencesWindowController(
            store: store, coordinator: coordinator, notificationCenter: NotificationCenter(), frameAutosaveName: nil, usesCutaway: true)
        for section in [SettingsSection.general, .about, .category(.cpu)] {
            weak var content: NSViewController?
            weak var window: NSWindow?
            autoreleasepool {
                controller.show(section: section)
                content = controller.window?.contentViewController
                window = controller.window
                PictureCostTests.pause(0.3)
                controller.close()
            }
            XCTAssertNil(controller.window)
            for _ in 0..<60 where content != nil || window != nil { try await Task.sleep(nanoseconds: 50_000_000) }
            XCTAssertNil(content, "\(section)")
            XCTAssertNil(window, "\(section)")
        }
    }

    /// The coordinator announces every reading. Only what the window shows may redraw it.
    func testReadingsThatChangeNothingHereDoNotRedrawTheWindow() {
        coordinator.setMachineForTesting(Machine(productName: "MacBook Pro (14-inch, 2024)", modelIdentifier: nil))
        let feed = SettingsFeed(coordinator: coordinator, store: store)
        feed.setSeen(true)
        var changes = 0
        let watch = feed.objectWillChange.sink { changes += 1 }
        defer { watch.cancel() }
        func deliver(_ readings: [MetricReading]) {
            coordinator.handleReadings(readings)
            PictureCostTests.pause(0.3)
        }
        for load in [10.0, 20, 30] { deliver([.cpu(Sample(value: CPUSample(totalUsage: load, perCore: [load], user: load, system: 0, idle: 100 - load)))]) }
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(feed.state.family, .macBookPro)
        XCTAssertTrue(feed.state.hasFans)
        deliver([.fan(Sample(value: FanSample(fans: [])))])
        XCTAssertFalse(feed.state.hasFans)
        XCTAssertEqual(changes, 1)
        coordinator.activateAlert(.memory, since: Date(), isNewAlert: true, condition: "", detail: "")
        PictureCostTests.pause(0.3)
        XCTAssertEqual(feed.state.alerts, [.memory: 1])
    }

    // MARK: - Search

    func testEveryResultOpensAPageThatShowsTheOption() throws {
        let navigation = SettingsNavigationModel(store: store)
        for entry in SettingsSearchIndex.entries() {
            navigation.open(entry)
            XCTAssertEqual(navigation.selection, entry.section)
            XCTAssertEqual(navigation.pointed?.option, entry.option == .page(entry.section) ? nil : entry.option)
        }
        let reset = try XCTUnwrap(SettingsSearchIndex.search("reset").first)
        navigation.open(reset)
        let first = navigation.pointed
        navigation.open(reset)
        XCTAssertNotEqual(navigation.pointed, first, "The same result can be opened twice")
        navigation.select(.about)
        XCTAssertNil(navigation.pointed)
    }

    /// The new pages hold every option the index lists for them. Reads the source: a row names its option.
    func testEveryPageHasARowForEveryOption() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let pages = [(SettingsSection.general, "BasicsPage"), (.about, "AboutPage"), (.menuBar, "MenuBarPage"), (.notifications, "AlertsPage")]
            + MetricCategory.allCases.map { (.category($0), "CategoryPage") }
        for (section, file) in pages {
            let source = try String(contentsOf: root.appendingPathComponent("iStats/UI/Cutaway/Settings/\(file).swift"), encoding: .utf8)
            for entry in SettingsSearchIndex.entries() where entry.section == section && entry.option != .page(section) {
                // Without the category: `.widgets(category)`. The alerts of a category name theirs in a function.
                let name = "\(entry.option)".prefix { $0 != "(" }
                XCTAssertNotNil(source.range(of: "(option(s: \\[|: )[^\\n]*|return \\[)\\.\(name)\\b", options: .regularExpression), "\(name)")
            }
        }
    }

    func testTypingFindsAnOptionAndReturnScrollsToIt() throws {
        let navigation = SettingsNavigationModel(store: store), asked = Asked()
        navigation.select(.about)
        let size = Cutaway.SettingsSize.smallestWindow, window = SettingsWindowProbe.window(view(navigation, asked), size: size)
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.4)
        SettingsWindowProbe.click(window, 150, Cutaway.SettingsSize.windowButtons + 19)
        for letter in "reset" { SettingsWindowProbe.press(window, String(letter), 0) }
        SettingsWindowProbe.press(window, "\r", 36)
        SettingsWindowProbe.pause(0.5)
        XCTAssertEqual(navigation.selection, .general)
        XCTAssertEqual(navigation.pointed?.option, .reset)
        // The button is at the very end of the page, so the page has scrolled.
        let page = DrawingGallery.views(NSScrollView.self, in: window.contentView).map(\.contentView.bounds.minY).max() ?? 0
        XCTAssertGreaterThan(page, 100)
    }

    // MARK: - The basics

    func testPillsAndSwitchesChangeThePreferencesAndTheOtherWayRound() throws {
        let store = try XCTUnwrap(self.store)
        store.launchAtLogin = false
        let navigation = SettingsNavigationModel(store: store), asked = Asked()
        navigation.select(.general)
        let window = SettingsWindowProbe.window(view(navigation, asked), size: CGSize(width: 1_000, height: 1_300))
        defer { SettingsWindowProbe.close(window) }
        func element(_ name: String) throws -> SettingsWindowProbe.Element {
            let all = try SettingsWindowProbe.elements(in: window, atLeast: 18)
            return try XCTUnwrap(all.first { $0.name.hasPrefix(name) }, "\(name) in \(all.map(\.name))")
        }
        let switches: [(String, ReferenceWritableKeyPath<PreferencesStore, Bool>)] = [
            ("Pause in Low Power Mode", \.autoPauseOnLowPowerMode), ("Pause everything now", \.isSamplingPaused), ("Open iStats when I log in", \.launchAtLogin),
            ("Show an icon in the Dock", \.showDockIcon), ("Check for updates by itself", \.automaticallyChecksForUpdates),
        ]
        for (name, key) in switches {
            let before = store[keyPath: key]
            _ = try element(name).press()
            SettingsWindowProbe.pause(0.1)
            XCTAssertEqual(store[keyPath: key], !before, name)
            store[keyPath: key] = before
            SettingsWindowProbe.pause(0.1)
            XCTAssertEqual(try element(name).value, before ? "1" : "0", name)
        }
        XCTAssertEqual(asked.all.count, 2)
        XCTAssertEqual(asked.all.first, "login true")

        // The pills show what is stored, also when it changes elsewhere.
        store.refreshInterval = 5
        store.temperatureUnit = .fahrenheit
        store.networkUnit = .bitsPerSecond
        store.byteUnitStandard = .iec
        SettingsWindowProbe.pause(0.1)
        for name in ["Refresh every, 5 seconds", "Temperature unit, °F", "Network speed unit, Mbps", "Storage unit, binary (1024)"] {
            XCTAssertNoThrow(try element(name))
        }
        _ = try element("Accessibility settings").press()
        XCTAssertEqual(asked.all.last, "open \(BasicsPage.accessibilityURL.absoluteString)")
    }

    /// Choosing in the menu, with the menu caught before it opens on the desktop.
    func testChoosingInAPillStoresTheValue() throws {
        let navigation = SettingsNavigationModel(store: store)
        navigation.select(.general)
        let window = SettingsWindowProbe.window(view(navigation, Asked()), size: CGSize(width: 1_000, height: 1_300))
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.4)
        // The first row of the first card.
        let x = 308 + 32 + 22 + Cutaway.Typography.sentence.width(of: "Refresh every") + 40
        let titles = try SettingsWindowProbe.menu(choosing: "10 seconds") {
            SettingsWindowProbe.click(window, x, 28 + 48 + 18 + 20 + 10 + 4 + 12 + 17)
        }.titles
        XCTAssertEqual(titles, ["0.5 seconds", "1 second", "2 seconds", "5 seconds", "10 seconds", "30 seconds", "60 seconds"])
        XCTAssertEqual(store.refreshInterval, 10)
    }

    func testAStoredIntervalThatIsNotInTheListStays() {
        XCTAssertEqual(BasicsPage.intervals(with: 3).map(\.title), [
            "0.5 seconds", "1 second", "2 seconds", "3 seconds", "5 seconds", "10 seconds", "30 seconds", "60 seconds",
        ])
        XCTAssertEqual(BasicsPage.intervals(with: 2).count, 7)
    }

    func testResetRestoresThePreferencesAndTellsTheRestOfTheMac() {
        let asked = Asked(), fresh = store.temperatureUnit
        store.temperatureUnit = fresh == .celsius ? .fahrenheit : .celsius
        store.refreshInterval = 60
        BasicsPage.reset(store, asked.actions)
        XCTAssertEqual(store.temperatureUnit, fresh)
        XCTAssertNotEqual(store.refreshInterval, 60)
        XCTAssertEqual(asked.all, ["dock \(store.showDockIcon)", "login \(store.launchAtLogin)"])
    }

    func testTheNoteNamesOnlyWhatThisMacHas() {
        func note(paused: Bool = false, low: Bool = false, battery: Bool = true, fans: Bool = true) -> String {
            BasicsPage.refreshNote(isPaused: paused, isLowPower: low, pausesInLowPower: true, hasBattery: battery, hasFans: fans)
        }
        XCTAssertEqual(note(), "Faster uses more energy. With panels closed, heat, fans and battery refresh every 6 seconds or slower.")
        XCTAssertTrue(note(fans: false).contains("closed, heat and battery refresh every"))
        XCTAssertTrue(note(battery: false).contains("closed, heat and fans refresh every"))
        XCTAssertTrue(note(battery: false, fans: false).contains("closed, heat refreshes every"))
        XCTAssertTrue(note(paused: true).hasPrefix("Monitoring is paused"))
        XCTAssertTrue(note(low: true).hasPrefix("You resumed"))
    }

    // MARK: - About

    func testTheUpdateCardHasWordsAndButtonsForEveryState() throws {
        let update = try Self.update(), now = Date(timeIntervalSince1970: 1_790_000_000), file = URL(fileURLWithPath: "/tmp/iStats.app")
        func card(_ state: UpdateState, _ last: Date? = nil) -> UpdateCardContent { .init(state, version: Self.version, lastCheck: last, now: now) }
        XCTAssertEqual(card(.idle).title, "iStats 1.4.2")
        XCTAssertEqual(card(.idle).buttons.map(\.action), [.check])
        XCTAssertEqual(card(.checking).progress, .waiting)
        XCTAssertTrue(card(.upToDate(checkedAt: now)).text.hasPrefix("You have 1.4.2 (build 212). Checked today at "))
        XCTAssertTrue(card(.upToDate(checkedAt: now.addingTimeInterval(-86_400))).text.contains("Checked yesterday at "))
        XCTAssertEqual(card(.available(update)).title, "Version 1.5.0 is ready")
        XCTAssertEqual(card(.available(update)).buttons.map(\.action), [.download(update), .showNotes(update), .skip(update)])
        XCTAssertEqual(card(.downloading(progress: 0.426)).progress, .share(0.426))
        XCTAssertEqual(card(.downloading(progress: 0.426)).text, "43% is here.")
        XCTAssertEqual(card(.verifying).progress, .waiting)
        XCTAssertEqual(card(.readyToInstall(update, stagedAppURL: file)).buttons.map(\.action), [.install])
        XCTAssertEqual(card(.needsManualInstall(stagedAppURL: file)).buttons.map(\.action), [.showInFinder(file)])
        XCTAssertEqual(card(.failed(message: "No connection")).text, "No connection")
        XCTAssertEqual(card(.failed(message: "")).buttons.map(\.action), [.check])
    }

    func testTheHelpButtonsAskForTheRightThing() async throws {
        let navigation = SettingsNavigationModel(store: store), asked = Asked()
        navigation.select(.about)
        let window = SettingsWindowProbe.window(view(navigation, asked), size: CGSize(width: 1_000, height: 900))
        defer { SettingsWindowProbe.close(window) }
        let all = try SettingsWindowProbe.elements(in: window, atLeast: 14)
        for name in ["Show the welcome tour", "Open issues on GitHub", "Open the source on GitHub", "Copy diagnostics"] {
            // The words of the row can be the same as the name of its button.
            _ = try XCTUnwrap(all.last { $0.name == name && $0.role == .button }, "\(name) in \(all)").press()
        }
        for _ in 0..<100 where asked.all.count < 4 { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertEqual(asked.all.prefix(3), [
            "welcome", "open \(AboutSettingsPage.issuesURL.absoluteString)", "open \(AboutSettingsPage.repositoryURL.absoluteString)",
        ])
        XCTAssertEqual(asked.all.last?.hasPrefix("copy "), true)
    }

    // MARK: - VoiceOver

    func testVoiceOverReadsTheSidebarAndThenThePage() throws {
        let navigation = SettingsNavigationModel(store: store)
        navigation.select(.general)
        let window = SettingsWindowProbe.window(view(navigation, Asked()), size: CGSize(width: 1_000, height: 1_300))
        defer { SettingsWindowProbe.close(window) }
        let names = try SettingsWindowProbe.elements(in: window, atLeast: 18).map { $0.name.isEmpty ? $0.value : $0.name }
        var last = -1
        for name in ["Search settings", "The basics", "Menu bar", "Alerts", "CPU", "About", "How often", "Refresh every", "Pause everything now", "Starting up", "Units", "Reset all settings"] {
            let index = try XCTUnwrap(names.indices.first { $0 > last && names[$0].hasPrefix(name) }, "\(name) after \(last) in \(names)")
            last = index
        }
    }

    // MARK: - Pictures to look at

    /// The widgets and readings of the boards.
    private static func addBoardReadings(to coordinator: MetricsCoordinator) {
        let gigabyte: UInt64 = 1_073_741_824
        for load in [30.0, 34, 31, 28, 33, 40, 36, 34] {
            coordinator.handleReadings([.cpu(Sample(value: CPUSample(
                totalUsage: load, perCore: [61, 58, 52, 49, 47, 45, 38, 24, 14, 10, 7, 3], user: load * 0.7, system: load * 0.3, idle: 100 - load,
                efficiencyCoreCount: 4, performanceCoreCount: 8)))])
        }
        coordinator.handleReadings([
            .memory(Sample(value: MemorySample(
                total: 36 * gigabyte, used: 23 * gigabyte, free: 13 * gigabyte, wired: 4 * gigabyte, compressed: 3 * gigabyte, cached: 0,
                swapUsed: 0, pressure: .normal, appMemory: 16 * gigabyte, active: 16 * gigabyte))),
            .thermal(Sample(value: ThermalSample(sensors: [SensorReading(name: "CPU Package", celsius: 58)], pressure: .nominal))),
            .network(Sample(value: NetworkSample(interfaces: [InterfaceThroughput(
                interfaceName: "en0", bytesInPerSec: 12_400_000, bytesOutPerSec: 1_800_000, totalBytesIn: 1, totalBytesOut: 1, type: .wifi)]))),
        ])
    }

    /// Writes the window as PNG files to the folder in `ISTATS_SETTINGS_DIR`. `ISTATS_SETTINGS_MODE=light` or `dark` writes only those.
    func testWritesTheSettingsWindow() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["ISTATS_SETTINGS_DIR"] else { throw XCTSkip("Set ISTATS_SETTINGS_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let full = Cutaway.SettingsSize.window, smallest = Cutaway.SettingsSize.smallestWindow
        store.byteUnitStandard = .si
        store.launchAtLogin = true
        store.menuBarItems = [
            .init(category: .cpu, style: .sparkline), .init(category: .memory, style: .cells), .init(category: .thermal, style: .text),
            .init(category: .network, style: .throughput), .init(category: .power, style: .glyph),
        ]
        for category in MetricCategory.allCases { store.setHistoryRange(.fifteenMinutes, for: category) }
        // The alerts of the board.
        store.notificationsEnabled = true
        store.memoryAlertCriticalPressureOnly = false
        store.defaultAlertCooldownSeconds = 900
        for (kind, limit, wait) in [(AlertKind.cpu, 90.0, 30.0), (.memory, 85, 30), (.temperature, 90, 15), (.disk, 90, 0), (.batteryLow, 20, 0)] {
            store.updateAlertRule(kind) {
                $0.enabled = true
                $0.threshold = limit
                $0.sustainSeconds = wait
                if kind == .disk { $0.target = "/Volumes/Samsung T7" }
            }
        }
        let updates = updates(Self.release)
        // Not an async test: the drawn pictures would arrive only after it.
        Task { await updates.checkForUpdates(isAutomatic: false) }
        for _ in 0..<40 where updates.state == .idle || updates.state == .checking { PictureCostTests.pause(0.05) }
        let macs: [(String, String, Bool, Int, SettingsSection)] = [
            ("", "MacBook Pro (14-inch, 2024)", true, 2, .menuBar), ("-Basics", "MacBook Pro (14-inch, 2024)", true, 2, .general),
            ("-About", "MacBook Pro (14-inch, 2024)", true, 2, .about), ("-Temperature", "MacBook Pro (14-inch, 2024)", true, 2, .category(.thermal)),
            ("-Alerts", "MacBook Pro (14-inch, 2024)", true, 2, .notifications),
            ("-Air", "MacBook Air (13-inch)", true, 0, .category(.cpu)), ("-Mini", "Mac mini", false, 1, .category(.fan)),
            ("-Studio", "Mac Studio", false, 2, .category(.power)), ("-iMac", "iMac (24-inch)", false, 2, .category(.fan)),
        ]
        for isDark in [false, true] where environment["ISTATS_SETTINGS_MODE"].map({ ($0 == "dark") == isDark }) ?? true {
            for (name, mac, hasBattery, fans, section) in macs {
                let coordinator = MetricsCoordinator(preferencesStore: store)
                coordinator.setMachineForTesting(Machine(productName: mac, modelIdentifier: nil))
                let hasHour = ["-Alerts", "-Temperature", ""].contains(name)
                if !hasHour { coordinator.handleReadings([.power(Sample(value: PowerSample(hasBattery: hasBattery, charge: hasBattery ? 78 : nil)))]) }
                coordinator.handleReadings([
                    .fan(Sample(value: FanSample(fans: (0..<fans).map { FanReading(name: "Fan \($0 + 1)", rpm: 2_000) }))),
                ])
                if hasHour {
                    CutawayAlertsPageTests.addHour(to: coordinator)
                    CutawayAlertsPageTests.addDisksAndBattery(to: coordinator)
                    CutawayAlertsPageTests.addLately(to: coordinator)
                } else {
                    coordinator.activateAlert(.disk, since: Date(), isNewAlert: true, condition: "", detail: "")
                }
                Self.addBoardReadings(to: coordinator)
                let standIn = CutawayAlertsPageTests.StandIn(name == "-Alerts" ? .notAsked : .allowed)
                func write(_ name: String, _ size: CGSize, _ point: String? = nil, _ section: SettingsSection = section) throws {
                    let navigation = SettingsNavigationModel(store: store)
                    navigation.select(section)
                    if let point, let entry = SettingsSearchIndex.search(point).first { navigation.open(entry) }
                    let bitmap = try CutawayShellTests.bitmap(
                        CutawaySettings(store: store, coordinator: coordinator, navigation: navigation, actions: Asked().actions, banners: standIn.banners, updates: updates,
                            version: Self.version),
                        size: size, isDark: isDark, waitsForPictures: true)
                    try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                        .write(to: URL(fileURLWithPath: folder).appendingPathComponent("A-Settings\(name)\(isDark ? "-Dark" : "").png"))
                }
                try write(name, full)
                if name.isEmpty {
                    try write("-Small", smallest)
                    try write("-Tall", CGSize(width: 1_000, height: 1_300))
                    for category in MetricCategory.allCases { try write("-\(category.rawValue)Tall", CGSize(width: 1_000, height: 1_500), nil, .category(category)) }
                }
                if name == "-Basics" { try write("-BasicsTall", CGSize(width: 1_000, height: 1_240)) }
                if name == "-Alerts" { try write("-AlertsTall", CGSize(width: 1_000, height: 1_960)) }
                if name == "-Alerts" { try write("-AlertsTall-Small", CGSize(width: smallest.width, height: 1_760)) }
                if name == "-Basics" { try write("-Found", full, "storage") }
                if ["-Basics", "-About", "-Air", "-Temperature", "-Alerts"].contains(name) { try write("\(name)-Small", smallest) }
            }
        }
    }
}
