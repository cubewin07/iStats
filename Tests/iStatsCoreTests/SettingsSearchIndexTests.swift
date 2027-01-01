import XCTest
@testable import iStatsCore

final class SettingsSearchIndexTests: XCTestCase {

    private typealias Option = SettingsSearchIndex.Option

    private func found(_ query: String, hasBattery: Bool = true) -> [Option] {
        SettingsSearchIndex.search(query, hasBattery: hasBattery).map(\.option)
    }

    func testEveryOptionCanBeFoundByItsNameAndItsOtherWords() {
        for hasBattery in [true, false] {
            for entry in SettingsSearchIndex.entries(hasBattery: hasBattery) {
                XCTAssertTrue(found(entry.title, hasBattery: hasBattery).contains(entry.option), entry.title)
                XCTAssertFalse(entry.words.isEmpty, entry.title)
                for word in entry.words.split(separator: " ") {
                    XCTAssertTrue(found(String(word), hasBattery: hasBattery).contains(entry.option), "\(entry.title): \(word)")
                }
            }
        }
    }

    func testEveryResultHasAPageAndEveryPageIsFound() {
        for hasBattery in [true, false] {
            let sections = SettingsSection.allSections(hasBattery: hasBattery)
            let entries = SettingsSearchIndex.entries(hasBattery: hasBattery)
            XCTAssertTrue(entries.allSatisfy { sections.contains($0.section) })
            for section in sections {
                XCTAssertEqual(found(section.pageTitle(hasBattery: hasBattery), hasBattery: hasBattery).first, .page(section))
            }
            XCTAssertEqual(Set(entries.map(\.option)).count, entries.count, "Each option once")
        }
    }

    /// Fails when a preference is added without deciding whether people can look for it.
    func testEveryPreferenceIsCovered() throws {
        let options: [String: [Option]] = [
            "refreshInterval": [.refreshInterval],
            "enabledCategories": MetricCategory.allCases.map { .monitor($0) },
            "temperatureUnit": [.temperatureUnit], "networkUnit": [.networkUnit], "byteUnitStandard": [.storageUnit],
            "showDockIcon": [.showDockIcon], "launchAtLogin": [.launchAtLogin],
            "menuBarItems": [.yourWidgets, .menuBarPresets, .addWidgets, .widgetSensor, .widgetLayout(.network), .widgetLayout(.disk)]
                + MetricCategory.allCases.flatMap { [.widgets($0), .widgetName($0), .onlyOneWidget($0)] },
            "categoryHistoryRanges": MetricCategory.allCases.map { .historyRange($0) },
            "isSamplingPaused": [.pauseMonitoring], "autoPauseOnLowPowerMode": [.pauseInLowPowerMode],
            "notificationsEnabled": [.showAlerts], "memoryAlertCriticalPressureOnly": [.criticalMemoryOnly],
            "alertRules": [.alertRepeat, .temperatureAlertSensor, .diskAlertVolume] + AlertKind.allCases.map { .alert($0) },
            "menuBarAppearance": [.menuBarColor], "networkInterfaceSelection": [.networkInterface],
            "automaticallyChecksForUpdates": [.automaticUpdates], "hasCompletedOnboarding": [.welcome]
        ]
        // What iStats remembers by itself.
        let remembered: Set = [
            "categoryLastTabs", "pinnedPanelOrigins", "isAutoPausedByLowPowerMode", "lastPanelDestination",
            "lastSettingsSection", "lastUpdateCheckDate", "lastUpdateETag", "lastCachedReleaseData",
            "skippedUpdateVersion", "lastAnnouncedUpdateVersion", "hidesMoveToApplicationsHint"
        ]
        let suite = "SettingsSearchIndexTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // `@Published` properties are stored with an underscore.
        let stored = Mirror(reflecting: PreferencesStore(userDefaults: defaults)).children.compactMap(\.label)
            .filter { $0.hasPrefix("_") }.map { String($0.dropFirst()) }
        XCTAssertGreaterThan(stored.count, 20)
        XCTAssertEqual(Set(stored), Set(options.keys).union(remembered))

        let known = Set(SettingsSearchIndex.entries().map(\.option))
        for (name, options) in options {
            XCTAssertTrue(known.isSuperset(of: options), name)
        }
    }

    func testOtherWordsLeadToTheOption() {
        XCTAssertEqual(found("fahrenheit"), [.temperatureUnit])
        XCTAssertEqual(found("startup").first, .page(.general))
        XCTAssertTrue(found("startup").contains(.launchAtLogin))
        XCTAssertEqual(found("licences"), [.acknowledgements])
        XCTAssertEqual(found("vpn"), [.networkInterface])
    }

    func testAllWordsMustMatchAndMayBeUnfinished() {
        XCTAssertEqual(found("disk hist"), [.historyRange(.disk)])
        XCTAssertEqual(found("dock banana"), [])
        XCTAssertEqual(found("monit gpu"), [.monitor(.gpu)])
    }

    func testCaseAccentsAndSignsDoNotMatter() {
        XCTAssertEqual(found("  DÓCK! "), found("dock"))
        XCTAssertEqual(found("wi-fi"), found("WI FI"))
        XCTAssertFalse(found("wi-fi").isEmpty)
    }

    func testTheBestResultComesFirst() {
        XCTAssertEqual(found("temperature").prefix(2), [.page(.category(.thermal)), .temperatureUnit])
        XCTAssertEqual(found("low").prefix(2), [.alert(.batteryLow), .alert(.disk)])
    }

    func testAMacWithoutABattery() {
        XCTAssertEqual(found("power", hasBattery: false).first, .page(.category(.power)))
        XCTAssertFalse(found("battery", hasBattery: false).contains(.alert(.batteryLow)))
        XCTAssertTrue(found("battery").contains(.alert(.batteryLow)))
    }

    func testAMacWithoutFansHasNoPageForThem() {
        XCTAssertFalse(SettingsSearchIndex.entries(hasFans: false).contains { $0.section == .category(.fan) })
        XCTAssertEqual(SettingsSearchIndex.search("rpm", hasFans: false), [])
        XCTAssertEqual(found("rpm").first, .page(.category(.fan)))
    }

    /// People who knew the older window look for its words.
    func testTheOldNamesStillLeadThere() {
        XCTAssertEqual(found("general").first, .page(.general))
        XCTAssertTrue(found("pause monitoring").contains(.pauseMonitoring))
        XCTAssertEqual(found("storage sizes"), [.storageUnit])
        XCTAssertEqual(found("check for updates automatically"), [.automaticUpdates])
        XCTAssertTrue(found("links").contains(.reportProblem))
        XCTAssertEqual(found("welcome again"), [.welcome])
        XCTAssertEqual(found("your widgets"), [.yourWidgets])
        XCTAssertEqual(found("add widgets").first, .addWidgets)
        XCTAssertEqual(found("active interface"), [.networkInterface])
        XCTAssertTrue(found("balanced").contains(.menuBarPresets))
        XCTAssertTrue(found("everyday").contains(.menuBarPresets))
    }

    func testNothingToLookFor() {
        XCTAssertEqual(found(""), [])
        XCTAssertEqual(found(" –, "), [])
        XCTAssertEqual(found("banana"), [])
    }
}
