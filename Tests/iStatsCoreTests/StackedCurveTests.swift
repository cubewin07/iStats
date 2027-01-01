import XCTest
@testable import iStatsCore

final class StackedCurveTests: XCTestCase {
    private func moments(_ values: [[Double]]) -> [StackedCurve.Moment] {
        values.enumerated().map { .init(timestamp: Double($0.offset), values: $0.element) }
    }

    /// With jumps and empty layers, where curves smoothed one by one do cross.
    func testLayersNeverCross() {
        var state: UInt64 = 7
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 40) / Double(1 << 24)
        }
        let values = (0..<200).map { _ in (0..<4).map { _ in next() < 0.4 ? 0 : pow(next(), 3) * 100 } }
        let run = StackedCurve(moments: moments(values), longestGap: 3).runs[0]
        XCTAssertEqual(run.edges.count, 4)
        for (lower, upper) in zip(run.edges, run.edges.dropFirst()) {
            for step in 0...(199 * 20) {
                let x = Double(step) / 20
                let low = LiveChartMath.yPosition(atX: x, on: lower) ?? .nan, high = LiveChartMath.yPosition(atX: x, on: upper) ?? .nan
                XCTAssertGreaterThanOrEqual(high, low - 1e-6, "at \(x)")
            }
        }
    }

    func testTheHighestEdgeIsTheTotalAtEveryReading() {
        let values = [[1.0, 2, 3], [4, 0, 1], [0, 0, 9], [2, 2, 2]]
        let run = StackedCurve(moments: moments(values), longestGap: 3).runs[0]
        for (index, segment) in run.edges[2].enumerated() {
            XCTAssertEqual(segment.start.y, values[index].reduce(0, +))
            XCTAssertEqual(segment.end.y, values[index + 1].reduce(0, +))
        }
        XCTAssertEqual(run.moments[1].total, 5)
    }

    /// The highest point drawn is one that was read.
    func testNoOvershoot() {
        let run = StackedCurve(moments: moments([[1, 1], [50, 0], [1, 60], [0, 1]]), longestGap: 3).runs[0]
        for segment in run.edges[1] {
            let highest = max(segment.start.y, segment.end.y), lowest = min(segment.start.y, segment.end.y)
            for control in [segment.control1, segment.control2] { XCTAssertTrue((lowest...highest).contains(control.y)) }
        }
    }

    func testGaps() {
        let read = [0.0, 1, 2, 10, 11, 12].map { StackedCurve.Moment(timestamp: $0, values: [$0 == 11 ? .nan : 1, 1]) }
        XCTAssertEqual(StackedCurve(moments: read, longestGap: 3).runs.map { $0.moments.map(\.timestamp) }, [[0, 1, 2], [10], [12]])
        XCTAssertTrue(StackedCurve(moments: [], longestGap: 3).runs.isEmpty)
        XCTAssertEqual(StackedCurve(moments: moments([[1, 2]]), longestGap: 3).runs[0].edges, [[], []])
    }
}
