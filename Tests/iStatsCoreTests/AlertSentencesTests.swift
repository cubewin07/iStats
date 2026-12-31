import XCTest
@testable import iStatsCore

/// What Settings says about a limit (task 10.20).
final class AlertSentencesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_040)

    /// CPU at 95% in the given seconds, else at 20%.
    private func replay(
        minutes: Double, peaks: [Range<Double>] = [], cooldown: TimeInterval = 300, isAverage: Bool = false
    ) -> AlertReplay? {
        let readings = stride(from: 0, through: minutes * 60, by: 5).map { second in
            AlertReplay.Reading(
                date: start.addingTimeInterval(second), value: peaks.contains { $0.contains(second) } ? 95 : 20, isAverage: isAverage)
        }
        return AlertReplay.run(rule: AlertRule(kind: .cpu, enabled: true, threshold: 90, sustainSeconds: 10, cooldownSeconds: cooldown), readings: readings)
    }

    func testTheReplay() {
        XCTAssertEqual(PanelSentences.replay(replay(minutes: 60)), "Would have stayed quiet for the last hour.")
        XCTAssertEqual(PanelSentences.replay(replay(minutes: 60, peaks: [600..<660])), "Would have told you once in the last hour.")
        let peaks: [Range<Double>] = [600..<660, 1_800..<1_860]
        XCTAssertEqual(PanelSentences.replay(replay(minutes: 60, peaks: peaks)), "Would have told you 2 times in the last hour.")
        XCTAssertEqual(PanelSentences.replay(replay(minutes: 25, peaks: [600..<660])), "Would have told you once in the last 25 minutes.")
        XCTAssertEqual(
            PanelSentences.replay(replay(minutes: 60, peaks: [600..<660]), isByPressure: true),
            "Would have told you once in the last hour, when macOS called memory tight.")
    }

    func testTheRepeatIntervalCounts() {
        // Two peaks 90 seconds apart.
        let peaks: [Range<Double>] = [600..<660, 750..<810]
        XCTAssertEqual(replay(minutes: 60, peaks: peaks, cooldown: 60)?.firings.count, 2)
        XCTAssertEqual(replay(minutes: 60, peaks: peaks, cooldown: 900)?.firings.count, 1)
    }

    func testAveragesAreAGuess() {
        XCTAssertEqual(PanelSentences.replay(replay(minutes: 60, isAverage: true)), "Would probably have stayed quiet for the last hour.")
        XCTAssertEqual(
            PanelSentences.replay(replay(minutes: 60, peaks: [600..<660], isAverage: true)), "Would have told you about once in the last hour.")
    }

    func testUnderTenMinutes() {
        let end = " After 10 minutes it can tell how often."
        XCTAssertEqual(PanelSentences.replay(nil), "iStats has hardly any readings yet." + end)
        XCTAssertEqual(PanelSentences.replay(replay(minutes: 1.5)), "iStats has a minute of readings." + end)
        XCTAssertEqual(PanelSentences.replay(replay(minutes: 9.5, peaks: [60..<120])), "iStats has 9 minutes of readings." + end)
    }

    func testTheDisk() {
        let volume = VolumeCapacity(name: "Backup", mountPoint: "/Volumes/Backup", total: 1_000_000_000_000, used: 800_000_000_000, free: 200_000_000_000)
        XCTAssertEqual(PanelSentences.diskAgainst(limit: 80, volume: volume, standard: .si), "Backup is past it now.")
        XCTAssertEqual(PanelSentences.diskAgainst(limit: 90, volume: volume, standard: .si), "Backup is below it, with 100 GB to go.")
        XCTAssertEqual(PanelSentences.diskAgainst(limit: 90, volume: nil, standard: .si), "This disk is not connected, or was not read yet.")
    }

    func testTheBattery() throws {
        // 40 Wh at 10 W: empty in 4 hours, and at 20% after 3.
        let forecast = try XCTUnwrap(BatteryForecast(energyWattHours: 40, drawWatts: 10, chargePercent: 80, date: start))
        XCTAssertEqual(forecast.date(atCharge: 20), start.addingTimeInterval(3 * 3_600))
        XCTAssertNil(forecast.date(atCharge: 80))
        func text(_ charge: Double?, plugged: Bool = false, _ forecast: BatteryForecast?) -> String {
            PanelSentences.batteryAgainst(limit: 20, charge: charge, isPlugged: plugged, forecast: forecast) { _ in "18:15" }
        }
        XCTAssertEqual(text(80, forecast), "At this pace, that is around 18:15.")
        XCTAssertEqual(text(80, plugged: true, forecast), "If you unplug now, that is around 18:15.")
        XCTAssertEqual(text(80, nil), "After a few more readings iStats can tell when that is.")
        XCTAssertEqual(text(80, plugged: true, nil), "Stays quiet while a charger is connected.")
        XCTAssertEqual(text(20, forecast), "It is there now.")
        XCTAssertEqual(text(15, plugged: true, nil), "It is below that, but a charger is connected.")
        XCTAssertEqual(text(nil, nil), "The battery was not read yet.")
    }

    func testTheLineShowsWhatWasMeasured() throws {
        var store = MetricsStore()
        for second in stride(from: 0.0, to: 900, by: 5) {
            let memory = MemorySample(total: 100, used: 60, free: 40, wired: 0, compressed: 0, cached: 0, swapUsed: 0, pressure: .critical)
            store.append(.memory(Sample(value: memory, timestamp: start.addingTimeInterval(second))))
        }
        let end = start.addingTimeInterval(900), rule = AlertRule.default(for: .memory)
        let line = try XCTUnwrap(AlertReplay.line(for: rule, store: store, at: end))
        XCTAssertEqual(line.map(\.value).max() ?? 0, 60, accuracy: 0.001, "Pressure is no share in use")
        XCTAssertEqual(line.map(\.timestamp), line.map(\.timestamp).sorted())
        XCTAssertEqual(AlertReplay.readings(for: rule, store: store, at: end)?.last?.value ?? 0, rule.threshold, accuracy: 0.001)
        XCTAssertNil(AlertReplay.line(for: .default(for: .disk), store: store, at: end))
    }
}
