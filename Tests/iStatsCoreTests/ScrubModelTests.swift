import XCTest
@testable import iStatsCore

final class ScrubModelTests: XCTestCase {

    /// Read every 2 seconds, with nothing between 8 and 20.
    private let points = [0.0, 2, 4, 6, 8, 20, 22, 24].map { ChartPoint(timestamp: $0, value: $0 * 10) }
    private let gap = 6.0

    private func pointing(at time: TimeInterval) -> ScrubModel {
        var model = ScrubModel()
        model.point(at: time, on: "cpu", points: points, longestGap: gap)
        return model
    }

    func testNowIsTheLastReading() {
        let model = ScrubModel()
        XCTAssertTrue(model.isNow)
        XCTAssertEqual(model.reading(in: points, longestGap: gap)?.value, 240)
        XCTAssertEqual(model.reading(in: points + [ChartPoint(timestamp: 26, value: .nan)], longestGap: gap)?.value, 240)
    }

    func testNearestReading() {
        XCTAssertEqual(pointing(at: 4.9).moment, 4)
        XCTAssertEqual(pointing(at: 5.1).moment, 6)
        XCTAssertEqual(pointing(at: 5).moment, 6, "Halfway, the later one")
        XCTAssertEqual(pointing(at: 4.9).reading(in: points, longestGap: gap)?.value, 40, "As stored, not from the curve")
    }

    func testEdges() {
        XCTAssertEqual(pointing(at: -50).moment, 0)
        XCTAssertEqual(pointing(at: 99).moment, 24)
        XCTAssertFalse(pointing(at: 99).isNow, "Only leaving returns to now")
    }

    func testGapsHaveNoReading() {
        let model = pointing(at: 14)
        XCTAssertEqual(model.moment, 14)
        XCTAssertNil(model.reading(in: points, longestGap: gap))
        XCTAssertEqual(pointing(at: 10.5).moment, 8, "Just beside the last reading before it")
    }

    func testAnotherSeriesShowsTheSameMoment() {
        let slow = [ChartPoint(timestamp: -10, value: 1), ChartPoint(timestamp: 20, value: 2)]
        XCTAssertEqual(pointing(at: 4).reading(in: slow, longestGap: 90)?.value, 1)
        XCTAssertEqual(pointing(at: 6).reading(in: slow, longestGap: 90)?.value, 2)
        XCTAssertNil(pointing(at: 6).reading(in: [], longestGap: 90))
    }

    func testLeaving() {
        var model = pointing(at: 4)
        model.leave("cpu")
        XCTAssertTrue(model.isNow)
        XCTAssertNil(model.chart)
    }

    func testMovingStraightToAnotherChart() {
        var model = pointing(at: 4)
        model.point(at: 6, on: "heat", points: points, longestGap: gap)
        model.leave("cpu")
        XCTAssertEqual(model.moment, 6)
        model.leave("heat")
        XCTAssertTrue(model.isNow)
    }

    func testAMomentThatHasLeftTheHistory() {
        XCTAssertNil(pointing(at: 0).reading(in: Array(points.suffix(3)), longestGap: gap))
    }

    func testArrowKeys() {
        var model = ScrubModel()
        model.step(by: 1, on: "cpu", points: points)
        XCTAssertTrue(model.isNow)
        model.step(by: -1, on: "cpu", points: points)
        XCTAssertEqual(model.moment, 22)
        model.step(by: -2, on: "cpu", points: points)
        XCTAssertEqual(model.moment, 8, "Across the gap")
        model.step(by: .min, on: "cpu", points: points)
        XCTAssertEqual(model.moment, 0)
        model.step(by: 7, on: "cpu", points: points)
        XCTAssertEqual(model.moment, 24)
        model.step(by: 1, on: "cpu", points: points)
        XCTAssertTrue(model.isNow)
    }

    func testArrowKeysFromInsideAGap() {
        var model = pointing(at: 14)
        model.step(by: -1, on: "cpu", points: points)
        XCTAssertEqual(model.moment, 8)
        model = pointing(at: 14)
        model.step(by: 1, on: "cpu", points: points)
        XCTAssertEqual(model.moment, 20)
    }

    func testMissingInput() {
        var model = ScrubModel()
        model.point(at: 4, on: "cpu", points: [], longestGap: gap)
        model.point(at: .nan, on: "cpu", points: points, longestGap: gap)
        model.step(by: -1, on: "cpu", points: [])
        XCTAssertEqual(model, ScrubModel())
        XCTAssertNil(model.reading(in: [], longestGap: gap))
    }
}
