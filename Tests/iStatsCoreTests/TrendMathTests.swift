import XCTest
@testable import iStatsCore

final class TrendMathTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_000_000)

    private func points(_ values: [Double], every step: TimeInterval = 2.0) -> [TrendPoint] {
        values.enumerated().map { TrendPoint(date: origin.addingTimeInterval(Double($0.offset) * step), value: $0.element) }
    }

    // MARK: - Hover hit testing

    func testSampleIndexSnapsToNearestSampleInFullBuffer() {
        // 5 samples across 100pt: one every 25pt.
        XCTAssertEqual(TrendMath.sampleIndex(atX: 0, width: 100, count: 5, capacity: 5), 0)
        XCTAssertEqual(TrendMath.sampleIndex(atX: 12, width: 100, count: 5, capacity: 5), 0)
        XCTAssertEqual(TrendMath.sampleIndex(atX: 13, width: 100, count: 5, capacity: 5), 1)
        XCTAssertEqual(TrendMath.sampleIndex(atX: 100, width: 100, count: 5, capacity: 5), 4)
    }

    func testSampleIndexIgnoresBlankLeadingSpace() {
        // 2 of 5 samples: they sit at x = 75 and x = 100.
        XCTAssertNil(TrendMath.sampleIndex(atX: 20, width: 100, count: 2, capacity: 5))
        XCTAssertEqual(TrendMath.sampleIndex(atX: 74, width: 100, count: 2, capacity: 5), 0)
        XCTAssertEqual(TrendMath.sampleIndex(atX: 99, width: 100, count: 2, capacity: 5), 1)
    }

    func testSampleIndexClampsPastTrailingEdgeAndRejectsEmptyInput() {
        XCTAssertEqual(TrendMath.sampleIndex(atX: 140, width: 100, count: 5, capacity: 5), 4)
        XCTAssertNil(TrendMath.sampleIndex(atX: 50, width: 100, count: 0, capacity: 5))
        XCTAssertNil(TrendMath.sampleIndex(atX: 50, width: 0, count: 5, capacity: 5))
        XCTAssertNil(TrendMath.sampleIndex(atX: .nan, width: 100, count: 5, capacity: 5))
    }

    // MARK: - Window

    func testWindowDurationUsesTimestampsOnlyWhenFull() {
        // Recorded at 10s spacing, but the interval preference now says 2s.
        let full = points([1, 2, 3, 4], every: 10)
        XCTAssertEqual(TrendMath.windowDuration(points: full, capacity: 4, interval: 2), 30)
        XCTAssertEqual(TrendMath.windowDuration(points: Array(full.prefix(2)), capacity: 4, interval: 2), 8)
        XCTAssertEqual(TrendMath.windowDuration(points: [], capacity: 60, interval: 2), 120)
    }

    // MARK: - Statistics

    func testAverage() {
        XCTAssertNil(TrendMath.average([]))
        XCTAssertEqual(TrendMath.average(points([10, 20, 60]))!, 30, accuracy: 1e-9)
    }

    func testChangePerMinuteFollowsTimestamps() {
        // +1 per sample. At one sample every 2s that is +30/min; at 10s it is +6/min.
        let ramp = (0..<20).map(Double.init)
        XCTAssertEqual(TrendMath.changePerMinute(points(ramp, every: 2))!, 30, accuracy: 1e-9)
        XCTAssertEqual(TrendMath.changePerMinute(points(ramp, every: 10))!, 6, accuracy: 1e-9)
        XCTAssertEqual(TrendMath.changePerMinute(points(Array(repeating: 42, count: 12)))!, 0, accuracy: 1e-9)
    }

    func testChangePerMinuteNeedsTwoSeparateWindows() {
        XCTAssertNil(TrendMath.changePerMinute(points([1, 2, 3, 4, 5, 6, 7, 8, 9])))
        XCTAssertNil(TrendMath.changePerMinute([]))
        // Identical timestamps carry no elapsed time.
        XCTAssertNil(TrendMath.changePerMinute(points(Array(repeating: 1, count: 10), every: 0)))
    }

    // MARK: - Formatting

    func testFormatDuration() {
        XCTAssertEqual(TrendMath.formatDuration(0), "0s")
        XCTAssertEqual(TrendMath.formatDuration(-4), "0s")
        XCTAssertEqual(TrendMath.formatDuration(.infinity), "0s")
        XCTAssertEqual(TrendMath.formatDuration(44.6), "45s")
        XCTAssertEqual(TrendMath.formatDuration(120), "2 min")
        XCTAssertEqual(TrendMath.formatDuration(150), "2m 30s")
        XCTAssertEqual(TrendMath.formatDuration(3600), "1h")
        XCTAssertEqual(TrendMath.formatDuration(3900), "1h 5m")
    }
}
