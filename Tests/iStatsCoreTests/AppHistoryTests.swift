import XCTest
@testable import iStatsCore

final class AppHistoryTests: XCTestCase {

    /// The start of a minute.
    private let start = Date(timeIntervalSince1970: 1_700_000_040)

    private func app(
        _ id: String, path: String? = nil, cpu: Double = 0, memory: UInt64 = 0,
        read: Double = 0, write: Double = 0, watts: Double = 0, gpu: Double = 0
    ) -> AppUsage {
        AppUsage(id: id, name: id, appPath: path, mainPID: 1, parts: [
            .init(pid: 1, name: id, cpuPercent: cpu, memoryBytes: memory, diskReadBytesPerSec: read,
                  diskWriteBytesPerSec: write, energyWatts: watts, gpuPercent: gpu)
        ])
    }

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    // MARK: - Averages

    func testAMinuteIsTheAverageOfItsReadingsForAllFive() throws {
        var history = AppHistory()
        history.record([app("a", cpu: 10, memory: 1_000, read: 1, write: 2, watts: 1, gpu: 20)], at: at(10), seconds: 30)
        history.record([app("a", cpu: 30, memory: 3_000, read: 3, write: 4, watts: 3, gpu: 40)], at: at(40), seconds: 30)
        history.record([app("a", cpu: 99)], at: at(70), seconds: 30)

        let minutes = try XCTUnwrap(history["a"]).minutePoints(at: at(70))
        XCTAssertEqual(minutes.count, 2)
        XCTAssertEqual(minutes[0].timestamp, at(30).timeIntervalSince1970)
        XCTAssertEqual(minutes[0].seconds, 60)
        XCTAssertEqual(minutes[0].cpuPercent, 20)
        XCTAssertEqual(minutes[0].memoryBytes, 2_000)
        XCTAssertEqual(minutes[0].diskBytesPerSec, 5)
        XCTAssertEqual(minutes[0].energyWatts, 2)
        XCTAssertEqual(minutes[0].gpuPercent, 30)
        XCTAssertEqual(minutes[1].cpuPercent, 99)
        XCTAssertEqual(minutes[1].timestamp, at(70).timeIntervalSince1970, "Never ahead of the last reading")
    }

    /// One slow reading and many fast ones, as when a panel opens halfway through a minute.
    func testAReadingCountsForTheTimeItCovers() throws {
        var history = AppHistory()
        history.record([app("a", cpu: 0)], at: at(30), seconds: 30)
        for second in stride(from: 32.0, through: 58, by: 2) {
            history.record([app("a", cpu: 100)], at: at(second), seconds: 2)
        }
        let minute = try XCTUnwrap(history["a"]?.minutePoints(at: at(58)).first)
        XCTAssertEqual(minute.cpuPercent, 100 * 28 / 58, accuracy: 0.01)
    }

    func testAGapStaysAGap() throws {
        var history = AppHistory()
        history.record([app("a", cpu: 10), app("b", cpu: 5)], at: at(0), seconds: 30)
        history.record([app("b", cpu: 5)], at: at(60), seconds: 30)
        history.record([app("b", cpu: 5)], at: at(120), seconds: 30)
        history.record([app("a", cpu: 20), app("b", cpu: 5)], at: at(180), seconds: 30)

        let points = try XCTUnwrap(history["a"]).minutePoints(at: at(180))
        XCTAssertEqual(points.map(\.cpuPercent), [10, 20])
        XCTAssertEqual(points[1].timestamp - points[0].timestamp, 150, accuracy: 0.001)
        XCTAssertEqual(history["b"]?.minutePoints(at: at(180)).count, 4)
    }

