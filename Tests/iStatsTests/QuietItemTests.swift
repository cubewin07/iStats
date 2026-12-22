import XCTest
import AppKit
@testable import iStatsCore
@testable import iStats

@MainActor
final class QuietItemTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "test.istats.quiet.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testOnlyNewInstallsStartQuiet() {
        XCTAssertTrue(PreferencesStore(userDefaults: defaults).menuBarIsQuiet)

        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(true, forKey: PreferencesStore.Keys.hasCompletedOnboarding)
        XCTAssertFalse(PreferencesStore(userDefaults: defaults).menuBarIsQuiet, "Existing widgets must stay")
    }

    func testQuietItemReplacesWidgetsAndGivesThemBack() {
        let preferences = PreferencesStore(userDefaults: defaults)
        preferences.menuBarItems = [MenuBarItemConfig(category: .cpu, style: .text)]
        preferences.menuBarIsQuiet = false
        let controller = MenuBarController(preferences: preferences, coordinator: MetricsCoordinator(preferencesStore: preferences))
        defer { controller.statusItems.values.forEach(NSStatusBar.system.removeStatusItem) }
        XCTAssertEqual(Array(controller.statusItems.keys), ["cpu.text"])

        preferences.menuBarIsQuiet = true
        controller.syncStatusItems()
        XCTAssertEqual(Array(controller.statusItems.keys), [MenuBarController.quietStatusItemId])
        XCTAssertNotNil(controller.statusItems[MenuBarController.quietStatusItemId]?.button?.image)

        preferences.menuBarIsQuiet = false
        controller.syncStatusItems()
        XCTAssertEqual(Array(controller.statusItems.keys), ["cpu.text"])
    }

    func testNamesAProblemOnlyOnceItHasLastedAndThenGoesQuiet() {
        let preferences = PreferencesStore(userDefaults: defaults)
        let coordinator = MetricsCoordinator(preferencesStore: preferences)
        let start = Date().addingTimeInterval(-60)
        func cpu(_ usage: Double, at seconds: TimeInterval) -> QuietItem {
            let now = start.addingTimeInterval(seconds)
            coordinator.handleReadings([.cpu(Sample(
                value: CPUSample(totalUsage: usage, perCore: [usage], user: usage, system: 0, idle: 100 - usage),
                timestamp: now
            ))])
            return QuietItem.make(coordinator: coordinator, preferences: preferences, now: now)
        }
        XCTAssertEqual(cpu(10, at: 0).title, "")
        XCTAssertEqual(cpu(96, at: 2).title, "", "One busy reading is not a problem")
        for second in stride(from: 4.0, through: 12, by: 2) { _ = cpu(96, at: second) }
        let busy = cpu(96, at: 14)
        XCTAssertEqual(busy.title, "CPU 96%")
        XCTAssertEqual(busy.problem, .cpu)
        XCTAssertNil(cpu(10, at: 16).problem)
    }

    func testClickOpensTheProblemsCategory() {
        let preferences = PreferencesStore(userDefaults: defaults)
        let controller = MenuBarController(preferences: preferences, coordinator: MetricsCoordinator(preferencesStore: preferences))
        defer { controller.statusItems.values.forEach(NSStatusBar.system.removeStatusItem) }
        XCTAssertEqual(controller.destinationForConfigId(MenuBarController.quietStatusItemId), .overview)
    }

    func testLabelOutlineFitsAndIsReused() {
        let path = LabelOutline.path("CPU", fitting: 16)
        XCTAssertLessThanOrEqual(path.boundingBoxOfPath.width, 16)
        XCTAssertEqual(path.boundingBoxOfPath.midX, 0, accuracy: 0.01)
        XCTAssertTrue(path === LabelOutline.path("CPU", fitting: 16))
    }
}
