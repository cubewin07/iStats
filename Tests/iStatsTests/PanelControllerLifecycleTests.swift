import XCTest
import SwiftUI
import AppKit
@testable import iStatsCore
@testable import iStats

@MainActor
final class CutawayPanelControllerLifecycleTests: PanelControllerLifecycleTests {
    override var metrics: PanelMetrics { .cutaway }
}

@MainActor
class PanelControllerLifecycleTests: XCTestCase {

    /// The size of the interface under test. `CutawayPanelControllerLifecycleTests` runs everything again with the other one.
    var metrics: PanelMetrics { .instrument }

    override func setUp() async throws { PanelController.shared.metrics = metrics }
    override func tearDown() async throws { PanelController.shared.metrics = .current }

    private func makeContext() -> (UserDefaults, PreferencesStore, MetricsCoordinator, String) {
        let suiteName = "test.istats.panel.lifecycle.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(preferencesStore: prefs)
        return (defaults, prefs, coord, suiteName)
    }

    private func cleanup(defaults: UserDefaults, suiteName: String) {
        PanelController.shared.animateInTests = false
        PanelController.shared.unpinAll(immediately: true)
        PanelController.shared.close(immediately: true)
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testPersistentHostReusesBackgroundAndHostingViewAcrossCategorySwitches() {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let item1 = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let item2 = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(item1)
            NSStatusBar.system.removeStatusItem(item2)
        }
        guard let btn1 = item1.button, let btn2 = item2.button else {
            XCTFail("Expected status bar buttons")
            return
        }

        PanelController.shared.show(category: .cpu, relativeTo: btn1) {
            Text("CPU")
        }
        guard let panel = PanelController.shared.transientPanel else {
            XCTFail("Expected transient panel")
            return
        }
        let bgID = ObjectIdentifier(panel.backgroundContainer)
        let hostID = ObjectIdentifier(panel.hostingView)
        XCTAssertTrue(panel.hostingView.sizingOptions.isEmpty, "sizingOptions must be [] so Auto Layout does not fight animated frames")

        PanelController.shared.show(category: .memory, relativeTo: btn2) {
            Text("Memory")
        }
        guard let switchedPanel = PanelController.shared.transientPanel else {
            XCTFail("Expected transient panel after switch")
            return
        }
        XCTAssertTrue(switchedPanel === panel)
        XCTAssertEqual(ObjectIdentifier(switchedPanel.backgroundContainer), bgID)
        XCTAssertEqual(ObjectIdentifier(switchedPanel.hostingView), hostID)
    }

