import XCTest
@testable import iStatsCore

final class PanelShellLogicTests: XCTestCase {
    private func key(
        _ code: UInt16,
        _ chars: String = "",
        cmd: Bool = false,
        ctrl: Bool = false,
        shift: Bool = false,
        opt: Bool = false
    ) -> PanelKeyInput {
        PanelKeyInput(keyCode: code, characters: chars, command: cmd, control: ctrl, shift: shift, option: opt)
    }

    // MARK: - Keyboard map

    func testSpaceIsNoLongerMapped() {
        XCTAssertNil(PanelKeyMap.action(for: key(49, " "), isPinned: false))
        XCTAssertNil(PanelKeyMap.action(for: key(49, " "), isPinned: true))
    }

    func testEscapeClosesButIsNoOpWhenPinned() {
        XCTAssertEqual(PanelKeyMap.action(for: key(53), isPinned: false), .close)
        XCTAssertEqual(PanelKeyMap.action(for: key(53), isPinned: true), .noOp)
    }

    func testCommandDigitsSelectStripPositions() {
        for digit in 1...9 {
            XCTAssertEqual(
                PanelKeyMap.action(for: key(0, String(digit), cmd: true), isPinned: false),
                .selectDestination(digit - 1)
            )
        }
        XCTAssertNil(PanelKeyMap.action(for: key(0, "0", cmd: true), isPinned: false))
        XCTAssertNil(PanelKeyMap.action(for: key(0, "1"), isPinned: false), "Plain digits are not shortcuts")
    }

    func testControlTabCyclesDestinations() {
        XCTAssertEqual(PanelKeyMap.action(for: key(48, "\t", ctrl: true), isPinned: false), .nextDestination)
        XCTAssertEqual(PanelKeyMap.action(for: key(48, "\t", ctrl: true, shift: true), isPinned: false), .previousDestination)
        XCTAssertNil(PanelKeyMap.action(for: key(48, "\t"), isPinned: false), "Plain Tab stays with the responder chain")
    }

    func testArrowsChangePageOnlyWithoutCommandOrControl() {
        XCTAssertEqual(PanelKeyMap.action(for: key(123), isPinned: false), .previousPage)
        XCTAssertEqual(PanelKeyMap.action(for: key(124), isPinned: false), .nextPage)
        XCTAssertNil(PanelKeyMap.action(for: key(123, cmd: true), isPinned: false))
        XCTAssertNil(PanelKeyMap.action(for: key(124, ctrl: true), isPinned: false))
    }

    func testCommandLettersPinCloseSettingsQuitCopy() {
        XCTAssertEqual(PanelKeyMap.action(for: key(0, "p", cmd: true), isPinned: false), .togglePin)
        XCTAssertEqual(PanelKeyMap.action(for: key(0, "P", cmd: true), isPinned: true), .togglePin)
        XCTAssertEqual(PanelKeyMap.action(for: key(0, "w", cmd: true), isPinned: false), .close)
        XCTAssertEqual(PanelKeyMap.action(for: key(0, "w", cmd: true), isPinned: true), .unpin)
        XCTAssertEqual(PanelKeyMap.action(for: key(0, ",", cmd: true), isPinned: false), .openSettings)
        XCTAssertEqual(PanelKeyMap.action(for: key(0, "q", cmd: true), isPinned: false), .quit)
        XCTAssertEqual(PanelKeyMap.action(for: key(0, "c", cmd: true), isPinned: false), .copy)
        XCTAssertNil(PanelKeyMap.action(for: key(0, "z", cmd: true), isPinned: false))
    }

    func testQuestionMarkOpensGlossaryHook() {
        XCTAssertEqual(PanelKeyMap.action(for: key(44, "?", shift: true), isPinned: false), .showGlossary)
        XCTAssertEqual(PanelKeyMap.action(for: key(44, "/", shift: true), isPinned: false), .showGlossary)
        XCTAssertNil(PanelKeyMap.action(for: key(44, "/"), isPinned: false))
    }

    // MARK: - Quick actions

    func testFooterQuickActionsPerDestination() {
        XCTAssertEqual(PanelQuickAction.footer(for: .overview).title, "Activity Monitor ↗")
        for category in [MetricCategory.cpu, .memory, .gpu, .thermal, .fan] {
            let action = PanelQuickAction.footer(for: .category(category))
            XCTAssertEqual(action.title, "Activity Monitor ↗")
            XCTAssertEqual(action.target, .activityMonitor)
        }
        XCTAssertEqual(PanelQuickAction.footer(for: .category(.network)).title, "Network Settings ↗")
        XCTAssertEqual(PanelQuickAction.footer(for: .category(.disk)).title, "Storage ↗")
        XCTAssertEqual(PanelQuickAction.footer(for: .category(.power)).title, "Battery Settings ↗")
        XCTAssertEqual(PanelQuickAction.footer(for: .category(.power), hasBattery: false).systemImage, "powerplug")
    }

