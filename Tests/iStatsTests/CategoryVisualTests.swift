import XCTest
@testable import iStatsCore
@testable import iStats

@MainActor
final class CategoryVisualTests: XCTestCase {
    func testSlowReadingsWaitOnlyWhileNoPanelIsOpen() {
        func interval(_ category: MetricCategory, _ refresh: TimeInterval, _ isOpen: Bool) -> TimeInterval {
            MetricsCoordinator.interval(for: category, refresh: refresh, isPanelOpen: isOpen)
        }
        XCTAssertEqual(interval(.thermal, 2, false), 6)
        XCTAssertEqual(interval(.thermal, 2, true), 2)
        XCTAssertEqual(interval(.fan, 10, false), 10, "Never faster than the refresh setting")
        XCTAssertEqual(interval(.cpu, 2, false), 2)
    }

    func testReadingsSlowDownWhileNobodyIsLooking() async throws {
        func interval(_ refresh: TimeInterval) -> TimeInterval {
            MetricsCoordinator.interval(for: .cpu, refresh: refresh, isPanelOpen: true, isUnattended: true)
        }
        XCTAssertEqual(interval(2), 30)
        XCTAssertEqual(interval(60), 60, "Never faster than the refresh setting")

        let suite = "test.istats.unattended.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let scheduler = SampleScheduler()
        let coordinator = MetricsCoordinator(
            scheduler: scheduler, store: MetricsStore(), preferencesStore: PreferencesStore(userDefaults: defaults)
        )
        coordinator.start()
        defer { coordinator.stop() }

        func waitForInterval(_ expected: TimeInterval) async throws {
            for _ in 0..<100 {
                if await scheduler.interval(for: .cpu) == expected { return }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("CPU interval never became \(expected)")
        }
        try await waitForInterval(2)
        coordinator.setUnattended(.displayAsleep, active: true)
        coordinator.setUnattended(.sessionInactive, active: true)
        try await waitForInterval(30)
        coordinator.setUnattended(.displayAsleep, active: false)
        XCTAssertEqual(coordinator.unattendedReasons, [.sessionInactive], "Still in the background")
        coordinator.setUnattended(.sessionInactive, active: false)
        try await waitForInterval(2)
    }

    func testOpeningAPanelRestoresTheRefreshRate() async throws {
        let suite = "test.istats.cadence.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let preferences = PreferencesStore(userDefaults: defaults)
        preferences.refreshInterval = 2
        let scheduler = SampleScheduler()
        let coordinator = MetricsCoordinator(scheduler: scheduler, store: MetricsStore(), preferencesStore: preferences)
        coordinator.start()
        defer { coordinator.stop() }

        func waitForInterval(_ expected: TimeInterval) async throws {
            for _ in 0..<100 {
                if await scheduler.interval(for: .thermal) == expected { return }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            XCTFail("Temperature interval never became \(expected)")
        }
        try await waitForInterval(6)
        coordinator.setPanelOpen(true)
        try await waitForInterval(2)
        coordinator.setPanelOpen(false)
        try await waitForInterval(6)
    }

    func testHeatSlotsFollowTheClock() {
        let now = Date()
        let points = [ChartPoint(timestamp: now.timeIntervalSince1970 - 35, value: 40),
                      ChartPoint(timestamp: now.timeIntervalSince1970 - 5, value: 60),
                      ChartPoint(timestamp: now.timeIntervalSince1970, value: 70)]
        XCTAssertEqual(CategoryVisual.heat(points: points, duration: 40, slots: 4, now: now), .heat([40, nil, nil, 65]))
    }

    func testMemorySharesAndDiskScale() {
        let sample = MemorySample(total: 100, used: 60, free: 10, wired: 20, compressed: 10, cached: 30, swapUsed: 0, pressure: .normal, appMemory: 30)
        XCTAssertEqual(CategoryVisual.memory(sample), .cells(app: 0.3, wired: 0.2, compressed: 0.1, cached: 0.3))
        XCTAssertEqual(CategoryVisual.activityHeight(0), 0)
        XCTAssertEqual(CategoryVisual.activityHeight(5_000_000_000), 1, accuracy: 0.001)
        XCTAssertEqual(CategoryVisual.latest([1, 2], 4), [nil, nil, 1, 2])
    }
}
