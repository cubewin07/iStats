import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// The frame around the pictures (task 10.9).
@MainActor
final class CutawayShellTests: XCTestCase {
    static let cpu = PanelDestination.category(.cpu)

    // MARK: - How a picture sits in the frame

    /// The frame draws the light behind the whole panel and a picture draws it again in its own area. Where the two
    /// meet, every pixel has to be the same, or the panel gets an edge.
    func testAPictureMeetsTheLightWithoutAnEdge() throws {
        for isDark in [false, true] {
            for scale in [1, 2] as [CGFloat] {
                let light = try pixels(PanelLightArt(destination: Self.cpu), PanelLightArt.size, scale, isDark)
                for height in [788, 700, 560] as [CGFloat] {
                    let stage = PictureStage(for: Self.cpu, tab: .overview, availableHeight: height)
                    let art = ChipArt(
                        cores: CoreArrangement(coreCount: 12, efficiencyCores: 4, performanceCores: 8)
                            .fitting(paneHeight: ChipArt.pane(in: stage).height), stage: stage)
                    let picture = try pixels(art, stage.size, scale, isDark)
                    let row = 420 * Int(scale) * 4
                    let headline = Int(stage.headline * scale) * row
                    XCTAssertEqual(picture[0..<headline], light[0..<headline], "above the drawing, \(height) at \(scale)x")
                    // The last line may still hold the end of a shadow: at most one step of 255.
                    let last = picture.count - row
                    let difference = zip(picture[last...], light[last..<picture.count]).map { abs(Int($0) - Int($1)) }.max() ?? 0
                    XCTAssertLessThanOrEqual(difference, 1, "below it, \(height) at \(scale)x")
                }
            }
        }
    }

    func testAStageKeepsItsSizeOnEveryTabAndWithAStrip() {
        for destination in BottomBarReading.destinations(enabled: Set(MetricCategory.allCases), hasBattery: true) {
            for height in [788, 700, 560, 440] as [CGFloat] {
                let now = PictureStage(for: destination, tab: .overview, availableHeight: height)
                for tab in PopoverTab.allCases {
                    let other = PictureStage(for: destination, tab: tab, availableHeight: height)
                    XCTAssertEqual(other.size, now.size, "\(destination) \(tab) at \(height)")
                }
            }
        }
        XCTAssertFalse(PictureStage(for: Self.cpu, tab: .detail, availableHeight: 788).showsDrawing)
        XCTAssertTrue(PictureStage(for: .category(.thermal), tab: .detail, availableHeight: 788).showsDrawing)
        XCTAssertEqual(PictureStage(for: Self.cpu, tab: .overview, availableHeight: 788), .full(Self.cpu))
    }

    func testPartsMoveCloserTogetherAndTheHeadlineStays() {
        let stage = PictureStage(destination: Self.cpu, height: 250, headline: 116, scale: 0.5)
        XCTAssertEqual(stage.rect(CGRect(x: 22, y: 48, width: 100, height: 60)), CGRect(x: 22, y: 48, width: 100, height: 60))
        XCTAssertEqual(stage.rect(CGRect(x: 14, y: 124, width: 392, height: 216)), CGRect(x: 14, y: 120, width: 392, height: 108))
    }

    /// On a low screen a labelled core still has room for its name, its number and a curve.
    func testCoresStayReadableOnALowScreen() throws {
        for (small, large) in [(4, 4), (4, 6), (6, 5), (6, 6), (4, 8), (4, 10), (4, 12)] {
            for height in [700, 560] as [CGFloat] {
                let stage = PictureStage(for: Self.cpu, tab: .overview, availableHeight: height)
                let pane = ChipArt.pane(in: stage)
                let layout = CoreArrangement(coreCount: small + large, efficiencyCores: small, performanceCores: large).fitting(paneHeight: pane.height)
                for index in 0..<layout.coreCount {
                    let cell = try XCTUnwrap(layout.cell(ofCore: index))
                    if layout.showsLabels {
                        XCTAssertGreaterThanOrEqual(cell.height, 34, "\(small) + \(large) at \(height)")
                        XCTAssertGreaterThanOrEqual(cell.width, 46, "\(small) + \(large) at \(height)")
                    }
                    XCTAssertLessThanOrEqual(cell.maxY, pane.height - 10)
                }
            }
        }
    }