    func testRibbonActionsAreAlwaysRealActions() {
        XCTAssertEqual(PanelQuickAction.ribbon(for: .power).title, "Battery Settings…")
        XCTAssertEqual(PanelQuickAction.ribbon(for: .disk).title, "Manage Storage…")
        XCTAssertEqual(PanelQuickAction.ribbon(for: .network).title, "Wi-Fi Settings…")
        XCTAssertEqual(PanelQuickAction.ribbon(for: .cpu).title, "Open Activity Monitor")
        for category in MetricCategory.allCases {
            let action = PanelQuickAction.ribbon(for: category)
            XCTAssertFalse(action.title.isEmpty)
            if case .systemSettings(let url) = action.target {
                XCTAssertTrue(url.hasPrefix("x-apple.systempreferences:"))
            }
        }
    }

    func testMenuQuickActionTitles() {
        XCTAssertEqual(PanelQuickAction.menu(for: .category(.cpu)).title, "Open Activity Monitor")
        XCTAssertEqual(PanelQuickAction.menu(for: .category(.network)).title, "Open Network Settings")
        XCTAssertEqual(PanelQuickAction.menu(for: .category(.disk)).title, "Open Storage Settings")
        XCTAssertEqual(PanelQuickAction.menu(for: .category(.power)).title, "Open Battery Settings")
    }

    // MARK: - Footer caption and Settings link

    func testFooterCaption() {
        XCTAssertEqual(PanelFooterCaption.text(isPaused: false, fact: "Load 3.10"), "Load 3.10")
        XCTAssertNil(PanelFooterCaption.text(isPaused: false, fact: nil))
        XCTAssertEqual(PanelFooterCaption.text(isPaused: true, fact: "Load 3.10"), "Paused")
        XCTAssertEqual(PanelFooterCaption.text(isPaused: true, fact: nil), "Paused")
    }

    func testFooterFactsWithReadings() {
        let gib: UInt64 = 1_073_741_824
        let cpu = CPUSample(totalUsage: 15, perCore: [], user: 10, system: 5, idle: 85,
                            loadAverage: LoadAverage(oneMinute: 3.1, fiveMinute: 2, fifteenMinute: 1))
        XCTAssertEqual(PanelFooterFact.cpu(cpu), "Load 3.10")

        let memory = MemorySample(total: 48 * gib, used: 29 * gib, free: 6 * gib, wired: 0, compressed: 0,
                                  cached: 0, swapUsed: 0, pressure: .normal)
        XCTAssertEqual(PanelFooterFact.memory(memory, standard: .iec), "19.0 GiB available")
        XCTAssertEqual(PanelFooterFact.gpu(GPUSample(allocatedMemory: 3 * gib), standard: .iec), "Memory 3.0 GiB")
        XCTAssertEqual(PanelFooterFact.thermal(hourPeakCelsius: 87, unit: .celsius), "1h peak 87 °C")
        XCTAssertEqual(PanelFooterFact.thermal(hourPeakCelsius: 100, unit: .fahrenheit), "1h peak 212 °F")
        XCTAssertEqual(PanelFooterFact.fan(hourPeakRPM: 2502), "1h peak 2,502 RPM")

        var log = [UInt8](repeating: 0, count: 512)
        log[5] = 3
        XCTAssertEqual(PanelFooterFact.disk(DiskSample(health: DiskHealth(smartLog: log))), "SSD 3% worn")
    }

    func testNetworkFooterFacts() {
        func health(_ status: NetworkConnectionStatus, latency: Double? = nil, probing: Bool = false) -> NetworkConnectionHealth {
            NetworkConnectionHealth(status: status, reason: "", isPathSatisfied: true, latencyMs: latency, isProbing: probing)
        }
        XCTAssertEqual(PanelFooterFact.overview(network: NetworkSample(connectionHealth: health(.connected, latency: 18))), "Online · 18 ms")
        XCTAssertEqual(PanelFooterFact.overview(network: NetworkSample(connectionHealth: health(.connected))), "Online")
        XCTAssertEqual(PanelFooterFact.overview(network: NetworkSample(connectionHealth: health(.degraded))), "Bad connection")
        XCTAssertEqual(PanelFooterFact.overview(network: NetworkSample(connectionHealth: health(.disconnected))), "Offline")
        XCTAssertNil(PanelFooterFact.overview(network: NetworkSample(connectionHealth: health(.connected, probing: true))))

        let wifi = WiFiLinkTelemetry(rssi: -58)
        XCTAssertEqual(PanelFooterFact.network(NetworkSample(primaryType: .wifi, gatewayIPv4: "192.168.1.1", wifiDetails: wifi)), "Excellent signal")
        XCTAssertEqual(PanelFooterFact.network(NetworkSample(primaryType: .ethernet, gatewayIPv4: "192.168.1.1", wifiDetails: wifi)), "Router 192.168.1.1")
        XCTAssertNil(PanelFooterFact.network(NetworkSample(primaryType: .wifi, wifiDetails: wifi, connectionHealth: health(.disconnected))))
    }

