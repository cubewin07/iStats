import XCTest
@testable import iStatsCore

final class ChargerVerdictTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func sample(
        _ state: BatteryState?, charge: Double? = 58, battery watts: Double? = nil, milliamps: Double? = nil,
        size: Double? = 30, charger: Bool = true, hasBattery: Bool = true
    ) -> PowerSample {
        PowerSample(
            hasBattery: hasBattery, charge: charge, state: state, amperageMilliAmps: milliamps,
            charger: charger ? ChargerReading(sizeWatts: size, batteryWatts: watts) : nil
        )
    }

    private func verdict(_ sample: PowerSample) -> ChargerVerdict? {
        var tracker = ChargerVerdictTracker()
        tracker.record(sample, at: start)
        return tracker.verdict
    }

    /// The same reading again and again.
    private func verdict(
        _ sample: PowerSample, for seconds: Int, every interval: Int = 2, in tracker: inout ChargerVerdictTracker,
        from begin: TimeInterval = 0
    ) -> ChargerVerdict? {
        for second in stride(from: 0, through: seconds, by: interval) {
            tracker.record(sample, at: start.addingTimeInterval(begin + Double(second)))
        }
        return tracker.verdict
    }

    private var helping: PowerSample { sample(.acConnected, battery: -12.2) }

    func testChargerThatKeepsUp() {
        XCTAssertEqual(verdict(sample(.charging, battery: 52)), .strongEnough)
        XCTAssertEqual(verdict(sample(.charging)), .strongEnough, "Also without watts")
        XCTAssertEqual(verdict(sample(.charged, charge: 100, battery: 0)), .plenty(.full))
        XCTAssertEqual(verdict(sample(.acConnected, charge: 99.5)), .plenty(.full))
        XCTAssertEqual(verdict(sample(.acConnected, charge: 80, battery: 0)), .plenty(.onHold))
    }

    func testBatteryHelpingForTenSecondsIsNoVerdictYet() {
        var tracker = ChargerVerdictTracker()
        XCTAssertEqual(verdict(helping, for: 10, in: &tracker), .notYet)
        XCTAssertNil(tracker.verdict?.title)
        XCTAssertEqual(verdict(helping, for: 48, in: &tracker, from: 10), .notYet, "58 seconds")
        XCTAssertEqual(verdict(helping, for: 2, in: &tracker, from: 58), .tooWeak, "A minute")
    }

    func testBatteryHelpingForTwoMinutesIsTooWeak() {
        for interval in [1, 6, 30, 60] {
            var tracker = ChargerVerdictTracker()
            XCTAssertEqual(verdict(helping, for: 120, every: interval, in: &tracker), .tooWeak, "Every \(interval) s")
            XCTAssertEqual(tracker.verdict?.needsAttention, true)
        }
        var full = ChargerVerdictTracker()
        XCTAssertEqual(verdict(sample(.charged, charge: 100, battery: -5), for: 120, in: &full), .tooWeak)
    }

    func testOnlyTheCurrentIsKnown() {
        var tracker = ChargerVerdictTracker()
        XCTAssertEqual(verdict(sample(.acConnected, milliamps: -900), for: 120, in: &tracker), .tooWeak)
        XCTAssertEqual(verdict(sample(.acConnected, milliamps: -150)), .plenty(.onHold))
    }

    func testMeasuringErrorIsNotHelp() {
        var tracker = ChargerVerdictTracker()
        XCTAssertEqual(verdict(sample(.acConnected, battery: -0.4), for: 120, in: &tracker), .plenty(.onHold))
    }

    func testAPauseStartsTheMinuteAgain() {
        var tracker = ChargerVerdictTracker()
        _ = verdict(helping, for: 50, in: &tracker)
        XCTAssertEqual(verdict(sample(.charging, battery: 3), for: 2, in: &tracker, from: 52), .strongEnough)
        XCTAssertEqual(verdict(helping, for: 40, in: &tracker, from: 56), .notYet)
    }

    func testSleepAndAClockSetBackProveNothing() {
        var tracker = ChargerVerdictTracker()
        _ = verdict(helping, for: 10, in: &tracker)
        XCTAssertEqual(verdict(helping, for: 0, in: &tracker, from: 3_600), .notYet)
        XCTAssertEqual(verdict(helping, for: 0, in: &tracker, from: 1_800), .notYet)
    }

    func testAnotherChargerStartsAgain() {
        var tracker = ChargerVerdictTracker()
        XCTAssertEqual(verdict(helping, for: 120, in: &tracker), .tooWeak)
        let bigger = sample(.acConnected, battery: -12.2, size: 45)
        XCTAssertEqual(verdict(bigger, for: 0, in: &tracker, from: 122), .notYet)
    }

    func testUnplugging() {
        var tracker = ChargerVerdictTracker()
        _ = verdict(helping, for: 120, in: &tracker)
        let unplugged = sample(.discharging, battery: nil, charger: false)
        XCTAssertNil(verdict(unplugged, for: 0, in: &tracker, from: 122))
        XCTAssertEqual(verdict(helping, for: 0, in: &tracker, from: 124), .notYet)
    }

    func testMissingAndImpossibleInput() {
        XCTAssertNil(ChargerVerdictTracker().verdict)
        XCTAssertNil(verdict(sample(nil, charger: false, hasBattery: false)))
        XCTAssertNil(verdict(sample(.charging, hasBattery: false)), "A desktop Mac")
        XCTAssertNil(verdict(sample(.discharging, charger: false)))
        XCTAssertEqual(verdict(sample(nil, charger: false)), .unknown)
        XCTAssertEqual(verdict(sample(.charging, charger: false)), .unknown, "Plugged in, but nothing known about it")
        XCTAssertEqual(verdict(sample(.unknown)), .unknown)
        XCTAssertEqual(verdict(sample(.discharging)), .unknown, "A charger, and no word on where power goes")
        XCTAssertEqual(verdict(sample(nil, battery: 20)), .strongEnough)
        XCTAssertEqual(verdict(sample(.acConnected, charge: nil)), .unknown)
        var tracker = ChargerVerdictTracker()
        XCTAssertEqual(verdict(sample(.acConnected, battery: .nan), for: 120, in: &tracker), .plenty(.onHold))
    }
}
