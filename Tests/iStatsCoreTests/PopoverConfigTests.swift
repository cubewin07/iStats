import XCTest
@testable import iStatsCore

final class PopoverConfigTests: XCTestCase {

    // MARK: - 1. Exhaustive Legacy PopoverStyle Raw Value Migration Tests

    /// The removed `PopoverStyle` enum's raw values: still decoded from pre-v2 data.
    private static let legacyOverview = [
        "categoryDefault", "cpuUserSystem", "memoryComposition", "memoryAllocation",
        "gpuLoadRing", "thermalRing", "fanDualRPM", "fanTachometer", "fanBlades", "fanBars",
        "networkBars", "diskStorageRing", "diskActivityLEDs", "powerBudget", "powerWattage",
        "powerChargeRing", "powerBar"
    ]
    private static let legacyDetail = [
        "cpuCluster", "memoryPressure", "gpuEngine", "gpuDie", "networkDiagnostics", "diskStorageTanks"
    ]
    private static let legacyThermalFocus: [String: MetricSource] = [
        "thermalCPU": .cpu, "thermalGPU": .gpu, "thermalMemory": .memory,
        "thermalStorage": .ssd, "thermalBattery": .battery
    ]

    func testAllLegacyPopoverStyleValuesMigration() {
        let total = Self.legacyOverview.count + Self.legacyDetail.count + Self.legacyThermalFocus.count + 1
        XCTAssertEqual(total, 29, "Expected 29 total legacy PopoverStyle raw values")

        for raw in Self.legacyOverview {
            let migrated = PopoverConfig.migrated(fromLegacyRawValue: raw, category: .cpu)
            XCTAssertEqual(migrated.openingTab, .overview, "\(raw) must migrate to .overview")
            XCTAssertNil(migrated.focusSource)
        }
        for raw in Self.legacyDetail {
            XCTAssertEqual(PopoverConfig.migrated(fromLegacyRawValue: raw, category: .cpu).openingTab, .detail, "\(raw) must migrate to .detail")
        }
        for (raw, source) in Self.legacyThermalFocus {
            let migrated = PopoverConfig.migrated(fromLegacyRawValue: raw, category: .thermal)
            XCTAssertEqual(migrated.openingTab, .overview)
            XCTAssertEqual(migrated.focusSource, source)
        }
        XCTAssertEqual(PopoverConfig.migrated(fromLegacyRawValue: "history", category: .cpu).openingTab, .history)
    }

    func testUnknownLegacyRawStringFallsBackToOverview() {
        let unknown = PopoverConfig.migrated(fromLegacyRawValue: "futurePopoverStyleXYZ", category: .memory)
        XCTAssertEqual(unknown.openingTab, .overview)
    }

    // MARK: - 2. PopoverTab Titles

    func testPopoverTabTitlesAcrossCategories() {
        // Overview & History are uniform
        for cat in MetricCategory.allCases {
            XCTAssertEqual(PopoverTab.overview.title(for: cat), "Overview")
            XCTAssertEqual(PopoverTab.history.title(for: cat), "History")
        }

        // Detail tab is category-specific
        XCTAssertEqual(PopoverTab.detail.title(for: .cpu), "Cores")
        XCTAssertEqual(PopoverTab.detail.title(for: .memory), "Pressure")
        XCTAssertEqual(PopoverTab.detail.title(for: .gpu, hasDetailedGPUEngines: true), "Engines")
        XCTAssertEqual(PopoverTab.detail.title(for: .gpu, hasDetailedGPUEngines: false), "Device")
        XCTAssertEqual(PopoverTab.detail.title(for: .thermal), "Sensors")
        XCTAssertEqual(PopoverTab.detail.title(for: .fan), "Fans")
        XCTAssertEqual(PopoverTab.detail.title(for: .network), "Connection")
        XCTAssertEqual(PopoverTab.detail.title(for: .disk), "Volumes")
        XCTAssertEqual(PopoverTab.detail.title(for: .power), "Health")
    }

    // MARK: - 3. Supported Tabs per Category

    func testSupportedTabs() {
        // Power has 3 tabs on laptop (with battery), 2 tabs on desktop (no battery)
        XCTAssertEqual(PopoverTab.supportedTabs(for: .power, hasBattery: true), [.overview, .detail, .history])
        XCTAssertEqual(PopoverTab.supportedTabs(for: .power, hasBattery: false), [.overview, .history])

        // All other categories (including Fan with its hardware Details table) have 3 tabs
        for cat in [MetricCategory.cpu, .memory, .gpu, .thermal, .fan, .network, .disk] {
            XCTAssertEqual(PopoverTab.supportedTabs(for: cat), [.overview, .detail, .history])
        }
    }

    // MARK: - Tabs of the Cutaway panels

