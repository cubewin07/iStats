import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

@MainActor
final class SwiftUIViewsTests: XCTestCase {

    private func makeContext() -> (UserDefaults, PreferencesStore, MetricsCoordinator, String) {
        let suiteName = "test.istats.swiftui.views.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(preferencesStore: prefs)
        return (defaults, prefs, coord, suiteName)
    }

    private func cleanup(defaults: UserDefaults, suiteName: String) {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - 1. PanelFactory Layout and Data Binding

    // MARK: - 2. PanelFactory Exhaustive 32-Widget Permutations Test

    func testPanelFactoryExhaustiveRenderAcrossAllCatalogWidgets() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        // Populate live samples
        coord.handleReading(.cpu(Sample(value: CPUSample(totalUsage: 42.0, perCore: [30.0, 54.0], user: 22.0, system: 20.0, idle: 58.0, efficiencyCoreCount: 2, performanceCoreCount: 2))))
        coord.handleReading(.memory(Sample(value: MemorySample(total: 16 * 1024 * 1024 * 1024, used: 10 * 1024 * 1024 * 1024, free: 6 * 1024 * 1024 * 1024, wired: 3 * 1024 * 1024 * 1024, compressed: 1 * 1024 * 1024 * 1024, cached: 2 * 1024 * 1024 * 1024, swapUsed: 512 * 1024 * 1024, pressure: .normal))))
        coord.handleReading(.gpu(Sample(value: GPUSample(utilization: 60.0, memoryUsed: 2048, tempCelsius: 58.0, powerWatts: 8.5))))
        coord.handleReading(.thermal(Sample(value: ThermalSample(sensors: [
            SensorReading(name: "CPU Package", celsius: 52.0),
            SensorReading(name: "GPU Cluster 1", celsius: 50.0),
            SensorReading(name: "Memory Module A", celsius: 48.0),
            SensorReading(name: "Storage NAND", celsius: 39.0),
            SensorReading(name: "Battery", celsius: 31.0)
        ], pressure: .nominal))))
        coord.handleReading(.fan(Sample(value: FanSample(fans: [
            FanReading(name: "Left Fan", rpm: 2100, minRPM: 1800, maxRPM: 6000),
            FanReading(name: "Right Fan", rpm: 2200, minRPM: 1800, maxRPM: 6000)
        ]))))
        coord.handleReading(.network(Sample(value: NetworkSample(interfaces: [
            InterfaceThroughput(interfaceName: "en0", bytesInPerSec: 500_000, bytesOutPerSec: 250_000, totalBytesIn: 10_000_000, totalBytesOut: 5_000_000)
        ]))))
        coord.handleReading(.disk(Sample(value: DiskSample(
            volumes: [VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 500_000_000_000, used: 300_000_000_000, free: 200_000_000_000)],
            io: DiskIO(bytesReadPerSec: 50_000_000, bytesWrittenPerSec: 25_000_000, readOpsPerSec: 150, writeOpsPerSec: 80)
        ))))
        coord.handleReading(.power(Sample(value: PowerSample(hasBattery: true, charge: 75.0, state: .discharging, timeRemaining: 5400, powerDrawWatts: 18.0, adapterWatts: 0.0))))

