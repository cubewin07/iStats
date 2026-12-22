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
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        let cpu = MenuBarItemConfig(category: .cpu, style: .bar)
        let mem = MenuBarItemConfig(category: .memory, style: .gauge)
        let net = MenuBarItemConfig(category: .network, style: .throughput)
        prefs.menuBarItems = [cpu, mem, net]

        let editor = MenuBarEditor(store: prefs)
        editor.move(net.id, to: 0)
        XCTAssertEqual(prefs.activeMenuBarItems.map(\.id), [net.id, cpu.id, mem.id])

        editor.move(cpu.id, to: 9)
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
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        let editor = MenuBarEditor(store: prefs)
        prefs.setCategory(.gpu, isEnabled: false)
        let entry = WidgetCatalog.entry(for: .gpu, style: .gauge)!
        let id = editor.add(entry)
        XCTAssertEqual(editor.items.first?.id, id, "Adding a widget turns its category on")
        editor.add(entry)
        XCTAssertEqual(editor.items.filter { $0.id == id }.count, 1)

        editor.remove(id)
        XCTAssertFalse(prefs.isExactItemEnabled(category: .gpu, style: .gauge))
    }

    func testChangingStyleKeepsPlaceSensorAndLabel() {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }
        let editor = MenuBarEditor(store: prefs)
        prefs.menuBarItems = [
            MenuBarItemConfig(category: .cpu, style: .bar),
            MenuBarItemConfig(category: .thermal, style: .text, source: .gpu),
            MenuBarItemConfig(category: .cpu, style: .gauge, showLabel: true),
        ]
        let glyph = editor.setStyle(WidgetCatalog.entry(for: .thermal, style: .glyph)!, of: "thermal.text.gpu")
        XCTAssertEqual(glyph, "thermal.glyph.gpu")
        XCTAssertEqual(editor.items[1].id, glyph)

        let taken = editor.setStyle(WidgetCatalog.entry(for: .cpu, style: .bar)!, of: "cpu.gauge")
        XCTAssertEqual(taken, "cpu.gauge", "A style that is already in the bar is not duplicated")
        let graph = editor.setStyle(WidgetCatalog.entry(for: .cpu, style: .sparkline)!, of: "cpu.gauge")
        XCTAssertEqual(editor.items.last?.id, graph)
        XCTAssertEqual(editor.items.last?.showLabel, true)
    }

    func testDropIndexCountsWidgetsPassed() {
        let frames = ["a": CGRect(x: 0, y: 0, width: 30, height: 20), "b": CGRect(x: 30, y: 0, width: 60, height: 20), "c": CGRect(x: 90, y: 0, width: 30, height: 20)]
        XCTAssertEqual(MenuBarEditor.dropIndex(of: "a", centerX: 15, frames: frames), 0)
        XCTAssertEqual(MenuBarEditor.dropIndex(of: "a", centerX: 70, frames: frames), 1)
        XCTAssertEqual(MenuBarEditor.dropIndex(of: "a", centerX: 200, frames: frames), 2)
        XCTAssertEqual(MenuBarEditor.dropIndex(of: "c", centerX: -5, frames: frames), 0)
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
