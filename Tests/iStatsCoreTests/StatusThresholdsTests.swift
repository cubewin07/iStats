import XCTest
@testable import iStatsCore

final class StatusThresholdsTests: XCTestCase {

    func testStatusLevelComparable() {
        XCTAssertTrue(StatusLevel.fine < StatusLevel.elevated)
        XCTAssertTrue(StatusLevel.elevated < StatusLevel.warning)
        XCTAssertTrue(StatusLevel.warning < StatusLevel.critical)
        XCTAssertEqual(max(StatusLevel.fine, StatusLevel.warning), StatusLevel.warning)
    }

    func testCPUThresholds() {
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 0.0), .fine)
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 24.9), .fine)
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 25.0), .elevated)
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 64.9), .elevated)
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 65.0), .warning)
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 89.9), .warning)
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 90.0), .critical)
        XCTAssertEqual(StatusThresholds.cpu(usagePercent: 100.0), .critical)
    }

    func testMemoryThresholds() {
        XCTAssertEqual(StatusThresholds.memory(pressure: .normal), .fine)
        XCTAssertEqual(StatusThresholds.memory(pressure: .warning), .warning)
        XCTAssertEqual(StatusThresholds.memory(pressure: .critical), .critical)
    }

    func testGPUThresholds() {
        XCTAssertEqual(StatusThresholds.gpu(utilizationPercent: 0.0), .fine)
        XCTAssertEqual(StatusThresholds.gpu(utilizationPercent: 49.9), .fine)
        XCTAssertEqual(StatusThresholds.gpu(utilizationPercent: 50.0), .elevated)
        XCTAssertEqual(StatusThresholds.gpu(utilizationPercent: 74.9), .elevated)
        XCTAssertEqual(StatusThresholds.gpu(utilizationPercent: 75.0), .warning)
        XCTAssertEqual(StatusThresholds.gpu(utilizationPercent: 91.9), .warning)
        XCTAssertEqual(StatusThresholds.gpu(utilizationPercent: 92.0), .critical)
    }

    func testTemperatureThresholdsBySource() {
        // CPU / GPU / Peak
        XCTAssertEqual(StatusThresholds.temperature(celsius: 55.0, source: .cpu), .fine)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 60.0, source: .cpu), .elevated)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 75.0, source: .gpu), .warning)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 90.0, source: .peak), .critical)

        // Memory
        XCTAssertEqual(StatusThresholds.temperature(celsius: 48.0, source: .memory), .fine)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 50.0, source: .memory), .elevated)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 60.0, source: .memory), .warning)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 75.0, source: .memory), .critical)

        // SSD
        XCTAssertEqual(StatusThresholds.temperature(celsius: 40.0, source: .ssd), .fine)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 45.0, source: .ssd), .elevated)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 55.0, source: .ssd), .warning)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 70.0, source: .ssd), .critical)

        // Battery
        XCTAssertEqual(StatusThresholds.temperature(celsius: 30.0, source: .battery), .fine)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 32.0, source: .battery), .elevated)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 38.0, source: .battery), .warning)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 45.0, source: .battery), .critical)

        // System thermal pressure override
        XCTAssertEqual(StatusThresholds.temperature(celsius: 40.0, source: .cpu, pressure: .fair), .elevated)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 40.0, source: .cpu, pressure: .serious), .warning)
        XCTAssertEqual(StatusThresholds.temperature(celsius: 40.0, source: .cpu, pressure: .critical), .critical)
    }

    func testFanThresholds() {
        let minR = 1200.0
        let maxR = 6000.0
        // Bad bounds guard
        XCTAssertEqual(StatusThresholds.fan(rpm: 2000, minRPM: 3000, maxRPM: 2000), .fine)

        // 0% -> fine
        XCTAssertEqual(StatusThresholds.fan(rpm: 1200, minRPM: minR, maxRPM: maxR), .fine)
        // 50% = 1200 + 0.5 * 4800 = 3600
        XCTAssertEqual(StatusThresholds.fan(rpm: 3600, minRPM: minR, maxRPM: maxR), .elevated)
        // 80% = 1200 + 0.8 * 4800 = 5040
        XCTAssertEqual(StatusThresholds.fan(rpm: 5040, minRPM: minR, maxRPM: maxR), .warning)
        // 95% = 1200 + 0.95 * 4800 = 5760
        XCTAssertEqual(StatusThresholds.fan(rpm: 5760, minRPM: minR, maxRPM: maxR), .critical)
    }

    func testDiskThresholds() {
        XCTAssertEqual(StatusThresholds.disk(usedPercent: 70.0), .fine)
        XCTAssertEqual(StatusThresholds.disk(usedPercent: 80.0), .fine)
        XCTAssertEqual(StatusThresholds.disk(usedPercent: 85.0), .elevated)
        XCTAssertEqual(StatusThresholds.disk(usedPercent: 90.0), .warning)
        XCTAssertEqual(StatusThresholds.disk(usedPercent: 95.0), .critical)
    }

    func testBatteryThresholds() {
        // Charging
        XCTAssertEqual(StatusThresholds.battery(chargePercent: 5.0, isCharging: true), .fine)
        // Discharging
        XCTAssertEqual(StatusThresholds.battery(chargePercent: 80.0, isCharging: false), .fine)
        XCTAssertEqual(StatusThresholds.battery(chargePercent: 30.0, isCharging: false), .elevated)
        XCTAssertEqual(StatusThresholds.battery(chargePercent: 20.0, isCharging: false), .warning)
        XCTAssertEqual(StatusThresholds.battery(chargePercent: 10.0, isCharging: false), .critical)
        // Power deficit
        XCTAssertEqual(StatusThresholds.battery(chargePercent: 80.0, isCharging: true, powerDeficitWatts: 15.0), .warning)
    }

    func testCPUPanelTables() {
        XCTAssertEqual(StatusThresholds.cpuCore(usagePercent: 74.9), .fine)
        XCTAssertEqual(StatusThresholds.cpuCore(usagePercent: 75.0), .elevated)
        XCTAssertEqual(StatusThresholds.cpuCore(usagePercent: 90.0), .critical)
        XCTAssertEqual(StatusThresholds.cpuLoad(oneMinute: 8.0, coreCount: 8), .fine)
        XCTAssertEqual(StatusThresholds.cpuLoad(oneMinute: 8.1, coreCount: 8), .elevated)
        XCTAssertEqual(StatusThresholds.cpuLoad(oneMinute: 12.0, coreCount: 8), .elevated)
        XCTAssertEqual(StatusThresholds.cpuLoad(oneMinute: 12.1, coreCount: 8), .warning)
        XCTAssertEqual(StatusThresholds.cpuLoad(oneMinute: 50, coreCount: 0), .fine)
        XCTAssertEqual(StatusThresholds.cpuPanel(usagePercent: 95, loadOneMinute: 20, coreCount: 8), .critical)
        XCTAssertEqual(StatusThresholds.cpuPanel(usagePercent: 80, loadOneMinute: 20, coreCount: 8), .elevated)
        XCTAssertEqual(StatusThresholds.cpuPanel(usagePercent: 10, loadOneMinute: 20, coreCount: 8), .warning)
        XCTAssertEqual(StatusThresholds.cpuPanel(usagePercent: 10, loadOneMinute: 9, coreCount: 8), .fine)
        XCTAssertEqual(StatusThresholds.cpuPanel(usagePercent: 10, loadOneMinute: nil, coreCount: 8), .fine)
    }

    func testGPUPanelTables() {
        XCTAssertEqual(StatusThresholds.gpuPanel(utilizationPercent: 79.9), .fine)
        XCTAssertEqual(StatusThresholds.gpuPanel(utilizationPercent: 80), .elevated)
        XCTAssertEqual(StatusThresholds.gpuPanel(utilizationPercent: 95), .critical)
        XCTAssertEqual(StatusThresholds.gpuPanel(utilizationPercent: 5, recoveryCount: 1), .warning)
        XCTAssertEqual(StatusThresholds.gpuMemory(allocatedRatio: 0.75), .fine)
        XCTAssertEqual(StatusThresholds.gpuMemory(allocatedRatio: 0.76), .elevated)
        XCTAssertEqual(StatusThresholds.gpuMemory(allocatedRatio: 0.91), .critical)
    }

    // MARK: - Temperature and fan panels

    private func thermal(_ sensors: [(String, Double)], _ pressure: ThermalPressure? = .nominal) -> ThermalSample {
        ThermalSample(sensors: sensors.map { SensorReading(name: $0.0, celsius: $0.1) }, pressure: pressure)
    }

    func testTemperaturePanelNamesTheHotPartEvenWhenItIsNotTheHottest() {
        let result = StatusThresholds.temperaturePanel(sample: thermal([("CPU", 55), ("Battery", 41)]))
        XCTAssertEqual(result.level, .warning)
        XCTAssertEqual(result.hotPart, ThermalAssessment.Part(source: .battery, celsius: 41))
    }

    func testTemperaturePanelIgnoresTheBatteryOfAMacWithoutOne() {
        let result = StatusThresholds.temperaturePanel(sample: thermal([("CPU", 55), ("Battery", 41)]), hasBattery: false)
        XCTAssertEqual(result, ThermalAssessment(level: .fine, hotPart: nil))
    }

    func testTemperaturePanelStaysQuietForWarmParts() {
        let sample = thermal([("CPU", 84.9), ("Memory", 59.9), ("SSD", 54.9), ("Battery", 37.9)])
        XCTAssertEqual(StatusThresholds.temperaturePanel(sample: sample).level, .fine)
    }

    func testTemperaturePanelMatchesTheLinesOnItsChart() {
        let warning = StatusThresholds.temperatureChartWarningCelsius
        let critical = StatusThresholds.temperatureChartCriticalCelsius
        for source in [MetricSource.cpu, .gpu, .peak] {
            XCTAssertEqual(StatusThresholds.temperaturePanelPart(celsius: warning - 0.1, source: source), .fine)
            XCTAssertEqual(StatusThresholds.temperaturePanelPart(celsius: warning, source: source), .warning)
            XCTAssertEqual(StatusThresholds.temperaturePanelPart(celsius: critical, source: source), .critical)
        }
    }

    func testThermalPressureWinsUnlessAPartIsWorse() {
        let serious = StatusThresholds.temperaturePanel(sample: thermal([("Battery", 41)], .serious))
        XCTAssertEqual(serious, ThermalAssessment(level: .warning, hotPart: nil))
        let worse = StatusThresholds.temperaturePanel(sample: thermal([("Battery", 46)], .serious))
        XCTAssertEqual(worse.level, .critical)
        XCTAssertEqual(worse.hotPart?.source, .battery)
        XCTAssertEqual(StatusThresholds.temperaturePanel(sample: thermal([], .fair)).level, .elevated)
        XCTAssertEqual(StatusThresholds.temperaturePanel(sample: thermal([], nil)).level, .fine)
    }

    func testChipHotSpotsAreLeftToThermalPressure() {
        let sensors: [(String, Double)] = [("CPU", 71), ("SoC Hot Spot B", 108.8)]
        XCTAssertEqual(StatusThresholds.temperaturePanel(sample: thermal(sensors, .nominal)), ThermalAssessment(level: .fine, hotPart: nil))
        XCTAssertEqual(StatusThresholds.temperaturePanel(sample: thermal(sensors, .serious)), ThermalAssessment(level: .warning, hotPart: nil))
        // A hot spot does not hide a part that really is too hot.
        let hotCPU = StatusThresholds.temperaturePanel(sample: thermal([("CPU", 99), ("SoC Hot Spot B", 108.8)], .nominal))
        XCTAssertEqual(hotCPU.hotPart, ThermalAssessment.Part(source: .cpu, celsius: 99))
    }

    func testUnnamedHotSensorIsStillReported() {
        let result = StatusThresholds.temperaturePanel(sample: thermal([("CPU", 60), ("Airflow Left", 88)]))
        XCTAssertEqual(result.hotPart, ThermalAssessment.Part(source: .peak, celsius: 88))
    }

    func testFanSampleUsesTheBusiestFanWithKnownLimits() {
        let slow = FanReading(name: "Left", rpm: 1300, minRPM: 1200, maxRPM: 6000)
        let fast = FanReading(name: "Right", rpm: 5100, minRPM: 1200, maxRPM: 6000)
        let unknown = FanReading(name: "Other", rpm: 9000)
        XCTAssertEqual(StatusThresholds.fan(sample: FanSample(fans: [slow, fast])), .warning)
        XCTAssertEqual(StatusThresholds.fan(sample: FanSample(fans: [slow, unknown])), .fine)
        XCTAssertEqual(StatusThresholds.fan(sample: FanSample(fans: [])), .fine)
    }
}
