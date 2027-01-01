import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// The app table, the app card and quitting (task 10.11). Every app here is invented, and only stand-ins are asked to quit.
@MainActor
final class CutawayAppTests: XCTestCase {
    static let cpu = PanelDestination.category(.cpu)
    private static let started = Date(timeIntervalSince1970: 1_800_000_000.25)

    // MARK: - Invented apps

    private func app(
        _ name: String, cpu: Double = 0, gigabytes: Double = 0, path: String? = nil, id: String? = nil, pid: Int32 = 500,
        started: Date? = CutawayAppTests.started, owner: AppUsage.Owner = .user
    ) -> AppUsage {
        AppUsage(
            id: id ?? "com.example.\(name.lowercased())", name: name, bundleID: "com.example.\(name.lowercased())",
            appPath: path ?? "/Applications/Example/\(name).app", mainPID: pid, startDate: started, owner: owner,
            parts: [.init(pid: pid, name: name, cpuPercent: cpu, memoryBytes: UInt64(gigabytes * 1_073_741_824))])
    }

    private func names(_ order: AppTableOrder) -> [String] { order.rows.map(\.app.name) }

    // MARK: - Order

    func testTheOrderIsStableWhileNumbersChange() {
        var order = AppTableOrder(reading: .cpu)
        order.show([app("Bee", cpu: 5), app("Ant", cpu: 5), app("Cat", cpu: 9)])
        XCTAssertEqual(names(order), ["Cat", "Ant", "Bee"])
        order.show([app("Cat", cpu: 9), app("Bee", cpu: 5), app("Ant", cpu: 5)])
        XCTAssertEqual(names(order), ["Cat", "Ant", "Bee"], "Equal numbers keep their places")

        // Under the pointer only the numbers change.
        order.hold(true)
        order.show([app("Bee", cpu: 80), app("Ant", cpu: 5), app("Cat", cpu: 1)])
        XCTAssertEqual(names(order), ["Cat", "Ant", "Bee"])
        XCTAssertEqual(order.rows.map(\.app.cpuPercent), [1, 5, 80])
        XCTAssertEqual(order.largest, 80)

        // An app that quits leaves its row, and a new one comes last.
        order.show([app("Bee", cpu: 80), app("Dog", cpu: 99), app("Cat", cpu: 1)])
        XCTAssertEqual(names(order), ["Cat", "Ant", "Bee", "Dog"])
        XCTAssertEqual(order.rows.map(\.isGone), [false, true, false, false])

        order.hold(false)
        XCTAssertEqual(names(order), ["Dog", "Bee", "Cat"])
    }

    func testAClickOnAHeadingSortsAtOnce() {
        var order = AppTableOrder(reading: .cpu)
        order.show([app("Ant", cpu: 9, gigabytes: 1), app("Bee", cpu: 5, gigabytes: 4)])
        order.hold(true)
        order.sort(by: .memory)
        XCTAssertEqual(names(order), ["Bee", "Ant"])
        XCTAssertEqual(order.largest, 4 * 1_073_741_824)
    }

    func testEachPanelSortsByItsOwnReading() {
        let expected: [MetricCategory: AppReading] = [.cpu: .cpu, .memory: .memory, .gpu: .graphics, .disk: .disk, .power: .processorPower]
        for (category, reading) in expected { XCTAssertEqual(AppReading(for: .category(category)), reading) }
    }

    func testSearchIgnoresCaseAndAccents() {
        var order = AppTableOrder(reading: .cpu)
        order.show([app("Café Notes", cpu: 3), app("Đồng Hồ", cpu: 2), app("Xcode", cpu: 1)])
        func found(_ query: String) -> [String] { order.rows(matching: query).map(\.app.name) }
        XCTAssertEqual(found("CAFE"), ["Café Notes"])
        XCTAssertEqual(found("café n"), ["Café Notes"])
        XCTAssertEqual(found("dong ho"), ["Đồng Hồ"])
        XCTAssertEqual(found("  xco "), ["Xcode"])
        XCTAssertEqual(found("o"), ["Café Notes", "Đồng Hồ", "Xcode"], "in the order of the table")
        XCTAssertEqual(found(" ").count, 3)
        XCTAssertEqual(found("zzz"), [])
    }

    // MARK: - Words

