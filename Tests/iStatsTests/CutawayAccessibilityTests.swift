#if DEBUG
import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// VoiceOver, the keyboard, what the Accessibility settings of macOS ask for, and the longest texts (task 10.21). The settings
/// are set in the environment of the views, never on this Mac.
@MainActor
final class CutawayAccessibilityTests: XCTestCase {
    static let cpu = PanelDestination.category(.cpu), thermal = PanelDestination.category(.thermal)
    static let panels: [PanelDestination] = [.overview] + MetricCategory.allCases.map { .category($0) }
    static let size = CGSize(width: 420, height: Cutaway.Size.panelHeight)

    private static func tabs(_ destination: PanelDestination, _ mac: CutawayMac) -> [PopoverTab] {
        let tabs = destination == .overview ? [] : CutawayTabs.tabs(for: destination, hasBattery: mac.hasBattery, hasFans: !mac.fans.isEmpty)
        return tabs.isEmpty ? [.overview] : tabs
    }

    // MARK: - VoiceOver

    /// What VoiceOver stops at, with its place from the upper left corner. Also what has no name, unlike `SettingsWindowProbe`.
    private struct Stop: CustomStringConvertible {
        let name: String, role: NSAccessibility.Role, frame: CGRect
        var isControl: Bool {
            [.button, .menuButton, .popUpButton, .checkBox, .radioButton, .slider, .textField, .link, .incrementor, .comboBox].contains(role)
        }
        var description: String { "\(role.rawValue) “\(name)” \(frame.integral)" }
    }

    private static func stops(in window: NSWindow, atLeast count: Int = 12) throws -> [Stop] {
        _ = try SettingsWindowProbe.elements(in: window, atLeast: count)
        func ask(_ element: NSObject, _ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
        }
        func read(_ item: Any) -> [Stop] {
            guard let object = item as? NSObject else { return [] }
            let children = (ask(object, "accessibilityChildren") as? [Any] ?? []).flatMap(read)
            if !children.isEmpty { return children }
            let title = (ask(object, "accessibilityTitle") as? NSAttributedString)?.string ?? ask(object, "accessibilityTitle") as? String
            let texts = [ask(object, "accessibilityLabel") as? String, title, ask(object, "accessibilityValue").map { "\($0)" }]
            let frame = (object as? any NSAccessibilityProtocol)?.accessibilityFrame()
                ?? (object as? any NSAccessibilityElementProtocol)?.accessibilityFrame() ?? .zero
            let role = NSAccessibility.Role(rawValue: ask(object, "accessibilityRole") as? String ?? "")
            // A value alone does not say what a control is for.
            let name = texts.prefix(role == .staticText || role == .unknown ? 3 : 2).compactMap { $0 }.first { !$0.isEmpty } ?? ""
            let stop = Stop(name: name, role: role, frame: CGRect(
                x: frame.minX - window.frame.minX, y: window.frame.maxY - frame.maxY, width: frame.width, height: frame.height))
            return name.isEmpty && !stop.isControl ? [] : [stop]
        }
        return try read(XCTUnwrap(window.contentView))
    }

    private func checkVoiceOver(_ panels: [PanelDestination]) throws {
        for mac in [CutawayMac.pro, .air, .mini, .iMac, .intel] {
            for destination in panels {
                let driver = mac.driver(for: destination)
                for tab in Self.tabs(destination, mac) {
                    let name = "\(destination.storageKey)-\(tab)-\(mac.id)"
                    let window = SettingsWindowProbe.window(CutawayShellTests.panel(destination, driver, tab: tab), size: Self.size)
                    defer { SettingsWindowProbe.close(window) }
                    let stops = try Self.stops(in: window)
                    for stop in stops where stop.isControl && stop.name.isEmpty { XCTFail("\(name): a control without a name, \(stop)") }

                    // The name of the panel and its buttons, the picture, the tabs, the cards, the other panels.
                    XCTAssertEqual(stops.first?.role, .init(rawValue: "AXHeading"), name)
                    let header = stops.prefix(5).map(\.name)
                    XCTAssertEqual(Array(header.dropFirst()), ["Pause", "Settings", "Pin", "More"], name)
                    XCTAssertTrue(stops.last?.frame.minY ?? 0 > Self.size.height - 80, "\(name) ends with \(stops.last.map(String.init(describing:)) ?? "-")")
                    if destination != .overview {
                        // One summary with the number of the panel, before any part.
                        let summary = try XCTUnwrap(stops.dropFirst(5).first)
                        XCTAssertFalse(summary.isControl, "\(name) begins with \(summary)")
                        XCTAssertGreaterThan(summary.name.count, 12, "\(name) begins with \(summary)")
                    }
                    let body = Array(stops.dropFirst(5))
                    for (a, b) in zip(body, body.dropFirst()) where b.frame.maxY <= a.frame.minY - 1 && b.frame.minX < a.frame.maxX - 1 {
                        // The number of a picture may stand below its drawing. It is the summary and comes first.
                        if a.name == body.first?.name, destination != .overview { continue }
                        // A row further down the scrolling cards, and after the last one the other panels.
                        if a.frame.minY > Self.size.height - 80 { continue }
                        XCTFail("\(name): after \(a) VoiceOver goes back up to \(b)")
                    }
                }
            }
        }
    }

