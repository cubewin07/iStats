import XCTest
@testable import iStatsCore

final class FanCurveTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// 100 RPM more for each degree, starting with 2,000 at 50.
    private func curve(_ celsius: [Double], at date: Date? = nil) -> FanCurve {
        var curve = FanCurve()
        for heat in celsius { curve.record(celsius: heat, rpm: 2_000 + (heat - 50) * 100, at: date ?? now) }
        return curve
    }

    private func speed(_ curve: FanCurve, _ celsius: Double, _ range: ClosedRange<Double>? = FanCurveTests.thisMac) -> Double {
        curve.line(over: celsius...celsius, fanRange: range)[0].rpm
    }

    /// The fans of the Mac that this was built on.
    static let thisMac = 2_317.0...7_826.0

    func testAverageInStepsOfTwoDegrees() {
        var curve = curve([51, 53, 55, 57, 59])
        curve.record(celsius: 59.1, rpm: 3_100, at: now)
        XCTAssertEqual(speed(curve, 59), 3_000, accuracy: 1e-6, "Average of 2,900 and 3,100")
        XCTAssertEqual(speed(curve, 51), 2_100, accuracy: 1e-6)
    }

    func testFiveStepsOrFiveMinutesAreNeeded() {
        XCTAssertFalse(curve([50, 50.5, 51, 53, 55, 57]).isReady)
        XCTAssertTrue(curve([51, 53, 55, 57, 59]).isReady)
        var still = FanCurve()
        for second in stride(from: 0.0, to: 300, by: 2) { still.record(celsius: 58, rpm: 2_317, at: now.addingTimeInterval(second)) }
        XCTAssertFalse(still.isReady)
        still.record(celsius: 58, rpm: 2_317, at: now.addingTimeInterval(300))
        XCTAssertTrue(still.isReady, "A Mac that stays at one heat has learned what is usual there")
        var asleep = FanCurve()
        for hour in 0..<3 { asleep.record(celsius: 58, rpm: 2_317, at: now.addingTimeInterval(Double(hour) * 3_600)) }
        XCTAssertFalse(asleep.isReady, "A night is not a lesson")
    }

    func testWhatWasMeasured() {
        XCTAssertEqual(curve([51, 53, 55, 61, 63]).measured, [50...56, 60...64])
        XCTAssertEqual(FanCurve().measured, [])
    }

    /// The board's fan on the board's own curve: then the estimate is that curve.
    func testTheEstimateIsTheCurveOfTheBoard() {
        func board(_ celsius: Double) -> Double { 1_350 + 4_550 * FanCurve.boardShare(celsius) }
        for heat in stride(from: 25.0, through: 105, by: 5) {
            XCTAssertEqual(speed(FanCurve(), heat, nil), board(heat), accuracy: 1e-6)
            XCTAssertEqual(speed(FanCurve(), heat), 2_317 + 5_509 * FanCurve.boardShare(heat), accuracy: 1e-6)
        }
        var curve = FanCurve()
        for heat in stride(from: 45.0, through: 65, by: 2) { curve.record(celsius: heat, rpm: board(heat), at: now) }
        for heat in stride(from: 25.0, through: 105, by: 5) { XCTAssertEqual(speed(curve, heat, 1_350...5_900), board(heat), accuracy: 40, "\(heat)") }
    }

    /// Before the first measurement the line goes through the reading.
    func testTheFirstMinute() {
        let line = FanCurve().line(over: 58...58, fanRange: Self.thisMac, now: .init(celsius: 58, rpm: 2_317))
        XCTAssertEqual(line[0].rpm, 2_317, accuracy: 1e-6)
        let taught = curve([51, 53, 55, 57, 59])
        XCTAssertEqual(taught.line(over: 20...110, now: .init(celsius: 58, rpm: 9_000)), taught.line(over: 20...110), "Measured is measured")
    }

    /// Idle, warm, loud, falling, with holes, at rest, beyond its range, with and without a range.
    func testNeverAJumpNeverAFallNeverPastTheFan() {
        let lessons: [(String, [(Double, Double)])] = [
            ("idle", stride(from: 51.0, through: 69, by: 2).map { ($0, 2_317) }),
            ("slow at 90", stride(from: 51.0, through: 91, by: 2).map { ($0, 2_500) }),
            ("loud", stride(from: 71.0, through: 95, by: 2).map { ($0, 2_317 + 220 * ($0 - 71)) }),
            ("late fans", [(51, 4_000), (53, 3_500), (55, 3_600), (57, 2_900), (59, 3_000)]),
            ("holes", [(41, 2_317), (55, 2_500), (57, 2_600), (79, 5_000)]),
            ("rest", stride(from: 41.0, through: 59, by: 2).map { ($0, 0) }),
            ("too fast", stride(from: 81.0, through: 95, by: 2).map { ($0, 8_100) }), ("one", [(58, 2_317)]), ("none", []),
        ]
        for (name, lesson) in lessons {
            var curve = FanCurve()
            for (heat, rpm) in lesson { curve.record(celsius: heat, rpm: rpm, at: now) }
            for range in [Self.thisMac, nil] as [ClosedRange<Double>?] {
                let line = curve.line(over: 20...110, every: 0.1, fanRange: range)
                let speeds = lesson.map(\.1), scale = range ?? FanCurve.usualRange
                XCTAssertEqual(line.count, 901)
                for (from, to) in zip(line, line.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(to.rpm, from.rpm - 1e-6, "\(name): falls at \(to.celsius)")
                    XCTAssertLessThan(to.rpm - from.rpm, 90, "\(name): jumps at \(to.celsius)")
                }
                XCTAssertGreaterThanOrEqual(line[0].rpm, min(scale.lowerBound, speeds.min() ?? .infinity) - 1e-6, name)
                XCTAssertLessThanOrEqual(line[900].rpm, max(scale.upperBound, speeds.max() ?? 0) + 5, "\(name), rounded to 10")
            }
        }
    }

    func testIdleFansAreFlatWhereMeasuredAndRiseBeyond() {
        var curve = FanCurve()
        for heat in stride(from: 49.0, through: 69, by: 2) { curve.record(celsius: heat, rpm: 2_317, at: now) }
        for heat in [30.0, 49, 60, 69] { XCTAssertEqual(speed(curve, heat), 2_317, accuracy: 4) }
        XCTAssertGreaterThan(speed(curve, 85), 4_500)
        XCTAssertGreaterThan(speed(curve, 100), 7_000)
    }

    func testImpossibleReadingsAreIgnored() {
        var curve = FanCurve()
        for (heat, rpm) in [(Double.nan, 2_000.0), (.infinity, 2_000), (-10, 2_000), (400, 2_000), (50, -1), (50, .nan)] {
            curve.record(celsius: heat, rpm: rpm, at: now)
        }
        XCTAssertEqual(curve, FanCurve())
        XCTAssertEqual(curve.line(over: 30...90, every: 0), [])
    }

    func testAFanAtRestCounts() {
        var curve = FanCurve()
        for heat in [41.0, 43, 45, 47, 49] { curve.record(celsius: heat, rpm: 0, at: now) }
        XCTAssertEqual(speed(curve, 45), 0)
        XCTAssertEqual(speed(curve, 30), 0)
        XCTAssertGreaterThan(speed(curve, 90), 2_317)
    }

    func testCalmKeepsBothEndsAndTheLevel() {
        XCTAssertEqual(FanCurve.calm([1000, 2000, 1000, 2000, 1000]).first, 1000)
        XCTAssertEqual(FanCurve.calm([1000, 2000, 1000, 2000, 1010]).last, 1010)
        XCTAssertEqual(FanCurve.calm(Array(repeating: 1500, count: 20)), Array(repeating: 1500, count: 20))
        XCTAssertEqual(FanCurve.calm([]), [])
    }

    // MARK: - Steady heat

    func testAShortPeakHardlyMovesTheHeat() throws {
        var heat = SteadyHeat()
        for second in stride(from: 0.0, through: 120, by: 2) { heat.record((90...96).contains(second) ? 95 : 60, at: now.addingTimeInterval(second)) }
        XCTAssertTrue(heat.isSettled)
        XCTAssertEqual(try XCTUnwrap(heat.celsius), 64, accuracy: 1)
        for second in stride(from: 122.0, through: 180, by: 2) { heat.record(60, at: now.addingTimeInterval(second)) }
        XCTAssertEqual(try XCTUnwrap(heat.celsius), 60, accuracy: 1e-6)
    }

    /// Readings come faster while a panel is open.
    func testEachReadingCountsForAsLongAsItLasted() throws {
        var heat = SteadyHeat()
        for second in [0.0, 30] { heat.record(60, at: now.addingTimeInterval(second)) }
        for second in stride(from: 31.0, through: 60, by: 1) { heat.record(80, at: now.addingTimeInterval(second)) }
        XCTAssertEqual(try XCTUnwrap(heat.celsius), 70, accuracy: 0.5)
    }

    func testTheHeatStartsAgainAfterSleepAndAnotherClock() {
        for jump in [3_600.0, -3_600] {
            var heat = SteadyHeat()
            XCTAssertNil(heat.celsius)
            for second in stride(from: 0.0, through: 60, by: 6) { heat.record(80, at: now.addingTimeInterval(second)) }
            XCTAssertTrue(heat.isSettled)
            heat.record(40, at: now.addingTimeInterval(jump))
            XCTAssertEqual(heat.celsius, 40)
            XCTAssertFalse(heat.isSettled)
        }
        var slow = SteadyHeat()
        for minute in 0..<3 { slow.record(50, at: now.addingTimeInterval(Double(minute) * 60)) }
        XCTAssertTrue(slow.isSettled, "One reading a minute is enough")
    }

    // MARK: - Zones

    func testZonesFollowTheFansOwnRange() {
        // The board: 3,000 and 4,500 RPM for a fan of 1,350 to 5,900 RPM.
        let limits = FanNoiseZone.limits(minRPM: 1_350, maxRPM: 5_900)
        XCTAssertEqual(limits.audible, 3_000, accuracy: 1e-9)
        XCTAssertEqual(limits.loud, 4_500, accuracy: 1e-9)
        XCTAssertEqual(FanNoiseZone(rpm: 2_500, minRPM: 1_000, maxRPM: 4_000), .audible)
        XCTAssertEqual(FanNoiseZone(rpm: 3_100, minRPM: 1_000, maxRPM: 4_000), .loud)
    }

    func testZonesWithoutAUsableRange() {
        for (low, high) in [(nil, nil), (1_200, nil), (nil, 6_000), (5_000, 5_000), (6_000, 1_000)] as [(Int?, Int?)] {
            XCTAssertEqual(FanNoiseZone(rpm: 2_999, minRPM: low, maxRPM: high), .quiet)
            XCTAssertEqual(FanNoiseZone(rpm: 3_000, minRPM: low, maxRPM: high), .audible)
            XCTAssertEqual(FanNoiseZone(rpm: 4_500, minRPM: low, maxRPM: high), .loud)
        }
        XCTAssertNil(FanNoiseZone(rpm: .nan))
        XCTAssertNil(FanNoiseZone(rpm: -1))
    }
}
