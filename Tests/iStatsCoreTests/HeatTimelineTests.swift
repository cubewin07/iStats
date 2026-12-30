import XCTest
@testable import iStatsCore

final class HeatTimelineTests: XCTestCase {

    /// The start of a minute.
    private let start = Date(timeIntervalSince1970: 1_700_000_040)
    private func at(_ minute: Double) -> Date { start.addingTimeInterval(minute * 60) }

    private func heat(_ values: [Double?]) -> [ChartPoint] {
        values.enumerated().compactMap { index, value in
            value.map { ChartPoint(timestamp: at(Double(index) + 0.5).timeIntervalSince1970, value: $0) }
        }
    }

    /// Cool for 15 minutes, 10 degrees hotter over the next five, then steady.
    private var rising: [Double?] { (0..<30).map { 48 + min(10, max(0, Double($0) - 14) * 2) } }

    private func history(xcodeFrom: Int, others: Double = 20, gaps: Range<Int> = 0..<0) -> AppHistory {
        TestApps.history(from: start, minutes: (0..<30).map { minute in
            gaps.contains(minute) ? nil : [
                TestApps.app("xcode", cpu: minute >= xcodeFrom ? 180 : 2),
                TestApps.app("server", cpu: others),
                TestApps.app("slack", cpu: 5)
            ]
        })
    }

    private func timeline(_ heat: [Double?], _ history: AppHistory, minutes: Int = 30, lanes: Int = 3) -> HeatTimeline? {
        HeatTimeline(heat: self.heat(heat), history: history, minutes: minutes, laneCount: lanes, at: at(29.9))
    }

    func testTheAppThatGotBusyJustBefore() throws {
        // The heat passes a fifth of the rise in minute 16.
        for minute in 14...16 {
            let rise = try XCTUnwrap(timeline(rising, history(xcodeFrom: minute))?.rise)
            XCTAssertEqual(rise.minute, 16)
            XCTAssertEqual(rise.date, at(16))
            XCTAssertEqual(rise.celsius, 10)
            XCTAssertEqual(rise.app?.name, "Xcode", "Busy from minute \(minute)")
        }
    }

    func testAnAppThatWasBusyEarlierOrLaterIsNotNamed() throws {
        for minute in [0, 5, 13, 17, 20] {
            let rise = try XCTUnwrap(timeline(rising, history(xcodeFrom: minute))?.rise)
            XCTAssertNil(rise.app, "Busy from minute \(minute)")
        }
    }

    func testNobodyIsNamedWhenTheTimeBeforeIsUnknown() throws {
        let rise = try XCTUnwrap(timeline(rising, history(xcodeFrom: 15, gaps: 0..<15))?.rise)
        XCTAssertNil(rise.app)
        XCTAssertNil(try XCTUnwrap(timeline(rising, AppHistory())?.rise).app)
    }

    func testSmallChangesAreNoRise() throws {
        let steady = (0..<30).map { 50 + Double($0 % 3) }
        XCTAssertNil(try XCTUnwrap(timeline(steady, history(xcodeFrom: 15))).rise)
        XCTAssertNil(try XCTUnwrap(timeline((0..<30).map { 80 - Double($0) }, history(xcodeFrom: 15))).rise, "Cooling down")
    }

    func testAJumpAcrossAGapIsNoRise() {
        var values: [Double?] = Array(repeating: 40, count: 30)
        for index in 10..<15 { values[index] = nil }
        for index in 15..<30 { values[index] = 70 }
        XCTAssertNil(HeatTimeline.largestRise(values).map(\.minute))
    }

    func testOneAxisWithGapsAndZeros() throws {
        var values = rising
        values[3] = nil
        let timeline = try XCTUnwrap(timeline(values, history(xcodeFrom: 15, gaps: 5..<7)))
        XCTAssertEqual(timeline.minutes.count, 30)
        XCTAssertEqual(timeline.minutes.first, start)
        XCTAssertNil(timeline.celsius[3])
        XCTAssertEqual(timeline.lanes.map(\.id), ["xcode", "server", "slack"])
        XCTAssertTrue(timeline.lanes.allSatisfy { $0.values.count == 30 && $0.values[5] == nil && $0.values[6] == nil })
        XCTAssertEqual(timeline.lanes[0].values[20], 180)
    }

    func testTheNamedAppAlwaysHasALane() throws {
        let timeline = try XCTUnwrap(timeline(rising, history(xcodeFrom: 15, others: 900), lanes: 1))
        XCTAssertEqual(timeline.rise?.app?.id, "xcode")
        XCTAssertEqual(timeline.lanes.map(\.id), ["xcode"])
    }

    func testWithoutHeatThereIsNoTimeline() {
        XCTAssertNil(timeline([], history(xcodeFrom: 15)))
        XCTAssertNil(timeline([.nan, .infinity], history(xcodeFrom: 15)))
        XCTAssertNil(timeline(rising, history(xcodeFrom: 15), minutes: 0))
    }

    func testGraphicsWork() throws {
        let history = TestApps.history(from: start, minutes: (0..<30).map { [TestApps.app("figma", gpu: $0 >= 15 ? 14 : 1)] })
        let timeline = HeatTimeline(heat: heat(rising), history: history, activity: .graphics, at: at(29.9))
        XCTAssertEqual(try XCTUnwrap(timeline?.rise).app?.name, "Figma")
    }
}
