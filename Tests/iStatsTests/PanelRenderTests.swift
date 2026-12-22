import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// Renders every panel and Settings section from fixture data. Set `ISTATS_SNAPSHOT_DIR`
/// to also write the images as PNG files for visual review.
@MainActor
final class PanelRenderTests: XCTestCase {

    private struct Variant {
        let name: String
        var appearance: NSAppearance.Name = .darkAqua
        var hasBattery = true
        var hasFans = true
        var hasData = true
        var isUnderPressure = false
    }

    private let gb: UInt64 = 1_073_741_824

    func testEveryPanelRenders() throws {
        let variants = [
            Variant(name: "dark"),
            Variant(name: "light", appearance: .aqua),
            Variant(name: "desktop-fanless", hasBattery: false, hasFans: false),
            Variant(name: "no-data", hasData: false),
        ]
        for variant in variants {
            let (preferences, coordinator) = makeContext(variant)
            let destinations = [PanelDestination.overview] + MetricCategory.allCases.map(PanelDestination.category)
            for destination in destinations {
                let view = PanelFactory.makePanelView(
                    destination: destination, initialTab: .overview, coordinator: coordinator, preferences: preferences
                )
                .environmentObject(preferences)
                .environmentObject(coordinator)
                .background(Color(nsColor: .windowBackgroundColor))
                let size = try render(view, appearance: variant.appearance, name: "\(variant.name)-\(destination.renderName)")
                XCTAssertGreaterThan(size.height, 100)
            }
        }
    }