        for config in MenuBarItemConfig.allAvailableItems {
            let view = PanelFactory.makePanelView(
                config: config,
                coordinator: coord,
                preferences: prefs
            )
            let hosting = NSHostingView(rootView: AnyView(view))
            hosting.frame = CGRect(x: 0, y: 0, width: 352, height: 500)
            hosting.layoutSubtreeIfNeeded()
            let fit = hosting.fittingSize
            XCTAssertGreaterThan(fit.width, 100, "Populated width for \(config.category) - \(config.style) should be >= 100pt")
            XCTAssertGreaterThan(fit.height, 50, "Populated height for \(config.category) - \(config.style) should be >= 50pt")
        }
    }

    // MARK: - 3. 8 Purpose-Driven Panels Concrete Layout & Tabs

    // MARK: - 4. SettingsView and Panes Layout

    func testSettingsViewLayout() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        let prefsView = SettingsView(store: prefs, coordinator: coord, navigation: SettingsNavigationModel(store: prefs))
        let hosting = NSHostingView(rootView: prefsView)
        hosting.frame = CGRect(x: 0, y: 0, width: 880, height: 600)
        hosting.layoutSubtreeIfNeeded()

        let fit = hosting.fittingSize
        XCTAssertGreaterThan(fit.width, 400)
        XCTAssertGreaterThan(fit.height, 300)
    }

    func testMenuBarPageWithMultiSourceThermalAndFanlessState() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        // Configure multi-source temperature widgets
        prefs.menuBarItems = [
            MenuBarItemConfig(category: .thermal, style: .text, source: .cpu),
            MenuBarItemConfig(category: .thermal, style: .glyph, source: .gpu),
            MenuBarItemConfig(category: .network, style: .throughput, throughputLayout: .singleLine),
            MenuBarItemConfig(category: .cpu, style: .gauge, showLabel: true)
        ]

        // Fanless hardware sample
        coord.handleReading(.fan(Sample(value: FanSample(fans: []))))
        coord.handleReading(.thermal(Sample(value: ThermalSample(sensors: [
            SensorReading(name: "CPU Core", celsius: 48.0),
            SensorReading(name: "GPU MESA", celsius: 52.0)
        ], pressure: .nominal))))

        let pane = MenuBarPage(store: prefs, coordinator: coord)
        let hosting = NSHostingView(rootView: pane)
        hosting.frame = CGRect(x: 0, y: 0, width: 700, height: 500)
        hosting.layoutSubtreeIfNeeded()

        let fit = hosting.fittingSize
        XCTAssertGreaterThan(fit.width, 100)
        XCTAssertGreaterThan(fit.height, 50)

        // Verify active items retained in store
        XCTAssertTrue(prefs.isExactItemEnabled(category: .thermal, style: .text, source: .cpu))
        XCTAssertTrue(prefs.isExactItemEnabled(category: .thermal, style: .glyph, source: .gpu))
    }

    // MARK: - 8. HistoryPage v3 Tests (Task 8.5.5 / B8, B9, B10, Kit v2)

    // MARK: - 9. Stage 4 & Stage 5: Polished Panels (8.5.8a–h) & InstrumentGalleryPreview

    private func populateRichTelemetry(in coord: MetricsCoordinator, endingAt endDate: Date, count: Int = 65) {
        let gib: UInt64 = 1_073_741_824
        var batch: [MetricReading] = []
        batch.reserveCapacity(count * 8)

        for i in 0..<count {
            let ts = endDate.addingTimeInterval(-Double(count - 1 - i))
            let wave = Double(i % 12)
            batch.append(.cpu(Sample(
                value: CPUSample(
                    totalUsage: 28.0 + wave * 1.5,
                    perCore: [18.0 + wave, 22.0 + wave, 16.0, 20.0, 35.0 + wave, 38.0 + wave, 30.0, 32.0, 34.0, 36.0],
                    user: 18.0 + wave,
                    system: 10.0 + wave * 0.5,
                    idle: 72.0 - wave * 1.5,
                    loadAverage: LoadAverage(oneMinute: 2.4, fiveMinute: 2.1, fifteenMinute: 1.8),
                    frequencyHz: 3_120_000_000,
                    efficiencyCoreCount: 4,
                    performanceCoreCount: 6
                ),
                timestamp: ts
            )))
            batch.append(.memory(Sample(
                value: MemorySample(
                    total: 16 * gib,
                    used: 10 * gib,
                    free: 6 * gib,
                    wired: 3 * gib,
                    compressed: 1 * gib,
                    cached: 2 * gib,
                    swapUsed: 256 * 1024 * 1024,
                    pressure: .normal,
                    appMemory: 6 * gib,
                    active: 4 * gib,
                    inactive: 2 * gib,
                    swapTotal: 2 * gib,
                    swapFree: (2 * gib) - (256 * 1024 * 1024)
                ),
                timestamp: ts
            )))
            batch.append(.gpu(Sample(
                value: GPUSample(
                    utilization: 34.0 + wave * 2.0,
                    memoryUsed: 2 * gib,
                    tempCelsius: 52.0 + wave * 0.4,
                    powerWatts: 7.5 + wave * 0.3,
                    coreCount: 16,
                    deviceName: "Apple M3 Pro",
                    allocatedMemory: 2 * gib,
                    recommendedMaxMemory: 18 * gib,
                    rendererUtilization: 30.0 + wave,
                    tilerUtilization: 22.0 + wave * 0.5,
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
                        SensorReading(name: "CPU Performance Core 1", celsius: 56.0 + wave * 0.5),
                        SensorReading(name: "GPU Cluster 1", celsius: 51.0 + wave * 0.4),
                        SensorReading(name: "Memory Proximity", celsius: 42.0),
                        SensorReading(name: "Storage NAND", celsius: 36.0),
                        SensorReading(name: "Battery Sensor 1", celsius: 31.0)
                    ],
                    pressure: .nominal
                ),
                timestamp: ts
            )))
            batch.append(.fan(Sample(
                value: FanSample(fans: [
                    FanReading(name: "Left Fan", rpm: 1600 + Int(wave) * 30, minRPM: 1200, maxRPM: 5800),
                    FanReading(name: "Right Fan", rpm: 1680 + Int(wave) * 30, minRPM: 1200, maxRPM: 6000)
                ]),
                timestamp: ts
            )))
            batch.append(.network(Sample(
                value: NetworkSample(
                    interfaces: [
                        InterfaceThroughput(
                            interfaceName: "en0",
                            bytesInPerSec: 2_400_000.0 + wave * 100_000.0,
                            bytesOutPerSec: 450_000.0 + wave * 20_000.0,
                            totalBytesIn: 120_000_000,
                            totalBytesOut: 28_000_000,
                            ipv4Address: "192.168.1.42",
                            type: .wifi
                        ),
                        InterfaceThroughput(
                            interfaceName: "en5",
                            bytesInPerSec: 0,
                            bytesOutPerSec: 0,
                            totalBytesIn: 0,
                            totalBytesOut: 0,
                            ipv4Address: nil,
                            type: .ethernet
                        )
                    ],
                    primaryInterface: "en0",
                    primaryType: .wifi,
                    localIPv4: "192.168.1.42",
                    gatewayIPv4: "192.168.1.1",
                    primaryDNS: "1.1.1.1",
                    wifiDetails: WiFiLinkTelemetry(
                        ssid: "LabNet-5G",
                        rssi: -54,
                        noise: -92,
                        txRate: 866.0,
                        channel: 36,
                        band: "5 GHz"
                    )
                ),
                timestamp: ts
            )))
            batch.append(.disk(Sample(
                value: DiskSample(
                    volumes: [
                        VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 1_000_000_000_000, used: 480_000_000_000, free: 520_000_000_000),
                        VolumeCapacity(name: "Backup", mountPoint: "/Volumes/Backup", total: 2_000_000_000_000, used: 700_000_000_000, free: 1_300_000_000_000)
                    ],
                    io: DiskIO(
                        bytesReadPerSec: 18_000_000.0 + wave * 500_000.0,
                        bytesWrittenPerSec: 4_500_000.0 + wave * 200_000.0,
                        readOpsPerSec: 210,
                        writeOpsPerSec: 85
                    )
                ),
                timestamp: ts
            )))
            batch.append(.power(Sample(
                value: PowerSample(
                    hasBattery: true,
                    charge: 84.0,
                    state: .charging,
                    timeRemaining: 2400,
                    cycleCount: 112,
                    condition: "Normal",
                    designCapacity: 5100,
                    currentMaxCapacity: 4950,
                    powerDrawWatts: 18.5 + wave * 0.4,
                    adapterWatts: 96.0,
                    voltageVolts: 12.2,
                    amperageMilliAmps: 1800.0,
                    designCycleCount: 1000,
                    adapterName: "Apple 96W USB-C"
                ),
                timestamp: ts
            )))
        }
        coord.handleReadings(batch)
        coord.updateProcessesForTesting(ProcessSample(
            topCPU: [
                ProcessInfoItem(pid: 201, name: "Xcode", bundleID: "com.apple.dt.Xcode", cpuPercent: 32.4, memoryBytes: 2_400_000_000),
                ProcessInfoItem(pid: 202, name: "swift-frontend", bundleID: nil, cpuPercent: 18.1, memoryBytes: 900_000_000)
            ],
            topMemory: [
                ProcessInfoItem(pid: 201, name: "Xcode", bundleID: "com.apple.dt.Xcode", cpuPercent: 32.4, memoryBytes: 2_400_000_000),
                ProcessInfoItem(pid: 202, name: "swift-frontend", bundleID: nil, cpuPercent: 18.1, memoryBytes: 900_000_000)
            ],
            skippedCount: 0
        ))
    }

    #if DEBUG
    #endif
}
