import XCTest
@testable import iStatsCore

final class FanPlotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func curve(_ range: ClosedRange<Double>, rpm: (Double) -> Double = { 1000 + $0 * 40 }) -> FanCurve {
        var curve = FanCurve()
        for heat in stride(from: range.lowerBound, through: range.upperBound, by: 1) { curve.record(celsius: heat, rpm: rpm(heat), at: now) }
        return curve
    }

    private func fan(_ rpm: Int, _ low: Int? = 1200, _ high: Int? = 7200) -> FanReading { FanReading(name: "Fan", rpm: rpm, minRPM: low, maxRPM: high) }

    func testZonesFollowTheRangeOfTheFan() {
        let known = FanPlot(curve: FanCurve(), fans: [fan(2000, 1350, 5900)], celsius: nil)
        XCTAssertEqual(known.audible, 3000, accuracy: 0.01)
        XCTAssertEqual(known.loud, 4500, accuracy: 0.01)
        XCTAssertEqual(FanPlot(curve: FanCurve(), fans: [fan(2000)], celsius: nil).top, 7332, accuracy: 1)
        let unknown = FanPlot(curve: FanCurve(), fans: [fan(2000, nil, nil)], celsius: nil)
        XCTAssertEqual([unknown.audible, unknown.loud, unknown.top], [3000, 4500, 6000])
        XCTAssertNil(unknown.range)
        XCTAssertEqual(FanPlot(curve: FanCurve(), fans: [fan(2000, 0, 0), fan(2000, 5000, 100)], celsius: nil).top, 6000, "A range that cannot be true is none")
    }

    func testTheTopGrowsWithAFasterFan() {
        XCTAssertEqual(FanPlot(curve: FanCurve(), fans: [fan(13_100, nil, nil)], celsius: nil).top, 13_500)
        XCTAssertLessThanOrEqual(FanPlot(curve: FanCurve(), fans: [fan(7300)], celsius: nil).height(rpm: 7300), 1)
    }

    func testTheZonesDoNotJumpWhenAnotherFanBecomesTheFastest() {
        let slow = fan(2000, 1000, 5000), fast = fan(2100, 1500, 6000)
        let one = FanPlot(curve: FanCurve(), fans: [slow, fast], celsius: nil), other = FanPlot(curve: FanCurve(), fans: [fan(2200, 1000, 5000), fast], celsius: nil)
        XCTAssertEqual(one, other)
        XCTAssertEqual(one.range, 1000...6000)
    }

    /// The board's fan goes from 1,350 to 5,900 on a scale of 6,000. Every fan has that place, and so the zones have theirs.
    func testTheRangeOfEveryFanIsWhereTheBoardHasIt() {
        for (low, high) in [(1350, 5900), (2317, 7826), (1200, 7200), (0, 4000), (1900, 2300)] {
            let plot = FanPlot(curve: FanCurve(), fans: [fan(low, low, high)], celsius: 58)
            XCTAssertEqual(plot.height(rpm: Double(low)), 0.225, accuracy: 1e-6)
            XCTAssertEqual(plot.height(rpm: Double(high)), 5900.0 / 6000, accuracy: 1e-6)
            XCTAssertEqual(plot.height(rpm: plot.audible), 0.5, accuracy: 1e-6, "y 224")
            XCTAssertEqual(plot.height(rpm: plot.loud), 0.75, accuracy: 1e-6, "y 177")
            XCTAssertLessThanOrEqual(plot.height(rpm: Double(high) * 3), 1)
            XCTAssertEqual(plot.height(rpm: -1), 0)
        }
        let rest = FanPlot(curve: FanCurve(), fans: [fan(0, 2317, 7826)], celsius: 40)
        XCTAssertEqual(rest.height(rpm: 0), 0)
        XCTAssertEqual(rest.height(rpm: 2316.9), 0.225, accuracy: 0.001, "No jump where the fan starts")
        let unknown = FanPlot(curve: FanCurve(), fans: [fan(2000, nil, nil)], celsius: 58)
        XCTAssertEqual(unknown.height(rpm: 3000), 0.5, accuracy: 1e-6)
    }

    /// In the first minute everything is an estimate that goes through the reading.
    func testTheFirstMinute() throws {
        let plot = FanPlot(curve: FanCurve(), fans: [fan(2317, 2317, 7826)], celsius: 58)
        XCTAssertFalse(plot.isLearned)
        XCTAssertEqual(plot.stretches, [.init(celsius: 25...105, isGuess: true)])
        XCTAssertEqual(try XCTUnwrap(plot.speed(at: 58)).rpm, 2317, accuracy: 60, "Two pixels")
        XCTAssertTrue(FanPlot(curve: FanCurve(), fans: [], celsius: 58).line.isEmpty)
    }

    func testOnlyWhatWasSeenIsNoGuess() throws {
        for (low, high) in [(1200, 7200), (nil, nil)] as [(Int?, Int?)] {
            let plot = FanPlot(curve: curve(50...79), fans: [fan(2000, low, high)], celsius: 65)
            XCTAssertTrue(plot.isLearned)
            XCTAssertEqual(plot.stretches, [.init(celsius: 25...50, isGuess: true), .init(celsius: 50...80, isGuess: false), .init(celsius: 80...105, isGuess: true)])
            XCTAssertEqual(try XCTUnwrap(plot.speed(at: 65)).rpm, 3600, accuracy: 40)
            XCTAssertEqual(plot.speed(at: 65)?.isGuess, false)
            XCTAssertEqual(plot.speed(at: 95)?.isGuess, true)
        }
    }

    func testAHoleIsAnEstimate() {
        var learned = curve(50...55)
        for heat in 70...73 { learned.record(celsius: Double(heat), rpm: 3800, at: now) }
        XCTAssertEqual(FanPlot(curve: learned, fans: [fan(2000)], celsius: 60).stretches.map(\.isGuess), [true, false, true, false, true])
    }
}

