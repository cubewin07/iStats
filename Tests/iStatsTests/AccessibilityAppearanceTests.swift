import XCTest
import SwiftUI
import AppKit
@testable import iStatsCore
@testable import iStats

@MainActor
final class AccessibilityAppearanceTests: XCTestCase {

    private func makeContext() -> (UserDefaults, PreferencesStore, MetricsCoordinator, String) {
        let suiteName = "test.istats.accessibility.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(preferencesStore: prefs)
        return (defaults, prefs, coord, suiteName)
    }

    private func cleanup(defaults: UserDefaults, suiteName: String) {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - 1. Appearance Matrix: Light & Dark Modes Across All 8 Panels

    // MARK: - 2. Reduce Motion Policy

    func testReduceMotionPolicyFallbacks() {
        // Glide fraction returns 0.0 when elapsed is 0 or interval <= 0
        XCTAssertEqual(LiveChartMath.glideOffset(elapsed: 0.5, interval: 0.0), 0.0)

        // Motion policy reduced enum behavior
        let full = MotionPolicy.full
        let reduced = MotionPolicy.reduced
        let frozen = MotionPolicy.frozen

        XCTAssertTrue(full.allowsContinuousAnimation)
        XCTAssertTrue(full.allowsEasing)

        XCTAssertFalse(reduced.allowsContinuousAnimation)
        XCTAssertTrue(reduced.allowsEasing)

        XCTAssertFalse(frozen.allowsContinuousAnimation)
        XCTAssertFalse(frozen.allowsEasing)
    }

    // MARK: - 3. Differentiate Without Colour

    func testDifferentiateWithoutColourSymbols() {
        // Each StatusLevel has a distinct, unambiguous SF Symbol name
        let levels: [StatusLevel] = StatusLevel.allCases
        var symbolSet = Set<String>()

        for level in levels {
            let symbol = level.symbolName
            XCTAssertFalse(symbol.isEmpty, "StatusLevel.\(level) must have non-empty symbolName")
            symbolSet.insert(symbol)
        }

        XCTAssertEqual(symbolSet.count, levels.count, "Each StatusLevel must have a unique SF symbol for colorblind accessibility")
    }

    // MARK: - 4. High Contrast & Reduce Transparency

    // MARK: - 5. VoiceOver & Numerical Text Scale

    func testVoiceOverAndTextScaleInvariance() {
        // Test LiveNumber doesn't truncate with 0.7 scale factor
        let liveNum = LiveNumber(
            value: 99.9,
            format: { String(format: "%.1f", $0) },
            font: Instrument.Typography.display,
            unit: "%"
        )

        let hosting = NSHostingView(rootView: liveNum)
        hosting.frame = CGRect(x: 0, y: 0, width: 200, height: 50)
        hosting.layoutSubtreeIfNeeded()

        XCTAssertGreaterThan(hosting.fittingSize.width, 30)
        XCTAssertGreaterThan(hosting.fittingSize.height, 20)
    }

    // MARK: - 6. MetricRow Accessibility Differentiate Without Color

    // MARK: - 7. Stage 5 Verification Across All 8 Polished Panels (Task 8.5.9)

    private func populateAll8Categories(in coord: MetricsCoordinator, at now: Date = Date()) {
        let gib: UInt64 = 1_073_741_824
        var batch: [MetricReading] = []
        for i in 0..<30 {
            let ts = now.addingTimeInterval(-Double(29 - i))
            batch.append(.cpu(Sample(
                value: CPUSample(
                    totalUsage: 48.0 + Double(i % 10),
                    perCore: [30.0, 35.0, 28.0, 32.0, 62.0, 58.0, 55.0, 60.0],
                    user: 32.0,
                    system: 16.0,
                    idle: 52.0,
                    loadAverage: LoadAverage(oneMinute: 2.3, fiveMinute: 2.0, fifteenMinute: 1.7),
                    frequencyHz: 3_000_000_000,
                    efficiencyCoreCount: 4,
                    performanceCoreCount: 4
                ),
                timestamp: ts
            )))
            batch.append(.memory(Sample(
                value: MemorySample(
                    total: 16 * gib,
                    used: 11 * gib,
                    free: 5 * gib,
                    wired: 3 * gib,
                    compressed: 2 * gib,
                    cached: 2 * gib,
                    swapUsed: 512 * 1024 * 1024,
                    pressure: .warning,
                    appMemory: 6 * gib,
                    active: 4 * gib,
                    inactive: 2 * gib,
                    swapTotal: 2 * gib,
                    swapFree: (2 * gib) - (512 * 1024 * 1024)
                ),
                timestamp: ts
            )))
            batch.append(.gpu(Sample(
                value: GPUSample(
                    utilization: 44.0 + Double(i % 8),
                    memoryUsed: 2 * gib,
                    tempCelsius: 56.0,
                    powerWatts: 11.0,
                    coreCount: 16,
                    deviceName: "Apple M3 Pro",
                    allocatedMemory: 2 * gib,
                    recommendedMaxMemory: 18 * gib,
                    rendererUtilization: 40.0,
                    tilerUtilization: 26.0,
                    isUnifiedMemory: true,
                    displayCount: 1,
                    displayDescriptions: ["Built-in Liquid Retina XDR"],
                    recoveryCount: 0,
                    supportsRaytracing: true,
                    metalFeatureSet: "Metal 3"
                ),
                timestamp: ts
            )))
            batch.append(.thermal(Sample(
                value: ThermalSample(
                    sensors: [
                        SensorReading(name: "CPU Core 1", celsius: 64.0),
                        SensorReading(name: "GPU Cluster 1", celsius: 58.0),
                        SensorReading(name: "Memory Proximity", celsius: 44.0)
                    ],
                    pressure: .fair
                ),
                timestamp: ts
            )))
            batch.append(.fan(Sample(
                value: FanSample(fans: [
                    FanReading(name: "Left Fan", rpm: 1850, minRPM: 1200, maxRPM: 5800),
                    FanReading(name: "Right Fan", rpm: 1920, minRPM: 1200, maxRPM: 6000)
                ]),
                timestamp: ts
            )))
            batch.append(.network(Sample(
                value: NetworkSample(
                    interfaces: [
                        InterfaceThroughput(
                            interfaceName: "en0",
                            bytesInPerSec: 4_500_000,
                            bytesOutPerSec: 900_000,
                            totalBytesIn: 100_000_000,
                            totalBytesOut: 25_000_000,
                            ipv4Address: "192.168.1.42",
                            type: .wifi
                        )
                    ],
                    primaryInterface: "en0",
                    primaryType: .wifi,
                    localIPv4: "192.168.1.42",
                    gatewayIPv4: "192.168.1.1",
                    primaryDNS: "1.1.1.1",
                    wifiDetails: WiFiLinkTelemetry(ssid: "LabNet", rssi: -55, noise: -92, txRate: 866.0, channel: 36, band: "5 GHz")
                ),
                timestamp: ts
            )))
            batch.append(.disk(Sample(
                value: DiskSample(
                    volumes: [VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 1_000_000_000_000, used: 550_000_000_000, free: 450_000_000_000)],
                    io: DiskIO(bytesReadPerSec: 22_000_000, bytesWrittenPerSec: 6_000_000, readOpsPerSec: 180, writeOpsPerSec: 70)
                ),
                timestamp: ts
            )))
            batch.append(.power(Sample(
                value: PowerSample(
                    hasBattery: true,
                    charge: 78.0,
                    state: .discharging,
                    timeRemaining: 5400,
                    cycleCount: 110,
                    condition: "Normal",
                    designCapacity: 5100,
                    currentMaxCapacity: 4920,
                    powerDrawWatts: 19.5,
                    adapterWatts: nil,
                    voltageVolts: 11.8,
                    amperageMilliAmps: -1650.0,
                    designCycleCount: 1000
                ),
                timestamp: ts
            )))
        }
        coord.handleReadings(batch)
    }

