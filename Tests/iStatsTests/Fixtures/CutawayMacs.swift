#if DEBUG
import Foundation
import XCTest
@testable import iStatsCore
@testable import iStats

/// The Macs and moments of design.md §10, for every panel. The readings are those that the tests of the panels have already;
/// here they get the parts of one Mac, so that all panels tell about the same one.
///
/// **What was recorded:** only the names of the sensors of `laptopSensors`, on a MacBook Pro with Apple silicon. The product
/// names are written as macOS writes them. **Everything else was put together:** all temperatures, speeds, loads, apps, drives
/// and chargers, and the sensors of every other Mac, from the names that `ThermalSampler` knows. No Mac except the MacBook Pro
/// was at hand. Names of apps, drives and networks are invented.
@MainActor
struct CutawayMac {
    enum Origin { case recorded, putTogether }

    let id: String
    let machine: Machine
    let origin: Origin
    var hasBattery = true
    var fans: [FanReading] = CutawayHeatPanelTests.fans(2_310, 2_490)
    var sensors: [(String, Double)]
    let cores: Int
    /// Nil where macOS names no clusters.
    let efficiencyCores: Int?
    var network = NetworkDiskPanelTests.NetworkState.board

    /// Which Mac Overview takes its board from.
    var drawn: MachineFamily { machine.family.drawn(hasBattery: hasBattery) }

    // MARK: - The Macs

    static let all = [pro, air, mini, studio, iMac, intel, unknown, unknownDesktop, manyCores, oneFan, hiddenFan, macPro]

    /// As `ThermalSampler` names them on an M-series MacBook Pro. No sensor for the memory. Recorded.
    static let laptopSensors = ["CPU Package"] + (1...14).map { "CPU Core \($0)" } + [
        "Efficiency Cores Cluster", "Efficiency Cores Die", "GPU Cluster 1", "GPU Cluster 2", "GPU Cluster 3", "SoC Core Cluster A", "SoC Core Cluster B",
        "Chipset / SoC", "SoC Hot Spot A", "SoC Hot Spot B", "Storage Flash (NAND)", "Battery", "Battery (Sensor 1)", "Battery (Sensor 2)", "Battery (Sensor 3)",
        "Palm Rest Proximity", "Trackpad Proximity", "Air Intake Left",
    ]
    /// Put together from the names in the code.
    static let desktopSensors = ["CPU Package", "CPU Core 1", "GPU Die", "GPU Cluster 3", "Heatsink", "Chipset / SoC", "Storage Flash (NAND)", "Battery"]

    private static func warm(_ names: [String]) -> [(String, Double)] {
        names.enumerated().map { index, name in
            let less = Double(index % 7) * 0.8
            return (name, name.contains("Battery") ? 30 : name.contains("Storage") ? 41 : name.contains("GPU") ? 51 - less : name.contains("CPU") ? 58 - less : 38 + less)
        }
    }
    private static func fan(_ index: Int, _ rpm: Int, most: Int = 4_900) -> FanReading { FanReading(name: "Fan \(index)", rpm: rpm, minRPM: 1_000, maxRPM: most) }
    private static func named(_ name: String?, _ identifier: String? = nil) -> Machine { Machine(productName: name, modelIdentifier: identifier) }

    static let pro = CutawayMac(
        id: "Pro", machine: named("MacBook Pro (14-inch, 2024)"), origin: .recorded, sensors: warm(laptopSensors), cores: 12, efficiencyCores: 4)
    static let air = CutawayMac(
        id: "Air", machine: named("MacBook Air (13-inch, M3, 2024)"), origin: .putTogether, fans: [], sensors: CutawayHeatPanelTests.boardSensors(.macBookAir),
        cores: 8, efficiencyCores: 4)
    static let mini = CutawayMac(
        id: "Mini", machine: named("Mac mini (2024)"), origin: .putTogether, hasBattery: false, fans: [fan(1, 1_500)],
        sensors: CutawayHeatPanelTests.boardSensors(.macMini), cores: 10, efficiencyCores: 6, network: .ethernet)
    static let studio = CutawayMac(
        id: "Studio", machine: named("Mac Studio (2025)"), origin: .putTogether, hasBattery: false, fans: [fan(1, 1_340, most: 3_400), fan(2, 1_330, most: 3_400)],
        sensors: CutawayHeatPanelTests.boardSensors(.macStudio), cores: 16, efficiencyCores: 4, network: .ethernet)
    static let iMac = CutawayMac(
        id: "iMac", machine: named("iMac (24-inch, 2024)"), origin: .putTogether, hasBattery: false, fans: [fan(1, 1_700), fan(2, 1_720)],
        sensors: CutawayHeatPanelTests.boardSensors(.iMac), cores: 10, efficiencyCores: 4)
    /// macOS names neither the clusters nor the product, only `hw.model`.
    static let intel = CutawayMac(
        id: "Intel", machine: named(nil, "MacBookPro15,1"), origin: .putTogether, sensors: warm(["CPU Package", "CPU Core 1", "CPU Core 2", "GPU Die", "Battery"]),
        cores: 12, efficiencyCores: nil)
    static let unknown = CutawayMac(
        id: "Unknown", machine: named(nil, "Mac99,1"), origin: .putTogether, sensors: warm(["CPU Package", "GPU Cluster 1"]), cores: 14, efficiencyCores: 4)
    static let unknownDesktop = CutawayMac(
        id: "UnknownDesktop", machine: named("Example Computer (2031)"), origin: .putTogether, hasBattery: false, fans: [fan(1, 1_500)], sensors: warm(desktopSensors),
        cores: 9, efficiencyCores: 3, network: .ethernet)
    static let manyCores = CutawayMac(
        id: "ManyCores", machine: named("Mac Studio (2025)"), origin: .putTogether, hasBattery: false, fans: [fan(1, 1_340, most: 3_400), fan(2, 1_330, most: 3_400)],
        sensors: CutawayHeatPanelTests.boardSensors(.macStudio), cores: 32, efficiencyCores: 8, network: .ethernet)
    static let oneFan = CutawayMac(
        id: "OneFan", machine: named("MacBook Pro (13-inch, M2, 2022)"), origin: .putTogether, fans: [fan(1, 2_400, most: 7_200)],
        sensors: CutawayHeatPanelTests.boardSensors(.macBookPro), cores: 8, efficiencyCores: 4)
    /// The picture of the Air has no fan, but the Intel Air has one.
    static let hiddenFan = CutawayMac(
        id: "HiddenFan", machine: named(nil, "MacBookAir9,1"), origin: .putTogether, fans: [fan(1, 2_700, most: 8_000)], sensors: warm(["CPU Package", "Battery"]),
        cores: 4, efficiencyCores: nil)
    /// Drawn as the Mac Studio, whose picture has two fans.
    static let macPro = CutawayMac(
        id: "MacPro", machine: named("Mac Pro (2023)"), origin: .putTogether, hasBattery: false, fans: [fan(1, 1_200), fan(2, 1_250), fan(3, 900)],
        sensors: CutawayHeatPanelTests.boardSensors(.macStudio), cores: 24, efficiencyCores: 8, network: .ethernet)

