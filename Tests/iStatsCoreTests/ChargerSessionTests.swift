import XCTest
@testable import iStatsCore

final class ChargerSessionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private var tracker = ChargerSessionTracker()

    override func setUp() { tracker = ChargerSessionTracker() }

    private func date(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func onBattery(_ charge: Double?, at seconds: TimeInterval) {
        tracker.record(PowerSample(hasBattery: true, charge: charge, state: .discharging), at: date(seconds))
    }

    private func charging(_ charge: Double?, size: Double? = 65, name: String? = nil, arriving: Double? = nil, at seconds: TimeInterval) {
        let charger = ChargerReading(sizeWatts: size, name: name, arrivingWatts: arriving)
        tracker.record(PowerSample(hasBattery: true, charge: charge, state: .charging, charger: charger), at: date(seconds))
    }

    func testPluggedInAndUnplugged() throws {
        onBattery(40, at: 0)
        XCTAssertNil(tracker.current)
        charging(40, arriving: 30, at: 10)
        charging(55, arriving: 60, at: 20)
        charging(62, arriving: 45, at: 30)
        XCTAssertEqual(tracker.current?.pluggedInAt, date(10))
        XCTAssertEqual(tracker.current?.chargeAdded, 22)
        XCTAssertEqual(tracker.current?.highestWatts, 60)
        XCTAssertNil(tracker.current?.unpluggedAt)
        XCTAssertNil(tracker.last)

        onBattery(61, at: 40)
        XCTAssertNil(tracker.current)
        let last = try XCTUnwrap(tracker.last)
        XCTAssertEqual(last.unpluggedAt, date(40))
        XCTAssertEqual(last.chargeAdded, 22, "what the battery lost afterwards does not count")

        charging(50, at: 100)
        XCTAssertEqual(tracker.current?.pluggedInAt, date(100))
        XCTAssertEqual(tracker.current?.chargeAdded, 0)
        XCTAssertEqual(tracker.last, last)
    }

    func testConnectedBeforeLaunchHasAnUnknownStart() {
        charging(80, at: 0)
        charging(85, at: 10)
        XCTAssertNotNil(tracker.current)
        XCTAssertNil(tracker.current?.pluggedInAt)
        XCTAssertEqual(tracker.current?.chargeAdded, 5)
        onBattery(85, at: 20)
        charging(85, at: 30)
        XCTAssertEqual(tracker.current?.pluggedInAt, date(30))
    }

    func testSwappedForAnother() {
        charging(80, at: 0)
        charging(82, size: 96, at: 10)
        XCTAssertEqual(tracker.last?.unpluggedAt, date(10))
        XCTAssertEqual(tracker.last?.charger.sizeWatts, 65)
        XCTAssertEqual(tracker.current?.charger.sizeWatts, 96)
        XCTAssertEqual(tracker.current?.pluggedInAt, date(10))
        XCTAssertEqual(tracker.current?.chargeAdded, 0)
    }

    func testDetailsThatArriveLaterAreTheSameCharger() {
        onBattery(50, at: 0)
        charging(50, size: nil, at: 10)
        charging(50, size: 65, name: "Desk", at: 12)
        charging(50, size: nil, at: 14)
        XCTAssertEqual(tracker.current?.pluggedInAt, date(10))
        XCTAssertEqual(tracker.current?.charger.label, "Desk")
        XCTAssertNil(tracker.last)
    }

    func testAReadingWithoutChargerDetailsChangesNothing() {
        charging(80, at: 0)
        let before = tracker
        tracker.record(PowerSample(hasBattery: true, charge: 80, state: .acConnected), at: date(10))
        tracker.record(PowerSample(hasBattery: false), at: date(20))
        XCTAssertEqual(tracker, before)
    }

    func testChargeNeverBelowZeroAndNilWhenUnknown() {
        charging(80, at: 0)
        charging(70, at: 10)
        XCTAssertEqual(tracker.current?.chargeAdded, 0, "a weak charger")
        tracker = ChargerSessionTracker()
        charging(nil, at: 0)
        XCTAssertNil(tracker.current?.chargeAdded)
        XCTAssertNil(tracker.current?.highestWatts)
    }
}
