import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// The Menu bar page and the category pages (task 10.19). Everything goes to a preferences suite of its own, and no menu or dialog
/// opens on the desktop.
@MainActor
final class CutawayWidgetPagesTests: XCTestCase {
    private var suite = ""
    private var store: PreferencesStore!
    private var coordinator: MetricsCoordinator!
    private var layout: MenuBarLayout { MenuBarLayout(store: store) }

    private let cpu = MenuBarItemConfig(category: .cpu, style: .bar)
    private let memory = MenuBarItemConfig(category: .memory, style: .gauge)
    private let network = MenuBarItemConfig(category: .network, style: .throughput)

    override func setUp() {
        super.setUp()
        suite = "test.istats.cutaway.widgets.\(UUID().uuidString)"
        store = PreferencesStore(userDefaults: UserDefaults(suiteName: suite)!)
        store.menuBarItems = [cpu, memory, network]
        coordinator = MetricsCoordinator(preferencesStore: store)
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func window(_ section: SettingsSection, height: CGFloat = 1_500) -> (NSWindow, SettingsNavigationModel) {
        let navigation = SettingsNavigationModel(store: store)
        navigation.select(section)
        let view = CutawaySettings(
            store: store, coordinator: coordinator, navigation: navigation, actions: CutawaySettingsTests.Asked().actions,
            banners: CutawayAlertsPageTests.StandIn().banners,
            version: CutawaySettingsTests.version)
            .modifier(WithoutActivation())
        return (SettingsWindowProbe.window(view, size: CGSize(width: 1_000, height: height)), navigation)
    }

    /// Inside the first chip: title 48, words 26, gap 16, inset 16, desktop 92, gap 14.
    private var firstPiece: CGPoint {
        CGPoint(x: 308 + 32 + 18 + 20, y: 28 + 48 + (coordinator.isShownBesideANotch ? 44 : 26) + 16 + 16 + 92 + 14 + 20)
    }

    private func element(_ window: NSWindow, _ name: String, _ role: NSAccessibility.Role? = nil) throws -> SettingsWindowProbe.Element {
        let all = try SettingsWindowProbe.elements(in: window, atLeast: 25)
        return try XCTUnwrap(all.first { $0.name.hasPrefix(name) && (role == nil || $0.role == role) }, "\(name) in \(all)")
    }

    private func reading(cpu load: Double) -> MetricReading {
        .cpu(Sample(value: CPUSample(totalUsage: load, perCore: [load, load], user: load, system: 0, idle: 100 - load)))
    }

    // MARK: - Pieces

    func testMovingAndTakingOut() {
        layout.move(network.id, by: -1)
        XCTAssertEqual(store.activeMenuBarItems, [cpu, network, memory])
        layout.move(cpu.id, by: -1)
        XCTAssertEqual(store.activeMenuBarItems, [cpu, network, memory], "It is the first already")
        layout.order([memory.id, cpu.id, network.id])
        XCTAssertEqual(store.activeMenuBarItems, [memory, cpu, network])
        layout.remove([cpu])
        XCTAssertEqual(store.menuBarItems, [memory, network])
        let gpu = MenuBarItemConfig(category: .gpu, style: .bar)
        layout.add(gpu)
        layout.add(gpu)
        XCTAssertEqual(store.menuBarItems, [gpu, memory, network], "macOS puts a new item to the left")
    }

    func testAPieceMovesWhenThePointerPassesTheMiddleOfAnother() {
        let frames = ["a": CGRect(x: 0, y: 0, width: 100, height: 40), "b": CGRect(x: 107, y: 0, width: 40, height: 40),
                      "c": CGRect(x: 0, y: 47, width: 60, height: 40)]
        func order(_ moving: String, _ x: CGFloat, _ y: CGFloat = 20) -> [String] {
            MenuBarLayout.order(["a", "b", "c"], moving: moving, to: CGPoint(x: x, y: y), frames: frames)
        }
        XCTAssertEqual(order("a", 120), ["a", "b", "c"])
        XCTAssertEqual(order("a", 130), ["b", "a", "c"])
        XCTAssertEqual(order("b", 60), ["a", "b", "c"])
        XCTAssertEqual(order("b", 40), ["b", "a", "c"])
        XCTAssertEqual(order("a", 10, 60), ["b", "c", "a"], "On another line the middle does not matter")
        XCTAssertEqual(order("a", 400, 200), ["a", "b", "c"], "Beside all pieces")
    }

    func testDraggingAPieceStoresTheOrderOnceAtTheEnd() throws {
        let (window, _) = window(.menuBar)
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.5)
        var changes = 0
        let watch = store.$menuBarItems.dropFirst().sink { _ in changes += 1 }
        defer { watch.cancel() }
        func send(_ type: NSEvent.EventType, _ x: CGFloat) throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: window.frame.height - firstPiece.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
            SettingsWindowProbe.pause(0.03)
        }
        let start = firstPiece.x
        try send(.leftMouseDown, start)
        for x in stride(from: start + 6, through: start + 330, by: 12) { try send(.leftMouseDragged, x) }
        XCTAssertEqual(changes, 0, "The menu bar stays as it is while a piece is dragged")
        try send(.leftMouseUp, start + 330)
        SettingsWindowProbe.pause(0.3)
        XCTAssertEqual(store.activeMenuBarItems.first, memory)
        XCTAssertEqual(store.activeMenuBarItems.count, 3)
        XCTAssertEqual(changes, 1)
    }

    func testTheKeyboardMovesAndTakesOut() throws {
        let (window, _) = window(.menuBar)
        defer { SettingsWindowProbe.close(window) }
        SettingsWindowProbe.pause(0.4)
        // A click gives it the keyboard. In a test process Tab does not get into a scrolling page.
        SettingsWindowProbe.click(window, firstPiece.x, firstPiece.y)
        XCTAssertEqual(store.activeMenuBarItems, [cpu, memory, network])
        SettingsWindowProbe.press(window, "\u{F703}", 124)
        XCTAssertEqual(store.activeMenuBarItems, [memory, cpu, network])
        SettingsWindowProbe.press(window, "\u{F703}", 124)
        XCTAssertEqual(store.activeMenuBarItems, [memory, network, cpu], "It keeps the keyboard")
        SettingsWindowProbe.press(window, "\u{F702}", 123)
        XCTAssertEqual(store.activeMenuBarItems, [memory, cpu, network])
        SettingsWindowProbe.press(window, "\u{7F}", 51)
        XCTAssertEqual(store.activeMenuBarItems, [memory, network])
    }

    func testVoiceOverMovesAndTakesOut() throws {
        let (window, _) = window(.menuBar)
        defer { SettingsWindowProbe.close(window) }
        func piece() throws -> SettingsWindowProbe.Element {
            let all = try SettingsWindowProbe.elements(in: window, atLeast: 25)
            return try XCTUnwrap(all.first { $0.name == "CPU, Cluster bars" }, "\(all)")
        }
        func act(_ name: String) throws {
            let actions = try piece().object.value(forKey: "accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? []
            let action = try XCTUnwrap(actions.first { $0.name == name }, "\(actions.map(\.name))")
            if let handler = action.handler { _ = handler() } else { _ = (action.target as? NSObject)?.perform(action.selector, with: action) }
            SettingsWindowProbe.pause(0.2)
        }
        try act("Move right")
        XCTAssertEqual(store.activeMenuBarItems, [memory, cpu, network])
        try act("Move left")
        XCTAssertEqual(store.activeMenuBarItems, [cpu, memory, network])
        _ = try element(window, "Take out CPU, Cluster bars", .button).press()
        XCTAssertEqual(store.menuBarItems, [memory, network])
    }

    func testWithoutTheLastPieceTheIStatsIconIsLeft() throws {
        store.menuBarItems = [cpu]
        let (window, _) = window(.menuBar)
        defer { SettingsWindowProbe.close(window) }
        _ = try element(window, "Take out CPU", .button).press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.menuBarItems, [])
        XCTAssertEqual(try element(window, "How your menu bar looks").value, "One iStats icon")
        let controller = MenuBarController(preferences: store, coordinator: coordinator)
        defer { controller.statusItems.values.forEach(NSStatusBar.system.removeStatusItem) }
        XCTAssertEqual(Array(controller.statusItems.keys), [MenuBarController.fallbackStatusItemId])
    }

    // MARK: - The menu bar itself

    /// The same picture, and the room macOS gives a real item.
    func testThePreviewIsAsWideAsTheRealItems() throws {
        let thermometer = MenuBarItemConfig(category: .thermal, style: .glyph)
        store.menuBarItems = [cpu, memory, thermometer, network]
        let controller = MenuBarController(preferences: store, coordinator: coordinator)
        defer { controller.statusItems.values.forEach(NSStatusBar.system.removeStatusItem) }
        SettingsWindowProbe.pause(0.4)
        for piece in store.activeMenuBarItems {
            let button = try XCTUnwrap(controller.statusItems[piece.id]?.button), image = try XCTUnwrap(button.image)
            let feed = WidgetFeed(
                config: piece, look: .menuBar(isDark: false), pixels: 2, example: nil, store: store, coordinator: coordinator, sight: PreviewSight())
            XCTAssertEqual(feed.image.size, image.size, piece.id)
            let width = try XCTUnwrap(button.window).frame.width
            XCTAssertEqual(LiveWidget.barWidth(feed.image.size.width), width, accuracy: 1, piece.id)
        }
    }

    func testAPresetMakesTheItemsAnewInItsOrder() throws {
        let controller = MenuBarController(preferences: store, coordinator: coordinator)
        defer { controller.statusItems.values.forEach(NSStatusBar.system.removeStatusItem) }
        let old = try XCTUnwrap(controller.statusItems[cpu.id])
        layout.add(MenuBarItemConfig(category: .gpu, style: .bar))
        controller.syncStatusItems()
        XCTAssertTrue(controller.statusItems[cpu.id] === old, "Adding one leaves the others alone")
        let all = MenuBarPreset.everything.configs()
        layout.arrange(all)
        controller.syncStatusItems()
        XCTAssertFalse(controller.statusItems[cpu.id] === old)
        XCTAssertEqual(controller.lastStatusItemCreationOrder, all.map(\.id).reversed())
        let kept = try XCTUnwrap(controller.statusItems[cpu.id]), generation = store.menuBarLayoutGeneration
        controller.syncStatusItems()
        XCTAssertTrue(controller.statusItems[cpu.id] === kept, "Once")
        XCTAssertEqual(store.menuBarLayoutGeneration, generation)
    }

    // MARK: - Presets

    func testPresetsAskOnlyWhenTheyWouldReplaceAChangedLayout() {
        XCTAssertTrue(layout.needsToAsk(hasBattery: true, hasFans: true))
        for preset in MenuBarPreset.allCases {
            layout.arrange(preset.configs(hasBattery: true, hasFans: false))
            XCTAssertEqual(layout.preset(hasBattery: true, hasFans: false), preset)
            XCTAssertFalse(layout.needsToAsk(hasBattery: true, hasFans: false))
        }
        layout.move(store.menuBarItems[0].id, by: 1)
        XCTAssertEqual(layout.preset(hasBattery: true, hasFans: false), .everything, "Another order is no other set")
        store.menuBarItems[0].showLabel.toggle()
        XCTAssertNil(layout.preset(hasBattery: true, hasFans: false))
        store.menuBarItems = []
        XCTAssertFalse(layout.needsToAsk(hasBattery: true, hasFans: true), "There is nothing to lose")
    }

    func testAPresetCanBeUndoneUntilTheNextChange() throws {
        store.menuBarItems = MenuBarPreset.minimal.configs()
        let (window, _) = window(.menuBar)
        defer { SettingsWindowProbe.close(window) }
        _ = try element(window, "Start from Everyday").press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.menuBarItems, MenuBarPreset.balanced.configs())
        _ = try element(window, "Undo").press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.menuBarItems, MenuBarPreset.minimal.configs())

        _ = try element(window, "Start from Everything").press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertNoThrow(try element(window, "Undo"))
        layout.remove([store.menuBarItems[0]])
        SettingsWindowProbe.pause(0.2)
        XCTAssertFalse(try SettingsWindowProbe.elements(in: window, atLeast: 25).contains { $0.name == "Undo" })
    }

    func testAChangedLayoutStaysUntilTheQuestionIsAnswered() throws {
        let (window, _) = window(.menuBar)
        defer { SettingsWindowProbe.close(window) }
        _ = try element(window, "Start from Minimal").press()
        SettingsWindowProbe.pause(0.4)
        XCTAssertEqual(store.menuBarItems, [cpu, memory, network])
        let question = try XCTUnwrap(window.attachedSheet, "It asks")
        window.endSheet(question, returnCode: .cancel)
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.menuBarItems, [cpu, memory, network])
    }

    // MARK: - Watching

    func testTurningACategoryOffKeepsItsWidgets() throws {
        let (window, _) = window(.category(.memory))
        defer { SettingsWindowProbe.close(window) }
        _ = try element(window, "Watch Memory", .checkBox).press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertFalse(store.isCategoryEnabled(.memory))
        XCTAssertEqual(store.menuBarItems, [cpu, memory, network])
        XCTAssertEqual(layout.shown, [cpu, network])
        XCTAssertEqual(layout.waiting, [memory])
        _ = try element(window, "Watch Memory", .checkBox).press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.activeMenuBarItems, [cpu, memory, network])
    }

    /// Only the picture that changed is drawn again.
    func testReadingsRedrawOnlyThePreviewsThatChanged() {
        let sight = PreviewSight()
        func feed(_ piece: MenuBarItemConfig) -> WidgetFeed {
            WidgetFeed(config: piece, look: .ink, pixels: 2, example: nil, store: store, coordinator: coordinator, sight: sight)
        }
        let text = feed(MenuBarItemConfig(category: .cpu, style: .text)), other = feed(memory)
        func deliver(_ load: Double) {
            coordinator.handleReadings([reading(cpu: load)])
            PictureCostTests.pause(0.1)
        }
        deliver(20)
        deliver(20.1)
        deliver(40)
        XCTAssertEqual(text.drawCount, 2, "20.1% looks like 20%")
        XCTAssertEqual(other.drawCount, 0)
        sight.isSeen.send(false)
        deliver(60)
        deliver(80)
        XCTAssertEqual(text.drawCount, 2, "Nobody can see it")
        sight.isSeen.send(true)
        XCTAssertEqual(text.drawCount, 3)
    }

    // MARK: - The category page

    func testCardsAddAndTakeOut() throws {
        let (window, _) = window(.category(.cpu))
        defer { SettingsWindowProbe.close(window) }
        XCTAssertEqual(try element(window, "Cluster bars").value, "In your menu bar")
        _ = try element(window, "Usage history").press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.items(for: .cpu).map(\.style), [.sparkline, .bar])
        XCTAssertTrue(store.items(for: .cpu)[0].showLabel, "Graphs start with their name")
        _ = try element(window, "Show the name beside “Usage history”", .checkBox).press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertFalse(store.items(for: .cpu)[0].showLabel)
        _ = try element(window, "Cluster bars").press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.items(for: .cpu).map(\.style), [.sparkline])
    }

    func testKeepingOneLeavesTheOtherCategoriesAlone() {
        let ring = MenuBarItemConfig(category: .cpu, style: .gauge), text = MenuBarItemConfig(category: .cpu, style: .text)
        store.menuBarItems = [memory, ring, network, cpu]
        layout.keepOnly(ring)
        XCTAssertEqual(store.menuBarItems, [memory, ring, network])
        layout.keepOnly(text)
        XCTAssertEqual(store.menuBarItems, [memory, text, network], "Another one takes the place of the first")
    }

    func testASensorBelongsToItsWidget() throws {
        let text = MenuBarItemConfig(category: .thermal, style: .text)
        store.menuBarItems = [cpu, text, network]
        let generation = store.menuBarLayoutGeneration
        layout.change(text) { $0.source = .gpu }
        XCTAssertEqual(store.menuBarItems.map(\.id), [cpu.id, "thermal.text.gpu", network.id])
        XCTAssertEqual(store.menuBarLayoutGeneration, generation + 1, "So that it keeps its place")

        let (window, _) = window(.category(.thermal))
        defer { SettingsWindowProbe.close(window) }
        XCTAssertNoThrow(try element(window, "Sensor, GPU"))
        _ = try element(window, "Show another sensor as well", .button).press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.items(for: .thermal).map(\.source), [.peak, .gpu])
        XCTAssertEqual(try element(window, "Temperature. ").value, "2 in your menu bar")
        _ = try element(window, "Take out Temperature, GPU", .button).press()
        SettingsWindowProbe.pause(0.2)
        XCTAssertEqual(store.items(for: .thermal).map(\.source), [.peak])
    }

    func testEveryOptionOfTheOlderPagesIsThere() throws {
        store.networkInterfaceSelection = "en9"
        store.setHistoryRange(.oneHour, for: .network)
        coordinator.handleReadings([
            .power(Sample(value: PowerSample(hasBattery: true, charge: 78))),
            .network(Sample(value: NetworkSample(interfaces: [
                InterfaceThroughput(interfaceName: "en0", bytesInPerSec: 1, bytesOutPerSec: 1, totalBytesIn: 1, totalBytesOut: 1, type: .wifi)
            ]))),
        ])
        let expected: [(MetricCategory, [String])] = [
            (.network, ["Watch Network", "Up and down", "Two-way history", "Activity arrows", "Put both speeds on, two lines",
                        "Open history on the last, hour", "Network connection to watch, en9 (not connected)"]),
            (.thermal, ["Sensor, hottest sensor", "Tell me if the hottest sensor stays above", "High Temperature sensor"]),
            (.disk, ["Put both speeds on", "Tell me if the startup disk is more than", "Low Disk Space disk"]),
            (.power, ["Watch Battery", "Tell me if the battery drops to", "Tell me when the battery is full"]), (.fan, ["Watch Fans", "Fan symbol"]),
            (.memory, ["Memory cells"]), (.gpu, ["Load bar"]),
        ]
        for (category, names) in expected {
            let (window, _) = window(.category(category), height: 1_800)
            defer { SettingsWindowProbe.close(window) }
            let all = try SettingsWindowProbe.elements(in: window, atLeast: 25)
            for name in names { XCTAssertTrue(all.contains { $0.name.hasPrefix(name) }, "\(name) in \(all.map(\.name))") }
        }
    }

    func testAMacWithoutFansOrABattery() throws {
        let fan = MenuBarItemConfig(category: .fan, style: .glyph)
        store.menuBarItems = [cpu, fan]
        coordinator.handleReadings([
            .power(Sample(value: PowerSample(hasBattery: false, charge: nil))), .fan(Sample(value: FanSample(fans: []))),
        ])
        let (window, navigation) = window(.menuBar)
        defer { SettingsWindowProbe.close(window) }
        let all = try SettingsWindowProbe.elements(in: window, atLeast: 25).map(\.name)
        XCTAssertFalse(all.contains("Fans"), "Nothing to add for fans")
        XCTAssertTrue(all.contains("Power"))
        XCTAssertFalse(all.contains("Battery"))
        _ = try element(window, "Take out Fans, Fan symbol", .button).press()
        XCTAssertEqual(store.menuBarItems, [cpu])
        // An old link may still lead to the page for fans.
        navigation.select(.category(.fan))
        SettingsWindowProbe.pause(0.3)
        let page = try SettingsWindowProbe.elements(in: window, atLeast: 15)
        XCTAssertTrue(page.contains { ($0.name + $0.value).contains("This Mac has no fans") }, "\(page)")
        XCTAssertFalse(page.contains { $0.name == "Watch Fans" })
    }

    // MARK: - Words

    func testTheHintClaimsNothingAboutHiddenItems() {
        XCTAssertEqual(MenuBarPage.hint(width: nil, hasNotch: true), "Drag a piece to move it. Press × to take it out.")
        XCTAssertEqual(MenuBarPage.hint(width: 213.6, hasNotch: false), "Drag a piece to move it. Press × to take it out. Together they are 214 points wide.")
        XCTAssertTrue(MenuBarPage.hint(width: 214, hasNotch: true).hasSuffix("iStats cannot see which."))
    }

    func testTheNoteNamesWidgetsThatCanShowTheirName() {
        XCTAssertEqual(CategoryPage.nameNote(.cpu, hasBattery: true), "Only for “Load ring”, “Core columns” and “Usage history”.")
        XCTAssertEqual(CategoryPage.nameNote(.thermal, hasBattery: true), "Only for “Peak history”.")
    }

    /// White on the pieces, the tiles and the cards that are in the menu bar, wherever they lie on the page.
    func testWhiteWordsHaveEnoughContrast() {
        let white = PaletteContrast.white
        for category in MetricCategory.allCases {
            XCTAssertGreaterThanOrEqual(white.contrastRatio(with: CutawayPalette.widgetFill(category, dark: false)), 4.5, "\(category)")
            for (strength, tint) in [(0.6, 0.09), (0.6, 0), (0.5, 0)] {
                let fill = CutawayPalette.widgetFill(category, dark: true, strength: strength)
                let ratios = stride(from: 0.31, through: 1, by: 0.03).flatMap { x in
                    stride(from: 0.0, through: 1, by: 0.05).map { y -> Double in
                        let light = CutawayPalette.lightColor(for: .overview, dark: true, wide: true, x: x, y: y)
                        return white.contrastRatio(with: fill.composited(over: white.withAlpha(tint).composited(over: light)))
                    }
                }
                XCTAssertGreaterThanOrEqual(ratios.min() ?? 0, 4.5, "\(category) \(strength) \(tint)")
            }
        }
    }
}

/// The tests run in the background, where the first click only brings a window to the front.
struct WithoutActivation: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content.allowsWindowActivationEvents(true) } else { content }
    }
}

private extension MetricsCoordinator {
    @MainActor var isShownBesideANotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }
}
