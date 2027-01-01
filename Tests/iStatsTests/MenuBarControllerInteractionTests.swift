import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

@MainActor
final class MenuBarControllerInteractionTests: XCTestCase {

    private func makeContext() -> (UserDefaults, PreferencesStore, MetricsCoordinator, MenuBarController, String) {
        let suiteName = "test.istats.controller.interaction.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(preferencesStore: prefs)
        let controller = MenuBarController(preferences: prefs, coordinator: coord)
        return (defaults, prefs, coord, controller, suiteName)
    }

    private func cleanup(defaults: UserDefaults, controller: MenuBarController, suiteName: String) {
        for (_, item) in controller.statusItems {
            NSStatusBar.system.removeStatusItem(item)
        }
        controller.hidePopover()
        PreferencesWindowController.shared.close()
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - 1. Multi-Item Dynamic Lifecycle & Synchronization

    func testDynamicAddRemoveReorderStatusItems() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        // Start with 2 items: CPU gauge and RAM bar
        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let ramItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, ramItem]
        controller.syncStatusItems()

        XCTAssertEqual(controller.statusItems.count, 2)
        XCTAssertNotNil(controller.statusItems[cpuItem.id])
        XCTAssertNotNil(controller.statusItems[ramItem.id])

        // Add 2 more items: Net throughput and GPU text
        let netItem = MenuBarItemConfig(category: .network, style: .throughput)
        let gpuItem = MenuBarItemConfig(category: .gpu, style: .text)
        prefs.menuBarItems = [cpuItem, ramItem, netItem, gpuItem]
        controller.syncStatusItems()

        XCTAssertEqual(controller.statusItems.count, 4)
        XCTAssertNotNil(controller.statusItems[netItem.id])
        XCTAssertNotNil(controller.statusItems[gpuItem.id])

        // Remove RAM item
        prefs.menuBarItems = [cpuItem, netItem, gpuItem]
        controller.syncStatusItems()

