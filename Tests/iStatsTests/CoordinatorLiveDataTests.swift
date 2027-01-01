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
        for step in 0..<80 {
            let seconds = Double(step) * 6, celsius = 65.0, rpm = 2_400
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
        XCTAssertEqual(coordinator.fanCurve.measured, [64...66])
        XCTAssertEqual(coordinator.fanCurve.line(over: 65...65)[0].rpm, 2_400, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(coordinator.fanHeat.celsius), 65, accuracy: 0.001)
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

    // MARK: - Download

    private func network(_ total: UInt64, at seconds: TimeInterval) -> MetricReading {
        .network(Sample(value: NetworkSample(interfaces: [
            InterfaceThroughput(interfaceName: "en0", bytesInPerSec: 0, bytesOutPerSec: 0, totalBytesIn: total, totalBytesOut: 0)
        ], primaryInterface: "en0"), timestamp: time(seconds)))
    }

    func testFastestDownloadReachesTheConnectionVerdict() throws {
        let coordinator = try makeCoordinator()
        func video() -> ConnectionFitness.Verdict {
            ConnectionFitness(latencyMs: 10, lossPercent: 0, jitterMs: 1,
                              fastestDownload: coordinator.fastestDownload.bytesPerSecond).video4K
        }
        coordinator.handleReadings([network(0, at: 0)])
        XCTAssertEqual(video(), .notSeenYet)
        coordinator.handleReadings([network(9_000_000_000, at: 3_600)])
        XCTAssertEqual(video(), .notSeenYet, "the first reading after sleep does not count")
        coordinator.handleReadings([network(9_008_000_000, at: 3_602)])
        coordinator.handleReadings([network(9_008_000_000, at: 3_604)])
        XCTAssertEqual(coordinator.fastestDownload.bytesPerSecond, 4_000_000)
        XCTAssertEqual(video(), .good)
    }

    // MARK: - Cost

    /// Every view that watches the coordinator updates once per change, so there may be no more than before.
    func testNothingExtraIsPublished() throws {
        let coordinator = try makeCoordinator()
        func round(_ seconds: TimeInterval) -> [MetricReading] {
            [power(-5, at: seconds), thermal(60, at: seconds), fan([2_000], at: seconds), network(UInt64(seconds) * 1_000, at: seconds)]
        }
        coordinator.handleReadings(round(0))
        var changes = 0
        let watcher = coordinator.objectWillChange.sink { changes += 1 }
        coordinator.handleReadings(round(6))
        XCTAssertEqual(changes, 4, "one for each latest reading")
        withExtendedLifetime(watcher) {}
        XCTAssertNotNil(coordinator.fastestDownload.bytesPerSecond)
        XCTAssertNotNil(coordinator.fanHeat.celsius)
    }
}
