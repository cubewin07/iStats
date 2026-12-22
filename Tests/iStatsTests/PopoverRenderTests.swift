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
        var isUnderPressure = false
    }

    private struct State {
        let name: String
        let variant: Variant
        var destination: PanelDestination = .overview
        var range: TimelineRange = .hour
        var playhead: Int?
        var showsDetails = false
    }

    private let gb: UInt64 = 1_073_741_824

    func testEveryStateRendersAtTheSameSize() throws {
        let dark = Variant(name: "dark")
        let light = Variant(name: "light", appearance: .aqua)
        let desktop = Variant(name: "desktop-fanless", hasBattery: false, hasFans: false)
        let empty = Variant(name: "no-data", hasData: false)
        var states: [State] = []
        for variant in [dark, light] {
            states.append(State(name: "calm", variant: variant))
            states.append(State(name: "rewound-cpu", variant: variant, destination: .category(.cpu), playhead: 37))
            for category in LaneModel.categories(enabled: Set(MetricCategory.allCases)) {
                states.append(State(name: category.rawValue, variant: variant, destination: .category(category)))
                states.append(State(name: "\(category.rawValue)-details", variant: variant, destination: .category(category), showsDetails: true))
            }
        }
        states += [
            State(name: "rewound-memory", variant: dark, destination: .category(.memory), playhead: 37),
            State(name: "ten-minutes", variant: dark, destination: .category(.gpu), range: .tenMinutes),
            State(name: "day", variant: dark, destination: .category(.cpu), range: .day),
            State(name: "pressure", variant: Variant(name: "dark", isUnderPressure: true)),
            State(name: "calm", variant: desktop),
            State(name: "thermal", variant: desktop, destination: .category(.thermal)),
            State(name: "calm", variant: empty),
            State(name: "cpu", variant: empty, destination: .category(.cpu)),
        ]

        var contexts: [String: (PreferencesStore, MetricsCoordinator)] = [:]
        for state in states {
            let key = "\(state.variant.name)-\(state.variant.isUnderPressure)"
            let (preferences, coordinator) = contexts[key] ?? makeContext(state.variant)
            contexts[key] = (preferences, coordinator)
            preferences.timelineRange = state.range
            let view = RingsView(
                destination: state.destination, coordinator: coordinator, preferences: preferences,
                playhead: state.playhead, showsDetails: state.showsDetails
            )
            .background(Color(nsColor: .windowBackgroundColor))
            let name = "\(state.variant.name)-\(state.name)"
            let size = try render(view, appearance: state.variant.appearance, name: name)
            XCTAssertEqual(size.width, Instrument.Size.panelWidth, accuracy: 1, name)
            XCTAssertLessThanOrEqual(size.height, Instrument.Size.maxHeight, name)
            XCTAssertEqual(size.height, RingsView.contentHeight + 2 * Instrument.Space.xl, accuracy: 1, "\(name): opening a metric must not resize the popover")
        }
    }

    func testEverySettingsTabRenders() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "settings"))
        preferences.notificationsEnabled = true
        for kind in [AlertKind.cpu, .temperature, .batteryLow, .disk] { preferences.updateAlertRule(kind) { $0.enabled = true } }
        preferences.updateAlertRule(.cpu) { $0.threshold = 60; $0.sustainSeconds = 60 }
        let navigation = SettingsNavigationModel(store: preferences)
        for (variant, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for tab in SettingsTab.allCases {
                navigation.select(tab.section)
                let view = SettingsView(store: preferences, coordinator: coordinator, navigation: navigation)
                    .background(Color(nsColor: .windowBackgroundColor))
                let size = try render(view, appearance: appearance, name: "settings-\(variant)-\(tab.rawValue)")
                XCTAssertEqual(size.width, SettingsView.windowSize.width, accuracy: 1)
            }
            navigation.select(.menuBar)
            preferences.menuBarIsQuiet = false
            let widgets = SettingsView(store: preferences, coordinator: coordinator, navigation: navigation)
                .background(Color(nsColor: .windowBackgroundColor))
            _ = try render(widgets, appearance: appearance, name: "settings-\(variant)-widgets")
            preferences.menuBarIsQuiet = true

            // The parts of the long pages that need scrolling.
            let pages: [(String, AnyView)] = [
                ("general", AnyView(GeneralPage(store: preferences, coordinator: coordinator))),
                ("alerts", AnyView(AlertsPage(store: preferences, coordinator: coordinator))),
            ]
            for (name, page) in pages {
                let tall = page.frame(width: 620, height: 1_250).background(Color(nsColor: .windowBackgroundColor))
                _ = try render(tall, appearance: appearance, name: "settings-\(variant)-\(name)-full")
            }
        }
    }

    func testWelcomeRenders() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "welcome"))
        let view = WelcomeView(model: WelcomeFlowModel(store: preferences, coordinator: coordinator))
            .background(Color(nsColor: .windowBackgroundColor))
        for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            let size = try render(view, appearance: appearance, name: "welcome-\(name)")
            XCTAssertEqual(size.height, WelcomeView.windowSize.height, accuracy: 1)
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
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))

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

        coordinator.samplesProcessesOnDemand = false
        // An hour of readings: a build 23 minutes ago, a GPU job 48 minutes ago, a download 40 minutes ago.
        let now = Date()
        for tick in stride(from: -3_600.0, through: 0, by: 10) {
            coordinator.handleReadings(readings(variant, tick: tick, date: now.addingTimeInterval(tick)))
        }
        for tick in stride(from: -3_600.0, through: 0, by: 30) {
            coordinator.recordAppMoment(processes(building: bump(tick, at: -23, width: 3) > 0.3), at: now.addingTimeInterval(tick))
        }
        coordinator.recordEventForTesting(.chargerDisconnected, at: now.addingTimeInterval(-33 * 60))
        coordinator.recordEventForTesting(.appOpened("Xcode"), at: now.addingTimeInterval(-27 * 60))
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
            swapTotal: 4 * gb, swapFree: 2 * gb, pageInBytesPerSec: 2_400_000, swapInBytesPerSec: 0
        )
        let gpu = GPUSample(
            utilization: 9 + wave * 30, tempCelsius: 48, powerWatts: 3.4, coreCount: 20,
            deviceName: "Apple M4 Pro", allocatedMemory: 3 * gb, recommendedMaxMemory: 36 * gb,
            rendererUtilization: 12 + wave * 8, tilerUtilization: 7 + wave * 5, isUnifiedMemory: true,
            displayCount: 1, metalFeatureSet: "Metal 3"
        )
        let thermal = ThermalSample(
            sensors: [
                SensorReading(name: "CPU Performance Core 1", celsius: 46 + bump(tick, at: -21, width: 5) * 47 + noise * 4),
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
            io: DiskIO(bytesReadPerSec: noise * 60_000 + build * 300_000_000, bytesWrittenPerSec: 30_000 + noise * 90_000 + build * 120_000_000, readOpsPerSec: 210, writeOpsPerSec: 80),
            health: DiskHealth(smartLog: [0, 0x3F, 1, 100, 10, 2] + [UInt8](repeating: 0, count: 506))
        )
        let power = variant.hasBattery
            ? PowerSample(
                hasBattery: true, charge: 76 - tick / 60 * 0.3, state: .discharging, timeRemaining: 4.5 * 3600, cycleCount: 112,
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

    private func processes(building: Bool) -> ProcessSample {
        let xcode = ProcessInfoItem(pid: 1, name: "Xcode", cpuPercent: building ? 980 : 12, memoryBytes: (building ? 14 : 8) * gb, diskBytesPerSec: 6_200_000, energyWatts: 4.2, gpuPercent: 3)
        let others = [
            ProcessInfoItem(pid: 2, name: "Safari", cpuPercent: 84, memoryBytes: 4 * gb, diskBytesPerSec: 900_000, energyWatts: 1.7, gpuPercent: 9, appPath: "/Applications/Safari.app"),
            ProcessInfoItem(pid: 3, name: "Music", cpuPercent: 24, memoryBytes: gb, diskBytesPerSec: 120_000, energyWatts: 0.6, appPath: "/System/Applications/Music.app"),
            ProcessInfoItem(pid: 4, name: "Mail", cpuPercent: 18, memoryBytes: gb / 2, diskBytesPerSec: 40_000, energyWatts: 0.2, appPath: "/System/Applications/Mail.app"),
        ]
        return ProcessSample(
            topCPU: building ? [xcode] + others : others + [xcode], topMemory: [xcode] + others, topDisk: [xcode] + others, topEnergy: [xcode] + others,
            sleepBlockers: [SleepBlocker(pid: 5, name: "Music", reason: "Playing audio", kind: .system), SleepBlocker(pid: 4, name: "zoom.us", reason: "Video call", kind: .display)],
            topGPU: Array(others.prefix(1)) + [xcode]
        )
    }
}
