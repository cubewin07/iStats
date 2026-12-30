import XCTest
@testable import iStatsCore

final class HistorySeriesTests: XCTestCase {
    private func points(_ values: [Double], every step: Double = 1) -> [ChartPoint] {
        values.enumerated().map { ChartPoint(timestamp: Double($0.offset) * step, value: $0.element) }
    }

    func testThePinsAreReadingsOfTheSeries() throws {
        let series = points([4, 9, 1, 6, 9, 1, 5])
        let pins = try XCTUnwrap(HistoryPins(series))
        XCTAssertEqual(pins.lowest, series[2], "The first of two")
        XCTAssertEqual(pins.highest, series[1])
        XCTAssertEqual(pins.now, series[6])
        XCTAssertEqual(pins.average, 5)
        XCTAssertEqual(pins.nearAverage, series[6])
        XCTAssertNil(HistoryPins([]))
        XCTAssertNil(HistoryPins([ChartPoint(timestamp: 1, value: .nan)]))
        XCTAssertEqual(HistoryPins(points([3]))?.lowest, HistoryPins(points([3]))?.now)
    }

    func testAPauseIsABreakAndSlowReadingIsNot() {
        func breaks(_ times: [Double], interval: Double = 1) -> [Double] {
            HistorySeries.breaks(in: times.map { ChartPoint(timestamp: $0, value: 1) }, interval: interval)
        }
        XCTAssertEqual(breaks([0, 1, 2, 4, 5]), [], "One lost reading")
        XCTAssertEqual(breaks([0, 1, 2, 42, 43, 44]), [22], "A pause of 40 seconds")
        XCTAssertEqual(breaks([0, 1, 2, 8, 14, 20, 21]), [], "The panel was closed for a while")
        XCTAssertEqual(breaks([0, 1, 31, 61, 91, 92]), [], "Nobody was there")
        XCTAssertEqual(breaks([0, 1, 601, 1201, 1202]), [301, 901], "Too long for any pace")
        XCTAssertEqual(breaks([5]), [])
    }

    func testABreakIsEmptyInTheCurve() {
        let read = [0.0, 1, 2, 42, 43].map { ChartPoint(timestamp: $0, value: $0) }
        let curve = HistorySeries.curve(
            read, breaks: HistorySeries.breaks(in: read, interval: 1), longestGap: HistorySeries.longestGap, bucketSeconds: nil)
        XCTAssertEqual(curve.runs.map { $0.points.count }, [3, 2])
        XCTAssertNil(curve.height(at: 20))
        XCTAssertEqual(curve.height(at: 1), 1)
    }

    /// The last minute is still filling. The chart ends with the reading itself.
    func testALongRangeEndsWithTheLatestReading() {
        let buckets = [30.0, 90, 125].map { BucketPoint(timestamp: $0, min: 0, max: 9, mean: 5) }
        let latest = ChartPoint(timestamp: 125, value: 8)
        XCTAssertEqual(HistorySeries.minutes(buckets, latest: latest).map(\.value), [5, 5, 8])
        XCTAssertEqual(HistorySeries.minutes(buckets, latest: nil).count, 3)
    }

    func testTheNeighboursAreEnoughForThePointer() {
        let series = [0.0, 1, 2, 9, 10, 40, 41].map { ChartPoint(timestamp: $0, value: $0) }
        for time in stride(from: -3.0, through: 45, by: 0.25) {
            var all = ScrubModel(), near = ScrubModel()
            all.point(at: time, on: "", points: series, longestGap: 8)
            near.point(at: time, on: "", points: HistorySeries.near(time, in: series), longestGap: 8)
            XCTAssertEqual(all, near, "\(time)")
        }
        XCTAssertEqual(HistorySeries.near(3, in: []), [])
    }

    func testScalesAreRoundAndLargeEnough() {
        XCTAssertEqual(HistorySeries.top(20_500_000, least: 100_000), 30_000_000)
        XCTAssertEqual(HistorySeries.top(12, least: 100_000), 100_000)
        XCTAssertEqual(HistorySeries.top(50, of: [45, 60]), 60)
        XCTAssertGreaterThanOrEqual(HistorySeries.top(1234, of: [45, 60]), 1234)
    }
}
