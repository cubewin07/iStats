import XCTest
@testable import iStatsCore

final class PowerPanelReadingTests: XCTestCase {
    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
    /// 14:32 on a day in UTC.
    private let now = Date(timeIntervalSince1970: 1_798_588_800 + 14 * 3600 + 32 * 60)
    private func at(_ hour: Double) -> Date { Date(timeIntervalSince1970: 1_798_588_800 + hour * 3600) }
    private func bucket(_ hour: Double, _ low: Double, _ high: Double) -> BucketPoint {
        BucketPoint(timestamp: at(hour).timeIntervalSince1970 + 30, min: low, max: high, mean: (low + high) / 2)
    }
    private func clock(_ date: Date) -> String {
        let minutes = Int(date.timeIntervalSince1970 / 60) % 1440
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
    private func app(_ id: String, watts: Double, gpu: Double = 0, isSystem: Bool = false, pid: Int32 = 50) -> AppUsage {
        AppUsage(
            id: id, name: id, bundleID: "com.example.\(id)", appPath: isSystem ? "/System/Example/\(id).app" : "/Applications/\(id).app", mainPID: pid,
            startDate: at(0), owner: isSystem ? .system : .user, parts: [.init(pid: pid, name: id, energyWatts: watts, gpuPercent: gpu)])
    }

    // MARK: - The day

    func testTodayOnlySinceMidnight() throws {
        let day = try XCTUnwrap(PowerDay(minutes: [bucket(-1, 1, 99), bucket(0, 6, 8), bucket(9, 7, 41)], latest: 12.6, at: now, calendar: utc))
        XCTAssertEqual(day.range, 6...41, "Yesterday does not count")
        XCTAssertNil(day.since)
        XCTAssertEqual(day.words(clock: clock), "today")
        // The first minute of the day is enough.
        XCTAssertNil(try XCTUnwrap(PowerDay(minutes: [bucket(0, 6, 8)], latest: nil, at: now, calendar: utc)).since)
    }

    func testOtherwiseSinceTheFirstReading() throws {
        let day = try XCTUnwrap(PowerDay(minutes: [bucket(9.2, 7, 9), bucket(10, 9, 11)], latest: 12.6, at: now, calendar: utc))
        XCTAssertEqual(day.range, 7...12.6, "The number on show lies inside")
        XCTAssertEqual(day.words(clock: clock), "since 09:12")
    }

    func testADayWithoutReadings() {
        XCTAssertNil(PowerDay(minutes: [], latest: nil, at: now, calendar: utc))
        XCTAssertNil(PowerDay(minutes: [], latest: .nan, at: now, calendar: utc))
        XCTAssertEqual(PowerDay(minutes: [], latest: 9, at: now, calendar: utc)?.range, 9...9)
    }

    // MARK: - Full since

    private func charges(_ values: [(Double, Double)]) -> [ChartPoint] { values.map { ChartPoint(timestamp: at($0.0).timeIntervalSince1970, value: $0.1) } }

    func testFullSince() {
        let rising = charges([(9, 80), (9.5, 95), (10, 100), (10.4, 100), (10.8, 99.5)])
        XCTAssertEqual(BatteryDay.fullSince(rising, pluggedInAt: at(9), longestGap: 1800), at(10))
        XCTAssertNil(BatteryDay.fullSince(charges([(9, 100), (9.4, 80)]), pluggedInAt: nil, longestGap: 1800), "Not full now")
        XCTAssertNil(BatteryDay.fullSince(charges([(9, 100), (9.4, 100)]), pluggedInAt: nil, longestGap: 1800), "It was full before")
        XCTAssertNil(BatteryDay.fullSince(charges([(8, 90), (9, 100), (12, 100)]), pluggedInAt: nil, longestGap: 1800), "Nobody watched")
        XCTAssertEqual(BatteryDay.fullSince(charges([(9, 100), (9.3, 100), (9.6, 100)]), pluggedInAt: at(9.2), longestGap: 1800), at(9.2))
        XCTAssertNil(BatteryDay.fullSince([], pluggedInAt: at(9), longestGap: 1800))
    }

    // MARK: - Averages of the apps

    func testAnAppThatWasNotSeenUsedNothing() {
        var history = AppHistory()
        for minute in 0..<5 {
            let date = now.addingTimeInterval(Double(minute - 5) * 60 + 30)
            history.record([app("a", watts: 4)] + (minute < 2 ? [app("b", watts: 5)] : []), at: date, seconds: 60)
        }
        let average = history.averageWatts(at: now)
        XCTAssertEqual(average["a"] ?? 0, 4, accuracy: 0.01)
        XCTAssertEqual(average["b"] ?? 0, 2, accuracy: 0.6)
        XCTAssertLessThan(average["b"] ?? 9, 3)
        XCTAssertEqual(AppHistory().averageWatts(at: now), [:])
        XCTAssertEqual(history.minuteWatts(at: now).first?.value ?? 0, 9, accuracy: 0.01)
        XCTAssertEqual(history.watts(inMinuteOf: now.addingTimeInterval(-270).timeIntervalSince1970, at: now)["b"] ?? 0, 5, accuracy: 0.01)
    }

    // MARK: - Quitting

    private var forecast: BatteryForecast { BatteryForecast(energyWattHours: 70.6, drawWatts: 14.2, chargePercent: 78, date: now)! }
    private func gains(_ apps: [AppUsage], selecting selection: Set<String> = [], averages: [String: Double] = [:]) -> QuitGains {
        QuitGains(forecast: forecast, apps: apps, averages: averages, selection: selection, ownPID: 1234)
    }

    func testOnlyAppsThatMakeADifference() {
        let apps = [app("small", watts: 0.1), app("safari", watts: 1.2), app("window", watts: 3, isSystem: true), app("xcode", watts: 4.1), app("own", watts: 2, pid: 1234)]
        let rows = gains(apps).rows
        XCTAssertEqual(rows.map(\.app.name), ["xcode", "safari"], "Largest first, without macOS, iStats and what buys less than 5 minutes")
        for row in rows { XCTAssertGreaterThanOrEqual(row.seconds, QuitGains.leastSeconds) }
        XCTAssertEqual(PanelSentences.timeGained(rows[0].seconds), "+2 h 1 m")
        XCTAssertEqual(gains([1, 2, 3, 4, 5].map { app("a\($0)", watts: Double($0)) }).rows.map(\.watts), [5, 4, 3])
        XCTAssertEqual(gains(apps, averages: ["safari": 2]).rows.map(\.app.name), ["safari"], "An app that has only just started has no average")
    }

    func testSeveralAppsAreWorkedOutTogether() throws {
        let apps = [app("xcode", watts: 4.1), app("safari", watts: 1.2)]
        let both = gains(apps, selecting: Set(apps.map(\.key)))
        let together = try XCTUnwrap(both.without).timeToEmpty - forecast.timeToEmpty
        XCTAssertEqual(together, forecast.timeGained(byRemoving: 5.3) ?? 0, accuracy: 0.001)
        XCTAssertGreaterThan(together, both.rows.reduce(0) { $0 + $1.seconds } + 60, "Gains do not add up")
        XCTAssertNil(gains(apps).without)
    }

    func testNearlyEverythingHasNoForecast() {
        let apps = [app("a", watts: 9), app("b", watts: 6)]
        let one = gains(apps, selecting: [apps[0].key])
        XCTAssertNotNil(one.without)
        XCTAssertFalse(one.canAdd(one.rows[1]))
        XCTAssertTrue(one.canAdd(one.rows[0]))
        let both = gains(apps, selecting: Set(apps.map(\.key)))
        XCTAssertNil(both.without)
        XCTAssertEqual(both.selected, [], "What is not in the forecast is not named either")
    }

    func testMuchGraphicsIsSaid() {
        XCTAssertEqual(gains([app("figma", watts: 2, gpu: 12), app("xcode", watts: 4, gpu: 3)]).rows.map(\.usesMuchGraphics), [false, true])
    }

    // MARK: - If you unplug

    private func unplugged(_ charge: Double, _ watts: Double = 14.2) -> BatteryForecast {
        BatteryForecast(energyWattHours: 0.905 * charge, drawWatts: watts, chargePercent: charge, date: now)!
    }

    func testWhileCharging() throws {
        let rows = try XCTUnwrap(UnpluggedOutlook(now: unplugged(56), ahead: .fills(at: at(15.7333)), timeZone: utc.timeZone)).rows
        XCTAssertEqual(rows.map(\.moment), [.now, .later(at(15)), .whenFull(at(15.7333))])
        XCTAssertEqual(rows.map(\.chargePercent).first, 56)
        XCTAssertEqual(rows.map(\.chargePercent).last, 100)
        XCTAssertEqual(rows.map(\.emptyDate), rows.map(\.emptyDate).sorted())
        // Nearly full: nothing in between.
        XCTAssertEqual(UnpluggedOutlook(now: unplugged(97), ahead: .fills(at: at(14.7)), timeZone: utc.timeZone)?.rows.count, 2)
    }

    func testWhileFull() throws {
        let busy = try XCTUnwrap(UnpluggedOutlook(now: unplugged(100, 9.6), ahead: .stays, peak: (14, "Xcode", at(14)))).rows
        XCTAssertEqual(busy.map(\.moment), [.now, .busy(app: "Xcode", at: at(14))])
        XCTAssertEqual(busy[1].seconds / busy[0].seconds, 9.6 / 14, accuracy: 0.001)
        XCTAssertEqual(UnpluggedOutlook(now: unplugged(100, 9.6), ahead: .stays, peak: (10, nil, at(14)))?.rows.count, 1, "The same work")
        XCTAssertNil(UnpluggedOutlook(now: nil, ahead: .stays))
        XCTAssertEqual(UnpluggedOutlook(now: unplugged(58), ahead: .empties(at: at(20)))?.rows.map(\.moment), [.now])
    }

    func testTheAppBehindTheBusyMinute() {
        XCTAssertEqual(UnpluggedOutlook.appBehind(peak: ["a": 5, "b": 3], now: ["a": 4.8, "b": 0.5], difference: 3), "b")
        XCTAssertNil(UnpluggedOutlook.appBehind(peak: ["a": 5], now: ["a": 4.8], difference: 3), "Something else was busy")
        XCTAssertNil(UnpluggedOutlook.appBehind(peak: [:], now: [:], difference: 3))
    }

    func testAChargerThatWouldDo() {
        XCTAssertEqual(WeakChargerHelp.size(forMacWatts: 41.3, current: 30), 45)
        XCTAssertEqual(WeakChargerHelp.size(forMacWatts: 44, current: 45), 60)
        XCTAssertNil(WeakChargerHelp.size(forMacWatts: 200, current: 140))
        XCTAssertNil(WeakChargerHelp.size(forMacWatts: .nan, current: nil))
    }

    // MARK: - The hour without a battery

    func testTheStoreKeepsAnHourOfGraphicsWatts() {
        var store = MetricsStore()
        for minute in 0..<200 {
            let date = now.addingTimeInterval(Double(minute - 199) * 60)
            store.append(.gpu(Sample(value: GPUSample(utilization: 10, powerWatts: Double(minute)), timestamp: date)))
        }
        let kept = store.gpuWattMinutes.buckets(duration: 24 * 3600, bucketWidth: 60, referenceDate: now)
        XCTAssertEqual(kept.count, 63)
        XCTAssertEqual(kept.last?.mean, 199)
        store.clear(category: .gpu)
        XCTAssertTrue(store.gpuWattMinutes.buckets(duration: 24 * 3600, bucketWidth: 60, referenceDate: now).isEmpty)
    }

    func testTheHourLeavesOutTheMinuteGoingOn() {
        let totals = [bucket(14, 10, 12), bucket(14.5, 11, 13), bucket(14.5333, 90, 92)]
        let hour = PowerMoment.hour(
            totals: totals, cpu: [ChartPoint(timestamp: at(14).timeIntervalSince1970 + 5, value: 6)], gpu: [bucket(14.5, 1, 3)], at: now)
        XCTAssertEqual(hour.map(\.shares.totalWatts), [11, 12])
        XCTAssertEqual(hour.map(\.shares.cpuWatts), [6, nil], "Not read is not zero")
        XCTAssertEqual(hour.map(\.shares.gpuWatts), [nil, 2])
    }
}
