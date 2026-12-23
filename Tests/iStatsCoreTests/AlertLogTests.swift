import XCTest
@testable import iStatsCore

final class AlertLogTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    private func raise(_ log: inout AlertLog, _ kind: AlertKind, after seconds: TimeInterval = 0, isNew: Bool = true) {
        log.activate(kind, since: t0.addingTimeInterval(seconds), isNewAlert: isNew, condition: "Condition", detail: "Detail")
    }

    func testBeginsAndEnds() {
        var log = AlertLog()
        raise(&log, .cpu)
        XCTAssertTrue(log.isActive(.cpu))
        XCTAssertEqual(log.visible.map(\.kind), [.cpu])
        log.end(.cpu, at: t0.addingTimeInterval(240))
        XCTAssertFalse(log.isActive(.cpu))
        XCTAssertTrue(log.visible.isEmpty)
        XCTAssertEqual(log.ended.first?.lengthText, "4 min")
    }

    func testAnAlertGoingOnIsNotAddedTwice() {
        var log = AlertLog()
        raise(&log, .cpu)
        raise(&log, .cpu, after: 60)
        XCTAssertEqual(log.records.count, 1)
        XCTAssertEqual(log.records.first?.since, t0)
    }

    func testSilentReturnContinuesTheLastRecordOnlyWhenRecent() {
        var log = AlertLog()
        raise(&log, .cpu)
        log.end(.cpu, at: t0.addingTimeInterval(30))
        raise(&log, .cpu, after: 60, isNew: false)
        XCTAssertEqual(log.records.count, 1)
        XCTAssertTrue(log.isActive(.cpu))

        log.end(.cpu, at: t0.addingTimeInterval(90))
        raise(&log, .cpu, after: 7_200, isNew: false)
        XCTAssertEqual(log.records.count, 2)
    }

    func testDismissedAlertStaysHiddenUntilItsNextBanner() {
        var log = AlertLog()
        raise(&log, .disk)
        log.dismiss(.disk)
        XCTAssertTrue(log.visible.isEmpty)
        XCTAssertEqual(log.active.count, 1)

        log.end(.disk, at: t0.addingTimeInterval(10))
        raise(&log, .disk, after: 20, isNew: false)
        XCTAssertTrue(log.visible.isEmpty)
        raise(&log, .disk, after: 400)
        XCTAssertEqual(log.visible.count, 1)
    }

    func testCapacityNeverDropsAnAlertGoingOn() {
        var log = AlertLog()
        raise(&log, .disk)
        for i in 1...40 {
            raise(&log, .cpu, after: Double(i) * 100)
            log.end(.cpu, at: t0.addingTimeInterval(Double(i) * 100 + 10))
        }
        XCTAssertEqual(log.records.count, AlertLog.capacity)
        XCTAssertTrue(log.isActive(.disk))
        XCTAssertEqual(Set(log.records.map(\.id)).count, log.records.count)

        log.removeEnded()
        XCTAssertEqual(log.records.map(\.kind), [.disk])
    }

    func testProblemsComeBeforeGoodNews() {
        var log = AlertLog()
        raise(&log, .cpu)
        raise(&log, .batteryFull)
        XCTAssertEqual(log.visible.map(\.kind), [.cpu, .batteryFull])
    }

    func testStatusTextShowsTimeOnlyWhereItHelps() {
        var log = AlertLog()
        raise(&log, .cpu)
        raise(&log, .disk)
        let cpu = log.records.first { $0.kind == .cpu }!
        let disk = log.records.first { $0.kind == .disk }!
        XCTAssertEqual(cpu.statusText(now: t0.addingTimeInterval(30)), "Condition")
        XCTAssertEqual(cpu.statusText(now: t0.addingTimeInterval(185)), "Condition for 3 min")
        XCTAssertEqual(cpu.statusText(now: t0.addingTimeInterval(7_300)), "Condition for 2 h")
        XCTAssertEqual(cpu.statusText(now: t0.addingTimeInterval(-50)), "Condition")
        XCTAssertEqual(disk.statusText(now: t0.addingTimeInterval(7_300)), "Condition")
    }

    func testConditionText() {
        XCTAssertEqual(AlertRule(kind: .cpu, threshold: 90).conditionText(), "CPU above 90%")
        XCTAssertEqual(AlertRule(kind: .disk, threshold: 88).conditionText(), "Disk more than 88% full")
        XCTAssertEqual(AlertRule(kind: .temperature, threshold: 90).conditionText(temperatureUnit: .fahrenheit), "Above 194 °F")
        XCTAssertEqual(AlertRule(kind: .memory).conditionText(criticalMemoryOnly: true), "Memory pressure critical")
    }
}