    func testNumbersAreWrittenAsOnTheBoards() {
        let gigabyte = 1_073_741_824.0
        for (value, reading, column, line) in [
            (182, .cpu, "182%", "182%"), (0, .cpu, "0%", "0%"), (0.3, .cpu, "0.3%", "0.3%"), (0.97, .cpu, "1%", "1%"),
            (6.2 * gigabyte, .memory, "6.2 GB", "6.2 GB"), (0.05 * gigabyte, .memory, "51 MB", "51 MB"), (900, .memory, "<1 MB", "<1 MB"),
            (128 * gigabyte, .memory, "128 GB", "128 GB"), (0, .disk, "0", "0 MB/s"), (61e6, .disk, "61 M", "61 MB/s"),
            (1.6e6, .disk, "1.6 M", "1.6 MB/s"), (900, .disk, "<0.1 M", "<0.1 MB/s"), (4.1, .processorPower, "4.1 W", "4.1 W"),
            (0.2, .processorPower, "0.20 W", "0.20 W"), (0.001, .processorPower, "0 W", "<0.01 W"), (0, .processorPower, "0 W", "0 W"),
            (.nan, .cpu, "—", "—"),
        ] as [(Double, AppReading, String, String)] {
            XCTAssertEqual(AppText.value(value, of: reading, width: .column), column)
            XCTAssertEqual(AppText.value(value, of: reading), line)
        }
    }

    func testTheSubtitle() {
        func after(_ seconds: TimeInterval, refusal: AppQuitPolicy.Refusal? = nil) -> String {
            AppText.subtitle(of: app("Xcode"), refusal: refusal, at: Self.started.addingTimeInterval(seconds))
        }
        XCTAssertEqual(after(3 * 3600 + 12 * 60), "1 process, open for 3 h 12 m")
        XCTAssertEqual(after(20), "1 process, open for less than a minute")
        XCTAssertEqual(after(86400), "1 process, open for 1 day")
        XCTAssertEqual(after(6 * 86400 + 5, refusal: .system), "Part of macOS, running for 6 days")
        XCTAssertEqual(after(-5), "1 process", "The clock was set back")
        XCTAssertEqual(AppText.subtitle(of: app("Xcode", started: nil), refusal: nil, at: Date()), "1 process")
    }

    func testProcessesWithOneNameAreOneLine() {
        let xcode = Self.boardApps(at: Date())[0]
        let groups = AppPartGroup.groups(of: xcode, by: .cpu)
        XCTAssertEqual(groups.prefix(3).map(\.title), ["swift-frontend, 9 of them", "Xcode", "SourceKitService, 4 of them"])
        XCTAssertEqual(groups.reduce(0) { $0 + $1.value }, xcode.cpuPercent, accuracy: 0.001)
    }

    func testTheLineEndsWithTheNumberBesideIt() throws {
        let date = Date()
        var history = AppHistory()
        for minute in stride(from: 9, through: 0, by: -1) {
            history.record([app("Ant", cpu: Double(minute))], at: date.addingTimeInterval(Double(minute) * -60 - 3), seconds: 60)
        }
        let trace = AppTrace(history: history["com.example.ant"], reading: .cpu, current: 77, at: date)
        XCTAssertEqual(trace.points.last, ChartPoint(timestamp: date.timeIntervalSince1970, value: 77))
        XCTAssertEqual(trace.interval, 60)
        XCTAssertTrue(zip(trace.points, trace.points.dropFirst()).allSatisfy { $0.timestamp < $1.timestamp })
        XCTAssertEqual(trace.start, try XCTUnwrap(trace.points.first).timestamp)

        let new = AppTrace(history: nil, reading: .cpu, current: 5, at: date)
        XCTAssertEqual(new.points.count, 1)
        XCTAssertEqual(new.end - new.start, 120)
        XCTAssertEqual(AppTrace(history: nil, reading: .cpu, current: nil, at: date).points, [])
    }

    // MARK: - The card

    private final class FakeApp: QuittableApp {
        let bundleIdentifier: String?
        let bundleURL: URL? = nil
        var isTerminated = false
        var quitsWhenAsked = false
        private(set) var requests: [String] = []
        init(_ bundleIdentifier: String?) { self.bundleIdentifier = bundleIdentifier }
        func terminate() -> Bool { requests.append("quit"); isTerminated = quitsWhenAsked; return true }
        func forceTerminate() -> Bool { requests.append("force"); isTerminated = true; return true }
    }