    func testRecentPointsCoverTwoMinutesAndMinutesCoverAnHour() throws {
        var history = AppHistory()
        for second in stride(from: 0.0, through: 7200, by: 2) {
            history.record([app("a", cpu: second)], at: at(second), seconds: 2)
        }
        let a = try XCTUnwrap(history["a"])
        let recent = a.recentPoints(at: at(7200))
        XCTAssertEqual(recent.count, 60)
        XCTAssertEqual(recent.first?.cpuPercent, 7082)
        XCTAssertEqual(recent.last?.cpuPercent, 7200)
        let minutes = a.minutePoints(at: at(7200))
        XCTAssertTrue((60...61).contains(minutes.count), "\(minutes.count)")
        XCTAssertGreaterThan(try XCTUnwrap(minutes.first).timestamp, at(3600).timeIntervalSince1970)
    }

    func testBackgroundReadingsFillThirtyMinutes() {
        var history = AppHistory()
        for second in stride(from: 0.0, to: 1800, by: 30) {
            history.record([app("a", cpu: 5)], at: at(second), seconds: 30)
        }
        XCTAssertEqual(history["a"]?.minutePoints(at: at(1799)).count, 30)
    }

    func testReadingsWithoutADurationOrFromBeforeTheLastAreIgnored() {
        var history = AppHistory()
        history.record([app("a", cpu: 1)], at: at(60), seconds: 0)
        history.record([app("a", cpu: 1)], at: at(60), seconds: -5)
        XCTAssertTrue(history.apps.isEmpty)
        history.record([app("a", cpu: 1)], at: at(60), seconds: 30)
        history.record([app("a", cpu: 50)], at: at(0), seconds: 30)
        XCTAssertEqual(history["a"]?.minutePoints(at: at(60)).map(\.cpuPercent), [1])
    }

    // MARK: - Which apps are kept

    func testAtMostFortyAppsTheBusiestOnes() {
        var history = AppHistory()
        let apps = (1...100).map { app("app\($0)", cpu: Double($0)) }
        for minute in 0..<5 { history.record(apps, at: at(Double(minute) * 60), seconds: 60) }
        XCTAssertEqual(history.apps.count, AppHistory.appLimit)
        XCTAssertEqual(Set(history.apps.map(\.id)), Set((61...100).map { "app\($0)" }))
    }

    func testEachReadingKeepsItsOwnApps() {
        var history = AppHistory()
        var apps = (1...100).map { app("cpu\($0)", cpu: Double($0)) }
        apps += [app("memory", memory: 1), app("disk", write: 1), app("watts", watts: 0.1), app("gpu", gpu: 0.1)]
        history.record(apps, at: at(0), seconds: 30)
        for id in ["memory", "disk", "watts", "gpu", "cpu100"] { XCTAssertNotNil(history[id], id) }
        XCTAssertEqual(history.apps.count, AppHistory.appLimit)
    }

    func testBusyForAnHourOutranksOneShortPeakThatIsOver() {
        var history = AppHistory()
        let steady = (1...40).map { app("steady\($0)", cpu: 20) }
        history.record(steady, at: at(0), seconds: 30)
        history.record(steady + [app("peak", cpu: 300)], at: at(30), seconds: 30)
        XCTAssertNotNil(history["peak"], "A new busy app gets in at once")
        for reading in 2...20 { history.record(steady, at: at(Double(reading) * 30), seconds: 30) }
        XCTAssertNil(history["peak"])
        XCTAssertEqual(history.apps.count, AppHistory.appLimit)
    }

    func testAnAppIsForgottenAnHourAfterItWasLastSeen() {
        var history = AppHistory()
        history.record([app("a", cpu: 50), app("b", cpu: 1)], at: at(0), seconds: 30)
        history.record([app("b", cpu: 1)], at: at(3599), seconds: 30)
        XCTAssertNotNil(history["a"])
        history.record([app("b", cpu: 1)], at: at(3600), seconds: 30)
        XCTAssertNil(history["a"])
        XCTAssertNotNil(history["b"])
    }

    // MARK: - Identity