final class PowerHourTests: XCTestCase {
    private let end = 1_000_000.0

    private func moments(_ minutes: [Int], cpu: Double? = 5, gpu: Double? = 2) -> [PowerMoment] {
        minutes.sorted(by: >).compactMap { PowerMoment(timestamp: end - Double($0) * 60, total: 10, cpu: cpu, gpu: gpu) }
    }

    func testAMomentNeedsATotal() {
        XCTAssertNil(PowerMoment(timestamp: end, total: nil, cpu: 5))
        XCTAssertNil(PowerMoment(timestamp: .nan, total: 5))
    }

    func testTheLayersAddUpToTheWholeMac() throws {
        let hour = PowerHour(moments: moments(Array(0...59)), end: end, longestGap: 180)
        let run = try XCTUnwrap(hour.runs.first)
        XCTAssertEqual(hour.runs.count, 1)
        XCTAssertEqual(run.edges.count, 3)
        XCTAssertEqual(try XCTUnwrap(run.edges[0].last).end.y, 5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(run.edges[2].last).end.y, 10, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(run.edges[2].last).end.x, 1, accuracy: 0.001)
        XCTAssertEqual(hour.maximum, 11.2, accuracy: 0.001)
    }

    func testAPartWithoutAReadingBelongsToTheRest() throws {
        let hour = PowerHour(moments: moments(Array(0...59), gpu: nil), end: end, longestGap: 180)
        XCTAssertEqual(try XCTUnwrap(hour.runs.first?.moments.last).values, [5, 0, 5])
    }

    func testAGapStaysEmpty() {
        XCTAssertEqual(PowerHour(moments: moments(Array(0...20) + Array(40...59)), end: end, longestGap: 180).runs.count, 2)
    }

    func testNothingRecorded() {
        let hour = PowerHour(moments: [], end: end, longestGap: 180)
        XCTAssertTrue(hour.runs.isEmpty)
        XCTAssertEqual(hour.maximum, 1)
    }
}