    private final class FakeApps: QuittableApps {
        var apps: [Int32: FakeApp] = [:]
        func app(pid: Int32) -> (any QuittableApp)? { apps[pid] }
        func startDate(of pid: Int32) async -> Date? { CutawayAppTests.started }
    }

    private func card(_ apps: [AppUsage], patience: Duration = .milliseconds(40)) -> (AppCardModel, FakeApps, InstrumentGalleryTelemetryDriver) {
        let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 0)
        driver.coordinator.updateProcessesForTesting(ProcessSample(apps: apps))
        let fakes = FakeApps()
        for app in apps { fakes.apps[app.mainPID] = FakeApp(app.bundleID) }
        let quitter = AppQuitter(apps: fakes, ownPID: 42, patience: patience, checkInterval: .milliseconds(5))
        return (AppCardModel(coordinator: driver.coordinator, quitter: quitter, ownPID: 42), fakes, driver)
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Waited too long")
    }

    func testTheCardStaysWithItsAppWhileNumbersChange() {
        let (model, _, driver) = card([app("Ant", cpu: 5), app("Bee", cpu: 3, pid: 501)])
        model.open("com.example.bee")
        XCTAssertEqual(model.openedKey, "/Applications/Example/Bee.app")
        driver.coordinator.updateProcessesForTesting(ProcessSample(apps: [app("Bee", cpu: 90, pid: 501), app("Ant", cpu: 5)]))
        XCTAssertEqual(model.content.shown?.name, "Bee")
        XCTAssertEqual(model.content.shown?.app?.cpuPercent, 90)

        // No longer listed: the card says so and stays.
        driver.coordinator.updateProcessesForTesting(ProcessSample(apps: [app("Ant", cpu: 5)]))
        XCTAssertEqual(model.content.shown?.name, "Bee")
        XCTAssertEqual(model.content.shown?.isListed, false)
        model.close()
        model.open("nothing")
        XCTAssertNil(model.openedKey)
    }

    /// The bundle ID moves to the second copy of an app when the first one quits. The card must not follow it.
    func testTheCardNeverMovesToAnotherCopyOfTheApp() async throws {
        let first = app("Ant", cpu: 5, path: "/Applications/Ant.app", pid: 500)
        let second = app("Ant", cpu: 1, path: "/Applications/Beta/Ant.app", id: "/Applications/Beta/Ant.app", pid: 600)
        let (model, fakes, driver) = card([first, second])
        model.open(first.id)
        let promoted = app("Ant", cpu: 1, path: "/Applications/Beta/Ant.app", pid: 600)
        driver.coordinator.updateProcessesForTesting(ProcessSample(apps: [promoted]))
        XCTAssertEqual(model.content.shown?.isListed, false)
        model.quit()
        try await wait { model.content.report != nil }
        XCTAssertEqual(fakes.apps[600]?.requests, [])
    }

    func testForceQuitNeedsARequestAndTwoClicks() async throws {
        let ant = app("Ant", cpu: 5)
        let (model, fakes, _) = card([ant])
        let fake = try XCTUnwrap(fakes.apps[500])
        model.open(ant.id)
        // Nothing asks an app to quit but the button.
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(fake.requests, [])

        model.askToForceQuit()
        XCTAssertFalse(model.content.asksToForce, "never the first request")
        model.confirmForceQuit()
        model.quit()
        model.quit()
        try await wait { model.content.report == .stillOpen }
        XCTAssertEqual(fake.requests, ["quit"], "asked once")

        XCTAssertTrue(model.content.canForceQuit)
        model.askToForceQuit()
        XCTAssertTrue(model.content.asksToForce)
        XCTAssertEqual(fake.requests, ["quit"], "the first click only asks")
        model.escape()
        XCTAssertFalse(model.content.asksToForce)
        XCTAssertNotNil(model.openedKey, "Esc takes back the question first")
        model.confirmForceQuit()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(fake.requests, ["quit"])

        model.askToForceQuit()
        model.confirmForceQuit()
        try await wait { model.content.report == .hasQuit }
        XCTAssertEqual(fake.requests, ["quit", "force"])
        model.escape()
        XCTAssertNil(model.openedKey)
    }

    func testForceQuitWhileStillWaiting() async throws {
        let ant = app("Ant")
        let (model, fakes, _) = card([ant], patience: .seconds(10))
        model.open(ant.id)
        model.quit()
        try await wait { model.content.report == .asked }
        // Closing the card does not lose what happened.
        model.close()
        model.open(ant.id)
        XCTAssertEqual(model.content.report, .asked)
        model.askToForceQuit()
        model.confirmForceQuit()
        try await wait { model.content.report == .hasQuit }
        XCTAssertEqual(fakes.apps[500]?.requests, ["quit", "force"])
    }

    func testAnAppStartedAgainIsAskedAnew() async throws {
        let ant = app("Ant")
        let (model, fakes, driver) = card([ant])
        fakes.apps[500]?.quitsWhenAsked = true
        model.open(ant.id)
        model.quit()
        try await wait { model.content.report == .hasQuit }
        driver.coordinator.updateProcessesForTesting(ProcessSample(apps: [app("Ant", pid: 700)]))
        XCTAssertNil(model.content.report)
        XCTAssertFalse(model.content.canForceQuit)
    }

    func testWhatTheCardOffers() {
        func offer(
            _ report: AppQuitter.Report? = nil, refusal: AppQuitPolicy.Refusal? = nil, canForce: Bool = false, option: Bool = false
        ) -> AppQuitOffer {
            AppQuitOffer(name: "Xcode", hasReading: true, refusal: refusal, report: report, canForceQuit: canForce, isOptionDown: option)
        }
        XCTAssertEqual(offer().button, .quit)
        XCTAssertNil(offer().sentence)
        XCTAssertEqual(offer(option: true).button, .quit)
        XCTAssertEqual(offer(option: true).sentence, "Ask Xcode to quit first. After that you can force it.")
        XCTAssertEqual(offer(.asked, canForce: true).sentence, "Asked Xcode to quit")
        XCTAssertTrue(offer(.asked, canForce: true).isWaiting)
        XCTAssertEqual(offer(.asked, canForce: true, option: true).button, .forceQuit)
        XCTAssertTrue(offer(.stillOpen, canForce: true).sentence?.hasPrefix("Xcode is still open") == true)
        XCTAssertEqual(offer(.stillOpen, canForce: true).button, .quit)
        XCTAssertNil(offer(.hasQuit).button)
        XCTAssertEqual(offer(.hasQuit).sentence, "Xcode has quit")
        for refusal in AppQuitPolicy.Refusal.allCases {
            XCTAssertNil(offer(refusal: refusal, canForce: true, option: true).button)
            XCTAssertEqual(offer(refusal: refusal).sentence, refusal.sentence)
        }
    }

    // MARK: - In the panel

    private struct Opener: View {
        let app: String
        @Environment(\.openApp) private var openApp
        var body: some View { Color.clear.onAppear { openApp(app) } }
    }

    /// Any row in any panel opens the card through the environment.
    static func panelWithCard(_ app: String, _ destination: PanelDestination, _ driver: InstrumentGalleryTelemetryDriver) -> some View {
        CutawayPanel(
            destination: destination, initialTab: .overview, rememberLastTab: false, coordinator: driver.coordinator, preferences: driver.preferences
        ) { stage in
            if destination == cpu { ChipPanelPicture(stage: stage, coordinator: driver.coordinator) }
        } cards: { _, _ in Opener(app: app) }
    }

    func testEscClosesTheCardBeforeThePanel() throws {
        let driver = Self.boardDriver()
        let panel = MetricPanel(contentRect: NSRect(x: -9_000, y: -9_000, width: 420, height: 788), metrics: .cutaway)
        var closed = 0
        panel.onCloseRequested = { closed += 1 }
        for destination in CutawayShellTests.everywhere {
            closed = 0
            panel.setSwiftUIContent(Self.panelWithCard("com.example.slack", destination, driver).id(destination))
            panel.orderFrontRegardless()
            PictureCostTests.pause(0.3)
            XCTAssertNotNil(panel.closeOverlay, "\(destination.storageKey) opens the card")
            func escape() throws {
                panel.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)))
                PictureCostTests.pause(0.3)
            }
            try escape()
            XCTAssertNil(panel.closeOverlay)
            XCTAssertEqual(closed, 0)
            try escape()
            XCTAssertEqual(closed, 1)
        }
        panel.clearContent()
        panel.close()
    }

    /// One click must be enough, whatever was clicked before it. Places are counted from the top left, like the boards.
    func testAClickOnARowOpensItsCardAndAClickOutsideClosesIt() throws {
        for (start, place) in [("the panel opened", nil), ("the magnifying glass", CGPoint(x: 36, y: 187)), ("the search field", CGPoint(x: 120, y: 187))] {
            let panel = MetricPanel(contentRect: NSRect(x: -9_000, y: -9_000, width: 420, height: 788), metrics: .cutaway)
            defer {
                panel.clearContent()
                panel.close()
            }
            panel.setSwiftUIContent(CutawayShellTests.panel(Self.cpu, Self.boardDriver(), tab: .apps))
            panel.makeKeyAndOrderFront(nil)
            PictureCostTests.pause(0.4)
            func click(_ x: CGFloat, _ y: CGFloat) throws {
                try SettingsWindowProbe.click(panel, at: NSPoint(x: x, y: panel.frame.height - y))
                PictureCostTests.pause(0.35)
            }
            /// A slow computer needs longer.
            func wait(_ isDone: () -> Bool) { for _ in 0..<60 where !isDone() { PictureCostTests.pause(0.05) } }
            if let place {
                try click(place.x, place.y)
                wait { panel.firstResponder is NSText }
                XCTAssertTrue(panel.firstResponder is NSText, "A click on \(start) starts a search")
            }
            try click(100, 390)
            wait { panel.closeOverlay != nil && !(panel.firstResponder is NSText) }
            if panel.closeOverlay == nil {
                try click(100, 390)
                wait { panel.closeOverlay != nil }
                XCTFail("After \(start), the row of Slack opens no card at the first click; at the second: \(panel.closeOverlay != nil)")
            }
            XCTAssertFalse(panel.firstResponder is NSText, "Esc must reach the card")
            try click(200, 100)
            wait { panel.closeOverlay == nil }
            XCTAssertNil(panel.closeOverlay)
        }
    }

    /// Opened straight on Apps, the arrow keys still belong to the panel and not to the search field.
    func testTheLinesOfTheCardLoseTheirColourWhilePaused() throws {
        // The strongest colour between the names and the numbers of the card, where only the five lines are.
        func strongest(isPaused: Bool) throws -> CGFloat {
            let driver = Self.boardDriver(), now = Date()
            driver.coordinator.recordAppsForTesting(Self.boardHour(Self.boardApps(at: now), endingAt: now))
            driver.coordinator.setSamplingPaused(isPaused)
            let bitmap = try CutawayShellTests.bitmap(
                Self.panelWithCard("com.example.xcode", Self.cpu, driver), size: CGSize(width: 420, height: 788), isDark: false)
            return (460..<600).flatMap { y in stride(from: 110, to: 300, by: 10).map { (x: $0 * 2, y: y * 2) } }
                .compactMap { bitmap.colorAt(x: $0.x, y: $0.y) }
                .map { max($0.redComponent, $0.greenComponent, $0.blueComponent) - min($0.redComponent, $0.greenComponent, $0.blueComponent) }
                .max() ?? 0
        }
        let live = try strongest(isPaused: false), paused = try strongest(isPaused: true)
        XCTAssertGreaterThan(live, 0.4)
        XCTAssertLessThan(paused, live * 0.6)
    }

    func testTheSearchFieldDoesNotTakeTheKeyboard() {
        let driver = Self.boardDriver()
        let panel = MetricPanel(contentRect: NSRect(x: -9_000, y: -9_000, width: 420, height: 788), metrics: .cutaway)
        panel.setSwiftUIContent(CutawayShellTests.panel(Self.cpu, driver, tab: .apps))
        panel.makeKeyAndOrderFront(nil)
        PictureCostTests.pause(0.3)
        XCTAssertFalse(panel.firstResponder is NSText, "\(String(describing: panel.firstResponder))")
        panel.clearContent()
        panel.close()
    }

    /// A list of hundreds of apps builds only the rows on screen.
    func testIconsAreLoadedOnlyForRowsOnScreen() throws {
        let driver = Self.boardDriver((0..<300).map {
            app("App \($0)", cpu: Double(300 - $0), path: "/Applications/Example/\($0).app", id: "com.example.\($0)", pid: Int32(1000 + $0))
        })
        let before = AppIconCache.shared.count
        _ = try CutawayShellTests.bitmap(CutawayShellTests.panel(Self.cpu, driver, tab: .apps), size: PanelLightArt.size, isDark: false, scale: 1, settle: 0.8)
        let loaded = AppIconCache.shared.count - before
        XCTAssertGreaterThan(loaded, 5)
        XCTAssertLessThan(loaded, 60)
    }

    func testTextOfTheCardHasEnoughContrast() {
        XCTAssertTrue(Cutaway.Typography.ofAppCard.allSatisfy { $0.size >= 11 })
        for isDark in [false, true] {
            for destination in CutawayShellTests.everywhere {
                let skin = CutawayPalette.Skin(for: destination, dark: isDark), warning = CutawayPalette.AlertStrip(dark: isDark)
                for (text, ground) in [
                    (skin.text, skin.solidCard), (skin.secondTextOnCard, skin.solidCard), (skin.buttonText, skin.button),
                    (skin.text, skin.track.composited(over: skin.solidCard)), (warning.buttonText, warning.button),
                ] {
                    XCTAssertGreaterThanOrEqual(text.contrastRatio(with: ground), 4.5, "\(destination.storageKey) \(isDark)")
                }
            }
        }
    }

    // MARK: - Pictures to look at

    /// Writes PNG files of the table and the card to the folder in `ISTATS_SHELL_DIR`.
    func testWritesTheTableAndTheCard() throws {
        let folder = try CutawayShellTests.folder()
        let icons = folder.appendingPathComponent("icons")
        func drawn(_ apps: [AppUsage]) throws -> [AppUsage] {
            try apps.map { app in
                // WindowServer has no icon on a real Mac either.
                let path = app.name == "WindowServer" ? nil : try Self.inventedIcon(app.name, in: icons)
                return AppUsage(
                    id: app.id, name: app.name, bundleID: path == nil ? nil : app.bundleID, appPath: path, mainPID: app.mainPID,
                    startDate: app.startDate, owner: app.owner, parts: app.parts)
            }
        }
        for isDark in [false, true] {
            let mode = isDark ? "-Dark" : ""
            func write<V: View>(_ name: String, _ view: V, height: CGFloat = 788) throws {
                try CutawayShellTests.write(
                    view, size: CGSize(width: 420, height: height), isDark: isDark, to: folder.appendingPathComponent("\(name)\(mode).png"))
            }
            let now = Date()
            let apps = try drawn(Self.boardApps(at: now))
            let driver = Self.boardDriver(apps)
            driver.coordinator.recordAppsForTesting(Self.boardHour(apps, endingAt: now))
            for destination in [Self.cpu, .category(.memory), .category(.disk), .category(.power)] {
                try write("table-\(destination.storageKey)", CutawayShellTests.panel(destination, driver, tab: .apps))
            }
            try write("card-Xcode", Self.panelWithCard("com.example.xcode", Self.cpu, driver))
            try write("card-Xcode-memory", Self.panelWithCard("com.example.xcode", .category(.memory), driver))
            try write("card-WindowServer", Self.panelWithCard("com.example.windowserver", Self.cpu, driver))
            try write("card-Xcode-low", Self.panelWithCard("com.example.xcode", Self.cpu, driver), height: 440)
            for (name, query) in [("search", "s"), ("nothing-found", "zebra")] {
                let table = AppTable(destination: Self.cpu, query: query, coordinator: driver.coordinator, preferences: driver.preferences)
                try write("table-\(name)", table.padding(14).frame(width: 420, height: 440, alignment: .top)
                    .background(Cutaway.colors(for: Self.cpu).base), height: 440)
            }
            let quitting = AppCardModel(coordinator: driver.coordinator, quitter: AppQuitter(apps: FakeApps()))
            quitting.open("com.example.xcode")
            func card() -> some View {
                AppCard(
                    destination: Self.cpu, maxHeight: 520, model: quitting, content: quitting.content, coordinator: driver.coordinator,
                    preferences: driver.preferences, showInFinder: { _ in }, openActivityMonitor: {}
                ).frame(width: 420, height: 560, alignment: .bottom).background(Cutaway.colors(for: Self.cpu).base)
            }
            quitting.content.showForTesting(report: .stillOpen, canForceQuit: true, asksToForce: false)
            try write("card-still-open", card(), height: 560)
            quitting.content.showForTesting(report: .stillOpen, canForceQuit: true, asksToForce: true)
            try write("card-force-question", card(), height: 560)
            // The bitmaps above leave out filters. This renderer draws them.
            let tiles = HStack {
                ForEach([1, 0.3], id: \.self) { saturation in
                    HStack { AppIcon(.macOS); AppIcon(.tool, side: 48); AppIcon(.everythingElse); Color.blue.frame(width: 22, height: 22) }
                        .saturation(saturation)
                }
            }
            let renderer = ImageRenderer(content: tiles.padding(8))
            renderer.scale = 2
            let image = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("tiles\(mode).png"))
            let paused = Self.boardDriver(apps)
            paused.coordinator.recordAppsForTesting(Self.boardHour(apps, endingAt: now))
            paused.coordinator.setSamplingPaused(true)
            try write("table-paused", CutawayShellTests.panel(Self.cpu, paused, tab: .apps))
            try write("card-paused", Self.panelWithCard("com.example.xcode", Self.cpu, paused))
        }
    }

    /// An hour whose lines look like those of the board.
    private static func boardHour(_ apps: [AppUsage], endingAt end: Date) -> [(date: Date, apps: [AppUsage])] {
        (0...60).map { step in
            let x = Double(step) / 60
            let busy = 0.8 + 0.35 * exp(-pow((x - 0.32) / 0.2, 2)) + 0.2 * exp(-pow((x - 0.65) / 0.12, 2)) + 0.2 * max(0, (x - 0.8) / 0.2)
            return (end.addingTimeInterval(Double(step - 60) * 60 - 1), apps.map { app in
                AppUsage(
                    id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.appPath, mainPID: app.mainPID, startDate: app.startDate,
                    owner: app.owner, parts: app.parts.map {
                        .init(pid: $0.pid, name: $0.name, startDate: $0.startDate, cpuPercent: $0.cpuPercent * busy,
                              memoryBytes: UInt64(Double($0.memoryBytes) * (0.93 + 0.07 * x)), diskReadBytesPerSec: $0.diskReadBytesPerSec * busy,
                              diskWriteBytesPerSec: $0.diskWriteBytesPerSec * busy, energyWatts: $0.energyWatts * busy, gpuPercent: $0.gpuPercent)
                    })
            })
        }
    }

    /// A folder with an icon like those on the boards, with the clear edge that icons on macOS have.
    static func inventedIcon(_ name: String, in folder: URL) throws -> String {
        let looks: [String: (UInt32, UInt32, String)] = [
            "Xcode": (0x5AA5F7, 0x1E6FE0, "hammer"), "Safari": (0x54BCEB, 0x1788C9, "safari"), "Slack": (0xA25BC4, 0x6B2F8E, "bubble.left"),
            "Spotlight": (0x76838F, 0x4A5560, "magnifyingglass"), "Figma": (0xF47B5A, 0xD2432C, "pencil"),
            "Music": (0xF56A85, 0xD3264B, "music.note"), "Photos": (0xE9A948, 0xB87418, "sun.max"),
        ]
        let url = folder.appendingPathComponent("\(name).app")
        guard let look = looks[name], !FileManager.default.fileExists(atPath: url.path) else { return url.path }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let picture = ZStack {
            RoundedRectangle(cornerRadius: 104 * 0.96, style: .circular)
                .fill(LinearGradient(
                    colors: [Color(iStatsCore.RGBColor(rgb: look.0)), Color(iStatsCore.RGBColor(rgb: look.1))], startPoint: .top, endPoint: .bottom))
                .frame(width: 433, height: 433)
            Image(systemName: look.2).resizable().aspectRatio(contentMode: .fit).foregroundStyle(.white).frame(width: 230, height: 230)
        }.frame(width: 512, height: 512)
        let image = try XCTUnwrap(ImageRenderer(content: picture).nsImage)
        XCTAssertTrue(NSWorkspace.shared.setIcon(image, forFile: url.path))
        return url.path
    }

    // MARK: - The apps of the boards

    /// The apps of `appdata.js`, in folders that do not exist, so that no icon of this Mac appears.
    static func boardApps(at date: Date) -> [AppUsage] {
        typealias Kind = (name: String, count: Int, cpu: Double)
        func make(
            _ name: String, _ age: TimeInterval, cpu: Double, gigabytes: Double, gpu: Double, read: Double, write: Double, watts: Double,
            _ kinds: [Kind], isSystem: Bool = false, pid: Int32
        ) -> AppUsage {
            var next = pid
            var parts: [AppUsage.Part] = []
            for kind in kinds {
                for _ in 0..<kind.count {
                    let share = 1 / Double(kinds.reduce(0) { $0 + $1.count })
                    parts.append(.init(
                        pid: next, name: kind.name, startDate: date.addingTimeInterval(-age), cpuPercent: kind.cpu / Double(kind.count),
                        memoryBytes: UInt64(gigabytes * 1_073_741_824 * share), diskReadBytesPerSec: read * 1e6 * share,
                        diskWriteBytesPerSec: write * 1e6 * share, energyWatts: watts * share, gpuPercent: gpu * share))
                    next += 1
                }
            }
            return AppUsage(
                id: "com.example.\(name.lowercased())", name: name, bundleID: "com.example.\(name.lowercased())",
                appPath: isSystem ? "/System/Example/\(name).app" : "/Applications/Example/\(name).app", mainPID: pid,
                startDate: date.addingTimeInterval(-age), owner: isSystem ? .system : .user, parts: parts)
        }
        let hour = 3600.0, day = 86400.0
        return [
            make("Xcode", 3 * hour + 12 * 60, cpu: 182, gigabytes: 6.2, gpu: 0, read: 52, write: 9, watts: 4.1,
                 [("swift-frontend", 9, 148), ("Xcode", 1, 22), ("SourceKitService", 4, 12)], pid: 100),
            make("WindowServer", 6 * day, cpu: 46, gigabytes: 0.9, gpu: 7, read: 0, write: 0, watts: 0.2, [("WindowServer", 1, 46)], isSystem: true, pid: 200),
            make("Safari", 2 * day, cpu: 38, gigabytes: 3.1, gpu: 3, read: 1.2, write: 0.4, watts: 1.2,
                 [("Web pages", 19, 27), ("Safari", 1, 7), ("Networking", 3, 4)], pid: 300),
            make("Slack", 2 * day, cpu: 21, gigabytes: 1.3, gpu: 0, read: 0.2, write: 0.1, watts: 0.62, [("Slack Helper", 5, 17), ("Slack", 1, 4)], pid: 400),
            make("Spotlight", 6 * day, cpu: 12, gigabytes: 0.3, gpu: 0, read: 16, write: 2, watts: 0.05, [("mds_stores", 1, 9), ("mdworker", 4, 3)], isSystem: true, pid: 500),
            make("Figma", 5 * hour + 40 * 60, cpu: 9, gigabytes: 2.4, gpu: 12, read: 0, write: 0, watts: 0.08, [("Figma Helper", 6, 7), ("Figma", 2, 2)], pid: 600),
            make("Photos", 26 * 60, cpu: 6, gigabytes: 0.6, gpu: 0, read: 8, write: 1.1, watts: 0.02, [("photoanalysisd", 1, 4), ("Photos", 2, 2)], pid: 700),
            make("Music", hour + 5 * 60, cpu: 4, gigabytes: 0.5, gpu: 0, read: 0, write: 0, watts: 0.03, [("Music", 2, 4)], pid: 800),
        ]
    }

    static func boardDriver(_ apps: [AppUsage]? = nil) -> InstrumentGalleryTelemetryDriver {
        let driver = CutawayShellTests.coordinator()
        driver.preferences.byteUnitStandard = .si
        let sample = ProcessSample(skippedCount: 12, apps: apps ?? boardApps(at: Date()))
        // A panel asks for readings, and those must not be of this Mac.
        driver.coordinator.processReaderForTesting = { sample }
        driver.coordinator.updateProcessesForTesting(sample)
        return driver
    }
}