    /// Details and History of every category, the help sheet and the welcome window.
    func testSecondaryPagesRender() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "pages"))
        for category in MetricCategory.allCases {
            for tab in [PopoverTab.detail, .history] {
                let view = PanelFactory.makePanelView(
                    destination: .category(category), initialTab: tab, coordinator: coordinator, preferences: preferences
                )
                .environmentObject(preferences)
                .environmentObject(coordinator)
                .background(Color(nsColor: .windowBackgroundColor))
                _ = try render(view, appearance: .darkAqua, name: "page-\(category.rawValue)-\(tab == .detail ? "details" : "history")")
            }
        }
        let help = GlossarySheetView(
            destination: .overview, enabledCategories: Set(MetricCategory.allCases), hasBattery: true, onDismiss: {}
        )
        .background(Color(nsColor: .windowBackgroundColor))
        _ = try render(help, appearance: .darkAqua, name: "help")
    }

    /// Every widget style on light and dark menu bars, three times their real size.
    func testMenuBarWidgetsRender() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "widgets"))
        for (variant, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            let view = VStack(alignment: .leading, spacing: 14) {
                ForEach(MetricCategory.allCases, id: \.self) { category in
                    HStack(spacing: 22) {
                        Text(category.rawValue).frame(width: 60, alignment: .leading)
                        ForEach(WidgetCatalog.entries(for: category), id: \.style) { entry in
                            let result = MenuBarIconRenderer.render(
                                config: MenuBarItemConfig(category: category, style: entry.style),
                                coordinator: coordinator, preferences: preferences
                            )
                            VStack(spacing: 4) {
                                if let image = result.image {
                                    Image(nsImage: image).scaleEffect(2.4)
                                        .frame(width: image.size.width * 2.4, height: 50)
                                }
                                Text(entry.style.rawValue).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
            .background(Color(nsColor: .windowBackgroundColor))
            _ = try render(view, appearance: appearance, name: "widgets-\(variant)")
        }
    }

    func testEverySettingsSectionRenders() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "settings"))
        let navigation = SettingsNavigationModel(store: preferences)
        for section in [SettingsSection.general, .appearance, .menuBar, .category(.cpu), .notifications, .about] {
            navigation.select(section)
            let view = SettingsView(store: preferences, coordinator: coordinator, navigation: navigation)
                .frame(width: 820, height: 620)
                .background(Color(nsColor: .windowBackgroundColor))
            _ = try render(view, appearance: .darkAqua, name: "settings-\(section.storageKey)")
        }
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

        // Preferences and lazy grids settle after the first pass.
        for _ in 0..<2 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let size = hosting.fittingSize
        window.setContentSize(size)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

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

        // An hour of readings: a build 23 minutes ago, a GPU job 48 minutes ago, a download 40 minutes ago.
        let now = Date()
        for tick in Array(stride(from: -3_600.0, to: -60, by: 5)) + Array(stride(from: -60.0, through: 0, by: 1.5)) {
            coordinator.handleReadings(readings(variant, tick: tick, date: now.addingTimeInterval(tick)))
        }
        coordinator.updateProcessesForTesting(processes(building: false))
        return (preferences, coordinator)
    }

    private func bump(_ tick: Double, at minute: Double, width: Double) -> Double {
        exp(-pow((tick / 60 - minute) / width, 2))
    }

    private func readings(_ variant: Variant, tick: Double, date: Date) -> [MetricReading] {
        let noise = (sin(tick / 37) + sin(tick / 91) * 0.6 + 1.6) / 3.2
        let build = bump(tick, at: -23, width: 3)
        let wave = min(1, noise * 0.3 + bump(tick, at: -40, width: 3) + bump(tick, at: -48, width: 4) * 0.8)
        let usage = min(98, 9 + noise * 12 + build * 82)
        let cpu = CPUSample(
            totalUsage: usage,
            perCore: (0..<14).map { min(100, usage * (1.6 - Double($0) * 0.09)) },
            user: usage * 0.7, system: usage * 0.3, idle: 100 - usage,
            loadAverage: LoadAverage(oneMinute: 3.1, fiveMinute: 2.8, fifteenMinute: 2.4),
            frequencyHz: 2_900_000_000,
            efficiencyCoreCount: 4, performanceCoreCount: 10
        )
        let memory = MemorySample(
            total: 48 * gb, used: UInt64((29 + build * 9) * Double(gb)), free: 6 * gb, wired: 5 * gb, compressed: 4 * gb,
            cached: 11 * gb, swapUsed: 2 * gb, pressure: variant.isUnderPressure && tick > -300 ? .critical : .normal, appMemory: 20 * gb,
            swapTotal: 4 * gb, swapFree: 2 * gb
        )
        let gpu = GPUSample(
            utilization: 9 + wave * 30 + (tick > -40 && tick < -15 ? 45 * noise : 0), tempCelsius: 48, powerWatts: 3.4, coreCount: 20,
            deviceName: "Apple M4 Pro", allocatedMemory: 3 * gb, recommendedMaxMemory: 36 * gb,
            rendererUtilization: 12 + wave * 8, tilerUtilization: 7 + wave * 5, isUnifiedMemory: true,
            displayCount: 1, metalFeatureSet: "Metal 3"
        )
        let thermal = ThermalSample(
            sensors: [
                SensorReading(name: "CPU Performance Core 1", celsius: 46 + bump(tick, at: -2.2, width: 0.9) * 41 + noise * 4),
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
                interfaceName: "en0", bytesInPerSec: 20_000 + noise * 90_000 + bump(tick, at: -40, width: 2) * 40_000_000, bytesOutPerSec: 6_000 + noise * 40_000,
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
            io: DiskIO(bytesReadPerSec: (tick > -55 && tick < -30 ? 40_000_000 * noise : 0) + noise * 60_000 + build * 300_000_000, bytesWrittenPerSec: 30_000 + noise * 90_000 + build * 120_000_000, readOpsPerSec: 210, writeOpsPerSec: 80)
        )
        let power = variant.hasBattery
            ? PowerSample(
                hasBattery: true, charge: 76 - tick / 60 * 0.3, state: .discharging, timeRemaining: 4.5 * 3600, cycleCount: 112,
                condition: "Normal", designCapacity: 6249, currentMaxCapacity: 5890, powerDrawWatts: 12.4,
                voltageVolts: 12.6, amperageMilliAmps: -980, designCycleCount: 1000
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

    private func processes(building: Bool) -> ProcessSample {
        let xcode = ProcessInfoItem(pid: 1, name: "Xcode", bundleID: "com.apple.dt.Xcode", cpuPercent: building ? 980 : 12, memoryBytes: (building ? 14 : 8) * gb)
        let others = [
            ProcessInfoItem(pid: 2, name: "Safari", bundleID: "com.apple.Safari", cpuPercent: 84, memoryBytes: 4 * gb),
            ProcessInfoItem(pid: 3, name: "Music", bundleID: "com.apple.Music", cpuPercent: 24, memoryBytes: gb),
            ProcessInfoItem(pid: 4, name: "Mail", bundleID: "com.apple.mail", cpuPercent: 18, memoryBytes: gb / 2),
        ]
        return ProcessSample(
            topCPU: building ? [xcode] + others : others + [xcode], topMemory: [xcode] + others
        )
    }
}

private extension PanelDestination {
    var renderName: String {
        switch self {
        case .overview: return "overview"
        case .category(let category): return category.rawValue
        }
    }
}