    func testCloseClearsHostedRootAndFiresOnDisappear() {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        guard let button = statusItem.button else {
            XCTFail("Expected status bar button")
            return
        }

        var appearCount = 0
        var disappearCount = 0

        struct ProbeView: View {
            let onAppearAction: () -> Void
            let onDisappearAction: () -> Void
            var body: some View {
                Text("Probe")
                    .frame(width: Instrument.Size.panelWidth, height: 200)
                    .onAppear(perform: onAppearAction)
                    .onDisappear(perform: onDisappearAction)
            }
        }

        PanelController.shared.show(category: .cpu, relativeTo: button) {
            ProbeView(
                onAppearAction: { appearCount += 1 },
                onDisappearAction: { disappearCount += 1 }
            )
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(appearCount, 1)
        XCTAssertEqual(disappearCount, 0)

        PanelController.shared.close(immediately: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(disappearCount, 1, "Closing panel must swap rootView to EmptyView so onDisappear fires")
    }

    func testShowDuringFadeOutKeepsPanelVisibleAndCancelsStaleCloseTeardown() throws {
        // Without animation close() finishes at once, so there is no fade-out to interrupt.
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "Reduce Motion is on.")
        try XCTSkipIf(NSAnimationContext.current.duration == 0, "Animations are off in this session.")

        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        PanelController.shared.animateInTests = true

        let item1 = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let item2 = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(item1)
            NSStatusBar.system.removeStatusItem(item2)
        }
        guard let btn1 = item1.button, let btn2 = item2.button else {
            XCTFail("Expected status bar buttons")
            return
        }

        PanelController.shared.show(category: .cpu, relativeTo: btn1) {
            Text("CPU")
        }
        guard let originalPanel = PanelController.shared.transientPanel else {
            XCTFail("Expected transient panel")
            return
        }
        XCTAssertTrue(originalPanel.isVisible)

        // Start async 0.12s fade-out close
        PanelController.shared.close()
        XCTAssertTrue(originalPanel.isVisible, "Panel stays visible during async fade-out")

        // Immediately show another category mid-fade-out (B1 race)
        PanelController.shared.show(category: .memory, relativeTo: btn2) {
            Text("Memory")
        }

        // Wait past the 0.12s fade-out duration so the stale close completion handler has fired
        let exp = expectation(description: "Wait past stale fade-out completion")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        XCTAssertTrue(originalPanel.isVisible, "Stale close teardown must not orderOut panel after show()")
        XCTAssertEqual(originalPanel.alphaValue, 1.0, accuracy: 0.02, "show() during fade-out must restore alpha to 1.0")
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .memory))
        XCTAssertTrue(PanelController.shared.transientPanel === originalPanel)
    }

    func testHoverOntoPinnedCategoryClosesTransientAndCreatesNoSecondTransient() {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let cpuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let memItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(cpuItem)
            NSStatusBar.system.removeStatusItem(memItem)
        }
        guard let cpuButton = cpuItem.button, let memButton = memItem.button else {
            XCTFail("Expected status bar buttons")
            return
        }

        // 1. Open and pin CPU
        PanelController.shared.show(category: .cpu, relativeTo: cpuButton) {
            Text("CPU")
        }
        PanelController.shared.togglePin(for: .cpu)
        XCTAssertTrue(PanelController.shared.isPinned(for: .cpu))

        // 2. Open transient Memory panel
        PanelController.shared.show(category: .memory, relativeTo: memButton) {
            Text("Memory")
        }
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .memory))

        // 3. Hover onto CPU (already pinned): must close transient Memory and create NO CPU transient (B6)
        PanelController.shared.handleStatusItemHover(category: .cpu, button: cpuButton) {
            Text("CPU Transient")
        }

        XCTAssertFalse(PanelController.shared.isTransientPanelOpen(for: .cpu))
        XCTAssertFalse(PanelController.shared.isTransientPanelOpen())
        XCTAssertNil(PanelController.shared.transientPanel)
        XCTAssertTrue(PanelController.shared.isPinned(for: .cpu))
    }

    func testShowOnPinnedCategoryClosesTransientAndFrontsPinned() {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let cpuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let memItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(cpuItem)
            NSStatusBar.system.removeStatusItem(memItem)
        }
        guard let cpuButton = cpuItem.button, let memButton = memItem.button else {
            XCTFail("Expected status bar buttons")
            return
        }

        PanelController.shared.show(category: .cpu, relativeTo: cpuButton) { Text("CPU") }
        PanelController.shared.togglePin(for: .cpu)

        PanelController.shared.show(category: .memory, relativeTo: memButton) { Text("Memory") }
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .memory))

        PanelController.shared.show(category: .cpu, relativeTo: cpuButton) { Text("CPU Transient") }
        XCTAssertNil(PanelController.shared.transientPanel)
        XCTAssertTrue(PanelController.shared.isPinned(for: .cpu))
    }

    func testHeightPreferenceResizesTopAnchoredAndClampsToScreen() {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        guard let button = statusItem.button else {
            XCTFail("Expected status bar button")
            return
        }

        let low = metrics.minimumHeight + 60 // 220 in the old interface
        PanelController.shared.show(category: .cpu, relativeTo: button) {
            Color.clear.frame(width: metrics.width, height: low)
        }

        guard let panel = PanelController.shared.transientPanel else {
            XCTFail("Expected transient panel")
            return
        }
        // In headless SwiftPM test runs, status bar buttons can sit at y=0, leaving < 360 pt above minY.
        // Position the panel near the top of visibleFrame so both an unclamped resize and screen-bottom clamp are exercised.
        if let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first {
            let topFrame = NSRect(
                x: panel.frame.origin.x,
                y: screen.visibleFrame.maxY - low - 6,
                width: panel.frame.width,
                height: low
            )
            panel.setFrame(topFrame, display: false)
        }
        let initialMaxY = panel.frame.maxY
        XCTAssertEqual(panel.frame.height, low, accuracy: 2.0)

        // Resize taller: top edge maxY must remain stationary
        PanelController.shared.setContentHeight(low + 140, for: .cpu, animated: false)
        XCTAssertEqual(panel.frame.maxY, initialMaxY, accuracy: 0.5, "Top edge must stay anchored during height resize")
        XCTAssertEqual(panel.frame.height, low + 140, accuracy: 2.0)

        // Resize past maxHeight (2000 pt): clamped to the largest height and visible bottom margin
        PanelController.shared.setContentHeight(2000.0, for: .cpu, animated: false)
        XCTAssertEqual(panel.frame.maxY, initialMaxY, accuracy: 0.5, "Top edge must stay anchored when clamped")
        XCTAssertLessThanOrEqual(panel.frame.height, metrics.maximumHeight + 0.5)
        if let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first {
            XCTAssertGreaterThanOrEqual(panel.frame.minY, screen.visibleFrame.minY + 8.0 - 0.5)
        }
    }

    func testSettleHeightFinishesADroppedResizeAndKeepsTheTopEdge() throws {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        PanelController.shared.configure(preferences: prefs)
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        let button = try XCTUnwrap(statusItem.button)
        let low = metrics.minimumHeight + 60
        PanelController.shared.show(category: .network, relativeTo: button) {
            Color.clear.frame(width: metrics.width, height: low)
        }
        let panel = try XCTUnwrap(PanelController.shared.transientPanel)

        // The state issue #29 describes: the content wants 400, the window is still 560 (more in the large panel).
        panel.setFrame(NSRect(x: panel.frame.minX, y: 200, width: panel.frame.width, height: low + 340), display: false)
        panel.targetHeight = low + 180
        let top = panel.frame.maxY
        PanelController.shared.settleHeight(of: panel)

        XCTAssertEqual(panel.frame.height, low + 180, accuracy: 0.5)
        XCTAssertEqual(panel.frame.maxY, top, accuracy: 0.5)
    }

    func testBodyHeightsAreKeptPerPageDuringACrossFade() {
        var heights: [PopoverTab: CGFloat] = [.overview: 210]
        PanelBodyHeightKey.reduce(value: &heights) { [.detail: 480] }
        XCTAssertEqual(heights, [.overview: 210, .detail: 480])
    }

    func testMenuBarControllerInjectsStatusItemHitTestClosure() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let memItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, memItem]

        let menuController = MenuBarController(preferences: prefs, coordinator: coord)
        menuController.syncStatusItems()

        guard let memButton = menuController.statusItems[memItem.id]?.button,
              let memWindow = memButton.window else {
            XCTFail("Expected Memory status item button with window")
            return
        }

        let memRect = memWindow.convertToScreen(memButton.convert(memButton.bounds, to: nil))
        let memCenter = NSPoint(x: memRect.midX, y: memRect.midY)

        XCTAssertTrue(menuController.containsStatusItem(at: memCenter))
        XCTAssertEqual(PanelController.shared.statusItemHitTest?(memCenter), true)
        XCTAssertEqual(PanelController.shared.statusItemHitTest?(NSPoint(x: -5000, y: -5000)), false)
    }

    func testPinRestoresSavedOriginAndUnpinClearsPanel() throws {
        let (defaults, prefs, _, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        let saved = CGPoint(x: 220, y: 340)
        prefs.setPinnedOrigin(saved, for: .cpu)
        PanelController.shared.configure(preferences: prefs)

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        guard let button = statusItem.button else {
            XCTFail("Expected status bar button")
            return
        }

        PanelController.shared.show(category: .cpu, relativeTo: button) {
            Text("CPU")
        }
        PanelController.shared.togglePin(for: .cpu)

        guard let pinned = PanelController.shared.pinnedPanels[.category(.cpu)] else {
            XCTFail("Expected pinned CPU panel")
            return
        }
        if let main = NSScreen.main, main.visibleFrame.intersects(CGRect(origin: saved, size: pinned.frame.size)) {
            // The large panel also moves back if it hangs over an edge.
            let expected = metrics.fitsScreen
                ? try XCTUnwrap(PanelPlacement.movedOnScreen(
                    CGRect(origin: saved, size: pinned.frame.size), visibleFrames: NSScreen.screens.map(\.visibleFrame))).origin
                : saved
            XCTAssertEqual(pinned.frame.origin.x, expected.x, accuracy: 1.0)
            XCTAssertEqual(pinned.frame.origin.y, expected.y, accuracy: 1.0)
        }

        PanelController.shared.unpin(category: .cpu)
        XCTAssertFalse(PanelController.shared.isPinned(for: .cpu))
        XCTAssertFalse(pinned.isVisible)
    }

    func testSwapToCategoryWorksOnPinnedPanelAndSyncsMenuBarButton() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer {
            PanelController.shared.statusButtonProvider = nil
            PanelController.shared.onTransientCategorySwapped = nil
            cleanup(defaults: defaults, suiteName: suiteName)
        }

        // 1. Pinned Fan panel WITHOUT Temperature status item: swapToCategory(.thermal) must still open .thermal
        let fanOnly = MenuBarItemConfig(category: .fan, style: .text)
        prefs.menuBarItems = [fanOnly]
        let menuController1 = MenuBarController(preferences: prefs, coordinator: coord)
        guard let fanButton = menuController1.statusItems[fanOnly.id]?.button else {
            XCTFail("Expected fan status button")
            return
        }
        menuController1.statusItemClicked(fanButton)
        PanelController.shared.togglePin(for: .fan)
        XCTAssertNil(PanelController.shared.currentButton)
        XCTAssertTrue(PanelController.shared.isPinned(for: .fan))

        PanelController.shared.swapToCategory(.thermal)
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .thermal))

        // 2. Transient Fan panel WITH Temperature status item: swapToCategory(.thermal) anchors to thermal button and syncs tracking
        PanelController.shared.unpinAll(immediately: true)
        PanelController.shared.close(immediately: true)

        let fanItem = MenuBarItemConfig(category: .fan, style: .text)
        let thermalItem = MenuBarItemConfig(category: .thermal, style: .text)
        prefs.menuBarItems = [fanItem, thermalItem]
        let menuController2 = MenuBarController(preferences: prefs, coordinator: coord)
        guard let fanBtn2 = menuController2.statusItems[fanItem.id]?.button,
              let thermalBtn2 = menuController2.statusItems[thermalItem.id]?.button else {
            XCTFail("Expected fan and thermal status buttons")
            return
        }

        menuController2.statusItemClicked(fanBtn2)
        XCTAssertTrue(menuController2.currentlyShownButton === fanBtn2)

        PanelController.shared.swapToCategory(.thermal)
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .thermal))
        XCTAssertEqual(PanelController.shared.currentItemID, thermalItem.id)
        XCTAssertTrue(PanelController.shared.currentButton === thermalBtn2)
        XCTAssertTrue(menuController2.currentlyShownButton === thermalBtn2)
    }

    func testDestinationKeyedPinningOverviewSwapAndLastDestinationPersistence() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer {
            PanelController.shared.statusButtonProvider = nil
            PanelController.shared.onTransientCategorySwapped = nil
            PanelController.shared.destinationViewProvider = nil
            cleanup(defaults: defaults, suiteName: suiteName)
        }

        PanelController.shared.configure(preferences: prefs)
        PanelController.shared.destinationViewProvider = { dest in
            AnyView(PanelFactory.makePanelView(destination: dest, coordinator: coord, preferences: prefs))
        }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        guard let button = statusItem.button else {
            XCTFail("Expected status bar button")
            return
        }

        // Open CPU and swap to Overview: lastPanelDestination tracks each destination
        PanelController.shared.show(destination: .category(.cpu), relativeTo: button) {
            Text("CPU")
        }
        XCTAssertEqual(prefs.lastPanelDestination, .category(.cpu))
        XCTAssertEqual(PanelController.shared.currentDestination, .category(.cpu))

        PanelController.shared.swap(to: .overview)
        XCTAssertEqual(PanelController.shared.currentDestination, .overview)
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .overview))
        XCTAssertEqual(prefs.lastPanelDestination, .overview)

        // Pin Overview and verify destination storage key "overview" persists origin
        PanelController.shared.togglePin(for: .overview)
        XCTAssertTrue(PanelController.shared.isPinned(for: .overview))
        XCTAssertNotNil(PanelController.shared.pinnedPanels[.overview])
        XCTAssertNotNil(prefs.pinnedOrigin(forDestinationKey: "overview"))
        XCTAssertNil(PanelController.shared.transientPanel)

        // Swap to Network from pinned Overview
        PanelController.shared.swap(to: .category(.network), from: .overview)
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .category(.network)))
        XCTAssertEqual(prefs.lastPanelDestination, .category(.network))

        PanelController.shared.unpin(destination: .overview, immediately: true)
        XCTAssertFalse(PanelController.shared.isPinned(for: .overview))
    }

    func testMetricPanelKeyDownRoutingAndSpaceUnmapped() throws {
        let panel = MetricPanel()
        panel.destination = .category(.cpu)

        var commands: [PanelCommand] = []
        var closeCount = 0
        var unpinCount = 0
        var glossaryCount = 0

        panel.onCommand = { commands.append($0) }
        panel.onCloseRequested = { closeCount += 1 }
        panel.onUnpinRequested = { unpinCount += 1 }
        panel.onGlossaryRequested = { glossaryCount += 1 }

        func sendKey(_ chars: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: chars,
                charactersIgnoringModifiers: chars,
                isARepeat: false,
                keyCode: keyCode
            ))
            panel.keyDown(with: event)
        }

        // Space (49) must NOT trigger pause or any PanelCommand
        try sendKey(" ", keyCode: 49)
        XCTAssertTrue(commands.isEmpty, "Space must not toggle pause or emit a PanelCommand")

        // Cmd+1..9 select strip positions 0..8
        try sendKey("1", keyCode: 18, modifiers: [.command])
        try sendKey("9", keyCode: 25, modifiers: [.command])
        // Ctrl+Tab / Ctrl+Shift+Tab cycle destinations
        try sendKey("\t", keyCode: 48, modifiers: [.control])
        try sendKey("\t", keyCode: 48, modifiers: [.control, .shift])
        // Left / Right switch pages
        try sendKey("", keyCode: 123)
        try sendKey("", keyCode: 124)
        // Pin, Settings, Quit, Glossary
        try sendKey("p", keyCode: 35, modifiers: [.command])
        try sendKey(",", keyCode: 43, modifiers: [.command])
        try sendKey("q", keyCode: 12, modifiers: [.command])
        try sendKey("?", keyCode: 44, modifiers: [.shift])

        XCTAssertEqual(commands, [
            .selectDestination(0),
            .selectDestination(8),
            .nextDestination,
            .previousDestination,
            .previousPage,
            .nextPage,
            .togglePin,
            .openPreferences,
            .quit,
            .showGlossary
        ])
        XCTAssertEqual(glossaryCount, 1)

        // Esc / Cmd+W when unpinned close; Esc when pinned is no-op; Cmd+W when pinned unpins
        commands.removeAll()
        try sendKey("\u{1B}", keyCode: 53)
        try sendKey("w", keyCode: 13, modifiers: [.command])
        XCTAssertEqual(closeCount, 2)
        XCTAssertEqual(unpinCount, 0)
        XCTAssertEqual(commands, [.close, .close])

        commands.removeAll()
        panel.isPinned = true
        try sendKey("\u{1B}", keyCode: 53)
        XCTAssertEqual(closeCount, 2, "Esc must be a no-op on pinned HUD")
        XCTAssertEqual(unpinCount, 0)
        XCTAssertTrue(commands.isEmpty)

        try sendKey("w", keyCode: 13, modifiers: [.command])
        XCTAssertEqual(unpinCount, 1, "Cmd+W on pinned HUD must unpin")
    }
}