    // MARK: - Moments

    enum Moment: String, CaseIterable {
        case live, first, paused
        /// macOS reports nothing at all.
        case nothing
    }

    /// Every charger of design.md §10. All of them were put together.
    enum Charger: String, CaseIterable {
        case weak, wireless, nameless, beforeLaunch
    }

    typealias Driver = InstrumentGalleryTelemetryDriver

    /// The readings of this Mac for one panel.
    func driver(for destination: PanelDestination, _ moment: Moment = .live, unit: Units.TemperatureUnit = .celsius) -> Driver {
        let driver: Driver
        switch moment {
        case .first: driver = Driver(seedSampleCount: 0)
        case .nothing:
            driver = Driver(seedSampleCount: 0)
            driver.coordinator.handleReadings(MetricCategory.allCases.map { .unavailable(category: $0, reason: Self.reason, timestamp: Date()) })
        case .live, .paused: driver = live(destination, unit)
        }
        driver.coordinator.samplesProcessesOnDemand = false
        driver.coordinator.setMachineForTesting(machine)
        driver.preferences.temperatureUnit = unit
        if moment == .paused { driver.coordinator.setSamplingPaused(true) }
        return driver
    }

    static let reason = "macOS returned no data."

    private func live(_ destination: PanelDestination, _ unit: Units.TemperatureUnit) -> Driver {
        let driver: Driver
        switch destination {
        case .category(.cpu):
            driver = CutawayPanelTests.board(cores: load, efficiency: efficiencyCores ?? 0, isPartial: efficiencyCores == nil, hasApps: true)
        case .category(.memory), .category(.gpu): driver = MemoryGPUPanelTests.board()
        case .category(.thermal), .category(.fan):
            driver = CutawayHeatPanelTests.board(sensors: sensors, fans: fans, hours: 1.2, machine: machine, hasBattery: hasBattery, unit: unit)
        case .category(.power): return BatteryPanelTests.board(hasBattery ? .battery : .desktop, at: Date())
        case .category(.network), .category(.disk): driver = NetworkDiskPanelTests.board(network: network)
        case .overview: driver = OverviewPanelTests.board(drawn, isNearlyFull: false)
        }
        // The rest of this Mac, for the bottom bar and what the frame leaves out.
        let now = Date()
        var rest: [MetricReading] = []
        if destination == .overview {
            rest.append(.cpu(Sample(value: CutawayPanelTests.sample(
                load, efficiency: efficiencyCores ?? 0, user: 24, system: 10, isPartial: efficiencyCores == nil), timestamp: now)))
        }
        if destination != .category(.thermal), destination != .category(.fan) {
            rest.append(.fan(Sample(value: FanSample(fans: fans), timestamp: now)))
            if destination != .overview {
                rest.append(.power(Sample(value: hasBattery ? BatteryPanelTests.sample(.battery) : BatteryPanelTests.sample(.desktop), timestamp: now)))
            }
        }
        driver.coordinator.handleReadings(rest)
        return driver
    }

    /// Busy cores first in each cluster, as on the boards.
    private var load: [Double] {
        let slow = efficiencyCores ?? 0
        return (0..<cores).map { $0 < slow ? 61 - 3 * Double($0) : max(3, 58 - 6 * Double($0 - slow)) }
    }

    /// The Battery panel with one of the chargers.
    static func driver(with charger: Charger) -> Driver {
        let driver: Driver
        switch charger {
        case .weak: driver = BatteryPanelTests.board(.weak, at: Date())
        case .wireless: driver = BatteryPanelTests.board(.charging, at: Date()) {
            ChargerReading(sizeWatts: 15, isWireless: true, arrivingWatts: $0.arrivingWatts.map { min($0, 13.4) }, macWatts: 9.2, batteryWatts: 4.2)
        }
        case .nameless: driver = BatteryPanelTests.board(.charging, at: Date(), isPartial: true)
        // iStats saw it connected from the first reading on, so it does not know since when.
        case .beforeLaunch: driver = BatteryPanelTests.board(.plugged, at: Date(), firstHour: 14)
        }
        driver.coordinator.samplesProcessesOnDemand = false
        driver.coordinator.setMachineForTesting(pro.machine)
        return driver
    }
}
#endif
