import XCTest
@testable import iStatsCore

final class FanPlotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func curve(_ range: ClosedRange<Double>, ago: TimeInterval = 7200, rpm: (Double) -> Double = { 1000 + $0 * 40 }) -> FanCurve {
        var curve = FanCurve()
        for heat in stride(from: range.lowerBound, through: range.upperBound, by: 1) { curve.record(celsius: heat, rpm: rpm(heat), at: now.addingTimeInterval(-ago)) }
        return curve
    }

    private func fan(_ rpm: Int, _ low: Int? = 1200, _ high: Int? = 7200) -> FanReading { FanReading(name: "Fan", rpm: rpm, minRPM: low, maxRPM: high) }

    func testZonesFollowTheRangeOfTheFan() {
        let known = FanPlot(curve: FanCurve(), fans: [fan(2000, 1350, 5900)], since: now)
        XCTAssertEqual(known.audible, 3000, accuracy: 0.01)
        XCTAssertEqual(known.loud, 4500, accuracy: 0.01)
        XCTAssertEqual(FanPlot(curve: FanCurve(), fans: [fan(2000)], since: now).top, 7500)
        let unknown = FanPlot(curve: FanCurve(), fans: [fan(2000, nil, nil)], since: now)
        XCTAssertEqual([unknown.audible, unknown.loud, unknown.top], [3000, 4500, 6000])
        XCTAssertNil(unknown.range)
        XCTAssertEqual(FanPlot(curve: FanCurve(), fans: [fan(2000, 0, 0), fan(2000, 5000, 100)], since: now).top, 6000, "A range that cannot be true is none")
    }

    func testTheTopGrowsWithAFasterFan() {
        XCTAssertEqual(FanPlot(curve: FanCurve(), fans: [fan(13_100, nil, nil)], since: now).top, 13_500)
        XCTAssertLessThanOrEqual(FanPlot(curve: FanCurve(), fans: [fan(7300)], since: now).height(rpm: 7300), 1)
    }

    func testTheZonesDoNotJumpWhenAnotherFanBecomesTheFastest() {
        let slow = fan(2000, 1000, 5000), fast = fan(2100, 1500, 6000)
        let one = FanPlot(curve: FanCurve(), fans: [slow, fast], since: now), other = FanPlot(curve: FanCurve(), fans: [fan(2200, 1000, 5000), fast], since: now)
        XCTAssertEqual(one, other)
        XCTAssertEqual(one.range, 1000...6000)
    }

    func testWithoutEnoughReadingsThereIsNoLine() {
        let plot = FanPlot(curve: curve(50...55), fans: [fan(2000)], since: now)
        XCTAssertTrue(plot.line.isEmpty)
        XCTAssertTrue(plot.stretches.isEmpty)
        XCTAssertNil(plot.used)
        XCTAssertNil(plot.speed(at: 52))
    }

    func testOnlyTheSeenStretchIsNoGuess() throws {
        let plot = FanPlot(curve: curve(50...80), fans: [fan(2000)], since: now)
        XCTAssertEqual(plot.stretches.map(\.isGuess), [true, false, true])
        XCTAssertEqual(try XCTUnwrap(plot.speed(at: 65)).rpm, 3600, accuracy: 40)
        XCTAssertEqual(plot.speed(at: 65)?.isGuess, false)
        XCTAssertEqual(plot.speed(at: 95)?.isGuess, true)
    }

    func testWithoutARangeNothingIsSaidBeyondWhatWasSeen() {
        let plot = FanPlot(curve: curve(50...80), fans: [fan(2000, nil, nil)], since: now)
        XCTAssertEqual(plot.stretches.map(\.isGuess), [false])
        XCTAssertNil(plot.speed(at: 95))
    }

    func testTheUsedStretchIsThatOfTheTimeAskedFor() {
        var learned = curve(40...90)
        for heat in 52...59 { learned.record(celsius: Double(heat), rpm: 3000, at: now) }
        XCTAssertEqual(FanPlot(curve: learned, fans: [fan(2000)], since: now.addingTimeInterval(-3600)).used, 52...60)
        XCTAssertNil(FanPlot(curve: curve(40...90), fans: [fan(2000)], since: now).used)
    }

    func testCalmKeepsBothEndsAndTheLevel() {
        XCTAssertEqual(FanPlot.calm([1000, 2000, 1000, 2000, 1000]).first, 1000)
        XCTAssertEqual(FanPlot.calm([1000, 2000, 1000, 2000, 1010]).last, 1010)
        XCTAssertEqual(FanPlot.calm(Array(repeating: 1500, count: 20)), Array(repeating: 1500, count: 20))
        XCTAssertEqual(FanPlot.calm([]), [])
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
