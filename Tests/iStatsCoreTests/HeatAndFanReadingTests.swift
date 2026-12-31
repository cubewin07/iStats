import XCTest
@testable import iStatsCore

/// What the Temperature and Fans panels need beyond the curve and the timeline.
final class HeatAndFanReadingTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let midnight = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400))

    private func minute(_ minutes: Double, _ low: Double, _ high: Double) -> BucketPoint {
        BucketPoint(timestamp: midnight.timeIntervalSince1970 + minutes * 60 + 30, min: low, max: high, mean: (low + high) / 2)
    }

    // MARK: - Today

    func testTodayOnlyIfReadSinceMidnight() throws {
        let now = midnight.addingTimeInterval(20 * 3600)
        let whole = try XCTUnwrap(DayRange([minute(-1, 5, 99), minute(0, 47, 50), minute(680, 52, 71)], at: now, calendar: calendar))
        XCTAssertEqual(whole.range, 47...71, "Yesterday does not count")
        XCTAssertNil(whole.since)
        XCTAssertEqual(whole.words { _ in "?" }, "today")
        XCTAssertEqual(whole.highestAt, midnight.addingTimeInterval(680 * 60 + 30))

        let late = try XCTUnwrap(DayRange([minute(552, 48, 55)], at: now, calendar: calendar))
        XCTAssertEqual(late.since, midnight.addingTimeInterval(552 * 60))
        XCTAssertEqual(late.words { $0 == self.midnight.addingTimeInterval(552 * 60) ? "09:12" : "?" }, "since 09:12")
        // A Mac that slept over midnight was not read since then either.
        XCTAssertNotNil(DayRange([minute(-30, 40, 50), minute(5, 40, 50)], at: now, calendar: calendar)?.since)
        XCTAssertNil(DayRange([minute(-1, 5, 99)], at: now, calendar: calendar))
        XCTAssertNil(DayRange([], at: now, calendar: calendar))
    }

    func testTheReadingOnShowIsNeverOutsideTheRange() throws {
        let now = midnight.addingTimeInterval(3600)
        var day = try XCTUnwrap(DayRange([minute(0, 47, 60)], at: now, calendar: calendar))
        day.include(55, at: now)
        XCTAssertEqual(day.highestAt, midnight.addingTimeInterval(30))
        day.include(72, at: now)
        day.include(.nan, at: now)
        XCTAssertEqual(day.range, 47...72)
        XCTAssertEqual(day.highestAt, now)
        XCTAssertGreaterThan(DayRange.duration(at: now, calendar: calendar), 3600)
    }

    // MARK: - The speed of each fan

    func testEachFanKeepsAQuarterOfAnHour() {
        var log = FanSpeedLog()
        for second in 0..<1_200 {
            log.record(FanSample(fans: [FanReading(name: "Left", rpm: 2_000 + second), FanReading(name: "Right", rpm: 0)]), at: midnight.addingTimeInterval(Double(second)))
        }
        let left = log.points(ofFan: 0), last = midnight.timeIntervalSince1970 + 1_199
        XCTAssertTrue(zip(left, left.dropFirst()).allSatisfy { $1.timestamp - $0.timestamp >= 4.5 })
        XCTAssertLessThanOrEqual(left.first?.timestamp ?? last, last - FanSpeedLog.seconds)
        XCTAssertLessThanOrEqual(left.count, FanSpeedLog.capacity)
        XCTAssertEqual(left.last?.value, 2_000 + (left.last!.timestamp - midnight.timeIntervalSince1970))
        XCTAssertTrue(log.points(ofFan: 1).allSatisfy { $0.value == 0 }, "Stopped is a speed")
        XCTAssertEqual(log.points(ofFan: 2), [])
        log.record(FanSample(fans: [FanReading(name: "Fan", rpm: 900)]), at: midnight.addingTimeInterval(1_200))
        XCTAssertEqual(log.points(ofFan: 0).map(\.value), [900], "Another set of fans begins again")
        XCTAssertEqual(log.points(ofFan: 1), [])
    }

    // MARK: - Why it is loud

    func testLoudNamesOnlyHotMinutesOfTheBusyApp() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 60))
        let history = TestApps.history(from: start, minutes: (0..<30).map { [TestApps.app("xcode", cpu: $0 < 20 ? 4 : 180, memory: 20_000_000)] })
        let now = start.addingTimeInterval(1_799), app = try XCTUnwrap(history["xcode"])
        func heat(hotFrom: Int, count: Int = 30) -> [ChartPoint] {
            (0..<count).map { ChartPoint(timestamp: start.timeIntervalSince1970 + Double($0) * 60 + 30, value: $0 < hotFrom ? 55 : 84) }
        }
        let busy = try XCTUnwrap(PanelSentences.busyMinutes(app.minutePoints(at: now), at: now))
        XCTAssertGreaterThan(busy, 8)
        XCTAssertEqual(PanelSentences.loudFans(heat: heat(hotFrom: 24), app: app, at: now)?.first, "Loud, after 6 hot")
        XCTAssertEqual(PanelSentences.loudFans(heat: heat(hotFrom: 24), app: app, at: now)?.second, "minutes of Xcode.")
        XCTAssertEqual(PanelSentences.loudFans(heat: heat(hotFrom: 0), app: app, at: now)?.first, "Loud, after \(busy) hot", "Not longer than it was busy")
        XCTAssertNil(PanelSentences.loudFans(heat: heat(hotFrom: 29), app: app, at: now), "One minute")
        XCTAssertNil(PanelSentences.loudFans(heat: heat(hotFrom: 30), app: app, at: now), "Not hot")
        XCTAssertNil(PanelSentences.loudFans(heat: heat(hotFrom: 0, count: 20), app: app, at: now), "Heat from ten minutes ago")
        XCTAssertNil(PanelSentences.loudFans(heat: heat(hotFrom: 0), app: nil, at: now))
    }

    func testTheHeatSentenceSaysWhen() {
        let start = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 60))
        let heat = (0..<30).map { ChartPoint(timestamp: start.timeIntervalSince1970 + Double($0) * 60, value: $0 < 15 ? 48 : 58) }
        let history = TestApps.history(from: start, minutes: (0..<30).map { [TestApps.app("xcode", cpu: $0 < 15 ? 0 : 180, memory: 20_000_000)] })
        let timeline = HeatTimeline(heat: heat, history: history, at: start.addingTimeInterval(1_799))
        let ago = 29 - (timeline?.rise?.minute ?? 0)
        XCTAssertEqual(
            PanelSentences.warmedUp(timeline, saysWhen: true), "Heat rose around the same time as Xcode got busy, \(ago) min ago.")
    }
}