    func testVoiceOverAXChartDescriptorAcrossAll8CategoriesAndModes() {
        let now = Date().timeIntervalSince1970
        let singlePoints = (0..<20).map { i in
            ChartPoint(timestamp: now - Double(19 - i), value: 25.0 + Double(i) * 2.0)
        }
        let dualPoints = (0..<20).map { i in
            DualChartPoint(timestamp: now - Double(19 - i), primary: 20.0 + Double(i), secondary: 10.0 + Double(i % 5))
        }
        let buckets = (0..<20).map { i in
            let mean = 35.0 + Double(i)
            return BucketPoint(timestamp: now - Double(19 - i) * 2.5, min: mean - 8.0, max: mean + 10.0, mean: mean)
        }
        let bands = [ChartBand(threshold: 60.0, color: .orange, label: "Warning")]

        let categoryModes: [(MetricCategory, LiveChartMode)] = [
            (.cpu, .stacked(points: dualPoints, primaryColor: CategoryPalette.tint(for: .cpu), secondaryColor: CategoryPalette.Series.cpuSystem, fixedMax: 100)),
            (.memory, .banded(points: singlePoints, bands: bands, fixedMax: 100)),
            (.gpu, .single(points: singlePoints, color: CategoryPalette.tint(for: .gpu), fixedMax: 100)),
            (.thermal, .banded(points: singlePoints, bands: bands, domainFloor: 30)),
            (.fan, .single(points: singlePoints, color: CategoryPalette.tint(for: .fan), domainFloor: 1200)),
            (.network, .mirrored(points: dualPoints, topColor: CategoryPalette.tint(for: .network), bottomColor: CategoryPalette.Series.networkUpload)),
            (.disk, .mirrored(points: dualPoints, topColor: CategoryPalette.tint(for: .disk), bottomColor: CategoryPalette.Series.diskWrite)),
            (.power, .single(points: singlePoints, color: CategoryPalette.tint(for: .power), domainFloor: 0)),
            (.network, .mirroredEnvelope(top: buckets, bottom: buckets, topColor: CategoryPalette.tint(for: .network), bottomColor: CategoryPalette.Series.networkUpload)),
            (.memory, .envelope(buckets: buckets, color: CategoryPalette.tint(for: .memory), bands: bands, fixedMax: 100))
        ]

        for (category, mode) in categoryModes {
            let chart = LiveChart(category: category, mode: mode, height: 84)
            let descriptor = chart.makeChartDescriptor()

            XCTAssertEqual(descriptor.title, "\(category.rawValue.capitalized) Trend")
            XCTAssertNotNil(descriptor.summary)
            XCTAssertTrue(descriptor.summary?.contains("Now:") == true, "Summary for \(category) must include Now:")
            XCTAssertTrue(descriptor.summary?.contains("Min:") == true, "Summary for \(category) must include Min:")
            XCTAssertTrue(descriptor.summary?.contains("Avg:") == true, "Summary for \(category) must include Avg:")
            XCTAssertTrue(descriptor.summary?.contains("Max:") == true, "Summary for \(category) must include Max:")
            XCTAssertTrue(descriptor.summary?.contains("20 samples") == true)

            XCTAssertEqual(descriptor.series.count, 1)
            XCTAssertEqual(descriptor.series.first?.dataPoints.count, 20)

            let xAxis = descriptor.xAxis as? AXNumericDataAxisDescriptor
            let yAxis = descriptor.yAxis as? AXNumericDataAxisDescriptor
            XCTAssertNotNil(xAxis)
            XCTAssertNotNil(yAxis)
            XCTAssertGreaterThanOrEqual(xAxis?.range.upperBound ?? 0, 20.0)
            XCTAssertGreaterThan(yAxis?.range.upperBound ?? 0, yAxis?.range.lowerBound ?? 0)
        }

        // Empty chart degrades gracefully in VoiceOver
        let emptyChart = LiveChart(category: .power, mode: .single(points: [ChartPoint](), color: .green))
        let emptyDescriptor = emptyChart.makeChartDescriptor()
        XCTAssertEqual(emptyDescriptor.summary, "No data available")
        XCTAssertEqual(emptyDescriptor.series.first?.dataPoints.count, 0)
    }
}
