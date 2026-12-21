import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// Renders every popover page and Settings tab from fixture data. Set `ISTATS_SNAPSHOT_DIR`
/// to also write the images as PNG files for visual review.
@MainActor
final class PopoverRenderTests: XCTestCase {

    private struct Variant {
        let name: String
        var appearance: NSAppearance.Name = .darkAqua
        var hasBattery = true
        var hasFans = true
        var hasData = true
    }

    private let gb: UInt64 = 1_073_741_824

    func testEveryPageRendersInEveryVariant() throws {
        let variants = [
            Variant(name: "dark"),
            Variant(name: "light", appearance: .aqua),
            Variant(name: "desktop-fanless", hasBattery: false, hasFans: false),
            Variant(name: "no-data", hasData: false),
        ]
        for variant in variants {
            let (preferences, coordinator) = makeContext(variant)
            let destinations = [PanelDestination.overview] + PanelDestination.pageCategories(
                enabled: preferences.enabledCategories,
                hasBattery: variant.hasBattery
            ).map { PanelDestination.category($0) }

            for destination in destinations {
                let view = PopoverRootView(
                    destination: destination,
                    coordinator: coordinator,
                    preferences: preferences,
                    expanded: variant.name == "light"
                )
                .background(Color(nsColor: .windowBackgroundColor))
                let size = try render(view, appearance: variant.appearance, name: "\(variant.name)-\(destination.storageKey)")
                XCTAssertEqual(size.width, Instrument.Size.panelWidth, accuracy: 1, "\(variant.name) \(destination)")
                XCTAssertGreaterThan(size.height, 100, "\(variant.name) \(destination)")
                XCTAssertLessThanOrEqual(size.height, Instrument.Size.maxHeight + 1, "\(variant.name) \(destination)")
            }
        }
    }

