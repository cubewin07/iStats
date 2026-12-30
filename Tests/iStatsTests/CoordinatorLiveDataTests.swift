import Combine
import XCTest
@testable import iStats
@testable import iStatsCore

/// What the coordinator learns from every reading, also while panels are closed (Phase 10).
@MainActor
final class CoordinatorLiveDataTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeCoordinator() throws -> MetricsCoordinator {
        let name = "live-data-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return MetricsCoordinator(preferencesStore: PreferencesStore(userDefaults: defaults))
    }

    private func time(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    // MARK: - Charger

    private func power(_ batteryWatts: Double, at seconds: TimeInterval) -> MetricReading {
        .power(Sample(
            value: PowerSample(hasBattery: true, charge: 60, state: .charging,
                               charger: ChargerReading(sizeWatts: 30, batteryWatts: batteryWatts)),
            timestamp: time(seconds)))
    }

    func testChargerVerdictFollowsEveryPowerReading() throws {
        let coordinator = try makeCoordinator()
        XCTAssertNil(coordinator.chargerVerdict.verdict)
        coordinator.handleReadings([power(10, at: 0)])
        XCTAssertEqual(coordinator.chargerVerdict.verdict, .strongEnough)
        coordinator.handleReadings([power(-5, at: 10)])
        XCTAssertEqual(coordinator.chargerVerdict.verdict, .notYet)
        // One read at once, as when a panel opens, takes the other way in.
        coordinator.handleReading(power(-5, at: 40))
        coordinator.handleReadings([.unavailable(category: .power, reason: "test", timestamp: time(60))])
        XCTAssertEqual(coordinator.chargerVerdict.verdict, .notYet, "a failed reading changes nothing")
        coordinator.handleReadings([power(-5, at: 70)])
        XCTAssertEqual(coordinator.chargerVerdict.verdict, .tooWeak)
    }
}