        XCTAssertEqual(controller.statusItems.count, 3)
        XCTAssertNil(controller.statusItems[ramItem.id])
        XCTAssertNotNil(controller.statusItems[cpuItem.id])
        XCTAssertNotNil(controller.statusItems[netItem.id])
        XCTAssertNotNil(controller.statusItems[gpuItem.id])
    }

    func testCategoryEnablementToggleRemovesAndRestoresItems() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuGauge = MenuBarItemConfig(category: .cpu, style: .gauge)
        let cpuText = MenuBarItemConfig(category: .cpu, style: .text)
        let ramBar = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuGauge, cpuText, ramBar]
        controller.syncStatusItems()

        XCTAssertEqual(controller.statusItems.count, 3)

        // Disable CPU category -> both cpuGauge and cpuText must be removed
        prefs.setCategory(.cpu, isEnabled: false)
        controller.syncStatusItems()

        XCTAssertEqual(controller.statusItems.count, 1)
        XCTAssertNil(controller.statusItems[cpuGauge.id])
        XCTAssertNil(controller.statusItems[cpuText.id])
        XCTAssertNotNil(controller.statusItems[ramBar.id])

        // Re-enable CPU category -> both cpuGauge and cpuText must be restored
        prefs.setCategory(.cpu, isEnabled: true)
        controller.syncStatusItems()

        XCTAssertEqual(controller.statusItems.count, 3)
        XCTAssertNotNil(controller.statusItems[cpuGauge.id])
        XCTAssertNotNil(controller.statusItems[cpuText.id])
        XCTAssertNotNil(controller.statusItems[ramBar.id])
    }

    func testFallbackStatusItemLifecycle() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        // Clear all active items
        prefs.menuBarItems = []
        controller.syncStatusItems()

        // Fallback status item must be installed so user is never orphaned
        XCTAssertEqual(controller.statusItems.count, 1)
        XCTAssertNotNil(controller.statusItems[MenuBarController.fallbackStatusItemId])

        let fallbackItem = controller.statusItems[MenuBarController.fallbackStatusItemId]
        XCTAssertEqual(fallbackItem?.button?.identifier?.rawValue, MenuBarController.fallbackStatusItemId)
        XCTAssertEqual(fallbackItem?.button?.toolTip, "iStats (All menu items disabled - Click for settings)")
        XCTAssertNotNil(fallbackItem?.button?.image)

        // Re-enable a category item
        let netItem = MenuBarItemConfig(category: .network, style: .throughput)
        prefs.menuBarItems = [netItem]
        controller.syncStatusItems()

        // Fallback must be removed and net item installed
        XCTAssertEqual(controller.statusItems.count, 1)
        XCTAssertNil(controller.statusItems[MenuBarController.fallbackStatusItemId])
        XCTAssertNotNil(controller.statusItems[netItem.id])
    }

    // MARK: - 2. Metric Subscriptions & Re-rendering

    func testTelemetryStreamUpdatesMatchingStatusItems() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .text)
        let memItem = MenuBarItemConfig(category: .memory, style: .text)
        prefs.menuBarItems = [cpuItem, memItem]
        controller.syncStatusItems()

        // 1. Emit CPU reading
        let cpuSample = CPUSample(totalUsage: 77.0, perCore: [77.0], user: 50.0, system: 27.0, idle: 23.0)
        coord.handleReading(.cpu(Sample(value: cpuSample)))

        controller.updateItems(for: .cpu)
        let cpuButton = controller.statusItems[cpuItem.id]?.button
        XCTAssertNotNil(cpuButton?.image)
        XCTAssertEqual(cpuButton?.toolTip, "CPU: 77.0% (User: 50.0%, Sys: 27.0%)")

        // 2. Emit Memory reading
        let memSample = MemorySample(total: 1000, used: 800, free: 200, wired: 100, compressed: 100, cached: 100, swapUsed: 0, pressure: .warning)
        coord.handleReading(.memory(Sample(value: memSample)))

        controller.updateItems(for: .memory)
        let memButton = controller.statusItems[memItem.id]?.button
        XCTAssertNotNil(memButton?.image)
        XCTAssertEqual(memButton?.toolTip, "MEM: 800 B / 1000 B (80.0%) - Pressure: Warning")
    }

    func testPreferenceChangesTriggerItemUpdates() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let thermalItem = MenuBarItemConfig(category: .thermal, style: .text)
        prefs.menuBarItems = [thermalItem]
        controller.syncStatusItems()

        let thermalSample = ThermalSample(sensors: [SensorReading(name: "CPU Package", celsius: 50.0)], pressure: .nominal)
        coord.handleReading(.thermal(Sample(value: thermalSample)))

        // Celsius check
        prefs.temperatureUnit = .celsius
        controller.updateAllStatusItems()
        let buttonC = controller.statusItems[thermalItem.id]?.button
        XCTAssertEqual(buttonC?.toolTip, "Peak Thermal: 50.0 °C (CPU Package)")

        // Fahrenheit check
        prefs.temperatureUnit = .fahrenheit
        controller.updateAllStatusItems()
        let buttonF = controller.statusItems[thermalItem.id]?.button
        XCTAssertEqual(buttonF?.toolTip, "Peak Thermal: 122.0 °F (CPU Package)")
    }

    // MARK: - 3. User Interactions & Action Routing

    func testStatusItemActionRoutingAndCategorySwitching() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let memItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, memItem]
        controller.syncStatusItems()

        guard let cpuButton = controller.statusItems[cpuItem.id]?.button,
              let memButton = controller.statusItems[memItem.id]?.button else {
            XCTFail("Status item buttons must exist")
            return
        }

        // 1. Click CPU button -> opens CPU dedicated panel
        controller.statusItemClicked(cpuButton)
        XCTAssertTrue(controller.currentlyShownButton === cpuButton)
        XCTAssertTrue(PanelController.shared.isPanelOpen(for: .cpu))

        // 2. Click Memory button -> closes CPU panel and opens Memory dedicated panel
        controller.statusItemClicked(memButton)
        XCTAssertTrue(controller.currentlyShownButton === memButton)
        XCTAssertTrue(PanelController.shared.isPanelOpen(for: .memory))

        // 3. Click Memory button again -> toggles off/dismisses
        controller.statusItemClicked(memButton)
        XCTAssertNil(controller.currentlyShownButton)
        XCTAssertFalse(PanelController.shared.isPanelOpen(for: .memory))

        // 4. Dismiss panel via hidePopover
        controller.statusItemClicked(cpuButton)
        XCTAssertTrue(controller.currentlyShownButton === cpuButton)
        controller.hidePopover()
        XCTAssertNil(controller.currentlyShownButton)
        XCTAssertFalse(PanelController.shared.isPanelOpen(for: .cpu))
    }

    func testFallbackStatusItemActionRouting() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        prefs.menuBarItems = []
        controller.syncStatusItems()

        guard let fallbackButton = controller.statusItems[MenuBarController.fallbackStatusItemId]?.button else {
            XCTFail("Fallback button must exist")
            return
        }

        // Click fallback button -> opens Overview destination panel
        controller.statusItemClicked(fallbackButton)
        XCTAssertTrue(controller.currentlyShownButton === fallbackButton)
        XCTAssertNotNil(PanelController.shared.activePanel)
        XCTAssertEqual(PanelController.shared.currentDestination, .overview)
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .overview))

        controller.hidePopover()
        XCTAssertNil(controller.currentlyShownButton)
    }

    func testWarmControllerCachingAndHoverScrubbing() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let memItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, memItem]
        controller.syncStatusItems()

        guard let cpuButton = controller.statusItems[cpuItem.id]?.button,
              let memButton = controller.statusItems[memItem.id]?.button else {
            XCTFail("Status item buttons must exist")
            return
        }

        // 1. Open CPU panel and verify initial activation
        controller.statusItemClicked(cpuButton)
        XCTAssertTrue(controller.currentlyShownButton === cpuButton)
        XCTAssertTrue(PanelController.shared.isPanelOpen(for: .cpu))

        // 2. Hover Scrubbing: simulate cursor moving over memButton screen rect
        if let window = memButton.window {
            let memScreenRect = window.convertToScreen(memButton.convert(memButton.bounds, to: nil))
            let hoverPoint = NSPoint(x: memScreenRect.midX, y: memScreenRect.midY)
            controller.handleMouseMovedDuringScrubbing(to: hoverPoint)

            XCTAssertTrue(controller.currentlyShownButton === memButton,
                          "Hover scrubbing must smoothly switch currentlyShownButton to memButton")
            XCTAssertTrue(PanelController.shared.isPanelOpen(for: .memory))

            // 3. Scrub back to CPU panel
            if let cpuWindow = cpuButton.window {
                let cpuScreenRect = cpuWindow.convertToScreen(cpuButton.convert(cpuButton.bounds, to: nil))
                let cpuHoverPoint = NSPoint(x: cpuScreenRect.midX, y: cpuScreenRect.midY)
                controller.handleMouseMovedDuringScrubbing(to: cpuHoverPoint)

                XCTAssertTrue(controller.currentlyShownButton === cpuButton)
                XCTAssertTrue(PanelController.shared.isPanelOpen(for: .cpu))
            }
        }

        // 4. Session ends (hidePopover)
        controller.hidePopover()
        XCTAssertNil(controller.currentlyShownButton)
        XCTAssertFalse(PanelController.shared.isPanelOpen(for: .cpu))
    }

    func testDedicatedPopoversPerCategoryConfigLifecycle() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let diskItem = MenuBarItemConfig(category: .disk, style: .bar)
        prefs.menuBarItems = [cpuItem, diskItem]
        controller.syncStatusItems()

        XCTAssertNotNil(controller.statusItems[cpuItem.id])
        XCTAssertNotNil(controller.statusItems[diskItem.id])

        // Remove diskItem from preferences -> item should be cleaned up
        prefs.menuBarItems = [cpuItem]
        controller.syncStatusItems()

        XCTAssertNotNil(controller.statusItems[cpuItem.id])
        XCTAssertNil(controller.statusItems[diskItem.id])
    }

    func testButtonPropertiesImagePositioning() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let configWithImage = MenuBarItemConfig(category: .cpu, style: .gauge)
        prefs.menuBarItems = [configWithImage]
        controller.syncStatusItems()

        let button = controller.statusItems[configWithImage.id]?.button
        XCTAssertNotNil(button?.image)
        XCTAssertEqual(button?.imagePosition, .imageOnly)
        XCTAssertEqual(button?.identifier?.rawValue, configWithImage.id)
    }

    func testThermalOffersHaveDedicatedPopovers() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuTemp = MenuBarItemConfig(category: .thermal, style: .text, source: .cpu)
        let gpuTemp = MenuBarItemConfig(category: .thermal, style: .text, source: .gpu)
        let memTemp = MenuBarItemConfig(category: .thermal, style: .text, source: .memory)
        let ssdTemp = MenuBarItemConfig(category: .thermal, style: .text, source: .ssd)
        let batTemp = MenuBarItemConfig(category: .thermal, style: .text, source: .battery)
        let glyphTemp = MenuBarItemConfig(category: .thermal, style: .glyph)
        let histTemp = MenuBarItemConfig(category: .thermal, style: .sparkline)

        let configs = [cpuTemp, gpuTemp, memTemp, ssdTemp, batTemp, glyphTemp, histTemp]
        for cfg in configs {
            let view = PanelFactory.makePanelView(config: cfg, coordinator: coord, preferences: prefs)
            let hosting = NSHostingView(rootView: AnyView(view))
            XCTAssertNotNil(hosting)
        }
    }

    func testCustomPopoverSelectionRouting() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        // 1. CPU Bar opens CPU Panel
        let cpuBar = MenuBarItemConfig(category: .cpu, style: .bar)
        prefs.menuBarItems = [cpuBar]
        controller.syncStatusItems()

        guard let button = controller.statusItems[cpuBar.id]?.button else {
            XCTFail("Button must exist")
            return
        }

        controller.statusItemClicked(button)
        XCTAssertTrue(PanelController.shared.isPanelOpen(for: .cpu))
        controller.hidePopover()
        XCTAssertFalse(PanelController.shared.isPanelOpen(for: .cpu))
    }

    func testPowerOffersHaveDedicatedPopovers() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let batSymbol = MenuBarItemConfig(category: .power, style: .symbol)
        let chargeText = MenuBarItemConfig(category: .power, style: .text)
        let wattageThroughput = MenuBarItemConfig(category: .power, style: .throughput)
        let chargeRing = MenuBarItemConfig(category: .power, style: .gauge)
        let chargeBar = MenuBarItemConfig(category: .power, style: .bar)
        let wattageHistory = MenuBarItemConfig(category: .power, style: .sparkline)

        let configs = [batSymbol, chargeText, wattageThroughput, chargeRing, chargeBar, wattageHistory]
        for cfg in configs {
            let view = PanelFactory.makePanelView(config: cfg, coordinator: coord, preferences: prefs)
            let hosting = NSHostingView(rootView: AnyView(view))
            XCTAssertNotNil(hosting)
        }
    }

    func testPauseSamplingStopsCoordinatorAndShowsMinimalIcon() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer {
            coord.stop()
            cleanup(defaults: defaults, controller: controller, suiteName: suiteName)
        }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let memItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, memItem]
        controller.syncStatusItems()

        coord.start()
        XCTAssertTrue(coord.isRunning)
        XCTAssertEqual(controller.statusItems.count, 2)
        XCTAssertNil(controller.statusItems[MenuBarController.fallbackStatusItemId])

        // 1. Pause sampling -> stops coordinator and collapses menu bar to minimal icon
        controller.toggleSamplingPaused()
        XCTAssertTrue(prefs.isSamplingPaused)
        XCTAssertFalse(coord.isRunning)
        XCTAssertEqual(controller.statusItems.count, 1)
        XCTAssertNotNil(controller.statusItems[MenuBarController.fallbackStatusItemId])

        guard let fallbackButton = controller.statusItems[MenuBarController.fallbackStatusItemId]?.button else {
            XCTFail("Minimal fallback icon button must exist when sampling is paused")
            return
        }
        XCTAssertEqual(fallbackButton.toolTip, "iStats (Sampling Paused — Click to resume or open settings)")

        // 2. Clicking the minimal icon opens panel and does NOT auto-restart sampling while paused
        controller.statusItemClicked(fallbackButton)
        XCTAssertTrue(controller.currentlyShownButton === fallbackButton)
        XCTAssertNotNil(PanelController.shared.activePanel)
        coord.start() // Simulates .onAppear guard check
        XCTAssertFalse(coord.isRunning, "Coordinator must remain stopped while isSamplingPaused is true")
        controller.hidePopover()

        // 3. Resume sampling -> restarts coordinator and restores configured menu bar widgets
        controller.toggleSamplingPaused()
        XCTAssertFalse(prefs.isSamplingPaused)
        XCTAssertTrue(coord.isRunning)
        XCTAssertEqual(controller.statusItems.count, 2)
        XCTAssertNil(controller.statusItems[MenuBarController.fallbackStatusItemId])
        XCTAssertNotNil(controller.statusItems[cpuItem.id])
        XCTAssertNotNil(controller.statusItems[memItem.id])
    }

    func testResumingKeepsTheOpenPanelAndMovesItToItsWidget() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer {
            coord.stop()
            cleanup(defaults: defaults, controller: controller, suiteName: suiteName)
        }
        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let memItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, memItem]
        coord.pauseSampling()
        controller.syncStatusItems()
        guard let fallback = controller.statusItems[MenuBarController.fallbackStatusItemId]?.button else {
            return XCTFail("No fallback item")
        }
        controller.statusItemClicked(fallback)
        PanelController.shared.swap(to: .category(.memory))
        let panel = PanelController.shared.transientPanel
        let topLeft = panel.map { NSPoint(x: $0.frame.minX, y: $0.frame.maxY) }

        coord.resumeSampling()
        controller.syncStatusItems()
        let memButton = controller.statusItems[memItem.id]?.button
        XCTAssertNotNil(memButton)
        XCTAssertNil(controller.statusItems[MenuBarController.fallbackStatusItemId])
        XCTAssertNotNil(panel)
        XCTAssertTrue(PanelController.shared.transientPanel === panel)
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .memory))
        XCTAssertTrue(controller.currentlyShownButton === memButton)
        XCTAssertEqual(PanelController.shared.currentItemID, memItem.id)
        XCTAssertEqual(panel.map { NSPoint(x: $0.frame.minX, y: $0.frame.maxY) }, topLeft, "The panel must not jump")

        // A click on that widget still closes it.
        if let memButton { controller.statusItemClicked(memButton) }
        XCTAssertFalse(PanelController.shared.isTransientPanelOpen())
    }

    func testResumingFromOverviewKeepsOverviewOpen() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer {
            coord.stop()
            cleanup(defaults: defaults, controller: controller, suiteName: suiteName)
        }
        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        prefs.menuBarItems = [cpuItem]
        coord.pauseSampling()
        controller.syncStatusItems()
        guard let fallback = controller.statusItems[MenuBarController.fallbackStatusItemId]?.button else {
            return XCTFail("No fallback item")
        }
        controller.statusItemClicked(fallback)

        coord.resumeSampling()
        controller.syncStatusItems()
        XCTAssertTrue(PanelController.shared.isTransientPanelOpen(for: .overview))
        XCTAssertTrue(controller.currentlyShownButton === controller.statusItems[cpuItem.id]?.button)
    }

    func testLowPowerModeAutoPausesUntilUserManuallyResumes() {
        let suiteName = "iStats.test.lowpower.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let prefs = PreferencesStore(userDefaults: defaults)
        let scheduler = SampleScheduler()
        let store = MetricsStore()

        final class LowPowerBox: @unchecked Sendable {
            var isLowPower = false
        }
        let box = LowPowerBox()

        let coord = MetricsCoordinator(
            scheduler: scheduler,
            store: store,
            preferencesStore: prefs,
            lowPowerModeProvider: { box.isLowPower }
        )
        let controller = MenuBarController(preferences: prefs, coordinator: coord)
        defer {
            coord.stop()
            cleanup(defaults: defaults, controller: controller, suiteName: suiteName)
        }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        prefs.menuBarItems = [cpuItem]
        controller.syncStatusItems()

        // 1. Start in normal power mode
        coord.start()
        XCTAssertTrue(coord.isRunning)
        XCTAssertFalse(prefs.isSamplingPaused)
        XCTAssertFalse(coord.isAutoPausedByLowPowerMode)

        // 2. macOS enters Low Power Mode -> auto-pauses sampling and shows minimal icon
        box.isLowPower = true
        coord.evaluateLowPowerModeState()
        controller.syncStatusItems()

        XCTAssertTrue(coord.isLowPowerModeActive)
        XCTAssertTrue(coord.isAutoPausedByLowPowerMode)
        XCTAssertTrue(prefs.isSamplingPaused)
        XCTAssertFalse(coord.isRunning)
        XCTAssertNotNil(controller.statusItems[MenuBarController.fallbackStatusItemId])

        // 3. User manually resumes while still in Low Power Mode -> stays running (override respected)
        coord.resumeSampling()
        controller.syncStatusItems()
        XCTAssertTrue(coord.isRunning)
        XCTAssertFalse(prefs.isSamplingPaused)
        XCTAssertFalse(coord.isAutoPausedByLowPowerMode)
        XCTAssertNotNil(controller.statusItems[cpuItem.id])

        // Re-evaluating while still in the same Low Power Mode session does not re-pause
        coord.evaluateLowPowerModeState()
        XCTAssertTrue(coord.isRunning)
        XCTAssertFalse(prefs.isSamplingPaused)

        // 4. Low Power Mode turns off, then later turns back on -> auto-pauses again and stays paused even if LPM turns off until user resumes
        box.isLowPower = false
        coord.evaluateLowPowerModeState()
        box.isLowPower = true
        coord.evaluateLowPowerModeState()
        XCTAssertTrue(prefs.isSamplingPaused)
        XCTAssertFalse(coord.isRunning)

        box.isLowPower = false
        coord.evaluateLowPowerModeState()
        XCTAssertTrue(prefs.isSamplingPaused, "Must remain paused until user explicitly turns it back on")
        XCTAssertFalse(coord.isRunning)
    }

    func testRapidStartStopDoesNotLeaveSchedulerRunningAndPreservesSamplers() async {
        let (defaults, _, coord, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        // Rapidly start and immediately pause/stop before async registration finishes
        coord.start()
        coord.pauseSampling()

        try? await Task.sleep(nanoseconds: 100_000_000)
        let runningAfterRapidStop = await coord.scheduler.isRunning
        XCTAssertFalse(coord.isRunning)
        XCTAssertFalse(runningAfterRapidStop, "Scheduler must not remain running after rapid start() -> pauseSampling()")
    }

    func testDisablingAutoPauseWhileAutoPausedResumesSampling() {
        let suiteName = "iStats.test.autopause.disable.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: prefs,
            lowPowerModeProvider: { true }
        )
        let controller = MenuBarController(preferences: prefs, coordinator: coord)
        defer {
            coord.stop()
            cleanup(defaults: defaults, controller: controller, suiteName: suiteName)
        }

        // Starts auto-paused because Low Power Mode is active
        XCTAssertTrue(prefs.isSamplingPaused)
        XCTAssertTrue(coord.isAutoPausedByLowPowerMode)
        XCTAssertFalse(coord.isRunning)

        // User unchecks "Auto-pause on macOS Low Power Mode" -> should immediately resume sampling
        prefs.autoPauseOnLowPowerMode = false
        XCTAssertFalse(coord.isAutoPausedByLowPowerMode)
        XCTAssertFalse(prefs.isSamplingPaused)
        XCTAssertTrue(coord.isRunning)
    }

    func testAutoPausedStatePersistsAcrossCoordinatorRelaunch() {
        let suiteName = "iStats.test.autopause.persist.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs1 = PreferencesStore(userDefaults: defaults)
        let coord1 = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: prefs1,
            lowPowerModeProvider: { true }
        )
        XCTAssertTrue(prefs1.isSamplingPaused)
        XCTAssertTrue(prefs1.isAutoPausedByLowPowerMode)
        XCTAssertTrue(coord1.isAutoPausedByLowPowerMode)
        coord1.stop()

        // Relaunch with new PreferencesStore & MetricsCoordinator after LPM turned off
        let prefs2 = PreferencesStore(userDefaults: defaults)
        let coord2 = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: prefs2,
            lowPowerModeProvider: { false }
        )
        XCTAssertTrue(prefs2.isSamplingPaused)
        XCTAssertTrue(coord2.isAutoPausedByLowPowerMode, "Auto-paused banner reason must survive app relaunch")
        coord2.stop()
    }

    func testFallbackPopoverDelegateClearsCurrentlyShownButtonOnTransientClose() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        prefs.menuBarItems = []
        controller.syncStatusItems()

        guard let fallbackButton = controller.statusItems[MenuBarController.fallbackStatusItemId]?.button else {
            XCTFail("Fallback status item must exist")
            return
        }

        // 1. Click fallback button -> opens panel
        controller.statusItemClicked(fallbackButton)
        XCTAssertTrue(controller.currentlyShownButton === fallbackButton)

        // 2. Hide panel -> clears currentlyShownButton
        controller.hidePanel()
        XCTAssertNil(controller.currentlyShownButton, "hidePanel must clear currentlyShownButton")

        // 3. Next click on fallback button must re-open panel instead of being swallowed
        controller.statusItemClicked(fallbackButton)
        XCTAssertTrue(controller.currentlyShownButton === fallbackButton)
    }

    func testPausingSamplingWhilePopoverIsOpenCleansUpSession() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        prefs.menuBarItems = [cpuItem]
        controller.syncStatusItems()

        guard let cpuButton = controller.statusItems[cpuItem.id]?.button else {
            XCTFail("CPU status button must exist")
            return
        }

        // 1. Open popover
        controller.statusItemClicked(cpuButton)
        XCTAssertTrue(controller.currentlyShownButton === cpuButton)

        // 2. Pause sampling while popover is open (e.g. from footer or preferences)
        controller.toggleSamplingPaused()

        // Popover session must be ended cleanly and currentlyShownButton cleared
        XCTAssertNil(controller.currentlyShownButton)
        XCTAssertEqual(controller.statusItems.count, 1)
        XCTAssertNotNil(controller.statusItems[MenuBarController.fallbackStatusItemId])

        // Moving mouse over the new fallback button must NOT trigger hover popover without a click
        if let fallbackButton = controller.statusItems[MenuBarController.fallbackStatusItemId]?.button,
           let window = fallbackButton.window {
            let screenRect = window.convertToScreen(fallbackButton.convert(fallbackButton.bounds, to: nil))
            let hoverPoint = NSPoint(x: screenRect.midX, y: screenRect.midY)
            controller.handleMouseMovedDuringScrubbing(to: hoverPoint)
            XCTAssertNil(controller.currentlyShownButton, "Scrubbing monitor must be stopped and not open popover on hover")
        }
    }

    func testRemovingActiveItemWhilePopoverIsOpenCleansUpSession() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .gauge)
        let memItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, memItem]
        controller.syncStatusItems()

        guard let cpuButton = controller.statusItems[cpuItem.id]?.button else {
            XCTFail("CPU status button must exist")
            return
        }

        // Open CPU popover
        controller.statusItemClicked(cpuButton)
        XCTAssertTrue(controller.currentlyShownButton === cpuButton)

        // Disable CPU item in preferences
        prefs.menuBarItems = [memItem]
        controller.syncStatusItems()

        // Session must be cleanly torn down
        XCTAssertNil(controller.currentlyShownButton)
        XCTAssertFalse(PanelController.shared.isPanelOpen(for: .cpu))
    }

    // MARK: - Screen Order (macOS owns positions; the store follows the bar)

    func testInitialItemsAreCreatedLastToFirstSoFirstItemStartsLeftmost() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpu = MenuBarItemConfig(category: .cpu, style: .gauge)
        let mem = MenuBarItemConfig(category: .memory, style: .bar)
        let net = MenuBarItemConfig(category: .network, style: .throughput)
        prefs.menuBarItems = []
        controller.syncStatusItems()

        prefs.menuBarItems = [cpu, mem, net]
        controller.syncStatusItems()
        XCTAssertEqual(controller.lastStatusItemCreationOrder, [net.id, mem.id, cpu.id])
    }

    func testChangingStoredOrderNeverMovesOpenPopover() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpu = MenuBarItemConfig(category: .cpu, style: .gauge)
        let mem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpu, mem]
        controller.syncStatusItems()
        guard let cpuButton = controller.statusItems[cpu.id]?.button else {
            return XCTFail("CPU status button must exist")
        }
        controller.statusItemClicked(cpuButton)

        prefs.setActiveMenuBarOrder([mem.id, cpu.id])
        controller.syncStatusItems()

        XCTAssertEqual(controller.lastStatusItemCreationOrder, [])
        XCTAssertTrue(controller.statusItems[cpu.id]?.button === cpuButton)
        XCTAssertTrue(controller.currentlyShownButton === cpuButton)
    }

    func testNewOrderFromSettingsRecreatesItemsUnderNewNames() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpu = MenuBarItemConfig(category: .cpu, style: .gauge)
        let mem = MenuBarItemConfig(category: .memory, style: .bar)
        let net = MenuBarItemConfig(category: .network, style: .throughput)
        prefs.menuBarItems = [cpu, mem, net]
        controller.syncStatusItems()
        let before = controller.statusItems[cpu.id]?.autosaveName
        XCTAssertTrue(before?.hasSuffix(cpu.id) ?? false, "Each item is named after its widget")

        prefs.menuBarItems = [net, cpu, mem]
        controller.syncStatusItems()
        XCTAssertEqual(controller.lastStatusItemCreationOrder, [mem.id, cpu.id, net.id])
        XCTAssertNotEqual(controller.statusItems[cpu.id]?.autosaveName, before)

        let button = controller.statusItems[cpu.id]?.button
        controller.syncStatusItems()
        XCTAssertEqual(controller.lastStatusItemCreationOrder, [], "The same order must not recreate anything")
        XCTAssertTrue(controller.statusItems[cpu.id]?.button === button)
    }

    func testReEnablingCategoryOnlyCreatesThatItem() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpu = MenuBarItemConfig(category: .cpu, style: .gauge)
        let mem = MenuBarItemConfig(category: .memory, style: .bar)
        let net = MenuBarItemConfig(category: .network, style: .throughput)
        prefs.menuBarItems = [cpu, mem, net]
        controller.syncStatusItems()
        let cpuButton = controller.statusItems[cpu.id]?.button

        prefs.setCategory(.memory, isEnabled: false)
        controller.syncStatusItems()
        prefs.setCategory(.memory, isEnabled: true)
        controller.syncStatusItems()

        XCTAssertEqual(controller.lastStatusItemCreationOrder, [mem.id])
        XCTAssertTrue(controller.statusItems[cpu.id]?.button === cpuButton)
    }

    // MARK: - Appearance Modes & Context Menu (Task 9.8)

    func testMenuBarAppearanceChangeRedrawsStatusItemsImmediately() {
        let (defaults, prefs, coord, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .bar)
        prefs.menuBarItems = [cpuItem]
        controller.syncStatusItems()

        coord.handleReading(.cpu(Sample(value: CPUSample(totalUsage: 30, perCore: [30, 30], user: 20, system: 10, idle: 70))))
        controller.updateItems(for: .cpu)

        let button = controller.statusItems[cpuItem.id]?.button
        XCTAssertEqual(button?.image?.isTemplate, true, "Normal CPU bar should be template under default .statusTint")
        let initialKey = controller.previousRenderStates[cpuItem.id]?.visualKey

        prefs.menuBarAppearance = .categoryColor
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(button?.image?.isTemplate, false, "CPU bar must redraw as non-template under .categoryColor")
        XCTAssertNotEqual(controller.previousRenderStates[cpuItem.id]?.visualKey, initialKey)

        prefs.menuBarAppearance = .monochrome
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(button?.image?.isTemplate, true, "CPU bar must redraw as template under .monochrome")
    }

    func testContextMenuContainsRequiredItemsAndActions() {
        let (defaults, prefs, _, controller, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, controller: controller, suiteName: suiteName) }

        let cpuItem = MenuBarItemConfig(category: .cpu, style: .bar)
        let memItem = MenuBarItemConfig(category: .memory, style: .bar)
        prefs.menuBarItems = [cpuItem, memItem]
        controller.syncStatusItems()

        guard let cpuButton = controller.statusItems[cpuItem.id]?.button else {
            return XCTFail("CPU status button must exist")
        }

        let menu = controller.makeContextMenu(for: cpuButton)
        let titles = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        XCTAssertEqual(titles, [
            "Show Overview",
            "Settings for CPU…",
            "Hide This Widget",
            "Pause Sampling",
            "Quit iStats"
        ])

        // Verify Show Overview hook / notification
        var overviewButton: NSStatusBarButton?
        controller.onShowOverview = { btn in overviewButton = btn }
        if let overviewItem = menu.items.first(where: { $0.title == "Show Overview" }),
           let action = overviewItem.action {
            _ = (overviewItem.target as AnyObject?)?.perform(action, with: overviewItem)
        }
        XCTAssertTrue(overviewButton === cpuButton)
        XCTAssertEqual(prefs.lastPanelDestination, .overview)

        // Verify Settings deep-link notification contract
        var receivedSection: String?
        let token = NotificationCenter.default.addObserver(
            forName: MenuBarController.openSettingsSectionNotification,
            object: nil,
            queue: .main
        ) { note in
            receivedSection = note.userInfo?["section"] as? String
        }
        defer { NotificationCenter.default.removeObserver(token) }

        if let settingsItem = menu.items.first(where: { $0.title == "Settings for CPU…" }),
           let action = settingsItem.action {
            _ = (settingsItem.target as AnyObject?)?.perform(action, with: settingsItem)
        }
        XCTAssertEqual(receivedSection, MetricCategory.cpu.rawValue)

        // Verify Hide This Widget removes only the clicked widget
        if let hideItem = menu.items.first(where: { $0.title == "Hide This Widget" }),
           let action = hideItem.action {
            _ = (hideItem.target as AnyObject?)?.perform(action, with: hideItem)
        }
        XCTAssertFalse(prefs.menuBarItems.contains(cpuItem))
        XCTAssertTrue(prefs.menuBarItems.contains(memItem))
        XCTAssertNil(controller.statusItems[cpuItem.id])
    }

    func testContextMenuOffersAPendingUpdate() throws {
        let suiteName = "test.istats.updatemenu.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = PreferencesStore(userDefaults: defaults)
        let item = MenuBarItemConfig(category: .cpu, style: .text)
        prefs.menuBarItems = [item]
        let controller = MenuBarController(preferences: prefs, coordinator: MetricsCoordinator(preferencesStore: prefs))
        let button = try XCTUnwrap(controller.statusItems[item.id]?.button)
        let url = try XCTUnwrap(URL(string: "https://example.com/a"))
        let asset = GitHubReleaseAsset(name: "a", browserDownloadURL: url, size: 1)
        controller.pendingUpdateProvider = {
            AvailableUpdate(
                version: AppVersion(major: 1, minor: 2, patch: 0), tagName: "v1.2.0", releaseName: "", releaseNotes: "",
                releaseURL: url, publishedAt: nil,
                assets: SelectedReleaseAssets(archive: asset, checksum: asset, signature: asset)
            )
        }
        XCTAssertEqual(controller.makeContextMenu(for: button).items.first?.title, "Update to iStats 1.2.0…")

        // A clicked alert opens its panel, even for a category without a widget.
        controller.revealPanel(for: .disk)
        XCTAssertEqual(PanelController.shared.currentDestination, .category(.disk))
        controller.hidePanel()
    }

    func testAlertNotificationsLeadToTheirCategory() {
        for type in AlertCoordinator.AlertType.allCases {
            XCTAssertNotNil(AlertCoordinator.AlertType.category(forNotification: type.notificationIdentifier), type.rawValue)
        }
        XCTAssertEqual(AlertCoordinator.AlertType.category(forNotification: "iStats.alert.diskLow"), .disk)
        XCTAssertNil(AlertCoordinator.AlertType.category(forNotification: "iStats.alert.test"))
    }
}
