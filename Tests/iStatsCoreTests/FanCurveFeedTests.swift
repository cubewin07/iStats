import XCTest
@testable import iStatsCore

final class FanCurveFeedTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func thermal(_ celsius: [Double], at seconds: TimeInterval, _ availability: Availability = .available) -> Sample<ThermalSample> {
        Sample(value: ThermalSample(sensors: celsius.map { SensorReading(name: "CPU", celsius: $0) }),
               timestamp: start.addingTimeInterval(seconds), availability: availability)
    }

    private func fan(_ rpm: [Int], at seconds: TimeInterval, _ availability: Availability = .available) -> Sample<FanSample> {
        Sample(value: FanSample(fans: rpm.map { FanReading(name: "Fan", rpm: $0) }),
               timestamp: start.addingTimeInterval(seconds), availability: availability)
    }

    /// Enough steps for an answer: 41, 43, 45, 47 and 49 degrees.
    private func taught() -> FanCurveFeed {
        var feed = FanCurveFeed()
        for step in 0..<5 {
            let time = Double(step) * 6
            feed.record(thermal: thermal([30, 41 + Double(step) * 2], at: time), fan: fan([1_000, 2_000 + step * 100], at: time))
        }
        return feed
    }

    func testLearnsTheHottestReadingAndTheFastestFan() throws {
        let curve = taught().curve
        XCTAssertTrue(curve.isReady)
        XCTAssertEqual(curve.seenRange, 40...50)
        XCTAssertEqual(try XCTUnwrap(curve.speed(at: 45)).rpm, 2_200, accuracy: 0.001)
    }

    func testAFanThatStandsStillCounts() {
        var feed = FanCurveFeed()
        feed.record(thermal: thermal([40], at: 0), fan: fan([0, 0], at: 0))
        XCTAssertNotNil(feed.curve.seenRange)
    }

    func testReadingsOfDifferentRoundsAreNotPaired() {
        var feed = FanCurveFeed()
        // The fans answered first, so the temperature is still that of the round before.
        feed.record(thermal: thermal([40], at: 0), fan: fan([2_000], at: 0.5))
        XCTAssertNil(feed.curve.seenRange)
        feed.record(thermal: thermal([60], at: 0.51), fan: fan([2_000], at: 0.5))
        XCTAssertEqual(feed.curve.seenRange, 60...62)
    }

    func testEachReadingCountsOnce() {
        var feed = FanCurveFeed()
        feed.record(thermal: thermal([40], at: 0), fan: fan([2_000], at: 0))
        let once = feed
        feed.record(thermal: thermal([40], at: 0), fan: fan([2_000], at: 0))
        feed.record(thermal: thermal([80], at: 0.1), fan: fan([2_000], at: 0))
        feed.record(thermal: thermal([40], at: 0), fan: fan([5_000], at: 0.1))
        XCTAssertEqual(feed, once)
    }

    func testNothingIsLearnedWithoutFansOrTemperature() {
        var feed = FanCurveFeed()
        feed.record(thermal: nil, fan: fan([2_000], at: 0))
        feed.record(thermal: thermal([40], at: 1), fan: nil)
        feed.record(thermal: thermal([40], at: 2), fan: fan([], at: 2))
        feed.record(thermal: thermal([], at: 3), fan: fan([2_000], at: 3))
        feed.record(thermal: thermal([40], at: 4, .unavailable(reason: "test")), fan: fan([2_000], at: 4))
        feed.record(thermal: thermal([40], at: 5), fan: fan([2_000], at: 5, .unavailable(reason: "test")))
        XCTAssertEqual(feed, FanCurveFeed())
    }

    func testGoesOnAfterTheClockWasSetBack() {
        var feed = FanCurveFeed()
        feed.record(thermal: thermal([40], at: 0), fan: fan([2_000], at: 0))
        feed.record(thermal: thermal([50], at: -3_600), fan: fan([2_500], at: -3_600))
        XCTAssertEqual(feed.curve.seenRange, 40...52)
    }
}
