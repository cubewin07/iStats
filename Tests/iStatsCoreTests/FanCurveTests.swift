import XCTest
@testable import iStatsCore

final class FanCurveTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let range = 1_200.0...7_200.0

    /// 100 RPM more for each degree, starting with 2,000 at 50.
    private func curve(_ celsius: [Double], at date: Date? = nil) -> FanCurve {
        var curve = FanCurve()
        for heat in celsius { curve.record(celsius: heat, rpm: 2_000 + (heat - 50) * 100, at: date ?? now) }
        return curve
    }

    func testAverageInStepsOfTwoDegrees() throws {
        var curve = curve([51, 53, 55, 57, 59])
        curve.record(celsius: 54.1, rpm: 2_900, at: now)
        XCTAssertEqual(curve.speed(at: 55), FanCurve.Speed(rpm: 2_700, isGuess: false), "Average of 2,500 and 2,900")
        XCTAssertEqual(try XCTUnwrap(curve.speed(at: 54)).rpm, 2_500, accuracy: 1e-9, "Halfway to 2,300 at 53")
    }

    func testFiveStepsAreNeeded() {
        let learning = curve([50, 50.5, 51, 53, 55, 57])
        XCTAssertFalse(learning.isReady)
        XCTAssertNil(learning.speed(at: 51))
        XCTAssertEqual(learning.line(over: 40...60), [])
        XCTAssertTrue(curve([51, 53, 55, 57, 59]).isReady)
        XCTAssertNil(FanCurve().seenRange)
    }

    func testBeyondWhatWasSeenIsAGuessOrUnknown() throws {
        let curve = curve([51, 53, 55, 57, 59])
        XCTAssertEqual(curve.seenRange, 50...60)
        XCTAssertNil(curve.speed(at: 75), "Without the fan's range")
        XCTAssertNil(curve.speed(at: 40))

        let hotter = try XCTUnwrap(curve.speed(at: 75, fanRange: range))
        XCTAssertTrue(hotter.isGuess)
        XCTAssertEqual(hotter.rpm, 2_900 + 15 * 100, accuracy: 1e-6)
        let hottest = try XCTUnwrap(curve.speed(at: 120, fanRange: range))
        XCTAssertEqual(hottest.rpm, 7_200, "Never faster than the fan can turn")
        let cooler = try XCTUnwrap(curve.speed(at: 20, fanRange: range))
        XCTAssertTrue(cooler.isGuess)
        XCTAssertEqual(cooler.rpm, 1_200)
    }

    func testEverySpeedOutsideTheSeenRangeIsMarked() throws {
        let curve = curve([51, 53, 55, 61, 63])
        let seen = try XCTUnwrap(curve.seenRange)
        for point in curve.line(over: 30...105, every: 0.5, fanRange: range) {
            if !seen.contains(point.celsius) { XCTAssertTrue(point.isGuess, "\(point.celsius)°") }
            XCTAssertTrue(point.rpm.isFinite && range.contains(point.rpm))
        }
        XCTAssertEqual(curve.speed(at: 58)?.isGuess, true, "Nothing was measured between 56° and 60°")
        XCTAssertEqual(curve.speed(at: 55.5)?.isGuess, false)
        XCTAssertEqual(curve.speed(at: 50.2)?.isGuess, false)
    }

    func testAFallingStretchDoesNotPromiseSlowerFans() throws {
        var curve = FanCurve()
        for (index, heat) in [51.0, 53, 55, 57, 59].enumerated() { curve.record(celsius: heat, rpm: 3_000 - Double(index) * 100, at: now) }
        XCTAssertEqual(try XCTUnwrap(curve.speed(at: 80, fanRange: range)).rpm, 2_600)
    }

    func testTheStretchUsedInTheLastHour() {
        var curve = curve([51, 53, 55, 57, 59, 61], at: now.addingTimeInterval(-7_200))
        curve.record(celsius: 55, rpm: 2_500, at: now.addingTimeInterval(-60))
        curve.record(celsius: 58, rpm: 2_800, at: now)
        XCTAssertEqual(curve.usedRange(since: now.addingTimeInterval(-3_600)), 54...60)
        XCTAssertNil(curve.usedRange(since: now.addingTimeInterval(1)))
        XCTAssertEqual(curve.seenRange, 50...62)
    }

    func testImpossibleReadingsAreIgnored() {
        var curve = FanCurve()
        for (heat, rpm) in [(Double.nan, 2_000.0), (.infinity, 2_000), (-10, 2_000), (400, 2_000), (50, -1), (50, .nan)] {
            curve.record(celsius: heat, rpm: rpm, at: now)
        }
        XCTAssertEqual(curve, FanCurve())
        let ready = self.curve([51, 53, 55, 57, 59])
        XCTAssertNil(ready.speed(at: .nan, fanRange: range))
        XCTAssertNil(ready.speed(at: 500, fanRange: range))
    }

    func testAFanAtRestCounts() {
        var curve = FanCurve()
        for heat in [41.0, 43, 45, 47, 49] { curve.record(celsius: heat, rpm: 0, at: now) }
        XCTAssertEqual(curve.speed(at: 45), FanCurve.Speed(rpm: 0, isGuess: false))
        XCTAssertEqual(curve.speed(at: 30, fanRange: range), FanCurve.Speed(rpm: 0, isGuess: true))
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