    func testAnAppThatRestartsKeepsItsHistory() {
        var history = AppHistory()
        let safari = "/Applications/Safari.app"
        history.record([app("com.apple.Safari", path: safari, cpu: 10)], at: at(0), seconds: 30)
        history.record([], at: at(60), seconds: 30)
        history.record([app("com.apple.Safari", path: safari, cpu: 20)], at: at(120), seconds: 30)
        XCTAssertEqual(history["com.apple.Safari"]?.minutePoints(at: at(120)).map(\.cpuPercent), [10, 20])
    }

    /// Goes through `ProcessRanking`, which gives the bundle ID to the older of two copies.
    func testTwoCopiesOfOneAppKeepTheirOwnHistoryWhenTheIDMoves() throws {
        let old = "/Applications/Xcode.app", beta = "/Applications/Xcode-beta.app", id = "com.apple.dt.Xcode"
        func copy(_ path: String, pid: Int32, startTime: UInt64, memory: UInt64) -> RawProcessSnapshot {
            RawProcessSnapshot(pid: pid, name: "Xcode", bundleID: id, totalCpuTimeNs: 0, physicalFootprintBytes: memory,
                               appPath: path, startTime: startTime, isMainProcess: true)
        }
        func usage(_ copies: [RawProcessSnapshot]) -> [AppUsage] {
            ProcessRanking.appUsage(currentSnapshots: copies, previousRecords: [:])
        }
        var history = AppHistory()
        history.record(usage([copy(old, pid: 1, startTime: 1, memory: 100), copy(beta, pid: 2, startTime: 2, memory: 200)]), at: at(0), seconds: 30)
        XCTAssertEqual(history[id]?.appPath, old)
        XCTAssertEqual(history[beta]?.appPath, beta)

        // The older one quits: the bundle ID now means the beta.
        history.record(usage([copy(beta, pid: 2, startTime: 2, memory: 210)]), at: at(60), seconds: 30)
        XCTAssertEqual(history[id]?.appPath, beta)
        XCTAssertEqual(history[id]?.minutePoints(at: at(60)).map(\.memoryBytes), [200, 210])
        XCTAssertEqual(history[old]?.minutePoints(at: at(60)).map(\.memoryBytes), [100])

        // It comes back as the younger one and continues where it stopped.
        history.record(usage([copy(beta, pid: 2, startTime: 2, memory: 220), copy(old, pid: 3, startTime: 3, memory: 110)]), at: at(120), seconds: 30)
        XCTAssertEqual(history[id]?.minutePoints(at: at(120)).map(\.memoryBytes), [200, 210, 220])
        XCTAssertEqual(history[old]?.minutePoints(at: at(120)).map(\.memoryBytes), [100, 110])
        XCTAssertEqual(Set(history.apps.map(\.id)).count, history.apps.count)
    }

    // MARK: - Size

    func testAFullHourStaysSmall() {
        XCTAssertEqual(MemoryLayout<AppHistory.Point>.stride, 32)
        func bytesInUse() -> Int {
            var statistics = malloc_statistics_t()
            malloc_zone_statistics(nil, &statistics)
            return Int(statistics.size_in_use)
        }
        let apps = (1...200).map {
            app("com.example.application\($0)", path: "/Applications/Example Application \($0).app", cpu: Double($0), memory: 1_000_000)
        }
        let before = bytesInUse()
        var history = AppHistory()
        // Every 10 seconds fills all minutes and, at the end, the recent readings.
        for second in stride(from: 0.0, to: 3600, by: 10) { history.record(apps, at: at(second), seconds: 10) }
        for second in stride(from: 3600.0, to: 3740, by: 2) { history.record(apps, at: at(second), seconds: 2) }
        let size = bytesInUse() - before
        print("AppHistory, \(history.apps.count) apps, one hour: \(size / 1024) KB")
        XCTAssertEqual(history.apps.count, 40)
        XCTAssertLessThan(size, 1_000_000)
    }
}
