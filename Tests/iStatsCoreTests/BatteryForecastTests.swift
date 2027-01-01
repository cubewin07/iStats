import XCTest
@testable import iStatsCore

final class BatteryForecastTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func sample(
        _ state: BatteryState? = .discharging, charge: Double? = 50, capacity: Int? = 8_000, volts: Double? = 12.5,
        milliamps: Double? = nil, hasBattery: Bool = true
    ) -> PowerSample {
        PowerSample(hasBattery: hasBattery, charge: charge, state: state, currentMaxCapacity: capacity,
                    voltageVolts: volts, amperageMilliAmps: milliamps)
    }

    /// Readings every 10 seconds up to now.
    private func draws(_ watts: Double, seconds: Int = 300) -> [ChartPoint] {
        stride(from: seconds, through: 0, by: -10).map { point(-Double($0), watts) }
    }

    private func point(_ seconds: TimeInterval, _ watts: Double) -> ChartPoint {
        ChartPoint(timestamp: now.timeIntervalSince1970 + seconds, value: watts)
    }

    func testFiftyWattHoursAtTenWatts() throws {
        // 50% of 8,000 mAh at 12.5 V is 50 Wh.
        let forecast = try XCTUnwrap(BatteryForecast(sample: sample(), draws: draws(10), at: now))
        XCTAssertEqual(forecast.energyWattHours, 50, accuracy: 1e-9)
        XCTAssertEqual(forecast.timeToEmpty, 5 * 3600, accuracy: 1e-6)
        let gained = try XCTUnwrap(forecast.timeGained(byRemoving: 3))
        XCTAssertEqual((gained / 60).rounded(), 129, "2 h 9 min")
        XCTAssertEqual(try XCTUnwrap(forecast.removing(watts: 3)).drawWatts, 7)
    }

    func testTheLineRunsFromNowToEmpty() throws {
        let forecast = try XCTUnwrap(BatteryForecast(sample: sample(), draws: draws(10), at: now))
        XCTAssertEqual(forecast.line.map(\.value), [50, 0])
        XCTAssertEqual(forecast.line[1].timestamp, now.timeIntervalSince1970 + 5 * 3600, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(forecast.charge(at: now)), 50)
        XCTAssertEqual(try XCTUnwrap(forecast.charge(at: now.addingTimeInterval(2.5 * 3600))), 25, accuracy: 1e-6)
        XCTAssertEqual(forecast.charge(at: now.addingTimeInterval(9 * 3600)), 0)
        XCTAssertNil(forecast.charge(at: now.addingTimeInterval(-1)), "The past was measured")
    }

    func testNoForecastWhileACharger() {
        for state in [BatteryState.charging, .charged, .acConnected, .unknown, nil] {
            XCTAssertNil(BatteryForecast(sample: sample(state), draws: draws(10), at: now))
        }
    }

    func testMissingOrImpossibleInputGivesNil() {
        let bad = [
            sample(charge: nil), sample(charge: 0), sample(charge: -3), sample(charge: 140), sample(charge: .nan),
            sample(capacity: nil), sample(capacity: 0), sample(volts: nil), sample(volts: 0), sample(volts: .infinity),
            sample(hasBattery: false)
        ]
        for sample in bad { XCTAssertNil(BatteryForecast(sample: sample, draws: draws(10), at: now), "\(sample)") }
        for watts in [0, 0.99, -5, .nan, .infinity] {
            XCTAssertNil(BatteryForecast(sample: sample(), draws: draws(watts), at: now), "\(watts) W")
        }
        XCTAssertNil(BatteryForecast(sample: sample(), draws: [], at: now))
        XCTAssertNil(BatteryForecast(sample: sample(), draws: [point(-301, 10), point(5, 10)], at: now), "Too old, or ahead")
    }

    func testOnlyAReasonableShareCanBeRemoved() throws {
        let forecast = try XCTUnwrap(BatteryForecast(sample: sample(), draws: draws(20), at: now))
        XCTAssertNotNil(forecast.timeGained(byRemoving: 18))
        for watts in [18.01, 20, 25, 0, -1, .nan, .infinity] { XCTAssertNil(forecast.timeGained(byRemoving: watts), "\(watts)") }

        let small = try XCTUnwrap(BatteryForecast(sample: sample(), draws: draws(2), at: now))
        XCTAssertNil(small.timeGained(byRemoving: 1.5), "Under 1 W would be left")
    }

    func testAnOpenPanelDoesNotWeighMore() throws {
        // Four minutes at 10 W read every minute, then one at 20 W read every second.
        let slow = (0...4).map { point(-300 + 1 + Double($0) * 60, 10) }
        let fast = (1...59).map { point(-59 + Double($0), 20) }
        let draw = try XCTUnwrap(BatteryForecast.averageDraw(slow + fast, since: nil, at: now))
        XCTAssertEqual(draw, 12, accuracy: 0.1)
    }

    func testReadingsFromBeforeUnpluggingAreLeftOut() throws {
        let points = draws(60).filter { $0.timestamp < now.timeIntervalSince1970 - 30 } + draws(8, seconds: 20)
        let forecast = BatteryForecast(sample: sample(), draws: points, unplugged: now.addingTimeInterval(-25), at: now)
        XCTAssertEqual(try XCTUnwrap(forecast).drawWatts, 8, accuracy: 1e-9)
    }

    func testIfUnplugged() throws {
        let full = try XCTUnwrap(BatteryForecast.ifUnplugged(sample: sample(.charging), chargePercent: 100, draws: draws(10), at: now))
        XCTAssertEqual(full.timeToEmpty, 10 * 3600, accuracy: 1e-6)
        XCTAssertEqual(BatteryForecast.ifUnplugged(sample: sample(.charged), draws: draws(10), at: now)?.chargePercent, 50)
        XCTAssertNil(BatteryForecast.ifUnplugged(sample: sample(.discharging), draws: draws(10), at: now))
        XCTAssertNil(BatteryForecast.ifUnplugged(sample: sample(nil), draws: draws(10), at: now))
    }

    func testTimeToFull() throws {
        // 50 Wh are missing; 4,000 mA at 12.5 V is 50 W.
        let charging = sample(.charging, milliamps: 4_000)
        XCTAssertEqual(try XCTUnwrap(BatteryForecast.timeToFull(sample: charging)), 3600, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(BatteryForecast.timeToFull(sample: charging, batteryWatts: 25)), 7200, accuracy: 1e-6)

        XCTAssertNil(BatteryForecast.timeToFull(sample: sample(.charging)), "Unknown power")
        XCTAssertNil(BatteryForecast.timeToFull(sample: sample(.charging, milliamps: -500)), "Power leaves the battery")
        XCTAssertNil(BatteryForecast.timeToFull(sample: sample(.charging, charge: 100, milliamps: 4_000)))
        XCTAssertNil(BatteryForecast.timeToFull(sample: sample(.acConnected, milliamps: 4_000)), "On hold")
    }
}