    func testVoiceOverInOverviewAndTheProcessor() throws { try checkVoiceOver([.overview, .category(.cpu), .category(.memory)]) }
    func testVoiceOverInGPUAndHeat() throws { try checkVoiceOver([.category(.gpu), .category(.thermal), .category(.fan)]) }
    func testVoiceOverInNetworkDiskAndPower() throws { try checkVoiceOver([.category(.network), .category(.disk), .category(.power)]) }

    func testVoiceOverInSettings() throws {
        let driver = CutawayMac.pro.driver(for: .overview), standIn = CutawayAlertsPageTests.StandIn()
        for section in [.general, .menuBar, .notifications, .about] + MetricCategory.allCases.map({ SettingsSection.category($0) }) {
            // High enough to show the whole page: what lies outside of a scrolling page is left out.
            let window = SettingsWindowProbe.window(CutawayMatrixTests.settings(section, driver, standIn), size: CGSize(width: 1_000, height: 2_200))
            defer { SettingsWindowProbe.close(window) }
            let stops = try Self.stops(in: window, atLeast: 20)
            for stop in stops where stop.isControl && stop.name.isEmpty { XCTFail("\(section.storageKey): a control without a name, \(stop)") }
            XCTAssertTrue(stops.contains { $0.role.rawValue == "AXHeading" && $0.frame.minX > 300 }, "\(section.storageKey) has no title")
        }
    }

    /// The sentence of Overview is a button only where it leads somewhere.
    func testTheSentenceOfOverviewIsAButtonOnlyWithALink() throws {
        for isNearlyFull in [false, true] {
            let window = SettingsWindowProbe.window(CutawayShellTests.panel(.overview, OverviewPanelTests.board(isNearlyFull: isNearlyFull)), size: Self.size)
            defer { SettingsWindowProbe.close(window) }
            let sentence = try XCTUnwrap(Self.stops(in: window).first { $0.name.hasSuffix(".") })
            XCTAssertEqual(sentence.isControl, isNearlyFull, "\(sentence)")
        }
    }

    // MARK: - Keyboard

    /// Every AppKit view that takes keys has a ring around what they act on, inside the panel.
    func testWhatTakesKeysHasARing() throws {
        var seen = Set<String>()
        for (destination, tab) in [(Self.cpu, PopoverTab.overview), (Self.cpu, .history), (.category(.memory), .overview), (Self.thermal, .overview)] {
            let window = SettingsWindowProbe.window(CutawayShellTests.panel(destination, CutawayMac.pro.driver(for: destination), tab: tab), size: Self.size)
            defer { SettingsWindowProbe.close(window) }
            SettingsWindowProbe.pause(0.6)
            let content = try XCTUnwrap(window.contentView)
            for view in DrawingGallery.views(NSView.self, in: content) where view is ChipKeys.KeyView || view is MemoryKeys.KeyView || view is PartKeys.KeyView || view is ChartPointerView {
                seen.insert(String(describing: type(of: view)) + (view is ChartPointerView ? "" : destination.storageKey))
                XCTAssertTrue(view.acceptsFirstResponder)
                XCTAssertTrue(window.makeFirstResponder(view))
                XCTAssertNotEqual(view.focusRingType, .none)
                let ring = view.convert(view.focusRingMaskBounds, to: content)
                XCTAssertGreaterThan(ring.width * ring.height, 300, "\(view)")
                XCTAssertTrue(content.bounds.intersects(ring), "\(view)")
            }
        }
        XCTAssertEqual(seen.count, 4, "\(seen)")
    }

