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

    // MARK: - Fans

    private func thermal(_ celsius: Double, at seconds: TimeInterval) -> MetricReading {
        .thermal(Sample(value: ThermalSample(sensors: [
            SensorReading(name: "Battery", celsius: 30), SensorReading(name: "CPU Package", celsius: celsius)
        ]), timestamp: time(seconds)))
    }

    private func fan(_ rpm: [Int], at seconds: TimeInterval) -> MetricReading {
        .fan(Sample(value: FanSample(fans: rpm.map { FanReading(name: "Fan", rpm: $0) }), timestamp: time(seconds)))
    }

    func testFanCurveLearnsWhilePanelsAreClosed() throws {
        let coordinator = try makeCoordinator()
        for step in 0..<5 {
            let seconds = Double(step) * 6, celsius = 61 + Double(step) * 2, rpm = 2_000 + step * 200
            // The order in a batch does not matter, and the two may come in separate batches.
            switch step % 3 {
            case 0: coordinator.handleReadings([thermal(celsius, at: seconds), fan([1_000, rpm], at: seconds)])
            case 1: coordinator.handleReadings([fan([1_000, rpm], at: seconds), thermal(celsius, at: seconds)])
            default:
                coordinator.handleReadings([fan([1_000, rpm], at: seconds)])
                coordinator.handleReading(thermal(celsius, at: seconds))
            }
        }
        XCTAssertTrue(coordinator.fanCurve.isReady)
        XCTAssertEqual(coordinator.fanCurve.seenRange, 60...70)
        XCTAssertEqual(try XCTUnwrap(coordinator.fanCurve.speed(at: 65)).rpm, 2_400, accuracy: 0.001)
    }

    func testNoFanCurveOnAMacWithoutFansOrTemperatures() throws {
        let fanless = try makeCoordinator()
        fanless.handleReadings([thermal(60, at: 0), fan([], at: 0)])
        fanless.handleReadings([thermal(60, at: 6), .unavailable(category: .fan, reason: "test", timestamp: time(6))])
        XCTAssertEqual(fanless.fanCurve, FanCurve())

        let blind = try makeCoordinator()
        blind.handleReadings([.thermal(Sample(value: ThermalSample(pressure: .nominal), timestamp: time(0))), fan([2_000], at: 0)])
        XCTAssertEqual(blind.fanCurve, FanCurve())
    }
}