    func testCutawayTabs() {
        func titles(_ category: MetricCategory, hasBattery: Bool = true, hasFans: Bool = true) -> [String] {
            CutawayTabs.tabs(for: .category(category), hasBattery: hasBattery, hasFans: hasFans).map { CutawayTabs.title($0, for: category) }
        }
        XCTAssertTrue(CutawayTabs.tabs(for: .overview).isEmpty)
        for category in [MetricCategory.cpu, .memory, .gpu] {
            XCTAssertEqual(titles(category), ["Now", "Apps", "Details", "History"])
        }
        XCTAssertEqual(titles(.thermal), ["Now", "Sensors", "History"])
        XCTAssertEqual(titles(.fan), ["Now", "Details", "History"])
        XCTAssertEqual(titles(.fan, hasFans: false), [])
        XCTAssertEqual(titles(.network), ["Now", "Connection", "History"])
        XCTAssertEqual(titles(.disk), ["Now", "Apps", "Volumes", "Health", "History"])
        XCTAssertEqual(titles(.power), ["Now", "Charger", "Apps", "Health", "History"])
        XCTAssertEqual(titles(.power, hasBattery: false), ["Now", "Apps", "History"])
    }

    func testASavedTabThatIsGoneOpensNow() {
        XCTAssertEqual(CutawayTabs.opening(.history, for: .category(.cpu)), .history)
        XCTAssertEqual(CutawayTabs.opening(nil, for: .category(.cpu)), .overview)
        XCTAssertEqual(CutawayTabs.opening(.detail, for: .category(.power)), .overview, "Saved by the old interface")
        XCTAssertEqual(CutawayTabs.opening(.charger, for: .category(.power), hasBattery: false), .overview)
        XCTAssertEqual(CutawayTabs.opening(.history, for: .category(.fan), hasFans: false), .overview)
        XCTAssertEqual(CutawayTabs.opening(.history, for: .overview), .overview)
        XCTAssertNil(PopoverTab(rawValue: "somethingElse"))
    }

    func testOldPanelsKeepTheirSavedTabs() {
        XCTAssertEqual(PopoverTab.allCases.map(\.forInstrument), [.overview, .detail, .history, .overview, .overview, .overview])
    }

    func testBottomBarOnADesktopMac() {
        let all = Set(MetricCategory.allCases)
        XCTAssertEqual(BottomBarReading.destinations(enabled: all, hasBattery: true).count, 9)
        XCTAssertEqual(Set(BottomBarReading.order), all)
        XCTAssertEqual(BottomBarReading.order.count, all.count)
        let desktop = BottomBarReading.destinations(enabled: all, hasBattery: false)
        XCTAssertEqual(desktop.count, 8)
        XCTAssertFalse(desktop.contains(.category(.power)))
        XCTAssertEqual(BottomBarReading.destinations(enabled: [.disk], hasBattery: true), [.overview, .category(.disk)])
    }

    func testBottomBarReadings() {
        func text(_ category: MetricCategory, _ reading: MetricReading?, _ availability: Availability? = .available) -> String {
            BottomBarReading.text(for: category, reading: reading, availability: availability, hasBattery: true, units: .init())
        }
        let now = Date()
        XCTAssertEqual(text(.cpu, nil, nil), "", "Nothing during the first seconds")
        XCTAssertEqual(text(.gpu, nil, .unavailable(reason: "No GPU")), "—")
        XCTAssertEqual(text(.cpu, .cpu(Sample(value: CPUSample(totalUsage: 34.4, perCore: [34], user: 30, system: 4, idle: 66), timestamp: now))), "34%")
        XCTAssertEqual(text(.fan, .fan(Sample(value: FanSample(fans: []), timestamp: now))), "None")

        func spoken(_ text: String, alerts: Int = 0) -> String {
            BottomBarReading(destination: .category(.disk), name: "Disk", text: text, alertCount: alerts).spokenText
        }
        XCTAssertEqual(spoken("62%", alerts: 1), "Disk, 62%, 1 alert")
        XCTAssertEqual(spoken("—"), "Disk, no reading")
        XCTAssertEqual(spoken(""), "Disk")
        XCTAssertEqual(BottomBarReading(destination: .overview, name: "Overview", text: "All").spokenText, "Overview")
    }

    // MARK: - 4. Decode JSON with Legacy popoverStyle Key

    func testDecodeJSONWithLegacyPopoverStyleKey() throws {
        let json = """
        {
            "category": "cpu",
            "style": "gauge",
            "popoverStyle": "cpuCluster"
        }
        """.data(using: .utf8)!

        let item = try JSONDecoder().decode(MenuBarItemConfig.self, from: json)
        XCTAssertEqual(item.category, .cpu)
        XCTAssertEqual(item.style, .gauge)
        XCTAssertNotNil(item.popover)
        XCTAssertEqual(item.popover?.openingTab, .detail)
    }

    func testDecodeJSONWithDirectPopoverConfig() throws {
        let json = """
        {
            "category": "thermal",
            "style": "text",
            "source": "gpu",
            "popover": {
                "openingTab": "overview",
                "rememberLastTab": false,
                "focusSource": "gpu"
            }
        }
        """.data(using: .utf8)!

        let item = try JSONDecoder().decode(MenuBarItemConfig.self, from: json)
        XCTAssertEqual(item.category, .thermal)
        XCTAssertEqual(item.style, .text)
        XCTAssertEqual(item.source, .gpu)
        XCTAssertEqual(item.popover?.openingTab, .overview)

        // `rememberLastTab` is decoded-and-ignored; it is never written back.
        let encoded = try JSONEncoder().encode(item.popover)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("rememberLastTab"))
        XCTAssertEqual(item.popover?.focusSource, .gpu)
    }
}
