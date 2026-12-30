import XCTest
@testable import iStatsCore

final class SmoothCurveTests: XCTestCase {

    private let start = 1_700_000_000.0

    /// One value every 2 seconds. Nil is a lost reading.
    private func points(_ values: [Double?]) -> [ChartPoint] {
        values.enumerated().compactMap { index, value in
            value.map { ChartPoint(timestamp: start + Double(index) * 2, value: $0) }
        }
    }

    private func curve(_ values: [Double?], bucketSeconds: Double? = nil) -> SmoothCurve {
        SmoothCurve(points: points(values), longestGap: SmoothCurve.longestGap(interval: 2), bucketSeconds: bucketSeconds)
    }

    private func randomValues(_ count: Int, seed: UInt64) -> [Double] {
        var seed = seed
        return (0..<count).map { _ in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 40) / Double(1 << 24) * 100
        }
    }

    func testEveryReadingIsExactAlsoTheLast() throws {
        let values = randomValues(60, seed: 1)
        let run = try XCTUnwrap(curve(values).runs.first)
        XCTAssertEqual(run.segments.map(\.end.y), Array(values.dropFirst()))
        XCTAssertEqual(run.segments.last?.end.y, values.last)
        XCTAssertEqual(curve(values).height(at: start + 118), values.last)
        XCTAssertEqual(curve(values, bucketSeconds: 9).runs[0].segments.last?.end.y, values.last)
    }

    func testNoOvershootBetweenTwoReadings() {
        for seed in 1...20 {
            var x = 0.0
            let points = randomValues(50, seed: UInt64(seed)).enumerated().map { index, value in
                // Uneven distances, and stretches where nothing changes.
                x += index % 5 == 0 ? 0.1 : 7
                return LiveChartMath.Point2D(x: x, y: index % 7 < 2 ? 30 : value)
            }
            let segments = SmoothCurve.segments(points)
            XCTAssertEqual(segments.count, 49)
            for segment in segments {
                let range = min(segment.start.y, segment.end.y) - 1e-9...max(segment.start.y, segment.end.y) + 1e-9
                for step in 0...20 {
                    let x = segment.start.x + (segment.end.x - segment.start.x) * Double(step) / 20
                    let y = LiveChartMath.yPosition(atX: x, on: [segment])
                    XCTAssertTrue(range.contains(y ?? .nan), "\(String(describing: y)) outside of \(range)")
                }
            }
        }
    }

    func testNoKinks() {
        let points = [10.0, 12, 11, 95, 12, 40, 41, 80, 5, 5, 60].enumerated().map {
            LiveChartMath.Point2D(x: Double($0.offset) * ($0.offset > 5 ? 3 : 1), y: $0.element)
        }
        let segments = SmoothCurve.segments(points)
        for (left, right) in zip(segments, segments.dropFirst()) {
            let before = (left.end.y - left.control2.y) / (left.end.x - left.control2.x)
            let after = (right.control1.y - right.start.y) / (right.control1.x - right.start.x)
            XCTAssertEqual(before, after, accuracy: 1e-6)
        }
    }

    func testASingleSpikeStaysVisible() {
        var values = [Double](repeating: 3, count: 1_800)
        values[901] = 97
        values[1_203] = 0
        XCTAssertEqual(curve(values).height(at: start + 1_802), 97)
        let thin = curve(values, bucketSeconds: 60).runs[0]
        XCTAssertLessThanOrEqual(thin.points.count, 2 * 61 + 2)
        XCTAssertEqual(thin.points.map(\.value).max(), 97)
        XCTAssertEqual(thin.points.map(\.value).min(), 0, "A dip counts as much as a spike")
        XCTAssertEqual(thin.points.map(\.timestamp), thin.points.map(\.timestamp).sorted())
    }

    func testOldPartsKeepTheirShapeWhenThinned() {
        let values = randomValues(600, seed: 9)
        let first = curve(Array(values.prefix(500)), bucketSeconds: 20).runs[0].points
        let later = curve(values, bucketSeconds: 20).runs[0].points
        let settled = start + 960
        XCTAssertEqual(first.filter { $0.timestamp < settled }, later.filter { $0.timestamp < settled })
    }

    func testGapsStayGaps() {
        let curve = curve([10, 20, nil, nil, 30, nil, nil, nil, 40, 50])
        XCTAssertEqual(curve.runs.map { $0.points.map(\.value) }, [[10, 20, 30], [40, 50]], "6 s is no gap, 8 s is one")
        XCTAssertNil(curve.height(at: start + 12))
        XCTAssertNotNil(curve.height(at: start + 5))
        XCTAssertNil(curve.height(at: start - 1))
        XCTAssertNil(curve.height(at: start + 19))
    }

    func testAValueThatIsNotANumberIsAGap() {
        let curve = curve([10, 20, .nan, 30, .infinity, 50])
        XCTAssertEqual(curve.runs.map { $0.points.map(\.value) }, [[10, 20], [30], [50]])
        XCTAssertTrue(curve.runs[1].segments.isEmpty, "One reading alone is a dot")
        XCTAssertEqual(curve.height(at: start + 6), 30)
    }

    func testUnorderedAndRepeatedReadings() {
        let points = [(4.0, 3.0), (0, 1), (2, 2), (2, 7)].map { ChartPoint(timestamp: $0.0, value: $0.1) }
        let curve = SmoothCurve(points: points, longestGap: 6)
        XCTAssertEqual(curve.runs.map { $0.points.map(\.value) }, [[1, 7, 3]])
    }

    func testMissingInput() {
        XCTAssertTrue(curve([]).runs.isEmpty)
        XCTAssertTrue(curve([.nan, .nan]).runs.isEmpty)
        XCTAssertEqual(curve([5]).runs.count, 1)
        XCTAssertEqual(SmoothCurve(points: points([1, 2]), longestGap: .nan).runs.count, 2)
        XCTAssertTrue(SmoothCurve.segments([.init(x: 2, y: 1), .init(x: 1, y: 1)]).isEmpty)
        XCTAssertTrue(SmoothCurve.segments([.init(x: 1, y: 1), .init(x: 2, y: .nan)]).isEmpty)
        for bucket in [0, -1, Double.nan] {
            XCTAssertEqual(curve([1, 2, 3], bucketSeconds: bucket).runs[0].points.count, 3)
        }
    }
}
