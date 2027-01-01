import XCTest
@testable import iStatsCore

final class MemoryGrowthTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_700_000_040)

    /// One value per minute, in megabytes.
    private func growth(_ megabytes: [Double], silentFor silence: TimeInterval = 0) -> MemoryGrowth? {
        let points = megabytes.enumerated().map {
            ChartPoint(timestamp: start.timeIntervalSince1970 + Double($0.offset) * 60, value: $0.element * 1e6)
        }
        return MemoryGrowth(memory: points, at: start.addingTimeInterval(Double(max(0, megabytes.count - 1)) * 60 + silence))
    }

    private func ramp(_ from: Double, _ to: Double, minutes: Int) -> [Double] {
        (0...minutes).map { from + (to - from) * Double($0) / Double(minutes) }
    }

    func testAllLimits() throws {
        let grown = try XCTUnwrap(growth(ramp(1_000, 1_300, minutes: 20)))
        XCTAssertEqual(grown.bytes, 300e6, accuracy: 1)
        XCTAssertEqual(grown.seconds, 1_200)
        XCTAssertNil(growth(ramp(1_000, 1_299, minutes: 20)), "Under 300 MB")
        XCTAssertNil(growth(ramp(2_000, 2_390, minutes: 20)), "Under 20%")
        XCTAssertNil(growth(ramp(1_000, 3_000, minutes: 19)), "Under 20 minutes")
    }

    func testMemoryGivenBack() {
        XCTAssertNotNil(growth(ramp(1_000, 2_000, minutes: 25) + [1_801]))
        XCTAssertNil(growth(ramp(1_000, 2_000, minutes: 25) + [1_799]), "More than 10% below its highest")
    }

    func testAnAppThatQuitHasNoBadge() {
        XCTAssertNil(growth(ramp(1_000, 2_000, minutes: 25), silentFor: 151))
    }

    func testMissingInput() {
        XCTAssertNil(growth([]))
        XCTAssertNil(growth([5_000]))
        XCTAssertNil(growth(Array(repeating: .nan, count: 30)))
        XCTAssertNil(MemoryGrowth(points: [], openedAt: nil, at: start))
    }

    func testFromTheHistoryOfAnApp() throws {
        let history = TestApps.history(from: start, minutes: (0...30).map { minute in
            [TestApps.app("safari", memory: UInt64(2_000_000_000 + minute * 30_000_000))]
        })
        let date = start.addingTimeInterval(30 * 60 + 31)
        let points = try XCTUnwrap(history["safari"]).minutePoints(at: date)
        XCTAssertEqual(try XCTUnwrap(MemoryGrowth(points: points, openedAt: nil, at: date)).bytes, 900e6, accuracy: 1_000)
    }

    /// Opened within the hour, an app fills its memory and then holds it.
    func testStartingUpIsNotGrowth() throws {
        let filling = (0...50).map { min(2_000, 200 + Double($0) * 300) }
        func growth(_ megabytes: [Double], openedAfter minutes: Double?) -> MemoryGrowth? {
            let points = megabytes.enumerated().map { ChartPoint(timestamp: start.timeIntervalSince1970 + Double($0.offset) * 60, value: $0.element * 1e6) }
            return MemoryGrowth(
                memory: points, openedAt: minutes.map { start.addingTimeInterval($0 * 60) }, at: start.addingTimeInterval(Double(megabytes.count - 1) * 60))
        }
        XCTAssertNotNil(growth(filling, openedAfter: nil), "Without the time it was opened nobody can tell")
        XCTAssertNil(growth(filling, openedAfter: 0))
        // One that goes on growing after that has a badge, for the time since it settled.
        let growing = filling.enumerated().map { $0.element + max(0, Double($0.offset) - 10) * 30 }
        let grown = try XCTUnwrap(growth(growing, openedAfter: 0))
        XCTAssertEqual(grown.bytes, 1_200e6, accuracy: 1)
        XCTAssertEqual(grown.seconds, 40 * 60)
        // Opened again: what the copy before used does not count.
        XCTAssertNil(growth(Array(repeating: 100, count: 20) + Array(repeating: 2_000, count: 31), openedAfter: 19.5))
        // Settled, but not watched for long enough since.
        XCTAssertNil(growth(growing, openedAfter: 25))
        XCTAssertNotNil(growth(ramp(1_000, 2_000, minutes: 25), openedAfter: -600))
    }
}
