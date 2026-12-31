import XCTest
@testable import iStatsCore

final class ResponseLogTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func sample(_ milliseconds: Double?, age: Double, loss: Double? = nil, isPathSatisfied: Bool = true) -> NetworkSample {
        NetworkSample(
            connectionHealth: NetworkConnectionHealth(
                status: .connected, reason: "", isPathSatisfied: isPathSatisfied, latencyMs: milliseconds, packetLossPercent: loss ?? (milliseconds == nil ? 12.5 : 0)),
            probe: NetworkProbeSnapshot(isReachable: milliseconds != nil, latencyMs: milliseconds, timestamp: now.addingTimeInterval(-age)))
    }

    private func log(_ checks: [(Double, Double?)]) -> ResponseLog {
        var log = ResponseLog()
        // Readings come more often than checks and repeat them.
        for (age, value) in checks { for _ in 0..<5 { log.record(sample(value, age: age)) } }
        return log
    }

    private func words(_ log: ResponseLog) -> String? { log.reading(at: now).sentence { "at-\(Int(self.now.timeIntervalSince($0)))" } }

    func testFiveMinutesWithOneSlowMoment() {
        let log = log(stride(from: 300.0, through: 0, by: -5).map { ($0, $0 == 75 ? 96 : 14) })
        let reading = log.reading(at: now)
        XCTAssertEqual(reading.checkCount, 61)
        XCTAssertEqual(words(log), "Nothing lost in 5 minutes. One slow moment at at-75, 96 ms.")
    }

    func testLossAndSeveralSlowMoments() {
        let log = log(stride(from: 120.0, through: 0, by: -5).map { ($0, $0 == 60 ? nil : [100, 95, 30].contains($0) ? 80 + $0 : 14) })
        XCTAssertEqual(words(log), "1 of 25 checks lost in 2 minutes. 2 slow moments, the slowest at at-100, 180 ms.", "Two answers in a row are one moment")
    }

    /// The panel was just opened: nobody watched the five minutes.
    func testItSaysHowLongItWatched() {
        XCTAssertNil(words(ResponseLog()))
        XCTAssertEqual(words(log([(0, 14)])), "Nothing lost in the last check.")
        XCTAssertEqual(words(log([(10, 14), (5, 14), (0, 14)])), "Nothing lost in the last 3 checks.")
        XCTAssertEqual(words(log([(10, 14), (5, nil), (0, 14)])), "1 of the last 3 checks lost.")
        XCTAssertEqual(log([(280, 14), (5, 14), (0, 14)]).reading(at: now).watchedSeconds, 5, "A gap is not watched")
    }

    func testAlwaysSlowIsNoSlowMoment() {
        XCTAssertTrue(log([(20, 190), (15, 200), (10, 210), (5, 230), (0, 200)]).reading(at: now).slowMoments.isEmpty)
        XCTAssertTrue(log([(20, 8), (15, 8), (10, 30), (5, 8)]).reading(at: now).slowMoments.isEmpty, "30 ms is quick enough")
    }

    func testWhatIsNoLostAnswer() {
        var log = ResponseLog()
        log.record(sample(nil, age: 10, loss: 100, isPathSatisfied: false))
        log.record(sample(nil, age: 5, loss: 0))
        XCTAssertEqual(log.reading(at: now).checkCount, 0, "No network, and a firewall that stops only the checks")
        for index in 0..<200 { log.record(sample(14, age: 1000 - Double(index) * 5)) }
        XCTAssertEqual(log.reading(at: now).checkCount, 60, "Older ones are gone")
    }
}