    func testPowerFooterFact() {
        XCTAssertEqual(PanelFooterFact.power(PowerSample(hasBattery: true, designCapacity: 6249, currentMaxCapacity: 5890)), "Health 94%")
        XCTAssertEqual(PanelFooterFact.power(PowerSample(hasBattery: true, designCapacity: 6000, currentMaxCapacity: 6100)), "Health 100%")
        let accessories = [AccessoryBattery(name: "Magic Keyboard", percent: 82), AccessoryBattery(name: "Magic Mouse", percent: 14)]
        XCTAssertEqual(PanelFooterFact.power(PowerSample(hasBattery: false, accessories: accessories)), "Magic Mouse 14%")
        XCTAssertNil(PanelFooterFact.power(PowerSample(hasBattery: false)))
    }

    func testFooterFactsWithoutReadings() {
        XCTAssertNil(PanelFooterFact.overview(network: nil))
        XCTAssertNil(PanelFooterFact.cpu(nil))
        XCTAssertNil(PanelFooterFact.memory(nil, standard: .iec))
        XCTAssertNil(PanelFooterFact.gpu(nil, standard: .iec))
        XCTAssertNil(PanelFooterFact.thermal(hourPeakCelsius: nil, unit: .celsius))
        XCTAssertNil(PanelFooterFact.fan(hourPeakRPM: 0), "Fans that never spun have no peak")
        XCTAssertNil(PanelFooterFact.network(nil))
        XCTAssertNil(PanelFooterFact.disk(DiskSample()))
        XCTAssertNil(PanelFooterFact.power(nil))
    }

    func testFooterFactHidesWhereThePageShowsTheValue() {
        XCTAssertTrue(MetricCategory.allCases.allSatisfy { PanelFooterFact.isShown(for: $0, on: .overview) })
        for category in [MetricCategory.cpu, .gpu, .network, .disk, .power] {
            XCTAssertFalse(PanelFooterFact.isShown(for: category, on: .detail))
        }
        XCTAssertFalse(PanelFooterFact.isShown(for: .thermal, on: .history))
        XCTAssertFalse(PanelFooterFact.isShown(for: .fan, on: .history))
    }

    func testSettingsDeepLinkSection() {
        XCTAssertEqual(PanelSettingsLink.notificationName, "iStats.openSettingsSection")
        XCTAssertEqual(PanelSettingsLink.section(for: .overview), "general")
        XCTAssertEqual(PanelSettingsLink.section(for: .category(.network)), "network")
        for category in MetricCategory.allCases {
            XCTAssertEqual(PanelSettingsLink.section(for: .category(category)), category.rawValue)
        }
    }

    // MARK: - Paused and empty states

    func testPauseMessageSaysWhenLowPowerModeDidIt() {
        XCTAssertEqual(PanelPauseCopy.message(isAutoPausedByLowPowerMode: false), "Sampling paused")
        XCTAssertEqual(PanelPauseCopy.message(isAutoPausedByLowPowerMode: true), "Paused by Low Power Mode")
    }

    func testEmptyStateResolution() {
        func resolve(enabled: Bool = true, _ availability: Availability?, paused: Bool = false) -> PanelEmptyState? {
            PanelEmptyState.resolve(displayName: "GPU", isCategoryEnabled: enabled, availability: availability, isPaused: paused)
        }
        XCTAssertNil(resolve(.available))
        XCTAssertNil(resolve(.available, paused: true), "Paused panels keep their last readings")
        XCTAssertNil(resolve(nil), "The first reading is on its way")
        XCTAssertEqual(resolve(nil, paused: true)?.title, "No Reading Yet")

        let unavailable = resolve(.unavailable(reason: "No GPU found"), paused: true)
        XCTAssertEqual(unavailable?.title, "GPU Unavailable")
        XCTAssertEqual(unavailable?.headline, "No GPU found")

        let off = resolve(enabled: false, .unavailable(reason: "No GPU found"), paused: true)
        XCTAssertEqual(off?.title, "GPU Is Turned Off")
        XCTAssertEqual(off?.offersSettings, true)
        XCTAssertNotNil(resolve(enabled: false, nil), "A category that is off never gets a first reading")
    }
}
