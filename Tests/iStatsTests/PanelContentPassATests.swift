import XCTest
@testable import iStatsCore
@testable import iStats

/// Task 9.5: derived content rules for the CPU, Memory, GPU and Temperature panels.
final class PanelContentPassATests: XCTestCase {
    private func memory(
        total: UInt64 = 16 * 1_073_741_824,
        used: UInt64 = 8 * 1_073_741_824,
        swapUsed: UInt64 = 0,
        active: UInt64? = nil,
        inactive: UInt64? = nil
    ) -> MemorySample {
        MemorySample(
            total: total, used: used, free: total - used, wired: 2 * 1_073_741_824,
            compressed: 1_073_741_824, cached: 1_073_741_824, swapUsed: swapUsed,
            pressure: .warning, active: active, inactive: inactive
        )
    }

    // MARK: Memory

    func testScrubReadoutUsesHeroUnitIEC() {
        let text = MemoryPageContent.scrubReadout(percentUsed: 50, totalBytes: 16 * 1_073_741_824, standard: .iec)
        XCTAssertEqual(text, "8.0 GiB")
        XCTAssertEqual(MemoryPageContent.heroUnit(standard: .iec).label, "GiB")
    }

    func testScrubReadoutUsesHeroUnitSI() {
        let text = MemoryPageContent.scrubReadout(percentUsed: 25, totalBytes: 16_000_000_000, standard: .si)
        XCTAssertEqual(text, "4.0 GB")
        XCTAssertTrue(text.hasSuffix(MemoryPageContent.heroUnit(standard: .si).label))
    }

    func testMemoryHeadlineDoesNotRepeatPressureOrCompression() {
        let headline = MemoryPageContent.headline(sample: memory(), standard: .iec)
        XCTAssertEqual(headline, "of 16 GiB")
        XCTAssertFalse(headline.contains("Pressure"))
        XCTAssertFalse(headline.lowercased().contains("compressed"))
    }

    func testMemoryHeadlineShowsSwapOnlyWhenActive() {
        let headline = MemoryPageContent.headline(sample: memory(swapUsed: 1_073_741_824), standard: .iec)
        XCTAssertTrue(headline.hasSuffix("swap"))
    }

    func testVirtualMemoryRowsExcludeNowLegendValues() {
        let rows = MemoryPageContent.virtualMemoryRows(
            sample: memory(active: 3_000_000_000, inactive: 2_000_000_000), standard: .iec
        )
        let labels = Set(rows.map(\.label))
        XCTAssertEqual(labels, ["Active Pages", "Inactive Pages"])
        for repeated in ["App Memory", "Wired", "Compressed", "Cached", "Free"] {
            XCTAssertFalse(labels.contains(repeated))
        }
        XCTAssertTrue(MemoryPageContent.virtualMemoryRows(sample: memory(), standard: .iec).isEmpty)
    }

    // MARK: CPU

    func testCPULoadLegendCarriesValueOnce() {
        XCTAssertEqual(CPUPageContent.loadLegend(window: "1m", value: 1.234), "1m 1.23")
        XCTAssertEqual(CPUPageContent.loadLegend(window: "15m", value: nil), "15m --")
    }

    func testCPUStatusBoundaries() {
        XCTAssertEqual(StatusThresholds.cpuPanel(usagePercent: 74.9, loadOneMinute: nil, coreCount: 8), .fine)
        XCTAssertGreaterThanOrEqual(StatusThresholds.cpuPanel(usagePercent: 75, loadOneMinute: nil, coreCount: 8), .elevated)
        XCTAssertEqual(StatusThresholds.cpuPanel(usagePercent: 90, loadOneMinute: nil, coreCount: 8), .critical)
    }

    // MARK: GPU

    func testGPUHeadlineIsStateWordWithoutRepeatedValues() {
        func sample(_ util: Double) -> GPUSample {
            GPUSample(utilization: util, tempCelsius: 61)
        }
        XCTAssertEqual(GPUPageContent.headline(sample: sample(5)), "Idle")
        XCTAssertEqual(GPUPageContent.headline(sample: sample(40)), "Active")
        XCTAssertEqual(GPUPageContent.headline(sample: sample(90)), "Heavy GPU load")
        for util in [5.0, 40.0, 90.0] {
            let text = GPUPageContent.headline(sample: sample(util))
            XCTAssertNil(text.rangeOfCharacter(from: .decimalDigits))
        }
    }

    // MARK: Temperature

    func testSensorsAreRankedHottestFirstAndSkipTheMissingBattery() {
        let sample = ThermalSample(sensors: [
            SensorReading(name: "Battery", celsius: 31),
            SensorReading(name: "GPU", celsius: 48),
            SensorReading(name: "CPU Performance Core 1", celsius: 62),
        ], pressure: .nominal)
        XCTAssertEqual(TemperaturePageContent.rankedSources(sample: sample, hasBattery: true).map(\.source), [.cpu, .gpu, .battery])
        XCTAssertEqual(TemperaturePageContent.rankedSources(sample: sample, hasBattery: false).map(\.source), [.cpu, .gpu])
    }

