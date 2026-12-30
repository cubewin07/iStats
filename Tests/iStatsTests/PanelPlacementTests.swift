import XCTest
import SwiftUI
import AppKit
@testable import iStatsCore
@testable import iStats

@MainActor
final class CutawayPanelPlacementTests: PanelPlacementTests {
    override var metrics: PanelMetrics { .cutaway }
}

@MainActor
class PanelPlacementTests: XCTestCase {

    /// The size of the interface under test. `CutawayPanelPlacementTests` runs everything again with the other one.
    var metrics: PanelMetrics { .instrument }

    override func setUp() async throws { PanelController.shared.metrics = metrics }
    override func tearDown() async throws { PanelController.shared.metrics = .current }

    private func makeContext() -> (UserDefaults, PreferencesStore, String) {
        let suiteName = "test.istats.panel.placement.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        return (defaults, prefs, suiteName)
    }

    private func cleanup(defaults: UserDefaults, suiteName: String) {
        PanelController.shared.unpinAll(immediately: true)
        PanelController.shared.close(immediately: true)
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testBottomMarginClampingWhenPanelHeightExceedsAvailableSpace() {
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 800)
        // Button near the top, but panel is taller than available room below and cannot flip above
        let buttonRect = CGRect(x: 700, y: 500, width: 40, height: 24)
        let panelSize = CGSize(width: metrics.width, height: 560)

        let result = PanelPlacement.frame(
            for: buttonRect,
            panelSize: panelSize,
            visibleFrame: visibleFrame,
            gap: 6.0,
            margin: 8.0
        )

        XCTAssertGreaterThanOrEqual(result.minY, visibleFrame.minY + 8.0)
        XCTAssertEqual(result.size.width, metrics.width)
        XCTAssertEqual(result.size.height, 560.0)
    }

    func testNarrowScreenClampsOriginToLeadingMargin() {
        let visibleFrame = CGRect(x: 100, y: 0, width: 320, height: 800)
        let buttonRect = CGRect(x: 240, y: 776, width: 30, height: 24)
        let panelSize = CGSize(width: metrics.width, height: 300)

        let result = PanelPlacement.frame(
            for: buttonRect,
            panelSize: panelSize,
            visibleFrame: visibleFrame,
            gap: 6.0,
            margin: 8.0
        )

        XCTAssertEqual(result.origin.x, visibleFrame.minX + 8.0)
    }

    func testFirstOpenMeasuresContentHeightBeforeOrderingFront() {
        let (defaults, prefs, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        guard let button = statusItem.button else {
            XCTFail("Expected status bar button")
            return
        }

        // A view of a fixed height should open at that height without an async jump (B5). 284 pt in the old interface.
        let height = metrics.minimumHeight + 124
        PanelController.shared.show(category: .cpu, relativeTo: button) {
            Color.clear.frame(width: Instrument.Size.panelWidth, height: height)
        }

        guard let panel = PanelController.shared.transientPanel else {
            XCTFail("Expected transient panel")
            return
        }
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.frame.height, height, accuracy: 2.0)
    }

    func testFirstOpenClampsTallSwiftUIContentToMaxHeight() {
        let (defaults, prefs, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        guard let button = statusItem.button else {
            XCTFail("Expected status bar button")
            return
        }

        PanelController.shared.show(category: .thermal, relativeTo: button) {
            Color.clear.frame(width: Instrument.Size.panelWidth, height: 900)
        }

        guard let panel = PanelController.shared.transientPanel else {
            XCTFail("Expected transient panel")
            return
        }
        XCTAssertEqual(panel.frame.height, metrics.height(for: 900, on: panel.screen?.visibleFrame), accuracy: 2.0)
    }

    func testAPanelThatHangsOverAnEdgeMovesBack() throws {
        let screens = [CGRect(x: 0, y: 70, width: 1280, height: 700), CGRect(x: 1280, y: 0, width: 1920, height: 1050)]
        let size = CGSize(width: metrics.width, height: 640)
        func moved(_ x: CGFloat, _ y: CGFloat) -> CGPoint? {
            PanelPlacement.movedOnScreen(CGRect(origin: CGPoint(x: x, y: y), size: size), visibleFrames: screens)?.origin
        }
        XCTAssertEqual(moved(300, 100), CGPoint(x: 300, y: 100), "Already on the screen")
        XCTAssertEqual(moved(-50, 100)?.x, 8)
        XCTAssertEqual(moved(300, 400)?.y, 130, "The title stays below the menu bar")
        XCTAssertEqual(moved(300, -100)?.y, 78)
        XCTAssertEqual(moved(3100, 300)?.x, 3200 - 8 - metrics.width, "Stays on the second screen")
        XCTAssertNil(moved(9000, 9000), "On no screen")
        XCTAssertNil(PanelPlacement.movedOnScreen(CGRect(origin: .zero, size: size), visibleFrames: []))
    }
}