    /// An idle core once let the light of its cell fill the whole pane.
    func testIdleCoresLeaveThePaneClear() throws {
        for cores in [12, 24] {
            let reading = PictureCostTests.reading(tick: 0, cores: cores, efficiency: 4, fixed: 0)
            let image = try XCTUnwrap(Painter.image(size: CGSize(width: 392, height: 216), scale: 1, isDark: true, isOpaque: false) {
                CoreMinutes.draw(reading, selected: 0, with: $0)
            })
            let color = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: 6, y: 210))
            XCTAssertEqual(color.alphaComponent, 0, accuracy: 0.001, "\(cores) cores")
        }
    }

    // MARK: - Contents

    static let everywhere = BottomBarReading.destinations(enabled: Set(MetricCategory.allCases), hasBattery: true)

    /// Readings for every category, with the 6 + 6 cores of the boards.
    static func coordinator(cores: Int = 12) -> InstrumentGalleryTelemetryDriver {
        let driver = InstrumentGalleryTelemetryDriver()
        let end = Date().addingTimeInterval(0.5)
        driver.coordinator.handleReadings((0...60).map {
            .cpu(Sample(value: PictureCostTests.cpu(tick: $0, cores: cores, efficiency: 6), timestamp: end.addingTimeInterval(Double($0 - 60))))
        })
        return driver
    }

    static func panel(_ destination: PanelDestination, _ driver: InstrumentGalleryTelemetryDriver, tab: PopoverTab = .overview) -> some View {
        PanelFactory.makePanelView(
            destination: destination, initialTab: tab, coordinator: driver.coordinator, preferences: driver.preferences, cutaway: true)
    }

    /// The longest reading each category can have, and nine of them beside each other.
    func testNineItemsFitWithTheLongestReadings() {
        let room = (Cutaway.Size.panelWidth - 2 * 10 - 2 * 6) / 9
        XCTAssertGreaterThanOrEqual(room, Cutaway.Size.barItem)
        for text in ["All", "100%", "None", "105°", "221°", "12,000", "↓ 1023", "↓ 999", "↓ 9.9", "—"] {
            let label = NSHostingView(rootView: Text(text).font(Cutaway.Typography.smallest.font).tracking(-0.33).fixedSize())
            XCTAssertLessThanOrEqual(label.fittingSize.width, room, text)
        }
        let feed = PanelFeed(destination: Self.cpu, coordinator: Self.coordinator().coordinator, preferences: PreferencesStore.shared)
        XCTAssertEqual(feed.bar.items.count, 9)
    }

    func testEveryPanelAndStateRendersInBothModes() throws {
        for isDark in [false, true] {
            for destination in Self.everywhere {
                for tab in destination == Self.cpu ? CutawayTabs.tabs(for: destination) : [.overview] {
                    try check(Self.panel(destination, Self.coordinator(), tab: tab), isDark, "\(destination.storageKey) \(tab)")
                }
            }
            for destination in [Self.cpu, .category(.gpu), .overview] {
                for state in ShellState.allCases {
                    let driver = state.driver(for: destination)
                    try check(Self.panel(destination, driver), isDark, "\(destination.storageKey) \(state)")
                }
            }
        }
    }

    private func check<V: View>(_ view: V, _ isDark: Bool, _ name: String) throws {
        let bitmap = try Self.bitmap(view, size: PanelLightArt.size, isDark: isDark, scale: 1, settle: 0.12, waitsForPictures: true)
        // The bar, the tabs and the light must all be there: many different colours, and none of them clear.
        var colors = Set<UInt32>()
        let data = try XCTUnwrap(bitmap.bitmapData)
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 7) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 5) {
                let pixel = data + y * bitmap.bytesPerRow + x * 4
                colors.insert(UInt32(pixel[0]) << 16 | UInt32(pixel[1]) << 8 | UInt32(pixel[2]))
                XCTAssertEqual(pixel[3], 255, "\(name): a hole at \(x), \(y)")
            }
        }
        XCTAssertGreaterThan(colors.count, 200, name)
    }

    enum ShellState: String, CaseIterable {
        case live, first, paused, pausedFirst, off, missing, alert, alerts

        @MainActor
        func driver(for destination: PanelDestination) -> InstrumentGalleryTelemetryDriver {
            let isEmpty = self == .first || self == .pausedFirst
            let driver = isEmpty ? InstrumentGalleryTelemetryDriver(seedSampleCount: 0) : CutawayShellTests.coordinator()
            let category = destination.category ?? .cpu
            switch self {
            case .live, .first: break
            case .paused, .pausedFirst: driver.coordinator.setSamplingPaused(true)
            case .off: driver.preferences.enabledCategories.remove(category)
            case .missing:
                driver.coordinator.handleReadings([.unavailable(category: category, reason: "macOS returned no data.", timestamp: Date())])
            case .alert, .alerts:
                let kind = AlertKind.allCases.first { $0.category == category } ?? .disk
                for kind in self == .alert ? [kind] : [kind, .temperature, .disk] {
                    driver.coordinator.activateAlert(
                        kind, since: Date().addingTimeInterval(-200), isNewAlert: true, condition: "Above the limit you set", detail: "")
                }
            }
            return driver
        }
    }

    func testEachStateHasItsMomentAndStrip() throws {
        func state(_ state: ShellState, _ destination: PanelDestination = CutawayShellTests.cpu) -> PanelFrameState {
            let driver = state.driver(for: destination)
            return PanelFeed(destination: destination, coordinator: driver.coordinator, preferences: driver.preferences).state
        }
        XCTAssertEqual(state(.live).moment, .live)
        XCTAssertNil(state(.live).strip)
        XCTAssertEqual(state(.first).moment, .first)
        XCTAssertNil(state(.first).empty)

        guard case .paused(let text)? = state(.paused).strip else { return XCTFail("No strip while paused") }
        XCTAssertTrue(text.hasPrefix("Paused at "), text)
        XCTAssertEqual(state(.paused).moment, .paused)
        XCTAssertEqual(state(.pausedFirst).strip, .paused("Paused"))
        XCTAssertEqual(state(.pausedFirst).empty?.offersSettings, false)

        let off = state(.off)
        XCTAssertEqual(off.empty?.offersSettings, true)
        XCTAssertFalse(off.destinations.contains(Self.cpu), "Nothing is selected in the bar")

        // Never shown as 0.
        let missing = state(.missing)
        XCTAssertEqual(missing.moment, .missing("No CPU reading. macOS is not reporting it right now."))
        XCTAssertEqual(missing.empty?.reason, "macOS returned no data.")

        guard case .alert(let alert)? = state(.alert).strip else { return XCTFail("No strip for an alert") }
        XCTAssertTrue(alert.isProblem)
        XCTAssertEqual(alert.kinds, [.cpu])
        // The sentence of Overview tells about them, and the lamps say where.
        XCTAssertNil(state(.alerts, .overview).strip)
        guard case .paused? = state(.paused, .overview).strip else { return XCTFail("No strip while paused") }
        XCTAssertNil(state(.alert, .category(.network)).strip.flatMap { if case .alert(let a) = $0, a.kinds.contains(.cpu) { a } else { nil } })

        // An alert gives way while paused.
        let driver = ShellState.alert.driver(for: Self.cpu)
        driver.coordinator.setSamplingPaused(true)
        guard case .paused? = PanelFeed(destination: Self.cpu, coordinator: driver.coordinator, preferences: driver.preferences).state.strip
        else { return XCTFail("The alert should give way") }
    }

    /// The first picture that tells what it has no reading for.
    func testAMissingReadingIsNeverZero() throws {
        let stage = PictureStage(for: Self.cpu, tab: .overview, availableHeight: 788, moment: .missing("No CPU reading. Why."))
        let view = ChipPicture(reading: nil, stage: stage, selected: .constant(0), cache: PictureCache())
        XCTAssertNoThrow(try Self.bitmap(view, size: stage.size, isDark: false, scale: 1))
        XCTAssertEqual(PictureHeadline.lines("No CPU reading. Why.").first, "No CPU reading.")
    }

    func testAMacWithoutABatteryHasPowerAndNoItemForIt() {
        let driver = Self.coordinator()
        driver.coordinator.handleReadings([.power(Sample(value: PowerSample(hasBattery: false), timestamp: Date().addingTimeInterval(1)))])
        let feed = PanelFeed(destination: .category(.power), coordinator: driver.coordinator, preferences: driver.preferences)
        XCTAssertEqual(feed.state.name, "Power")
        XCTAssertFalse(feed.bar.items.contains { $0.destination == .category(.power) })
        XCTAssertEqual(feed.bar.items.count, 8)
    }

    /// A picture that changes while it is open has to be drawn by its new art, not by the one it replaces.
    func testAChangedPictureIsDrawnByItsNewArt() {
        final class Drawn: @unchecked Sendable {
            private let lock = NSLock()
            private var list: [String] = []
            func add(_ name: String) { lock.withLock { list.append(name) } }
            var names: Set<String> { lock.withLock { Set(list) } }
        }
        struct Art: PictureArt {
            let id: String
            let drawn: Drawn
            func drawBack(_ painter: Painter) { drawn.add(id) }
            func drawFront(_ painter: Painter) {}
            var hasFront: Bool { false }
        }
        final class Model: ObservableObject { @Published var name = "first" }
        struct Host: View {
            @ObservedObject var model: Model
            let drawn: Drawn
            let cache: PictureCache
            var body: some View {
                LayeredPicture(art: Art(id: model.name, drawn: drawn), size: CGSize(width: 20, height: 20), ground: .red, cache: cache) { EmptyView() }
            }
        }
        let model = Model(), drawn = Drawn()
        let window = NSWindow(contentRect: NSRect(x: -9_000, y: -9_000, width: 20, height: 20), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(model: model, drawn: drawn, cache: PictureCache()))
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.3)
        model.name = "second"
        PictureCostTests.pause(0.3)
        XCTAssertEqual(drawn.names, ["first", "second"])
    }

    /// Pictures are kept by name and size only, so two different drawings must never share both.
    func testTheCPUDrawingIsNamedByEverythingItDependsOn() {
        var known: [String: (pane: CGRect, cores: CoreArrangement)] = [:]
        for (cores, efficiency) in [(8, 4), (10, 4), (12, 4), (12, 6), (16, 4), (24, 8), (8, 0)] {
            for height in stride(from: 422, through: 788, by: 6) {
                for hasStrip in [false, true] {
                    for tab in [PopoverTab.overview, .history] {
                        let stage = PictureStage(for: Self.cpu, tab: tab, availableHeight: CGFloat(height), hasStrip: hasStrip)
                        let art = ChipArt(
                            cores: CoreArrangement(coreCount: cores, efficiencyCores: efficiency, performanceCores: cores - efficiency)
                                .fitting(paneHeight: ChipArt.pane(in: stage).height), stage: stage)
                        let name = "\(art.id) \(stage.size)"
                        if let other = known[name] {
                            XCTAssertEqual(other.pane, art.pane, name)
                            XCTAssertEqual(other.cores, art.cores, name)
                        }
                        known[name] = (art.pane, art.cores)
                    }
                }
            }
        }
        XCTAssertGreaterThan(known.count, 20)
    }

    // MARK: - Work

    func testTheFrameWorksOnlyWhenSomethingItShowsChanges() {
        let driver = Self.coordinator()
        let feed = PanelFeed(destination: Self.cpu, coordinator: driver.coordinator, preferences: driver.preferences)
        PictureCostTests.pause(0.05)
        var frames = 0, bars = 0
        let watch = [feed.objectWillChange.sink { frames += 1 }, feed.bar.objectWillChange.sink { bars += 1 }]
        defer { watch.forEach { $0.cancel() } }
        func send(_ usage: Double) {
            driver.coordinator.handleReadings([.cpu(Sample(
                value: CPUSample(totalUsage: usage, perCore: [usage], user: usage, system: 0, idle: 100 - usage), timestamp: Date().addingTimeInterval(1)))])
            PictureCostTests.pause(0.05)
        }
        send(50)
        XCTAssertEqual([frames, bars], [0, 1], "A new number is only for the bar")
        let updates = feed.updateCount
        send(50.2)
        XCTAssertEqual([frames, bars], [0, 1], "The same text")
        XCTAssertEqual(feed.updateCount, updates + 1, "One look per set of readings")

        feed.setSeen(false)
        send(70)
        XCTAssertEqual(feed.updateCount, updates + 1, "Nobody can see the panel")
        XCTAssertEqual(bars, 1)
        feed.setSeen(true)
        XCTAssertEqual(feed.bar.items.first { $0.destination == Self.cpu }?.text, "70%", "It catches up at once")
    }

    // MARK: - Keyboard

    func testEveryShortcutWorksInTheRealWindow() throws {
        let driver = Self.coordinator()
        let controller = PanelController.shared
        controller.metrics = .cutaway
        controller.configure(preferences: driver.preferences)
        controller.destinationViewProvider = { AnyView(Self.panel($0, driver)) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            controller.unpinAll(immediately: true)
            controller.close(immediately: true)
            controller.destinationViewProvider = nil
            controller.metrics = .current
            NSStatusBar.system.removeStatusItem(item)
        }
        PictureCostTests.pause(1) // A new item slides into the menu bar.
        controller.show(destination: .overview, relativeTo: try XCTUnwrap(item.button)) { Self.panel(.overview, driver) }
        PictureCostTests.pause(0.1)
        let panel = try XCTUnwrap(controller.transientPanel)
        XCTAssertEqual(panel.frame.width, 420)

        func press(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws {
            panel.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)))
            PictureCostTests.pause(0.06)
        }
        let top = panel.frame.maxY
        for (index, destination) in Self.everywhere.enumerated() {
            try press("\(index + 1)", 18, .command)
            XCTAssertEqual(controller.currentDestination, destination, "⌘\(index + 1)")
            XCTAssertEqual(panel.frame.maxY, top, accuracy: 0.5, "⌘\(index + 1)")
        }
        try press("\t", 48, .control)
        XCTAssertEqual(controller.currentDestination, .overview)
        try press("\t", 48, [.control, .shift])
        XCTAssertEqual(controller.currentDestination, .category(.power))

        try press("2", 19, .command)
        for tab in [PopoverTab.apps, .detail, .history, .history] {
            try press("", 124)
            XCTAssertEqual(driver.preferences.lastSelectedTab(for: .cpu), tab)
        }
        try press("", 123)
        XCTAssertEqual(driver.preferences.lastSelectedTab(for: .cpu), .detail)

        XCTAssertTrue(try XCTUnwrap(panel.readingToCopy?()).hasPrefix("CPU "))

        // Help lies over the panel, and Esc closes only the help.
        XCTAssertNil(panel.closeOverlay)
        try press("?", 44, .shift)
        XCTAssertNotNil(panel.closeOverlay)
        try press("\u{1B}", 53)
        XCTAssertNil(panel.closeOverlay)
        XCTAssertTrue(controller.isTransientPanelOpen(for: Self.cpu))

        try press("p", 35, .command)
        XCTAssertTrue(controller.isPinned(for: Self.cpu))
        try press("\u{1B}", 53)
        XCTAssertTrue(controller.isPinned(for: Self.cpu), "Esc leaves a pinned panel alone")
        try press("w", 13, .command)
        XCTAssertFalse(controller.isPinned(for: Self.cpu))
    }

    func testEveryPanelOpensPinsAndClosesByMouse() throws {
        let driver = Self.coordinator()
        let controller = PanelController.shared
        controller.metrics = .cutaway
        controller.configure(preferences: driver.preferences)
        controller.destinationViewProvider = { AnyView(Self.panel($0, driver)) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            controller.unpinAll(immediately: true)
            controller.close(immediately: true)
            controller.destinationViewProvider = nil
            controller.metrics = .current
            NSStatusBar.system.removeStatusItem(item)
        }
        controller.show(destination: .overview, relativeTo: try XCTUnwrap(item.button)) { Self.panel(.overview, driver) }
        PictureCostTests.pause(0.3)
        let panel = try XCTUnwrap(controller.transientPanel)

        /// Counted from the top left, like the boards.
        func click(_ x: CGFloat, _ y: CGFloat) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: panel.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)))
            }
            PictureCostTests.pause(0.15)
        }
        let bottom = panel.frame.height - 10 - 27
        func bar(_ index: Int) -> CGFloat { 16 + 388 * (CGFloat(index) + 0.5) / 9 }
        for (index, destination) in Self.everywhere.enumerated().reversed() {
            try click(bar(index), bottom)
            XCTAssertEqual(controller.currentDestination, destination, "Item \(index + 1)")
        }
        try click(bar(1), bottom)
        XCTAssertEqual(controller.currentDestination, Self.cpu)

        // The third of four tabs, below the picture.
        let layout = try XCTUnwrap(StageLayout(for: Self.cpu, tab: .overview, availableHeight: panel.frame.height, hasStrip: false))
        try click(14 + 392 * 0.625, layout.picture + 8 + 17)
        XCTAssertEqual(driver.preferences.lastSelectedTab(for: .cpu), .detail)

        // Pause, Settings, pin and the menu are 28 pt wide with 2 pt between them, 10 pt from the edge.
        try click(306, 23)
        XCTAssertTrue(driver.coordinator.isSamplingPaused)
        try click(306, 23)
        XCTAssertFalse(driver.coordinator.isSamplingPaused)
        try click(366, 23)
        XCTAssertTrue(controller.isPinned(for: Self.cpu))
        try click(366, 23)
        XCTAssertFalse(controller.isPinned(for: Self.cpu))
    }

    /// What VoiceOver reads, in its order. SwiftUI may start at the bottom, so the parts say which comes first.
    func testVoiceOverReadsFromTopToBottom() throws {
        let driver = ShellState.alert.driver(for: Self.cpu)
        let window = NSWindow(
            contentRect: NSRect(x: -9_000, y: -9_000, width: 420, height: 788), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Self.panel(Self.cpu, driver))
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.4)
        // SwiftUI builds its elements only once something like VoiceOver asks for them, and then a little later.
        NSApplication.shared.finishLaunching()
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()), "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        let view = try XCTUnwrap(window.contentView)
        func ask(_ element: NSObject, _ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
        }
        func read(_ element: Any) -> [String] {
            guard let element = element as? NSObject else { return [] }
            let children = (ask(element, "accessibilityChildren") as? [Any] ?? []).flatMap(read)
            if !children.isEmpty { return children }
            // A menu keeps its name in the title, as attributed text.
            if let title = ask(element, "accessibilityTitle") as? NSAttributedString, title.length > 0 { return [title.string] }
            return [ask(element, "accessibilityLabel") as? String, ask(element, "accessibilityValue") as? String]
                .compactMap { $0 }.filter { !$0.isEmpty }
        }
        for _ in 0..<20 where read(view).count < 10 {
            _ = view.accessibilityHitTest(NSPoint(x: window.frame.minX + 60, y: window.frame.maxY - 90))
            PictureCostTests.pause(0.1)
        }
        let spoken = read(view)
        let parts = [
            "CPU", "Pause", "Settings", "Pin", "More", "CPU, 39 percent", "Efficiency", "Efficiency core 1, ", "Efficiency core 6, ",
            "Performance core 7, ", "Performance core 12, ", "Efficiency core 1, 48% busy", "Alert: ", "Hide", "Open Activity Monitor", "Now", "Apps",
            "Details", "History", "Busiest apps, last minute", "Overview", "CPU, ", "Memory, ", "GPU, ", "Temperature, ", "Fans, ", "Network, ", "Disk, ", "Battery, "
        ]
        var next = 0
        for part in parts {
            guard let found = spoken[next...].firstIndex(where: { $0.hasPrefix(part) }) else {
                return XCTFail("\(part) is missing or in the wrong place:\n" + spoken.joined(separator: "\n"))
            }
            next = found + 1
        }
    }

    func testHelpSearchesEverythingAndNamesEveryShortcut() {
        let own = PanelHelp.entries("", for: Self.cpu, enabled: Set(MetricCategory.allCases))
        XCTAssertTrue(own.allSatisfy { $0.category == .cpu })
        let found = PanelHelp.entries("battery", for: Self.cpu, enabled: Set(MetricCategory.allCases))
        XCTAssertTrue(found.contains { $0.category == .power })
        XCTAssertTrue(PanelHelp.entries("zzzz", for: Self.cpu, enabled: [.cpu]).isEmpty)
        XCTAssertEqual(Set(PanelHelp.shortcuts.map(\.keys)).count, PanelHelp.shortcuts.count)
    }

    // MARK: - Contrast

    /// Text of the frame against the light and the cards it lies on, drawn as on screen: every panel, on Now and on the
    /// other tabs, without a strip, while paused and with an alert.
    func testTextOfTheFrameHasEnoughContrast() throws {
        var misses: [String] = []
        let titles = ["Now", "Apps", "Details", "History", "Sensors", "Connection", "Volumes", "Health", "Charger"]
        let titleWidths = Dictionary(uniqueKeysWithValues: titles.map {
            ($0, NSHostingView(rootView: Text($0).cutaway(Cutaway.Typography.bodyStrong)).fittingSize.width)
        })
        for isDark in [false, true] {
            for destination in Self.everywhere {
                let skin = CutawayPalette.Skin(for: destination, dark: isDark)
                let tint = CutawayPalette.AlertStrip(dark: isDark)
                let tabs = CutawayTabs.tabs(for: destination)
                for tab in tabs.isEmpty ? [PopoverTab.overview] : tabs {
                    // Only these can have an alert.
                    let hasAlerts = AlertKind.allCases.contains { $0.category == destination.category }
                    for strip in hasAlerts ? ["none", "paused", "alert"] : ["none", "paused"] {
                        let layout = try XCTUnwrap(StageLayout(for: destination, tab: tab, availableHeight: 788, hasStrip: strip != "none"))
                        let stripArea = CGRect(x: 14, y: layout.picture + 6, width: 392, height: 42)
                        let tabsArea = CGRect(x: 14, y: layout.picture + (strip == "none" ? 0 : 50) + 8, width: 392, height: 34)
                        let bar = CGRect(x: 10, y: 724, width: 400, height: 54)
                        let image = try XCTUnwrap(Painter.image(size: PanelLightArt.size, scale: 1, isDark: isDark, isOpaque: true) { painter in
                            painter.light(of: destination)
                            if strip == "paused" { painter.card(stripArea, radius: 21, of: destination) }
                            if strip == "alert", let gradient = Painter.gradient([(0, tint.from), (1, tint.to)]) {
                                painter.context.saveGState()
                                painter.context.clip(to: stripArea)
                                painter.context.drawLinearGradient(
                                    gradient, start: CGPoint(x: 14, y: 0), end: CGPoint(x: 406, y: 0), options: [])
                                painter.context.restoreGState()
                            }
                            if destination != .overview { painter.card(tabsArea, radius: 17, of: destination) }
                            painter.card(bar, radius: 27, of: destination)
                        })
                        let pixels = NSBitmapImageRep(cgImage: image)
                        func check(_ name: String, _ text: iStatsCore.RGBColor, in area: CGRect, over: iStatsCore.RGBColor? = nil) {
                            var worst = 99.0
                            for y in stride(from: Int(area.minY), to: Int(area.maxY), by: 4) {
                                for x in stride(from: Int(area.minX), to: Int(area.maxX), by: 4) {
                                    // Four by four pixels: a single speck of the grain says nothing about reading.
                                    let near = (0..<16).compactMap { pixels.colorAt(x: x + $0 % 4 - 1, y: y + $0 / 4 - 1) }
                                    guard near.count == 16 else { continue }
                                    var below = iStatsCore.RGBColor(
                                        red: near.map(\.redComponent).reduce(0, +) / 16, green: near.map(\.greenComponent).reduce(0, +) / 16,
                                        blue: near.map(\.blueComponent).reduce(0, +) / 16)
                                    if let over { below = over.composited(over: below) }
                                    worst = min(worst, text.contrastRatio(with: below))
                                }
                            }
                            if worst < 4.5 {
                                misses.append("\(name) \(destination.storageKey) \(isDark ? "dark" : "light") \(tab) \(strip): \(String(format: "%.2f", worst))")
                            }
                        }
                        check("title", skin.text, in: CGRect(x: 22, y: 14, width: 100, height: 18))
                        check("buttons", skin.text, in: CGRect(x: 292, y: 9, width: 118, height: 28))
                        check("bar", skin.secondTextOnCard, in: bar.insetBy(dx: 8, dy: 6))
                        check("selected item", skin.selectedItemText, in: bar.insetBy(dx: 8, dy: 6), over: skin.selectedItem)
                        if destination != .overview {
                            let width = (tabsArea.width - 6) / CGFloat(tabs.count)
                            for (index, other) in tabs.enumerated() {
                                let title = CutawayTabs.title(other, for: destination.category ?? .cpu)
                                let wide = titleWidths[title] ?? 72
                                let text = CGRect(
                                    x: tabsArea.minX + 3 + (CGFloat(index) + 0.5) * width - wide / 2, y: tabsArea.minY + 10, width: wide, height: 14)
                                if other == tab {
                                    check("selected tab", skin.text, in: text, over: skin.selectedTab)
                                } else {
                                    check("tab", skin.secondTextOnCard, in: text)
                                }
                            }
                        }
                        let line = stripArea.insetBy(dx: 15, dy: 12)
                        if strip == "paused" {
                            check("strip", skin.text, in: line)
                            check("resume", skin.buttonText, in: line, over: skin.button)
                        }
                        if strip == "alert" {
                            // The buttons take the right part.
                            check("alert", tint.text, in: CGRect(x: 46, y: line.minY, width: 200, height: line.height))
                            check("alert button", tint.buttonText, in: line, over: tint.button)
                        }
                    }
                }
                for (text, name) in [(skin.text, "help"), (skin.secondTextOnLight, "help, second")] {
                    let ratio = text.contrastRatio(with: skin.sheet)
                    if ratio < 4.5 { misses.append("\(name) \(destination.storageKey) \(isDark): \(ratio)") }
                }
            }
            for text in [PaletteContrast.white, CutawayPalette.explanationTypical] {
                XCTAssertGreaterThanOrEqual(text.contrastRatio(with: CutawayPalette.explanation(dark: isDark)), 4.5)
            }
        }
        XCTAssertTrue(misses.isEmpty, "MISS " + misses.joined(separator: "\nMISS "))
    }

    /// The card behind the tabs and the bar is one stretched image. It has to look like the drawing it stands for.
    func testAStretchedCardLooksLikeADrawnOne() throws {
        for isDark in [false, true] {
            let clock = ContinuousClock()
            let time = clock.measure {
                _ = CardImage.image(.init(destination: Self.cpu, radius: 24, height: nil, isDark: isDark, scale: 2))
            }
            XCTAssertLessThan(time, .milliseconds(60))
            // Beyond the corner nothing changes any more, or stretching would show.
            let size = CGSize(width: 400, height: 300)
            let image = try XCTUnwrap(CardImage.draw(.init(destination: Self.cpu, radius: 24, height: nil, isDark: isDark, scale: 1), size: size))
            let data = try XCTUnwrap(image.dataProvider?.data) as Data
            func column(_ x: Int) -> [UInt8] {
                (0..<image.height).flatMap { y -> Data in
                    let start: Int = y * image.bytesPerRow + x * 4
                    return data[start..<(start + 4)]
                }
            }
            func row(_ y: Int) -> [UInt8] { Array(data[(y * image.bytesPerRow)..<(y * image.bytesPerRow + image.width * 4)]) }
            func difference(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 255 }
            XCTAssertLessThanOrEqual(difference(column(106), column(200)), 1)
            XCTAssertLessThanOrEqual(difference(row(106), row(150)), 1)
        }
    }

    // MARK: - Pictures to look at

    /// Writes PNG files to the folder in `ISTATS_SHELL_DIR`.
    func testWritesTheCPUPictureOnLowScreens() throws {
        let folder = try Self.folder()
        for height in [788, 700, 560] as [CGFloat] {
            for (cores, efficiency) in [(12, 4), (12, 6), (16, 4), (24, 8)] {
                let stage = PictureStage(for: Self.cpu, tab: .overview, availableHeight: height)
                let view = ChipPicture(
                    reading: PictureCostTests.reading(tick: 3, cores: cores, efficiency: efficiency), stage: stage,
                    selected: .constant(0), cache: PictureCache())
                try Self.write(view, size: stage.size, isDark: true, to: folder.appendingPathComponent("chip-\(efficiency)+\(cores - efficiency)-\(Int(height)).png"))
            }
        }
    }

    func testWritesThePanels() throws {
        let folder = try Self.folder()
        for isDark in [false, true] {
            let mode = isDark ? "-Dark" : ""
            func write(_ name: String, _ destination: PanelDestination, _ driver: InstrumentGalleryTelemetryDriver, tab: PopoverTab = .overview, height: CGFloat = 788) throws {
                try Self.write(
                    Self.panel(destination, driver, tab: tab), size: CGSize(width: 420, height: height), isDark: isDark,
                    to: folder.appendingPathComponent("\(name)\(mode).png"))
            }
            if ProcessInfo.processInfo.environment["ISTATS_ONLY_FIRST"] != nil {
                try write("first-slow", Self.cpu, ShellState.first.driver(for: Self.cpu))
                continue
            }
            for destination in Self.everywhere { try write("panel-\(destination.storageKey)", destination, Self.coordinator()) }
            for state in ShellState.allCases {
                try write("cpu-\(state)", Self.cpu, state.driver(for: Self.cpu))
            }
            try write("cpu-history-alert", Self.cpu, ShellState.alert.driver(for: Self.cpu), tab: .history)
            try write("disk-alert", .category(.disk), ShellState.alert.driver(for: .category(.disk)))
            try write("overview-alerts", .overview, ShellState.alerts.driver(for: .overview))
            for height in [700, 560] as [CGFloat] {
                try write("cpu-\(Int(height))", Self.cpu, Self.coordinator(), height: height)
                try write("cpu-\(Int(height))-paused", Self.cpu, ShellState.paused.driver(for: Self.cpu), height: height)
                try write("thermal-\(Int(height))", .category(.thermal), Self.coordinator(), height: height)
            }
            let help = PanelHelp(destination: Self.cpu, enabled: Set(MetricCategory.allCases), hasBattery: true) {}
            try Self.write(help, size: PanelLightArt.size, isDark: isDark, to: folder.appendingPathComponent("help\(mode).png"))
            let card = ExplanationCard(entry: MetricGlossary.entry(for: .cpuUsage)) {}.frame(width: 420, height: 260, alignment: .bottom)
            try Self.write(card, size: CGSize(width: 420, height: 260), isDark: isDark, to: folder.appendingPathComponent("explanation\(mode).png"))
        }
    }

    // MARK: - Helpers

    static func folder() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_SHELL_DIR"], !folder.isEmpty else { throw XCTSkip("Set ISTATS_SHELL_DIR") }
        let url = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func pixels(_ art: any PictureArt, _ size: CGSize, _ scale: CGFloat, _ isDark: Bool) throws -> [UInt8] {
        let image = try XCTUnwrap(Painter.image(size: size, scale: scale, isDark: isDark, isOpaque: true, draw: art.drawBack))
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        let row = image.width * 4
        return (0..<image.height).flatMap { data[($0 * image.bytesPerRow)..<($0 * image.bytesPerRow + row)] }
    }

    /// Draws a view into a bitmap, off screen.
    /// - Parameter waitsForPictures: Until the fixed layers are drawn. On a busy Mac that takes longer than `settle`.
    static func bitmap<V: View>(
        _ view: V, size: CGSize, isDark: Bool, scale: CGFloat = 2, settle: Double = 0.4, waitsForPictures: Bool = false
    ) throws -> NSBitmapImageRep {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -10_000, y: -10_000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view.environment(\.displayScale, scale).environment(\.colorScheme, isDark ? .dark : .light))
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(settle)
        let content = try XCTUnwrap(window.contentView)
        let end = Date().addingTimeInterval(20)
        while waitsForPictures, PictureCache.shared.isDrawing || DrawingGallery.views(KeptImageView.self, in: content).isEmpty {
            guard Date() < end else { throw DrawingGallery.Problem(errorDescription: "The picture was not drawn within 20 seconds") }
            PictureCostTests.pause(0.02)
        }
        // The last picture is drawn, but may not be on screen yet.
        if waitsForPictures { PictureCostTests.pause(0.02) }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB))
        bitmap.size = size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap
    }

    /// `ISTATS_PICTURE_SCALE=1` writes every picture as a 1x display shows it.
    static var pictureScale: CGFloat { ProcessInfo.processInfo.environment["ISTATS_PICTURE_SCALE"].flatMap(Double.init).map { CGFloat($0) } ?? 2 }

    static func write<V: View>(_ view: V, size: CGSize, isDark: Bool, scale: CGFloat = pictureScale, to url: URL) throws {
        let settle = Double(ProcessInfo.processInfo.environment["ISTATS_SETTLE"] ?? "") ?? 0.4
        let bitmap = try bitmap(view, size: size, isDark: isDark, scale: scale, settle: settle)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