    /// Whatever answers a click without being a button has a way for the keyboard as well. Reads the source, so that a new one is
    /// noticed. Tab itself depends on “Keyboard navigation” in System Settings, which a test must not turn on.
    func testNothingAnswersOnlyThePointer() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("iStats/UI/Cutaway")
        let known: Set = [
            // Next to `focusable` and arrow keys; and the space around a text field.
            "AlertSentence.swift", "MenuBarPieces.swift", "CutawaySettings.swift", "PanelSearchField.swift",
        ]
        let files = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 40)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for word in ["onTapGesture", "DragGesture(", "onLongPressGesture", "TapGesture("] where source.contains(word) {
                XCTAssertTrue(known.contains(file.lastPathComponent), "\(file.lastPathComponent) uses \(word)")
            }
            // Movement asks for the setting of macOS.
            for line in source.split(separator: "\n") where line.contains("withAnimation(") || line.contains(" .animation(") {
                XCTAssertTrue(line.contains("reduceMotion") || line.contains("withAnimation(slide)"), "\(file.lastPathComponent): \(line)")
            }
        }
    }

    // MARK: - Reduce Motion

    private func picture(_ window: NSWindow) throws -> Data {
        let content = try XCTUnwrap(window.contentView), bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }

    /// The picture folds away when another tab is chosen, at once with Reduce Motion.
    func testATabChangesAtOnceWithReduceMotion() throws {
        for reduces in [true, false] {
            let driver = CutawayMac.pro.driver(for: Self.cpu)
            let window = SettingsWindowProbe.window(
                CutawayShellTests.panel(Self.cpu, driver).environment(\._accessibilityReduceMotion, reduces), size: Self.size)
            defer { SettingsWindowProbe.close(window) }
            // Once, so that everything of both tabs is drawn.
            for tab in ["Details", "Now"] {
                XCTAssertTrue(try XCTUnwrap(SettingsWindowProbe.elements(in: window, atLeast: 12).first { $0.name == tab }).press())
                SettingsWindowProbe.pause(0.6)
            }
            let tab = try XCTUnwrap(SettingsWindowProbe.elements(in: window, atLeast: 12).first { $0.name == "Details" })
            XCTAssertTrue(tab.press())
            SettingsWindowProbe.pause(0.06)
            let early = try picture(window)
            SettingsWindowProbe.pause(0.6)
            let late = try picture(window)
            let different = zip(early, late).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
            if reduces { XCTAssertLessThan(different, late.count / 500) } else { try XCTSkipIf(ProcessInfo.processInfo.isLowPowerModeEnabled); XCTAssertGreaterThan(different, late.count / 100) }
        }
    }

    /// Overview's part does not grow into its panel with Reduce Motion, nor in Low Power Mode.
    func testOverviewChangesAtOnceWithReduceMotion() throws {
        let reduces = MetricPanel.reducesMotion, saves = MetricPanel.savesPower
        let driver = OverviewPanelTests.board(), controller = PanelController.shared
        controller.metrics = .cutaway
        controller.configure(preferences: driver.preferences)
        controller.destinationViewProvider = { AnyView(CutawayShellTests.panel($0, driver)) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            MetricPanel.reducesMotion = reduces
            MetricPanel.savesPower = saves
            controller.animateInTests = false
            controller.close(immediately: true)
            controller.destinationViewProvider = nil
            controller.metrics = .current
            NSStatusBar.system.removeStatusItem(item)
        }
        controller.show(destination: .overview, relativeTo: try XCTUnwrap(item.button)) { CutawayShellTests.panel(.overview, driver) }
        PictureCostTests.pause(0.6)
        controller.animateInTests = true
        let panel = try XCTUnwrap(controller.transientPanel)
        for (isReduced, isLow, moves) in [(false, false, true), (true, false, false), (false, true, false)] {
            MetricPanel.reducesMotion = { isReduced }
            MetricPanel.savesPower = { isLow }
            let content = panel.move.contentForTesting
            for (to, from) in [(Self.cpu, PanelDestination.overview), (.overview, Self.cpu)] {
                let part = try XCTUnwrap(OverviewPanelPicture.part(.cpu, panelHeight: panel.frame.height, coordinator: driver.coordinator))
                controller.swap(to: to, from: from, growingFrom: to == .overview ? nil : part)
                XCTAssertEqual(controller.currentDestination, to)
                XCTAssertEqual(panel.move.still != nil, moves, "reduced \(isReduced), low power \(isLow), to \(to)")
                if !moves {
                    XCTAssertEqual(panel.move.contentForTesting.layer?.animationKeys() ?? [], [])
                    XCTAssertNil(panel.move.contentForTesting.layer?.mask)
                }
                PictureCostTests.pause(PanelMove.seconds + 0.25)
                // A slow computer ends the movement later, but it must end.
                for _ in 0..<50 where panel.move.still != nil { PictureCostTests.pause(0.1) }
                XCTAssertNil(panel.move.still)
            }
            XCTAssertTrue(content === panel.move.contentForTesting || panel.move.still == nil)
        }
    }

    // MARK: - Increase Contrast, Reduce Transparency, Differentiate Without Color

    private static func color(of view: some View, over ground: Color, at point: CGPoint, size: CGSize, isDark: Bool = false) throws -> [Double] {
        let window = DrawingGallery.window(ZStack { ground; view }, size: size, isDark: isDark, scale: 2)
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.3)
        let bitmap = NSBitmapImageRep(cgImage: try DrawingGallery.image(of: window, scale: 2))
        let color = try XCTUnwrap(bitmap.colorAt(x: Int(point.x * 2), y: Int(point.y * 2)))
        return [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
    }

    private static func distance(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.max() ?? 0 }

    func testLinesAndTextAreSolidWithIncreaseContrast() throws {
        let size = CGSize(width: 60, height: 40), middle = CGPoint(x: 30, y: 20)
        for isDark in [false, true] {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                func isSolid(_ view: some View) throws -> Bool {
                    let view = view.environment(\._colorSchemeContrast, contrast)
                    return try Self.distance(
                        Self.color(of: view, over: .white, at: middle, size: size, isDark: isDark),
                        Self.color(of: view, over: .black, at: middle, size: size, isDark: isDark)) < 0.02
                }
                // The line fills the whole test area, so that its place does not matter.
                XCTAssertEqual(try isSolid(Hairline(colors: Cutaway.colors(for: Self.cpu)).scaleEffect(y: 60)), contrast == .increased)
                XCTAssertEqual(try isSolid(Color.blue.steppedBack(true)), contrast == .increased)
                XCTAssertTrue(try isSolid(Color.blue.steppedBack(false)))
            }
        }
    }

    func testCardsAreSolidWithReduceTransparency() throws {
        let size = CGSize(width: 120, height: 80), middle = CGPoint(x: 60, y: 40)
        for destination in Self.panels {
            for isDark in [false, true] {
                for reduces in [false, true] {
                    let card = CardGround(destination: destination, radius: Cutaway.Radius.card).environment(\._accessibilityReduceTransparency, reduces)
                    let distance = try Self.distance(
                        Self.color(of: card, over: .white, at: middle, size: size, isDark: isDark),
                        Self.color(of: card, over: .black, at: middle, size: size, isDark: isDark))
                    if reduces { XCTAssertLessThan(distance, 0.02, "\(destination), dark \(isDark)") } else { XCTAssertGreaterThan(distance, 0.1, "\(destination), dark \(isDark)") }
                }
            }
        }
    }

    /// Each setting changes the panel it is meant for, and the panel is the same as ever without them.
    func testTheSettingsReachThePictures() throws {
        func bitmap(_ view: some View, _ name: String) throws -> NSBitmapImageRep {
            let window = DrawingGallery.window(view, size: Self.size, isDark: name.hasSuffix("Dark"), scale: 2)
            defer { window.contentView = nil; window.close() }
            try CutawayMatrixTests.settle(window)
            PictureCostTests.pause(0.3)
            let bitmap = NSBitmapImageRep(cgImage: try DrawingGallery.image(of: window, scale: 2))
            try CutawayMatrixTests.write(bitmap, name)
            return bitmap
        }
        func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) throws -> Int {
            let x = try XCTUnwrap(a.bitmapData), y = try XCTUnwrap(b.bitmapData)
            return (0..<a.bytesPerRow * a.pixelsHigh).reduce(0) { $0 + (abs(Int(x[$1]) - Int(y[$1])) > 6 ? 1 : 0) }
        }
        let wanted = CutawayMatrixTests.writesPictures ? Self.panels : [.overview, .category(.memory)]
        for destination in wanted {
            let driver = CutawayMac.pro.driver(for: destination)
            for mode in ["", "-Dark"] {
                let panel = CutawayShellTests.panel(destination, driver), name = "needs-\(destination.storageKey)"
                let plain = try bitmap(panel, "\(name)-plain\(mode)")
                XCTAssertGreaterThan(try difference(plain, bitmap(panel.environment(\._colorSchemeContrast, .increased), "\(name)-contrast\(mode)")), 1_000)
                XCTAssertGreaterThan(try difference(plain, bitmap(panel.environment(\._accessibilityReduceTransparency, true), "\(name)-solid\(mode)")), 1_000)
            }
        }
        // Two lines in one chart are not told apart by their colour alone.
        for destination in [Self.thermal, .category(.network), .category(.disk), .category(.power)] {
            let panel = CutawayShellTests.panel(destination, CutawayMac.pro.driver(for: destination), tab: .history), name = "needs-\(destination.storageKey)-history"
            let plain = try bitmap(panel, "\(name)-plain")
            XCTAssertGreaterThan(try difference(plain, bitmap(panel.environment(\._accessibilityDifferentiateWithoutColor, true), "\(name)-signs")), 200, "\(destination)")
        }
    }

    // MARK: - The longest texts

    /// Names may be shortened, numbers never.
    @available(macOS 15, *)
    private func checkLong(_ view: some View, size: CGSize, _ name: String) throws {
        let audit = TextAudit(view, size: size, isDark: false)
        defer { audit.close() }
        try CutawayMatrixTests.settle(audit.window)
        PictureCostTests.pause(0.1)
        try CutawayMatrixTests.write(audit.bitmap(), name)
        for problem in try CutawayMatrixTests.problems(audit) {
            let width = problem.split(whereSeparator: { $0 == " " || $0 == "×" }).dropFirst(2).first.flatMap { Double($0) } ?? 0
            if problem.contains("shortened"), !problem.contains(where: { $0 == "“" }), width >= 30 { continue }
            XCTFail("\(name): \(problem)")
        }
    }

    private static let longName = "An Application With a Remarkably Long Name for Professional Video Editing"

    func testTheLongestTexts() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("Needs macOS 15 to look at the texts") }
        // Three digits of Fahrenheit.
        let hot = CutawayMac.pro.sensors.map { ($0.0, $0.1 + 46) }
        for destination in [Self.thermal, .category(.fan)] {
            let driver = CutawayHeatPanelTests.board(sensors: hot, fans: CutawayMac.pro.fans, hours: 1.2, machine: CutawayMac.pro.machine, hasBattery: true, unit: .fahrenheit)
            driver.preferences.temperatureUnit = .fahrenheit
            for tab in Self.tabs(destination, .pro) {
                for height in [Self.size.height, 560] {
                    try checkLong(CutawayShellTests.panel(destination, driver, tab: tab), size: CGSize(width: 420, height: height), "long-\(destination.storageKey)-\(tab)-\(Int(height))")
                }
            }
        }
        // Long names of apps and drives.
        let volumes: [VolumeCapacity] = [.sample("Macintosh HD With an Unusually Long Name", total: 7_994, free: 1_334, purgeable: 148, isStartup: true)]
            + (1...4).map { .sample("Backup Drive for the Whole Family Number \($0)", total: 22_000, free: 180) }
        for destination in [Self.cpu, .category(.memory), .category(.gpu), .category(.disk), .category(.network), .category(.power), .overview] {
            let driver = destination == .category(.disk) ? NetworkDiskPanelTests.board(disk: NetworkDiskPanelTests.disk(volumes)) : CutawayMac.pro.driver(for: destination)
            let now = Date()
            let apps = CutawayAppTests.boardApps(at: now).enumerated().map { index, app in
                AppUsage(
                    id: app.id, name: "\(Self.longName) \(index)", bundleID: app.bundleID, appPath: app.appPath, mainPID: app.mainPID, startDate: app.startDate,
                    owner: app.owner, parts: app.parts.map {
                        .init(pid: $0.pid, name: Self.longName, startDate: $0.startDate, cpuPercent: $0.cpuPercent * 4, memoryBytes: $0.memoryBytes,
                              diskReadBytesPerSec: $0.diskReadBytesPerSec, diskWriteBytesPerSec: $0.diskWriteBytesPerSec, energyWatts: $0.energyWatts, gpuPercent: $0.gpuPercent)
                    })
            }
            driver.coordinator.recordAppsForTesting([(now, apps)], seconds: 2)
            driver.coordinator.updateProcessesForTesting(ProcessSample(apps: apps))
            for tab in Self.tabs(destination, .pro) {
                try checkLong(CutawayShellTests.panel(destination, driver, tab: tab), size: Self.size, "long-\(destination.storageKey)-\(tab)")
            }
        }
    }

    func testTwentyFourItemsInTheMenuBar() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("Needs macOS 15 to look at the texts") }
        let driver = CutawayMac.pro.driver(for: .overview), styles: [MetricDisplayStyle] = [.text, .bar, .gauge]
        driver.preferences.menuBarItems = MetricCategory.allCases.flatMap { category in styles.map { MenuBarItemConfig(category: category, style: $0) } }
        XCTAssertEqual(driver.preferences.activeMenuBarItems.count, 24)
        for section in [SettingsSection.menuBar, .category(.cpu)] {
            for size in [Cutaway.SettingsSize.window, Cutaway.SettingsSize.smallestWindow] {
                try checkLong(CutawayMatrixTests.settings(section, driver, .init()), size: size, "long-24-\(section.storageKey)-\(Int(size.height))")
            }
        }
        // All of them can be reached, for VoiceOver as well.
        let window = SettingsWindowProbe.window(CutawayMatrixTests.settings(.menuBar, driver, .init()), size: CGSize(width: 1_000, height: 1_800))
        defer { SettingsWindowProbe.close(window) }
        let stops = try Self.stops(in: window, atLeast: 40)
        for stop in stops where stop.isControl { XCTAssertFalse(stop.name.isEmpty, "\(stop)") }
    }

    // MARK: - A menu bar item of one part

    func testAMenuBarItemOfOnePartSelectsIt() throws {
        func selected(_ source: MetricSource?, sensors: [(String, Double)]? = nil) throws -> MetricSource? {
            let driver = CutawayHeatPanelTests.board(sensors: sensors ?? CutawayMac.pro.sensors, fans: CutawayMac.pro.fans, hours: 0.1, machine: CutawayMac.pro.machine)
            var config = MenuBarItemConfig(category: .thermal, style: .text)
            if let source { config.source = source }
            let window = SettingsWindowProbe.window(
                PanelFactory.makePanelView(config: config, coordinator: driver.coordinator, preferences: driver.preferences, cutaway: true), size: Self.size)
            defer { SettingsWindowProbe.close(window) }
            SettingsWindowProbe.pause(0.6)
            return try XCTUnwrap(DrawingGallery.views(PartKeys.KeyView.self, in: window.contentView).first).keys?.selected
        }
        XCTAssertEqual(try selected(.gpu), .gpu)
        XCTAssertEqual(try selected(.battery), .battery)
        XCTAssertEqual(try selected(.ssd), .ssd)
        // The hottest one: always the CPU here.
        XCTAssertEqual(try selected(.peak), .cpu)
        XCTAssertEqual(try selected(nil), .cpu)
        // The laptop has no sensor for its memory.
        XCTAssertEqual(try selected(.memory), .cpu)
    }

    // MARK: - A gap in a range

    /// While the Mac slept nothing was recorded: empty space, neither a line at zero nor one across the gap.
    func testNothingRecordedIsEmptySpace() throws {
        let driver = MemoryGPUPanelTests.board(skipping: 1_200...2_400)
        let feed = HistoryFeed(category: .memory, coordinator: driver.coordinator, preferences: driver.preferences)
        feed.show(.oneHour)
        let reading = try XCTUnwrap(feed.reading), points = reading.points(0)
        XCTAssertGreaterThan(points.count, 30)
        XCTAssertFalse(points.contains { $0.value == 0 })
        XCTAssertFalse(points.contains { (1_260...2_340).contains(reading.end - $0.timestamp) })
        XCTAssertEqual(reading.curve(0).runs.count, 2, "Two lines with nothing between them")
        XCTAssertNil(reading.value(0, at: reading.end - 1_800), "No number for the time without readings")
    }
}
#endif
