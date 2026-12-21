import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

@MainActor
final class MenuBarSettingsTests: XCTestCase {
    private func makeContext() -> (UserDefaults, PreferencesStore, MetricsCoordinator, String) {
        let suiteName = "test.istats.menubarsettings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(preferencesStore: prefs)
        return (defaults, prefs, coord, suiteName)
    }

    private func cleanup(defaults: UserDefaults, suiteName: String) {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testReorderingUpdatesActiveMenuBarItemsAndSyncsWithObservedOrder() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        let cpu = MenuBarItemConfig(category: .cpu, style: .bar)
        let mem = MenuBarItemConfig(category: .memory, style: .gauge)
        let net = MenuBarItemConfig(category: .network, style: .throughput)
        prefs.menuBarItems = [cpu, mem, net]

        let view = MenuBarSettingsView(store: prefs, coordinator: coord)
        view.moveCategory(.network, before: .cpu)
        XCTAssertEqual(prefs.activeMenuBarItems.map(\.id), [net.id, cpu.id, mem.id])

        // Moving rightwards lands after the target, so a row can reach the end.
        view.moveCategory(.cpu, before: .memory)
        XCTAssertEqual(prefs.activeMenuBarItems.map(\.id), [net.id, mem.id, cpu.id])

        // Simulated Cmd-drag via MenuBarOrdering.observedOrder updates PreferencesStore
        let frames: [(id: String, frame: CGRect)] = [
            (cpu.id, CGRect(x: 100, y: 0, width: 32, height: 22)),
            (net.id, CGRect(x: 140, y: 0, width: 60, height: 22)),
            (mem.id, CGRect(x: 210, y: 0, width: 24, height: 22))
        ]
        let observed = MenuBarOrdering.observedOrder(frames: frames)
        XCTAssertEqual(observed, [cpu.id, net.id, mem.id])
        if let observed {
            prefs.setActiveMenuBarOrder(observed)
        }
        XCTAssertEqual(prefs.activeMenuBarItems.map(\.id), [cpu.id, net.id, mem.id])
    }

    func testAddAndRemoveWidgetUpdatesStore() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        let view = MenuBarSettingsView(store: prefs, coordinator: coord)
        let gpu = MenuBarItemConfig(category: .gpu, style: .gauge)
        view.addItem(gpu)
        XCTAssertTrue(prefs.isExactItemEnabled(category: .gpu, style: .gauge))

        view.removeItem(gpu)
        XCTAssertFalse(prefs.isExactItemEnabled(category: .gpu, style: .gauge))
    }

    func testEditingAlertRulePersistsAcrossStoreInstances() {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        prefs.updateAlertRule(.temperature) { rule in
            rule.enabled = true
            rule.threshold = TemperatureThresholdScale.celsius(fromDisplay: 180.0, unit: .fahrenheit)
            rule.sustainSeconds = 30
            rule.cooldownSeconds = 900
            rule.target = MetricSource.gpu.rawValue
        }
        prefs.updateAlertRule(.disk) { rule in
            rule.enabled = true
            rule.threshold = 88
            rule.sustainSeconds = 15
            rule.target = "/Volumes/External"
        }

        let reloaded = PreferencesStore(userDefaults: defaults)
        let tempRule = reloaded.alertRule(for: .temperature)
        XCTAssertTrue(tempRule.enabled)
        XCTAssertEqual(tempRule.sustainSeconds, 30)
        XCTAssertEqual(tempRule.cooldownSeconds, 900)
        XCTAssertEqual(tempRule.target, MetricSource.gpu.rawValue)
        XCTAssertEqual(
            TemperatureThresholdScale.displayValue(celsius: tempRule.threshold, unit: .fahrenheit),
            180.0,
            accuracy: 1.0
        )

        let diskRule = reloaded.alertRule(for: .disk)
        XCTAssertTrue(diskRule.enabled)
        XCTAssertEqual(diskRule.threshold, 88)
        XCTAssertEqual(diskRule.sustainSeconds, 15)
        XCTAssertEqual(diskRule.target, "/Volumes/External")
    }
}