    // MARK: Overview and History

    func testBusiestAppsLeavesOutIdleOnesAndStopsAtThree() {
        let apps = [84.0, 24, 18, 12, 0.4].enumerated().map { ProcessInfoItem(pid: Int32($0.offset), name: "App", cpuPercent: $0.element, memoryBytes: 0) }
        XCTAssertEqual(BusiestAppsRow.busiest(apps).map(\.cpuPercent), [84, 24, 18])
        XCTAssertTrue(BusiestAppsRow.busiest([apps[4]]).isEmpty)
    }

    func testChartScaleUsesRoundNumbers() {
        XCTAssertEqual(ChartRenderer.gridDivisions(span: 100), 2)
        XCTAssertEqual(ChartRenderer.gridDivisions(span: 15), 3)
        XCTAssertEqual(ChartRenderer.gridDivisions(span: 0.3), 3)
        XCTAssertEqual(ChartRenderer.gridDivisions(span: 20), 2)
        XCTAssertEqual(ChartRenderer.gridDivisions(span: 0), 3)
    }

    func testSensorGroupSummaryHasNoTemperature() {
        XCTAssertEqual(TemperaturePageContent.groupSummary(sensorCount: 1), "1 sensor")
        XCTAssertEqual(TemperaturePageContent.groupSummary(sensorCount: 6), "6 sensors")
        XCTAssertFalse(TemperaturePageContent.groupSummary(sensorCount: 6).contains("°"))
    }

    // MARK: Missing readings and hot parts

    @MainActor
    private func withPanelContext(_ body: (PreferencesStore, MetricsCoordinator) -> Void) {
        let suite = "test.istats.panel.gaps.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = PreferencesStore(userDefaults: defaults)
        body(prefs, MetricsCoordinator(preferencesStore: prefs))
    }

    @MainActor
    func testGPUWithoutUsageShowsADashInsteadOfZero() {
        withPanelContext { prefs, coord in
            let panel = GPUPanel(coordinator: coord, preferences: prefs)
            let missing = panel.deriveGlance(sample: GPUSample(utilization: nil, powerWatts: 3), referenceDate: Date())
            XCTAssertEqual(missing.formattedValue, "—")
            XCTAssertEqual(missing.unit, "")
            XCTAssertEqual(missing.headline, "Usage not reported · 3.0 W")
            let idle = panel.deriveGlance(sample: GPUSample(utilization: 0), referenceDate: Date())
            XCTAssertNil(idle.formattedValue)
            XCTAssertEqual(idle.value, 0)
        }
    }

    @MainActor
    func testTemperatureWithoutSensorsShowsADashInsteadOfZero() {
        withPanelContext { prefs, coord in
            let panel = TemperaturePanel(coordinator: coord, preferences: prefs)
            let glance = panel.deriveGlance(
                sample: ThermalSample(sensors: [], pressure: .nominal), status: .fine, unit: .fahrenheit, referenceDate: Date()
            )
            XCTAssertEqual(glance.formattedValue, "—")
            XCTAssertEqual(glance.unit, "")
        }
    }

    @MainActor
    func testDiskWithoutAVolumeShowsADashInsteadOfZero() {
        withPanelContext { prefs, coord in
            let glance = DiskPanel(coordinator: coord, preferences: prefs).computeDerivedState(sampleWrapper: nil).glance
            XCTAssertEqual(glance.formattedValue, "—")
            XCTAssertEqual(glance.unit, "")
        }
    }

    func testHotPartIsNamedInWords() {
        let battery = ThermalAssessment.Part(source: .battery, celsius: 41)
        let temperature = Units.formatTemperature(41, unit: .celsius, fractionDigits: 0)
        XCTAssertEqual(
            TemperaturePageContent.hotPartMessage(battery, level: .warning, unit: .celsius), "Battery is hot: \(temperature)"
        )
        XCTAssertTrue(TemperaturePageContent.hotPartMessage(battery, level: .critical, unit: .celsius).contains("very hot"))
        XCTAssertEqual(
            TemperaturePageContent.rowValue(SubsystemPeak(source: .battery, peak: 41), unit: .celsius), "\(temperature), hot"
        )
        XCTAssertEqual(TemperaturePageContent.rowValue(SubsystemPeak(source: .cpu, peak: 41), unit: .celsius), temperature)
    }

    func testFanRibbonSpeaksOnlyNearTheLimit() {
        XCTAssertNil(FanPanelCopy.ribbon(for: .fine))
        XCTAssertNil(FanPanelCopy.ribbon(for: .elevated))
        XCTAssertNotNil(FanPanelCopy.ribbon(for: .warning))
        XCTAssertNotNil(FanPanelCopy.ribbon(for: .critical))
    }
}
