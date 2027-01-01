import XCTest
@testable import iStatsCore

final class ChargerPowerSplitTests: XCTestCase {
    private func split(_ arriving: Double?, mac: Double?, battery: Double?) -> ChargerPowerSplit? {
        ChargerReading(arrivingWatts: arriving, macWatts: mac, batteryWatts: battery).split
    }

    func testShowsBothPartsWhenTheReadingsAgree() {
        XCTAssertEqual(split(60, mac: 20, battery: 40)?.macWatts, 20)
        XCTAssertEqual(split(60, mac: 20, battery: 40)?.batteryWatts, 40)
        XCTAssertNotNil(split(16, mac: 16, battery: 0), "a full battery takes nothing")
    }

    func testHidesTheSplitBeyondTenPercent() {
        XCTAssertNotNil(split(60, mac: 20, battery: 34))
        XCTAssertNil(split(60, mac: 20, battery: 33.9))
        XCTAssertNotNil(split(60, mac: 20, battery: 46))
        XCTAssertNil(split(60, mac: 20, battery: 46.1))
    }

    func testAHelpingBatteryCountsAsPowerForTheMac() {
        XCTAssertEqual(split(30, mac: 42, battery: -12)?.batteryWatts, -12)
        XCTAssertNil(split(30, mac: 42, battery: 12))
    }

    func testMissingAndImpossibleValuesGiveNoSplit() {
        XCTAssertNil(split(nil, mac: 20, battery: 40))
        XCTAssertNil(split(60, mac: nil, battery: 40))
        XCTAssertNil(split(60, mac: 60, battery: nil))
        XCTAssertNil(split(0, mac: 0, battery: 0))
        XCTAssertNil(split(-5, mac: 0, battery: -5))
        XCTAssertNil(split(.nan, mac: 20, battery: 40))
        XCTAssertNil(split(.infinity, mac: .infinity, battery: 1))
        XCTAssertNil(split(60, mac: -10, battery: 70))
    }
}
