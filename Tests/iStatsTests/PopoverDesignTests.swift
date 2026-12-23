import XCTest
@testable import iStatsCore
@testable import iStats

/// Covers the decisions behind the popovers: which state is shown, and what the derived numbers say.
final class PopoverDesignTests: XCTestCase {
    private let verdict = MetricVerdict(level: .fine, badgeText: "Fine", dadSentence: "OK", primaryValue: "1%")

    // MARK: - State

    func testStatePrefersOffThenPausedOverALeftoverReading() {
        XCTAssertEqual(
            PopoverState.resolve(isEnabled: false, isPaused: true, verdict: verdict, unavailableReason: "x"), .disabled
        )
        XCTAssertEqual(
            PopoverState.resolve(isEnabled: true, isPaused: true, verdict: verdict, unavailableReason: nil), .paused
        )
        XCTAssertEqual(
            PopoverState.resolve(isEnabled: true, isPaused: false, verdict: verdict, unavailableReason: nil), .live(verdict)
        )
    }

    func testStateWithoutAReadingGivesTheReasonOrWaits() {
        let unavailable = PopoverState.resolve(
            isEnabled: true, isPaused: false, verdict: nil, unavailableReason: "The SMC could not be opened."
        )
        XCTAssertEqual(unavailable, .unavailable(reason: "The SMC could not be opened."))
        XCTAssertEqual(unavailable.badgeText, "Unavailable")

        let waiting = PopoverState.resolve(isEnabled: true, isPaused: false, verdict: nil, unavailableReason: nil)
        XCTAssertEqual(waiting, .waiting)
        XCTAssertEqual(waiting.badgeText, "Starting")
    }

    // MARK: - Temperature

    func testSubsystemVerdictUsesItsOwnLimits() {
        let sample = ThermalSample(sensors: [
            SensorReading(name: "CPU Package", celsius: 60),
            SensorReading(name: "GPU Core", celsius: 72),
            SensorReading(name: "Battery", celsius: 36),
            SensorReading(name: "NAND", celsius: 71)
        ])
        XCTAssertEqual(ThermalSubsystem.cpu.verdict(for: sample).level, .fine)
        XCTAssertEqual(ThermalSubsystem.gpu.verdict(for: sample).level, .warning)
        XCTAssertEqual(ThermalSubsystem.battery.verdict(for: sample).level, .warning)
        XCTAssertEqual(ThermalSubsystem.storage.verdict(for: sample).level, .critical)
        XCTAssertEqual(ThermalSubsystem.cpu.peak(in: sample), 60, "A GPU core must not count as a CPU sensor")
    }

    func testSubsystemWithoutASensorDoesNotInventAValue() {
        let verdict = ThermalSubsystem.memory.verdict(for: ThermalSample(sensors: []))
        XCTAssertEqual(verdict.primaryValue, "—")
        XCTAssertEqual(verdict.badgeText, "No sensor")
        XCTAssertNil(ThermalSubsystem.memory.peak(in: ThermalSample(sensors: [])))
    }

    // MARK: - Fans

    func testFanEffortIsMeasuredBetweenItsOwnLimits() throws {
        let half = FanReading(name: "Left", rpm: 3000, minRPM: 1000, maxRPM: 5000)
        XCTAssertEqual(try XCTUnwrap(half.effort), 0.5, accuracy: 0.0001)
        XCTAssertEqual(half.effortText, "50%")
        XCTAssertEqual(FanReading(name: "Left", rpm: 0, minRPM: 1000, maxRPM: 5000).effort, 0)
        XCTAssertEqual(FanReading(name: "Left", rpm: 9000, minRPM: 1000, maxRPM: 5000).effort, 1)
        XCTAssertNil(FanReading(name: "Left", rpm: 3000).effort)
    }

    // MARK: - Power

    func testTimeEstimateIsLabelledForTheDirection() {
        let charging = PowerSample(hasBattery: true, charge: 50, state: .charging, timeRemaining: 4500)
        XCTAssertEqual(charging.timeEstimate?.label, "Time to full")
        XCTAssertEqual(charging.timeEstimate?.value, "1h 15m")

        let draining = PowerSample(hasBattery: true, charge: 50, state: .discharging, timeRemaining: nil)
        XCTAssertEqual(draining.timeEstimate?.label, "Time left")
        XCTAssertEqual(draining.timeEstimate?.value, "Estimating…")

        XCTAssertNil(PowerSample(hasBattery: false).timeEstimate)
    }

    // MARK: - Memory

    func testAppMemoryFallsBackToWhatIsLeftOver() {
        let sample = MemorySample(total: 100, used: 60, free: 40, wired: 20, compressed: 10, cached: 0,
                                  swapUsed: 0, pressure: .normal)
        XCTAssertEqual(sample.resolvedAppMemory, 30)
        XCTAssertEqual(sample.usedPercent, 60, accuracy: 0.0001)
    }

    // MARK: - Charts

    func testAutoRangeKeepsAFloorSoIdleNoiseStaysFlat() {
        XCTAssertEqual(TrendCard.autoRange([], floor: 1024), 0...1024)
        let busy = TrendSeries("Down", points: [TrendPoint(date: Date(), value: 10_000)], color: PopoverPalette.series1)
        XCTAssertEqual(TrendCard.autoRange([busy], floor: 1024).upperBound, 11_000, accuracy: 0.001)
    }
}
