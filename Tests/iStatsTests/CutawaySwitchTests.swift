import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// The Cutaway interface appears only with `-iStatsCutaway YES` until task 10.23.
@MainActor
final class CutawaySwitchTests: XCTestCase {

    func testOnlyYesTurnsItOn() {
        XCTAssertTrue(Cutaway.isRequested(arguments: ["iStats", "-iStatsCutaway", "YES"]))
        XCTAssertTrue(Cutaway.isRequested(arguments: ["iStats", "-iStatsUseScratchDefaults", "YES", "-iStatsCutaway", "yes"]))
        for arguments in [
            ["iStats"], ["iStats", "-iStatsCutaway"], ["iStats", "-iStatsCutaway", "NO"],
            ["iStats", "-iStatsUseScratchDefaults", "YES"],
        ] {
            XCTAssertFalse(Cutaway.isRequested(arguments: arguments), "\(arguments)")
        }
    }

    func testOldPanelsAppearWithoutTheArgument() throws {
        XCTAssertFalse(Cutaway.isEnabled, "Tests run without the launch argument")
        let (preferences, coordinator) = try makeContext()

        for destination in PanelDestination.strip(categories: MetricCategory.allCases) {
            let panel = NSHostingView(rootView: PanelFactory.makePanelView(
                destination: destination, coordinator: coordinator, preferences: preferences))
            XCTAssertNotEqual(panel.fittingSize, CutawayPlaceholder.size, destination.storageKey)

            let cutaway = NSHostingView(rootView: PanelFactory.makePanelView(
                destination: destination, coordinator: coordinator, preferences: preferences, cutaway: true))
            let expected = destination == .category(.cpu)
                ? CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight) : CutawayPlaceholder.size
            XCTAssertEqual(cutaway.fittingSize, expected, destination.storageKey)
        }
    }

    func testTheWindowWithoutTheSwitchIsAsBefore() {
        XCTAssertEqual(PanelWindowStyle.current, PanelWindowStyle(cutaway: false), "Tests run without the launch argument")
        let old = PanelWindowStyle(cutaway: false)
        XCTAssertEqual(old.width, 352)
        XCTAssertEqual(old.maxHeight, 640)
        // The height never depended on the screen here.
        XCTAssertEqual(old.height(900, on: CGRect(x: 0, y: 0, width: 1280, height: 500)), 640)
        XCTAssertEqual(old.height(20), 160)

        let background = PanelBackgroundView(style: old)
        XCTAssertEqual(background.subviews.count, 1, "The glass is there")
        XCTAssertNil(background.layer?.backgroundColor)
        XCTAssertEqual(background.layer?.cornerRadius, Instrument.Radius.panel)
        XCTAssertEqual(MetricPanel().frame.width, 352)
    }

    func testTheWindowWithTheSwitchIsLargeSolidAndOnTheScreen() {
        let new = PanelWindowStyle(cutaway: true)
        XCTAssertEqual(new.height(788, on: CGRect(x: 0, y: 0, width: 2560, height: 1400)), 788)
        XCTAssertEqual(CGSize(width: new.width, height: new.maxHeight), CGSize(width: 420, height: 788))

        // A small display: 1280 x 800 with a menu bar and the Dock.
        let visible = CGRect(x: 0, y: 70, width: 1280, height: 700)
        let size = CGSize(width: new.width, height: new.height(788, on: visible))
        let frame = PanelPlacement.frame(for: CGRect(x: 1000, y: 770, width: 50, height: 30), panelSize: size, visibleFrame: visible)
        XCTAssertTrue(visible.contains(frame), "\(frame)")

        let background = PanelBackgroundView(style: new)
        XCTAssertTrue(background.subviews.isEmpty, "No glass")
        XCTAssertEqual(background.layer?.backgroundColor?.alpha, 1)
        XCTAssertEqual(background.layer?.cornerRadius, Cutaway.Radius.panel)
    }

    func testSettingsWindowFollowsTheSwitch() throws {
        let (preferences, coordinator) = try makeContext()
        for usesCutaway in [false, true] {
            let controller = PreferencesWindowController(
                store: preferences, coordinator: coordinator, notificationCenter: NotificationCenter(),
                frameAutosaveName: nil, usesCutaway: usesCutaway)
            defer { controller.close() }
            controller.showPreferences()
            let content = try XCTUnwrap(controller.window?.contentViewController)
            XCTAssertEqual(content is NSHostingController<CutawayPlaceholder>, usesCutaway)
            XCTAssertEqual(content is NSHostingController<SettingsView>, !usesCutaway)
        }
    }

    func testNoTextIsSmallerThanElevenPoints() {
        for style in Cutaway.Typography.all {
            XCTAssertGreaterThanOrEqual(style.size, 11)
        }
        XCTAssertEqual(Cutaway.Typography.smallest.size, 11)
    }

    func testColoursFollowTheAppearance() throws {
        let light = CutawayPalette.Skin(for: .category(.cpu), dark: false).text
        let dark = CutawayPalette.Skin(for: .category(.cpu), dark: true).text
        let color = Cutaway.dynamic(light: light, dark: dark)
        for (name, expected) in [(NSAppearance.Name.aqua, light), (.darkAqua, dark)] {
            var resolved: NSColor?
            try XCTUnwrap(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                resolved = color.usingColorSpace(.sRGB)
            }
            let components = try XCTUnwrap(resolved)
            XCTAssertEqual(components.redComponent, expected.red, accuracy: 0.002)
            XCTAssertEqual(components.blueComponent, expected.blue, accuracy: 0.002)
        }
    }

    private func makeContext() throws -> (PreferencesStore, MetricsCoordinator) {
        let suite = "test.istats.cutaway.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let preferences = PreferencesStore(userDefaults: defaults)
        return (preferences, MetricsCoordinator(preferencesStore: preferences))
    }
}
