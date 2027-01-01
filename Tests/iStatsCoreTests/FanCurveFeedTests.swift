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

    /// A minute at each of these, a reading every 6 seconds.
    private func feed(_ minutes: [(celsius: Double, rpm: Int)]) -> FanCurveFeed {
        var feed = FanCurveFeed()
        for step in 0..<minutes.count * 10 {
            let minute = minutes[step / 10], time = Double(step) * 6
            feed.record(thermal: thermal([30, minute.celsius], at: time), fan: fan([minute.rpm / 2, minute.rpm], at: time))
        }
        return feed
    }

    private func speed(_ feed: FanCurveFeed, _ celsius: Double) -> Double {
        feed.curve.line(over: celsius...celsius, fanRange: 2_317...7_826)[0].rpm
    }

    func testLearnsTheHottestReadingAndTheFastestFan() {
        let feed = feed([(61, 2_400), (61, 2_400)])
        XCTAssertEqual(feed.curve.measured, [60...62])
        XCTAssertEqual(speed(feed, 61), 2_400, accuracy: 0.001)
        XCTAssertEqual(feed.heat.celsius ?? 0, 61, accuracy: 0.001)
    }

    func testNothingIsLearnedBeforeTheHeatLastedAMinute() {
        XCTAssertEqual(feed([(61, 2_400)]).curve, FanCurve())
        XCTAssertEqual(feed([(61, 2_400)]).heat.celsius ?? 0, 61, accuracy: 0.001, "The marker has its place already")
    }

    /// Finding 5: peaks of a few seconds marked 90 to 100 degrees as measured at the idle speed.
    func testShortPeaksDoNotFlattenTheCurve() {
        var feed = FanCurveFeed()
        for step in 0..<600 {
            let time = Double(step) * 2, celsius = step % 30 < 4 ? 97.0 : 62
            feed.record(thermal: thermal([celsius], at: time), fan: fan([2_317], at: time))
        }
        XCTAssertLessThan(feed.curve.measured.last?.upperBound ?? 0, 72)
        XCTAssertEqual(speed(feed, 66), 2_317, accuracy: 5)
        XCTAssertGreaterThan(speed(feed, 90), 5_000, "The estimate, not a flat line")
    }

    /// Fans that really stay slow through ten hot minutes are shown slow.
    func testALongHotTimeStaysAsMeasured() {
        let feed = feed(Array(repeating: (60, 2_500), count: 3) + Array(repeating: (91, 2_500), count: 10))
        XCTAssertEqual(feed.curve.measured.last?.upperBound, 92)
        for heat in stride(from: 61.0, through: 91, by: 2) { XCTAssertEqual(speed(feed, heat), 2_500, accuracy: 0.001) }
        XCTAssertGreaterThan(speed(feed, 100), 2_500)
    }

    /// As seen on a real Mac: three hot minutes before the fans speed up. The line then goes where they stay, and the marker with it.
    func testFansThatAnswerLate() {
        let hot = feed(Array(repeating: (62, 2_317), count: 3) + Array(repeating: (97, 2_317), count: 3) + [(97, 3_300), (97, 4_300)] + Array(repeating: (97, 5_311), count: 6))
        XCTAssertEqual(speed(hot, 97), 5_311, accuracy: 300)
        XCTAssertEqual(speed(hot, 62), 2_317, accuracy: 5)
    }

    func testAFanThatStandsStillCounts() {
        XCTAssertEqual(speed(feed([(40, 0), (40, 0)]), 40), 0)
    }

    func testReadingsOfDifferentRoundsAreNotPaired() {
        var feed = FanCurveFeed()
        for step in 0..<11 { feed.record(thermal: thermal([60], at: Double(step) * 6), fan: nil) }
        // The fans answered first, so the temperature is still that of the round before.
        feed.record(thermal: thermal([60], at: 60), fan: fan([2_000], at: 66))
        XCTAssertEqual(feed.curve.measured, [])
        feed.record(thermal: thermal([60], at: 66.01), fan: fan([2_000], at: 66))
        XCTAssertEqual(feed.curve.measured, [60...62])
    }

    func testEachReadingCountsOnce() {
        var feed = feed([(61, 2_400), (61, 2_400)])
        let once = feed.curve
        feed.record(thermal: thermal([61], at: 114), fan: fan([2_400], at: 114))
        feed.record(thermal: thermal([80], at: 114.1), fan: fan([2_400], at: 114))
        feed.record(thermal: thermal([61], at: 114), fan: fan([5_000], at: 114.1))
        XCTAssertEqual(feed.curve, once)
    }

    func testNothingIsLearnedWithoutFansOrTemperature() {
        var feed = FanCurveFeed()
        feed.record(thermal: nil, fan: fan([2_000], at: 0))
        feed.record(thermal: thermal([40], at: 1), fan: nil)
        feed.record(thermal: thermal([40], at: 2), fan: fan([], at: 2))
        feed.record(thermal: thermal([], at: 3), fan: fan([2_000], at: 3))
        feed.record(thermal: thermal([40], at: 4, .unavailable(reason: "test")), fan: fan([2_000], at: 4))
        feed.record(thermal: thermal([40], at: 5), fan: fan([2_000], at: 5, .unavailable(reason: "test")))
        XCTAssertEqual(feed.curve, FanCurve())
    }

    func testGoesOnAfterTheClockWasSetBack() {
        var feed = feed([(41, 2_000), (41, 2_000)])
        for step in 0..<12 {
            let time = Double(step) * 6 - 3_600
            feed.record(thermal: thermal([51], at: time), fan: fan([2_500], at: time))
        }
        XCTAssertEqual(feed.curve.measured, [40...42, 50...52])
    }
}
