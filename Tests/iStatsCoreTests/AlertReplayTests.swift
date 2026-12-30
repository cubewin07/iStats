import XCTest
@testable import iStatsCore

final class AlertReplayTests: XCTestCase {

    /// The start of a minute.
    private let start = Date(timeIntervalSince1970: 1_700_000_040)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    /// An hour of ordinary work with three peaks, every 5 seconds: 95% for 20 s, 93% for 60 s, 97% for 120 s.
    private var hour: [AlertReplay.Reading] {
        (0..<720).map { index in
            let second = index * 5
            let value: Double
            switch second {
            case 600..<620: value = 95
            case 1_800..<1_860: value = 93
            case 3_000..<3_120: value = 97
            default: value = 30 + Double(index % 7)
            }
            return .init(date: at(Double(second)), value: value)
        }
    }

    private func rule(_ limit: Double, wait: TimeInterval = 0, kind: AlertKind = .cpu, target: String? = nil) -> AlertRule {
        AlertRule(kind: kind, enabled: true, threshold: limit, sustainSeconds: wait, target: target)
    }

    func testAgreesWithTheEvaluator() throws {
        for limit in stride(from: 50.0, through: 100, by: 5) {
            for wait in [0.0, 10, 30, 90, 300] {
                let rule = rule(limit, wait: wait)
                var evaluator = AlertEvaluator()
                let expected = hour.filter { evaluator.evaluate(rule: rule, value: $0.value, now: $0.date) == .fire }.map(\.date)
                let replay = try XCTUnwrap(AlertReplay.run(rule: rule, readings: hour))
                XCTAssertEqual(replay.firings.map(\.date), expected, "\(limit)% for \(wait) s")
                XCTAssertFalse(replay.isGuess)
            }
        }
    }

    func testTheLimitAndTheWaitChangeTheCount() throws {
        func count(_ limit: Double, _ wait: TimeInterval) throws -> Int {
            try XCTUnwrap(AlertReplay.run(rule: rule(limit, wait: wait), readings: hour)).firings.count
        }
        XCTAssertEqual(try count(90, 0), 3)
        XCTAssertEqual(try count(94, 0), 2)
        XCTAssertEqual(try count(90, 30), 2)
        XCTAssertEqual(try count(90, 180), 0, "Longer than every peak")
        XCTAssertEqual(try count(99, 0), 0)
    }

    func testARuleThatIsOffIsTriedAsIfItWereOn() throws {
        var off = rule(90)
        off.enabled = false
        XCTAssertEqual(try XCTUnwrap(AlertReplay.run(rule: off, readings: hour)).firings.count, 3)
    }

    func testTooFewReadings() throws {
        XCTAssertNil(AlertReplay.run(rule: rule(90), readings: []))
        XCTAssertNil(AlertReplay.run(rule: rule(90), readings: [.init(date: start, value: .nan)]))
        let short = try XCTUnwrap(AlertReplay.run(rule: rule(90), readings: Array(hour.prefix(60))))
        XCTAssertEqual(short.measuredSeconds, 295)
        XCTAssertFalse(short.hasEnoughReadings)

        // Sleeping does not count as measured.
        let apart = [0, 5, 3_000, 3_005].map { AlertReplay.Reading(date: at($0), value: 10) }
        XCTAssertEqual(try XCTUnwrap(AlertReplay.run(rule: rule(90), readings: apart)).measuredSeconds, 10)
    }

    // MARK: - From the store

    private func cpu(_ total: Double) -> CPUSample {
        CPUSample(totalUsage: total, perCore: [total], user: total - 5, system: 5, idle: 100 - total)
    }

    private func record(_ reading: MetricReading, in store: inout MetricsStore) { store.append(reading) }

    func testOlderMinutesAreAveragesAndMarked() throws {
        // Only the last 60 readings are kept as read: 5 minutes.
        var store = MetricsStore(scalarCapacity: 60)
        for second in stride(from: 0.0, to: 3_600, by: 5) {
            // Two whole minutes past the limit early on, 10 seconds a little later, and 30 seconds near the end.
            let isBusy = (600..<720).contains(second) || (1_200..<1_210).contains(second) || (3_500..<3_530).contains(second)
            record(.cpu(Sample(value: cpu(isBusy ? 96 : 30), timestamp: at(second))), in: &store)
        }
        let readings = try XCTUnwrap(AlertReplay.readings(for: rule(90), store: store, at: at(3_599)))
        XCTAssertEqual(readings.map(\.date), readings.map(\.date).sorted())
        XCTAssertEqual(readings.filter { !$0.isAverage }.count, 60)

        let replay = try XCTUnwrap(AlertReplay.lastHour(rule: rule(90, wait: 20), store: store, at: at(3_599)))
        XCTAssertTrue(replay.isGuess)
        XCTAssertEqual(replay.firings.map(\.isGuess), [true, false], "The 10-second peak is lost in its average")
        XCTAssertEqual(replay.firings[1].date, at(3_520))
        XCTAssertTrue(replay.hasEnoughReadings)
    }

    func testMemoryPressureCountsAsPastTheLimit() throws {
        var store = MetricsStore()
        for second in stride(from: 0.0, to: 900, by: 5) {
            let pressure: MemoryPressure = (300..<360).contains(second) ? .warning : ((600..<660).contains(second) ? .critical : .normal)
            let memory = MemorySample(total: 100, used: 60, free: 40, wired: 0, compressed: 0, cached: 0, swapUsed: 0, pressure: pressure)
            record(.memory(Sample(value: memory, timestamp: at(second))), in: &store)
        }
        let memory = rule(85, kind: .memory)
        XCTAssertEqual(try XCTUnwrap(AlertReplay.lastHour(rule: memory, store: store, at: at(900))).firings.map(\.date), [at(300), at(600)])
        XCTAssertEqual(
            try XCTUnwrap(AlertReplay.lastHour(rule: memory, store: store, criticalMemoryOnly: true, at: at(900))).firings.map(\.date),
            [at(600)]
        )
    }

    func testTemperatureFollowsTheChosenPart() throws {
        var store = MetricsStore()
        for second in stride(from: 0.0, to: 700, by: 5) {
            let sensors = [SensorReading(name: "CPU", celsius: second < 300 ? 60 : 95), SensorReading(name: "GPU", celsius: 50)]
            record(.thermal(Sample(value: ThermalSample(sensors: sensors), timestamp: at(second))), in: &store)
        }
        func count(_ target: String?) -> Int? {
            AlertReplay.lastHour(rule: rule(90, kind: .temperature, target: target), store: store, at: at(700))?.firings.count
        }
        XCTAssertEqual(count(nil), 1)
        XCTAssertEqual(count("cpu"), 1)
        XCTAssertEqual(count("gpu"), 0)
        XCTAssertNil(count("battery"), "No such sensor")
    }

    func testBatteryAndDiskHaveNoReplay() {
        for kind in [AlertKind.batteryLow, .batteryFull, .disk] {
            XCTAssertNil(AlertReplay.lastHour(rule: .default(for: kind), store: MetricsStore(), at: start))
        }
        XCTAssertNil(AlertReplay.lastHour(rule: rule(90), store: MetricsStore(), at: start))
    }
}
