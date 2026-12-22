import XCTest
@testable import iStatsCore

final class AlertReplayTests: XCTestCase {
    private func points(_ values: [Double?]) -> [BucketPoint] {
        values.enumerated().compactMap { index, value in
            value.map { BucketPoint(timestamp: Double(index) * 60, min: $0, max: $0, mean: $0) }
        }
    }

    private func rule(sustain: TimeInterval = 0, cooldown: TimeInterval = 30) -> AlertRule {
        AlertRule(kind: .cpu, threshold: 90, sustainSeconds: sustain, cooldownSeconds: cooldown)
    }

    func testCountsSeparateStretchesOnce() {
        XCTAssertEqual(AlertReplay.count(rule: rule(), readings: points([10, 95, 96, 95, 10, 97, 10])), 2)
        XCTAssertEqual(AlertReplay.count(rule: rule(), readings: points([10, 20, 89])), 0)
        XCTAssertEqual(AlertReplay.count(rule: rule(), readings: []), 0)
    }

    func testLongerSustainNeedsMoreMinutes() {
        XCTAssertEqual(AlertReplay.count(rule: rule(sustain: 60), readings: points([95, 10])), 1)
        XCTAssertEqual(AlertReplay.count(rule: rule(sustain: 120), readings: points([95, 10])), 0)
        XCTAssertEqual(AlertReplay.count(rule: rule(sustain: 120), readings: points([95, 95, 10])), 1)
    }

    func testASleepGapBreaksTheStretch() {
        XCTAssertEqual(AlertReplay.count(rule: rule(sustain: 120), readings: points([95, nil, nil, nil, 95])), 0)
    }

    func testCooldownSwallowsQuickRepeats() {
        XCTAssertEqual(AlertReplay.count(rule: rule(cooldown: 600), readings: points([95, 10, 95, 10])), 1)
    }

    func testRulesWithoutRecordedReadingsSaySo() {
        let store = MetricsStore()
        XCTAssertNil(AlertReplay.readings(for: AlertRule(kind: .disk), store: store))
        XCTAssertNil(AlertReplay.readings(for: AlertRule(kind: .temperature, target: MetricSource.gpu.rawValue), store: store))
        XCTAssertNotNil(AlertReplay.readings(for: AlertRule(kind: .temperature), store: store))
    }

    func testMemoryFollowsPressure() {
        var store = MetricsStore()
        let now = Date(timeIntervalSince1970: 1_000_000)
        for (offset, pressure) in [(-180.0, MemoryPressure.normal), (-120, .critical), (-60, .normal)] {
            store.append(.memory(Sample(
                value: MemorySample(total: 100, used: 60, free: 40, wired: 10, compressed: 5, cached: 5, swapUsed: 0, pressure: pressure),
                timestamp: now.addingTimeInterval(offset)
            )))
        }
        let memory = AlertRule(kind: .memory, threshold: 85)
        let strict = AlertReplay.readings(for: memory, criticalPressureOnly: true, store: store, now: now) ?? []
        XCTAssertEqual(AlertReplay.count(rule: memory, readings: strict), 1)
        let usage = AlertReplay.readings(for: memory, store: store, now: now) ?? []
        XCTAssertEqual(usage.map(\.mean).max(), 85)
    }
}