    func testEverySettingsTabRenders() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "settings"))
        let navigation = SettingsNavigationModel(store: preferences)
        for (variant, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for tab in SettingsTab.allCases {
                navigation.select(tab.section)
                let view = SettingsView(store: preferences, coordinator: coordinator, navigation: navigation)
                    .background(Color(nsColor: .windowBackgroundColor))
                let size = try render(view, appearance: appearance, name: "settings-\(variant)-\(tab.rawValue)")
                XCTAssertEqual(size.width, SettingsView.windowSize.width, accuracy: 1)
            }
        }
    }

    func testWelcomeRenders() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "welcome"))
        let view = WelcomeView(model: WelcomeFlowModel(store: preferences, coordinator: coordinator))
            .background(Color(nsColor: .windowBackgroundColor))
        _ = try render(view, appearance: .darkAqua, name: "welcome")
    }

    // MARK: - Rendering

    private func render<V: View>(_ view: V, appearance: NSAppearance.Name, name: String) throws -> CGSize {
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 700, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        window.orderFrontRegardless()
        defer { window.close() }

        // The popover measures its page before it settles on a height.
        for _ in 0..<4 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let size = hosting.fittingSize
        window.setContentSize(size)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        if let directory = ProcessInfo.processInfo.environment["ISTATS_SNAPSHOT_DIR"] {
            let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        return size
    }

    // MARK: - Fixtures

    private func makeContext(_ variant: Variant) -> (PreferencesStore, MetricsCoordinator) {
        let suite = "test.istats.render.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let preferences = PreferencesStore(userDefaults: defaults)
        let coordinator = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: preferences
        )
        guard variant.hasData else { return (preferences, coordinator) }

        let start = Date().addingTimeInterval(-60)
        for tick in 0..<60 {
            let date = start.addingTimeInterval(Double(tick))
            coordinator.handleReadings(readings(variant, tick: Double(tick), date: date))
        }
        coordinator.updateProcessesForTesting(processes())
        return (preferences, coordinator)
    }

    private func readings(_ variant: Variant, tick: Double, date: Date) -> [MetricReading] {
        let wave = (sin(tick / 6) + 1) / 2
        let cpu = CPUSample(
            totalUsage: 18 + wave * 30,
            perCore: (0..<14).map { Double(($0 * 17 + Int(tick)) % 90) },
            user: 12 + wave * 20, system: 6 + wave * 10, idle: 82 - wave * 30,
            loadAverage: LoadAverage(oneMinute: 3.1, fiveMinute: 2.8, fifteenMinute: 2.4),
            efficiencyCoreCount: 4, performanceCoreCount: 10
        )
        let memory = MemorySample(
            total: 48 * gb, used: 29 * gb, free: 6 * gb, wired: 5 * gb, compressed: 4 * gb,
            cached: 11 * gb, swapUsed: 2 * gb, pressure: .normal, appMemory: 20 * gb,
            swapTotal: 4 * gb, swapFree: 2 * gb, pageInBytesPerSec: 2_400_000, swapInBytesPerSec: 0
        )
        let gpu = GPUSample(
            utilization: 9 + wave * 20, tempCelsius: 48, powerWatts: 3.4, coreCount: 20,
            deviceName: "Apple M4 Pro", allocatedMemory: 3 * gb, recommendedMaxMemory: 36 * gb,
            rendererUtilization: 12 + wave * 8, tilerUtilization: 7 + wave * 5, isUnifiedMemory: true,
            displayCount: 1, metalFeatureSet: "Metal 3"
        )
        let thermal = ThermalSample(
            sensors: [
                SensorReading(name: "CPU Performance Core 1", celsius: 58 + wave * 6),
                SensorReading(name: "CPU Efficiency Core 1", celsius: 51),
                SensorReading(name: "GPU Cluster", celsius: 48),
                SensorReading(name: "SSD NAND", celsius: 39),
                SensorReading(name: "Battery", celsius: 31),
            ],
            pressure: .nominal
        )
        let fans = FanSample(fans: variant.hasFans ? [
            FanReading(name: "Left Fan", rpm: 2317, minRPM: 1500, maxRPM: 5800),
            FanReading(name: "Right Fan", rpm: 2502, minRPM: 1500, maxRPM: 6200),
        ] : [])
        let network = NetworkSample(
            interfaces: [InterfaceThroughput(
                interfaceName: "en0", bytesInPerSec: 800_000 + wave * 3_000_000, bytesOutPerSec: 120_000 + wave * 400_000,
                totalBytesIn: 4 * gb, totalBytesOut: gb, ipv4Address: "192.168.1.23", type: .wifi
            )],
            primaryInterface: "en0", primaryType: .wifi, localIPv4: "192.168.1.23",
            gatewayIPv4: "192.168.1.1", primaryDNS: "192.168.1.1",
            wifiDetails: WiFiLinkTelemetry(ssid: "Home", rssi: -58, noise: -92, txRate: 866, channel: 44, band: "5 GHz"),
            connectionHealth: NetworkConnectionHealth(
                status: .connected, reason: "Connected", isPathSatisfied: true,
                isInternetReachable: true, latencyMs: 18
            )
        )
        let disk = DiskSample(
            volumes: [
                VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 994 * gb, used: 612 * gb, free: 382 * gb),
                VolumeCapacity(name: "Backup Drive", mountPoint: "/Volumes/Backup", total: 1863 * gb, used: 1200 * gb, free: 663 * gb),
            ],
            io: DiskIO(bytesReadPerSec: wave * 24_000_000, bytesWrittenPerSec: wave * 8_000_000, readOpsPerSec: 210, writeOpsPerSec: 80),
            health: DiskHealth(smartLog: [0, 0x3F, 1, 100, 10, 2] + [UInt8](repeating: 0, count: 506))
        )
        let power = variant.hasBattery
            ? PowerSample(
                hasBattery: true, charge: 76, state: .discharging, timeRemaining: 4.5 * 3600, cycleCount: 112,
                condition: "Normal", designCapacity: 6249, currentMaxCapacity: 5890, powerDrawWatts: 12.4,
                voltageVolts: 12.6, amperageMilliAmps: -980, designCycleCount: 1000, systemWatts: 26.3, accessories: [AccessoryBattery(name: "Magic Mouse", percent: 64)]
            )
            : PowerSample(hasBattery: false, state: .acConnected)

        return [
            .cpu(Sample(value: cpu, timestamp: date)),
            .memory(Sample(value: memory, timestamp: date)),
            .gpu(Sample(value: gpu, timestamp: date)),
            .thermal(Sample(value: thermal, timestamp: date)),
            .fan(Sample(value: fans, timestamp: date)),
            .network(Sample(value: network, timestamp: date)),
            .disk(Sample(value: disk, timestamp: date)),
            .power(Sample(value: power, timestamp: date)),
        ]
    }

    private func processes() -> ProcessSample {
        let items = [
            ProcessInfoItem(pid: 1, name: "Xcode", cpuPercent: 42, memoryBytes: 8 * gb, diskBytesPerSec: 6_200_000, energyWatts: 4.2, gpuPercent: 14),
            ProcessInfoItem(pid: 2, name: "Google Chrome", cpuPercent: 18, memoryBytes: 4 * gb, diskBytesPerSec: 900_000, energyWatts: 1.7),
            ProcessInfoItem(pid: 3, name: "Visual Studio Code", cpuPercent: 7, memoryBytes: 2 * gb, diskBytesPerSec: 120_000, energyWatts: 0.6),
        ]
        return ProcessSample(
            topCPU: items, topMemory: items, topDisk: items, topEnergy: items,
            sleepBlockers: [SleepBlocker(pid: 4, name: "zoom.us", reason: "Video call", kind: .display)],
            topGPU: items
        )
    }
}
