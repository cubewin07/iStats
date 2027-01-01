import XCTest
@testable import iStatsCore

/// Apps and their use, for tests that need an `AppHistory`.
enum TestApps {
    static func app(_ id: String, cpu: Double = 0, memory: UInt64 = 0, watts: Double = 0, gpu: Double = 0) -> AppUsage {
        AppUsage(id: id, name: id.capitalized, mainPID: 1, parts: [
            .init(pid: 1, name: id, cpuPercent: cpu, memoryBytes: memory, energyWatts: watts, gpuPercent: gpu)
        ])
    }

    /// One reading in the middle of each minute, covering all of it. Nil is a minute without a reading.
    static func history(from start: Date, minutes: [[AppUsage]?]) -> AppHistory {
        var history = AppHistory()
        for (index, apps) in minutes.enumerated() {
            guard let apps else { continue }
            history.record(apps, at: start.addingTimeInterval(Double(index) * 60 + 30), seconds: 60)
        }
        return history
    }
}

final class AppStackTests: XCTestCase {

    /// The start of a minute.
    private let start = Date(timeIntervalSince1970: 1_700_000_040)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func history(_ readings: [[String: Double]]) -> AppHistory {
        var history = AppHistory()
        for (index, reading) in readings.enumerated() {
            history.record(reading.map { TestApps.app($0.key, cpu: $0.value) }, at: at(Double(index) * 2 + 2), seconds: 2)
        }
        return history
    }

    func testTopThreeAndEverythingElse() throws {
        let history = history([
            ["a": 100, "b": 50, "c": 30, "d": 10, "e": 5],
            ["a": 80, "c": 40, "d": 10]
        ])
        let totals = [ChartPoint(timestamp: at(1).timeIntervalSince1970, value: 300),
                      ChartPoint(timestamp: at(2).timeIntervalSince1970, value: 200)]
        var tones = AppTones()
        let stack = try XCTUnwrap(AppStack.make(history: history, reading: .cpu, span: .minute, totals: totals, tones: &tones, at: at(5)))

        XCTAssertEqual(stack.layers.map(\.id), ["a", "c", "b"])
        XCTAssertEqual(stack.layers.map(\.tone), [0, 1, 2])
        XCTAssertEqual(stack.moments.count, 2)
        XCTAssertEqual(stack.moments[0].values, [100, 30, 50])
        XCTAssertEqual(stack.moments[0].everythingElse, 70, "The two totals in this time average 250")
        XCTAssertFalse(stack.moments[0].isElsePartial)
        XCTAssertEqual(stack.moments[1].values, [80, 40, 0])
        XCTAssertEqual(stack.moments[1].everythingElse, 10, "Without a total, the other apps are left")
        XCTAssertTrue(stack.moments[1].isElsePartial)
    }

    func testEverythingElseIsNeverNegative() throws {
        var tones = AppTones()
        let totals = [ChartPoint(timestamp: at(2).timeIntervalSince1970, value: 90)]
        let stack = try XCTUnwrap(AppStack.make(history: history([["a": 100]]), reading: .cpu, span: .minute, totals: totals, tones: &tones, at: at(3)))
        XCTAssertEqual(stack.moments[0].everythingElse, 0)
    }

    /// With every panel closed iStats reads the apps every 30 seconds. The minute must not have holes because of that.
    func testReadingsOverThirtySecondsFillTheMinute() throws {
        var history = AppHistory()
        for end in [0, 30] { history.record([TestApps.app("a", cpu: 50)], at: at(Double(end)), seconds: 30) }
        for end in stride(from: 32, through: 50, by: 2) { history.record([TestApps.app("a", cpu: 50)], at: at(Double(end)), seconds: 2) }
        var tones = AppTones()
        let stack = try XCTUnwrap(AppStack.make(history: history, reading: .cpu, span: .minute, tones: &tones, at: at(50)))
        let times = stack.moments.map(\.timestamp).filter { $0 > at(-10).timeIntervalSince1970 }
        let covered = zip(times, times.dropFirst()).filter { $1 - $0 <= 5 }.reduce(0) { $0 + $1.1 - $1.0 }
        XCTAssertGreaterThan(covered, 54, "90% of the width has a fill")
        XCTAssertEqual(stack.moments.allSatisfy { $0.values == [50] }, true)
    }

    func testNothingReadGivesNil() {
        var tones = AppTones()
        XCTAssertNil(AppStack.make(history: AppHistory(), reading: .cpu, span: .minute, tones: &tones, at: at(0)))
        XCTAssertNil(AppStack.make(history: history([["a": 1]]), reading: .cpu, span: .minute, tones: &tones, at: at(300)))
    }

    func testTonesStayWhenTheRankingChanges() throws {
        var tones = AppTones()
        XCTAssertEqual(tones.assign(["a", "b", "c"]), ["a": 0, "b": 1, "c": 2])
        XCTAssertEqual(tones.assign(["c", "a", "b"]), ["a": 0, "b": 1, "c": 2])
        XCTAssertEqual(tones.assign(["d", "c", "a"]), ["a": 0, "d": 1, "c": 2], "The newcomer takes the free tone")
        XCTAssertEqual(tones.assign(["c", "a"]), ["a": 0, "c": 2])
        XCTAssertEqual(tones.assign(["e", "b", "c"]), ["b": 1, "e": 0, "c": 2], "b has its tone back")
        XCTAssertEqual(tones.assign(["a", "b", "c", "d"]).count, 3)
    }

    func testAnHourCountsTheShareOfEachMinuteAndKeepsGaps() throws {
        var history = AppHistory()
        history.record([TestApps.app("a", cpu: 100), TestApps.app("b", cpu: 10)], at: at(30), seconds: 30)
        history.record([TestApps.app("b", cpu: 10)], at: at(59), seconds: 30)
        // Nothing in the second minute.
        history.record([TestApps.app("a", cpu: 60), TestApps.app("b", cpu: 10)], at: at(130), seconds: 10)
        var tones = AppTones()
        let stack = try XCTUnwrap(AppStack.make(history: history, reading: .cpu, span: .hour, tones: &tones, at: at(131)))

        XCTAssertEqual(stack.moments.count, 2)
        XCTAssertEqual(stack.layers.map(\.id), ["a", "b"])
        XCTAssertEqual(stack.moments[0].values, [50, 10], "a ran for half of the minute")
        XCTAssertEqual(stack.moments[1].values, [60, 10], "The running minute is not diluted")
        XCTAssertEqual(stack.moments[0].timestamp, at(30).timeIntervalSince1970)
    }

    func testReadingsFindTheirValue() throws {
        var history = AppHistory()
        history.record([AppUsage(id: "a", name: "a", mainPID: 1, parts: [
            .init(pid: 1, name: "a", cpuPercent: 1, memoryBytes: 2, diskReadBytesPerSec: 1, diskWriteBytesPerSec: 2, energyWatts: 4, gpuPercent: 5)
        ])], at: at(2), seconds: 2)
        let point = try XCTUnwrap(history["a"]?.recentPoints(at: at(3)).first)
        XCTAssertEqual(AppReading.allCases.map { $0.value(of: point) }, [1, 2, 3, 4, 5])
    }
}
