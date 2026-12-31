#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// Overview as a whole: its readings, its sentence, its table and the move into a panel. What every panel must do is
/// in `CutawayPanelTests`, the opened Mac by itself in `OverviewPartTests`.
@MainActor
final class OverviewPanelTests: XCTestCase {

    private func feed(_ driver: InstrumentGalleryTelemetryDriver) -> OverviewFeed {
        OverviewFeed(coordinator: driver.coordinator, preferences: driver.preferences)
    }

    private func sentence(_ driver: InstrumentGalleryTelemetryDriver) -> PanelSentences.Overview {
        OverviewSentenceFeed(coordinator: driver.coordinator, preferences: driver.preferences).sentence
    }

    private func value<Value>(_ part: OverviewReading.Part<Value>?, file: StaticString = #filePath, line: UInt = #line) throws -> Value {
        guard case .reading(let value)? = part else { XCTFail("No reading: \(String(describing: part))", file: file, line: line); throw CancellationError() }
        return value
    }

    // MARK: - Readings

    /// The picture, the bottom bar and the panels say the same.
    func testTheNumbersAreThoseOfTheBarAndThePanels() throws {
        for family in Self.families {
            let driver = Self.board(family), shown = feed(driver).shown, reading = try XCTUnwrap(shown.reading)
            XCTAssertEqual(shown.family, family)
            let bar = PanelFeed(destination: .overview, coordinator: driver.coordinator, preferences: driver.preferences).bar.items
            func text(_ category: MetricCategory) -> String? { bar.first { $0.destination == .category(category) }?.text }
            XCTAssertEqual("\(Int(try value(reading.cpu).percent.rounded()))%", text(.cpu))
            XCTAssertEqual("\(Int(try value(reading.gpu).percent.rounded()))%", text(.gpu))
            let memory = try value(reading.memory)
            XCTAssertEqual("\(Int((Double(memory.used) / Double(memory.total) * 100).rounded()))%", text(.memory))
            // Space that macOS can clear counts as used, as in the bar and for the alert.
            XCTAssertEqual("\(Int((try value(reading.disk).usedShare * 100).rounded()))%", text(.disk))
            XCTAssertEqual("\(Int(try value(reading.thermal).celsius.rounded()))°", text(.thermal))
            let traffic = try value(reading.network)
            XCTAssertEqual(traffic.down, 12.4e6, accuracy: 1)
            XCTAssertEqual(traffic.up, 1.8e6, accuracy: 1)
            XCTAssertGreaterThan(traffic.minute.count, 20)
            XCTAssertEqual(try value(reading.fans).count, family == .macBookAir ? 0 : family == .macMini ? 1 : 2, "\(family)")
            switch try value(reading.power) {
            case .battery(let battery):
                XCTAssertTrue(shown.hasBattery)
                XCTAssertEqual(battery, BatteryPanelModel(coordinator: driver.coordinator).reading?.battery)
                XCTAssertEqual("\(Int(try XCTUnwrap(battery.charge).rounded()))%", text(.power))
            case .watts(let shares, let day):
                XCTAssertFalse(shown.hasBattery)
                XCTAssertNil(text(.power))
                XCTAssertGreaterThan(shares.totalWatts, 0)
                XCTAssertNotNil(day)
            }
        }
    }

    func testAPartFollowsOnlyItsOwnReading() {
        let driver = Self.board(), feed = feed(driver)
        feed.setSeen(true)
        PictureCostTests.pause(0.1)
        let before = feed.workCount, shown = feed.shown
        driver.coordinator.handleReadings([.memory(Sample(value: MemoryGPUPanelTests.memory(apps: 12), timestamp: Date().addingTimeInterval(1)))])
        PictureCostTests.pause(0.1)
        XCTAssertEqual(feed.workCount.filter { before[$0.key] != $0.value }.keys.map { $0 }, [.memory])
        XCTAssertNotEqual(feed.shown.reading?.memory, shown.reading?.memory)
        XCTAssertEqual(feed.shown.reading?.cpu, shown.reading?.cpu)
    }

    /// In the whole panel, too: neither the light, nor the other parts, nor the table.
    func testOneReadingDrawsOneLayer() throws {
        let driver = Self.board()
        let window = CutawayPanelTests.window(CutawayShellTests.panel(.overview, driver))
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(1)
        let before = CutawayPanelTests.drawings(in: window)
        XCTAssertGreaterThan(before.count, 9)
        driver.coordinator.handleReadings([.memory(Sample(value: MemoryGPUPanelTests.memory(apps: 12), timestamp: Date().addingTimeInterval(1)))])
        PictureCostTests.pause(0.3)
        XCTAssertEqual(zip(before, CutawayPanelTests.drawings(in: window)).map { $1 - $0 }.reduce(0, +), 1)
    }

    func testWhatMacOSDoesNotReportIsMissingAndNeverZero() throws {
        let driver = Self.board()
        driver.coordinator.handleReadings([.unavailable(category: .gpu, reason: "Why.", timestamp: Date())])
        XCTAssertEqual(feed(driver).shown.reading?.gpu, .missing)
        XCTAssertEqual(sentence(driver).text, "Your Samsung T7 is nearly full. No reading from the GPU.")
        XCTAssertFalse(sentence(driver).text.contains("well"))

        let calm = Self.board(isNearlyFull: false)
        XCTAssertEqual(sentence(calm).text, "All running well.")
        calm.coordinator.handleReadings([.unavailable(category: .gpu, reason: "Why.", timestamp: Date())])
        XCTAssertEqual(sentence(calm).text, "No problems seen. No reading from the GPU.")
        calm.coordinator.setSamplingPaused(true)
        XCTAssertFalse(sentence(calm).text.contains("well"), sentence(calm).text)

        // A category that is off is no missing one.
        let off = Self.board(isNearlyFull: false)
        off.preferences.enabledCategories = [.cpu]
        let reading = try XCTUnwrap(feed(off).shown.reading)
        XCTAssertEqual(reading.gpu, .off)
        XCTAssertEqual(reading.power, .off)
        XCTAssertEqual(try value(reading.cpu).percent, 34, accuracy: 0.5)
        XCTAssertEqual(sentence(off).text, "All running well.")

        let first = CutawayShellTests.ShellState.first.driver(for: .overview)
        XCTAssertEqual(feed(first).shown.reading?.cpu, .waiting)
        XCTAssertEqual(sentence(first).text, "Taking the first reading.")
    }

    /// The hottest of all sensors, as in the bar, also when it belongs to no part.
    func testHeatHasAName() throws {
        let mac = MachineLayout.of(.macBookPro, hasBattery: true)
        func heat(_ sensors: [(String, Double)]) -> OverviewReading.Heat? { OverviewFeed.heat(ThermalSample(sensors: CutawayHeatPanelTests.sensors(sensors)), on: mac) }
        XCTAssertEqual(heat([("CPU Performance Cluster 1", 58), ("GPU Cluster 1", 51)]), .init(celsius: 58, part: "CPU"))
        let unnamed = try XCTUnwrap(heat([("CPU Performance Cluster 1", 58), ("Example", 63)]))
        XCTAssertEqual(unnamed.celsius, 63)
        XCTAssertFalse(unnamed.part.isEmpty)
        XCTAssertNotEqual(unnamed.part, "CPU")
        XCTAssertNil(heat([]))
    }

    func testAChargerThatIsTooWeakIsInTheSentence() {
        let driver = BatteryPanelTests.board(.weak)
        XCTAssertEqual(driver.coordinator.chargerVerdict.verdict, .tooWeak)
        let sentence = sentence(driver)
        XCTAssertTrue(sentence.text.contains("charger is too weak"), sentence.text)
        XCTAssertEqual(sentence.category, .power)
    }

    // MARK: - Words

    func testTheDayOfAMacWithoutABatterySaysSinceWhen() throws {
        let shares = try XCTUnwrap(PowerShares(total: 12.6, cpu: 7.1, gpu: 1.4))
        func words(_ day: PowerDay?, _ family: MachineFamily = .macMini) -> String? {
            let reading = OverviewReading.board(family).with { $0.power = .reading(.watts(shares, day: day)) }
            let stage = PictureStage.full(.overview)
            let content = OverviewContent(
                reading: reading, places: OverviewPlaces(family, hasBattery: false, fanCount: 1, stage: stage), moment: .live, clock: { _ in "09:12" })
            return content.items.first { $0.category == .power }?.texts.first { $0.name == "today" }?.text
        }
        XCTAssertEqual(words(PowerDay(range: 6...41)), "6 to 41 W today")
        for family in [MachineFamily.macMini, .macStudio, .iMac] {
            let since = try XCTUnwrap(words(PowerDay(range: 6...41, since: Date()), family), "\(family)")
            XCTAssertTrue(since.hasSuffix("since 09:12"), since)
        }
        XCTAssertNil(words(nil))
    }

    func testVoiceOverReadsTheTable() async throws {
        let spoken = try await CutawayPanelTests.spoken(CutawayShellTests.panel(.overview, Self.board()), .overview)
        let xcode = try XCTUnwrap(spoken.first { $0.hasPrefix("Xcode") }, "\(spoken)")
        XCTAssertTrue(xcode.hasPrefix("Xcode: CPU 182%, Memory 6.2 GB, GPU none, Disk 61 MB a second, Power 4.1 W"), xcode)
        XCTAssertTrue(spoken.contains { $0 == "All running well. Your Samsung T7 is nearly full." }, "\(spoken)")
        XCTAssertTrue(spoken.contains("Who is using what"))
    }

    func testNoRowMovesUnderThePointer() {
        let driver = Self.board(), feed = OverviewAppsFeed(coordinator: driver.coordinator, preferences: driver.preferences)
        XCTAssertEqual(feed.rows?.count, 5)
        XCTAssertEqual(feed.rows?.first?.name, "Xcode")
        let order = feed.rows?.map(\.id)
        feed.setSeen(true)
        feed.hold(true)
        let apps = CutawayAppTests.boardApps(at: Date())
        driver.coordinator.updateProcessesForTesting(ProcessSample(apps: apps.map { $0.name == "Music" ? BatteryPanelTests.scaled($0, by: 90) : $0 }))
        PictureCostTests.pause(0.1)
        XCTAssertEqual(feed.rows?.map(\.id), order)
    }

    // MARK: - The move

    /// On real layers, because a view and its parent may count from the top or from the bottom.
    func testAPartGrowsIntoThePanelFromItsOwnPlace() throws {
        final class TopDown: NSView { override var isFlipped: Bool { true } }
        let frame = CGRect(x: 0, y: 0, width: 420, height: 788), part = PanelMove.Part(rect: CGRect(x: 20, y: 100, width: 105, height: 80), radius: 20)
        for parent in [NSView(frame: frame), TopDown(frame: frame)] {
            let views: [NSView] = [NSView(frame: frame), TopDown(frame: frame), NSHostingView(rootView: Color.red), KeptImageView()]
            for view in views {
                let window = NSWindow(contentRect: frame.offsetBy(dx: -9_000, dy: -9_000), styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                defer { window.contentView = nil; window.close() }
                window.contentView = NSView(frame: frame)
                window.contentView?.wantsLayer = true
                view.frame = frame
                window.contentView?.addSubview(parent)
                parent.addSubview(view)
                defer { view.removeFromSuperview() }
                window.orderFrontRegardless()
                PictureCostTests.pause(0.05)
                let layer = try XCTUnwrap(view.layer), root = try XCTUnwrap(window.contentView?.layer)
                layer.transform = PanelMove.transform(into: part.rect, size: frame.size, isParentFlipped: parent.isFlipped)
                let masks = PanelMove.masks(of: part, size: frame.size, isFlipped: view.isFlipped)
                // What shows of the small panel is the part itself.
                var shown = layer.convert(masks.small.boundingBoxOfPath, to: root)
                shown.origin.y = frame.height - shown.maxY
                let what = "\(type(of: view)) in \(type(of: parent))"
                XCTAssertEqual(shown.minX, 20, accuracy: 0.01, what)
                XCTAssertEqual(shown.minY, 100, accuracy: 0.01, what)
                XCTAssertEqual(shown.width, 105, accuracy: 0.01, what)
                XCTAssertEqual(shown.height, 80, accuracy: 0.01, what)
                XCTAssertEqual(masks.large.boundingBoxOfPath, frame)
            }
        }
    }

    /// Clicks in the real window, faster than the move and slower.
    func testNeverTwoPanelsOnTopOfEachOther() throws {
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled, "The change is plain on this Mac now")
        let driver = Self.board(), controller = PanelController.shared
        controller.metrics = .cutaway
        controller.configure(preferences: driver.preferences)
        controller.destinationViewProvider = { AnyView(CutawayShellTests.panel($0, driver)) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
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
        let host = try XCTUnwrap(panel.move.contentForTesting.superview)
        let resting = host.subviews.count
        func click(_ category: MetricCategory) throws {
            let part = try XCTUnwrap(OverviewPanelPicture.part(category, panelHeight: panel.frame.height, coordinator: driver.coordinator)).rect
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: part.midX, y: panel.frame.height - part.midY), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: type == .leftMouseDown ? 1 : 0)))
            }
            PictureCostTests.pause(0.02)
        }

        try click(.cpu)
        XCTAssertEqual(controller.currentDestination, .category(.cpu))
        XCTAssertNotNil(panel.move.still, "The part grows")
        XCTAssertEqual(host.subviews.count, resting + 1)
        // In the middle of it: back, into the next one, and to a third that only fades.
        PictureCostTests.pause(0.1)
        controller.swap(to: .overview, from: .category(.cpu))
        XCTAssertEqual(host.subviews.count, resting + 1)
        PictureCostTests.pause(0.1)
        try click(.memory)
        XCTAssertEqual(controller.currentDestination, .category(.memory))
        XCTAssertEqual(host.subviews.count, resting + 1)
        controller.swap(to: .category(.gpu), from: .category(.memory))
        XCTAssertNil(panel.move.still)
        XCTAssertEqual(host.subviews.count, resting)

        // Back, and nothing of the move is left behind.
        controller.swap(to: .overview, from: .category(.gpu))
        XCTAssertNotNil(panel.move.still)
        PictureCostTests.pause(PanelMove.seconds + 0.25)
        XCTAssertNil(panel.move.still)
        XCTAssertEqual(host.subviews.count, resting)
        XCTAssertNil(panel.move.contentForTesting.layer?.mask)
        XCTAssertEqual(panel.move.contentForTesting.layer?.animationKeys() ?? [], [])

        // Closing in the middle takes it away as well.
        try click(.disk)
        controller.close(immediately: true)
        XCTAssertNil(panel.move.still)
    }

    /// Before and after are never far apart: the first and the last picture of the move are the two panels.
    func testThePictureThatLeavesIsThePanelItself() throws {
        let driver = Self.board()
        let window = CutawayPanelTests.window(CutawayShellTests.panel(.overview, driver))
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.8)
        let content = try XCTUnwrap(window.contentView)
        let host = NSView(frame: content.frame)
        window.contentView = host
        host.addSubview(content)
        content.wantsLayer = true
        PictureCostTests.pause(0.2)
        let move = PanelMove(content: content), clock = ContinuousClock()
        var started = false
        let time = clock.measure { started = move.begin(.into(.init(rect: CGRect(x: 20, y: 100, width: 105, height: 80), radius: 20))) }
        XCTAssertTrue(started)
        XCTAssertLessThan(time, .milliseconds(150))
        print("MOVE the still picture took \(time)")
        XCTAssertTrue(host.subviews.first === move.still, "The panel that leaves lies below the one that grows")
        move.end()
        XCTAssertTrue(move.begin(.backTo(.init(rect: CGRect(x: 20, y: 100, width: 105, height: 80), radius: 20))))
        XCTAssertTrue(host.subviews.last === move.still, "The panel that shrinks lies above")
        XCTAssertFalse(move.begin(.into(.init(rect: .zero, radius: 0))))
        XCTAssertNil(move.still)
    }

    // MARK: - Pictures to look at

    /// Writes PNG files beside the boards to the folder in `ISTATS_OVERVIEW_DIR`. `ISTATS_OVERVIEW_MODE=dark` or `light` picks one mode.
    func testWritesOverview() throws {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_OVERVIEW_DIR"] else { throw XCTSkip("Set ISTATS_OVERVIEW_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let mode = ProcessInfo.processInfo.environment["ISTATS_OVERVIEW_MODE"]
        for isDark in [false, true] where mode == nil || (mode == "dark") == isDark {
            func write(_ name: String, _ driver: InstrumentGalleryTelemetryDriver, height: CGFloat = 788) throws {
                try CutawayShellTests.write(
                    CutawayShellTests.panel(.overview, driver), size: CGSize(width: 420, height: height), isDark: isDark,
                    to: URL(fileURLWithPath: folder).appendingPathComponent("Main\(name)\(isDark ? "-Dark" : "").png"))
            }
            for (name, family) in [("", MachineFamily.macBookPro), ("-Air", .macBookAir), ("-Mini", .macMini), ("-Studio", .macStudio), ("-iMac", .iMac)] {
                try write(name, Self.board(family))
                try write("\(name)-560", Self.board(family), height: 560)
            }
            let missing = Self.board()
            missing.coordinator.handleReadings([.unavailable(category: .gpu, reason: "Why.", timestamp: Date())])
            // Nor does macOS say which app uses it.
            missing.coordinator.updateProcessesForTesting(ProcessSample(apps: (missing.coordinator.latestProcesses?.value.apps ?? []).map { app in
                AppUsage(
                    id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.appPath, mainPID: app.mainPID, startDate: app.startDate, owner: app.owner,
                    parts: app.parts.map {
                        .init(pid: $0.pid, name: $0.name, startDate: $0.startDate, cpuPercent: $0.cpuPercent, memoryBytes: $0.memoryBytes,
                              diskReadBytesPerSec: $0.diskReadBytesPerSec, diskWriteBytesPerSec: $0.diskWriteBytesPerSec, energyWatts: $0.energyWatts, gpuPercent: 0)
                    })
            }))
            try write("-Missing", missing)
            try write("-First", CutawayShellTests.ShellState.first.driver(for: .overview))
            let paused = Self.board()
            paused.coordinator.setSamplingPaused(true)
            try write("-Paused", paused)
            try write("-Paused-560", paused, height: 560)
        }
    }

    /// Writes what is on screen in the middle of the move to the folder in `ISTATS_OVERVIEW_DIR`.
    func testWritesTheMove() throws {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_OVERVIEW_DIR"] else { throw XCTSkip("Set ISTATS_OVERVIEW_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let driver = Self.board()
        for (name, category) in [("into", MetricCategory.cpu), ("back", .disk)] {
            let isBack = name == "back"
            let host = NSHostingView(rootView: AnyView(CutawayShellTests.panel(isBack ? .category(category) : .overview, driver)))
            let window = CutawayPanelTests.window(Color.clear), root = NSView(frame: CGRect(origin: .zero, size: PanelLightArt.size))
            defer { window.contentView = nil; window.close() }
            root.wantsLayer = true
            window.contentView = root
            host.frame = root.bounds
            host.wantsLayer = true
            root.addSubview(host)
            PictureCostTests.pause(1)
            let part = try XCTUnwrap(OverviewPanelPicture.part(category, panelHeight: 788, coordinator: driver.coordinator)), move = PanelMove(content: host)
            XCTAssertTrue(move.begin(isBack ? .backTo(part) : .into(part)))
            host.rootView = AnyView(CutawayShellTests.panel(isBack ? .overview : .category(category), driver))
            for step in 1...4 {
                PictureCostTests.pause(0.05)
                guard let shown = root.layer?.presentation() else { continue }
                let image = try XCTUnwrap(NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 420, pixelsHigh: 788, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                shown.render(in: try XCTUnwrap(NSGraphicsContext(bitmapImageRep: image)).cgContext)
                try XCTUnwrap(image.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("move-\(name)-\(step).png"))
            }
        }
    }

    // MARK: - Invented readings

    static let families: [MachineFamily] = [.macBookPro, .macBookAir, .macMini, .macStudio, .iMac]

    static func driver(_ readings: CutawayPanelTests.Panel.Readings) -> InstrumentGalleryTelemetryDriver {
        switch readings {
        case .full: return board()
        // Nothing about the GPU, the temperature and the fans, and no app was read.
        case .partial:
            let driver = board(hasApps: false)
            driver.coordinator.handleReadings([MetricCategory.gpu, .thermal, .fan].map { .unavailable(category: $0, reason: "Why.", timestamp: Date()) })
            return driver
        case .none:
            let driver = board(hasApps: false)
            driver.coordinator.handleReadings(MetricCategory.allCases.map { .unavailable(category: $0, reason: "Why.", timestamp: Date()) })
            return driver
        }
    }

    /// The readings of the boards `Main`, with the same numbers as the drawings of `OverviewReading.board`.
    static func board(_ family: MachineFamily = .macBookPro, isNearlyFull: Bool = true, hasApps: Bool = true) -> InstrumentGalleryTelemetryDriver {
        let startup = VolumeCapacity.sample("Macintosh HD", total: 994, free: 334, purgeable: 48, isStartup: true)
        let isLaptop = family == .macBookPro || family == .macBookAir
        let driver = NetworkDiskPanelTests.board(
            network: isLaptop || family == .iMac ? .board : .ethernet,
            disk: NetworkDiskPanelTests.disk(isNearlyFull ? [startup, .sample("Samsung T7", total: 2000, free: 180)] : [startup]), hasApps: hasApps, seconds: 90,
            // The day comes after it.
            seedAge: 60 * 3_600)
        let coordinator = driver.coordinator, now = Date()
        let name: String = switch family {
        case .macBookAir: "MacBook Air (13-inch, M3, 2024)"
        case .macMini: "Mac mini (2024)"
        case .macStudio: "Mac Studio (2025)"
        case .iMac: "iMac (24-inch, 2024)"
        default: "MacBook Pro (14-inch, 2024)"
        }
        coordinator.setMachineForTesting(Machine(productName: name, modelIdentifier: nil))
        let of = OverviewReading.board(family)
        guard case .reading(let cpu) = of.cpu, case .reading(let gpu) = of.gpu, case .reading(let memory) = of.memory, case .reading(let heat) = of.thermal,
              case .reading(let fans) = of.fans else { preconditionFailure("The boards have every reading") }
        let watts: Double? = if case .reading(.watts(let shares, _)) = of.power { shares.totalWatts } else { nil }
        func fan(_ index: Int, _ fan: OverviewReading.Fan) -> FanReading {
            let low = 1_000, share = fan.share ?? 0
            return FanReading(name: "Fan \(index + 1)", rpm: fan.rpm, minRPM: low, maxRPM: share > 0 ? low + max(1, Int((Double(fan.rpm - low) / share).rounded())) : 4_900)
        }
        // The lowest and the highest of the day, whatever the time is now.
        let day = now.timeIntervalSince(Calendar.current.startOfDay(for: now))
        if let watts, case .reading(.watts(_, let range?)) = of.power {
            for (share, value) in [(1.05, watts), (0.7, range.range.lowerBound), (0.5, range.range.upperBound), (0.3, watts)] {
                coordinator.handleReadings([.power(Sample(
                    value: PowerSample(hasBattery: false, powerDrawWatts: value, systemWatts: value), timestamp: now.addingTimeInterval(-day * share - 1)))])
            }
        }
        if watts == nil {
            for step in 0..<60 {
                let share = Double(step) / 60, charge = share < 0.35 ? 62 + 36 * share / 0.35 : 98 - 20 * (share - 0.35) / 0.65
                coordinator.handleReadings([.power(Sample(
                    value: BatteryPanelTests.sample(share < 0.35 ? .charging : .battery, charge: charge), timestamp: now.addingTimeInterval(-day * (1 - share) - 1)))])
            }
        }
        for age in stride(from: 60, through: 0, by: -1) {
            let place = (1 - Double(age) / 60) * Double(cpu.minute.count - 1), index = min(cpu.minute.count - 2, Int(place)), share = place - Double(index)
            func value(_ load: OverviewReading.Load) -> Double {
                age == 0 ? load.percent : load.minute[index].value + (load.minute[index + 1].value - load.minute[index].value) * share
            }
            coordinator.handleReadings([
                .cpu(Sample(value: CutawayPanelTests.sample(
                    Array(repeating: value(cpu), count: 12), user: value(cpu) * 0.7, system: value(cpu) * 0.3), timestamp: now.addingTimeInterval(-Double(age)))),
                .gpu(Sample(value: GPUSample(utilization: value(gpu), tempCelsius: 45, powerWatts: gpu.watts), timestamp: now.addingTimeInterval(-Double(age)))),
            ])
        }
        let used = Double(memory.used)
        coordinator.handleReadings([
            .memory(Sample(value: MemorySample(
                total: memory.total, used: memory.used, free: memory.total - memory.used, wired: UInt64(used * 0.17), compressed: UInt64(used * 0.16), cached: 0,
                swapUsed: 0, pressure: .normal), timestamp: now)),
            .thermal(Sample(value: ThermalSample(
                sensors: CutawayHeatPanelTests.sensors([
                    (heat.part == "GPU" ? "GPU Cluster 1" : "CPU Performance Cluster 1", heat.celsius),
                    (heat.part == "GPU" ? "CPU Performance Cluster 1" : "GPU Cluster 1", heat.celsius - 7),
                ]), pressure: .nominal), timestamp: now)),
            .fan(Sample(value: FanSample(fans: fans.enumerated().map(fan)), timestamp: now)),
            .power(Sample(
                value: watts.map { PowerSample(hasBattery: false, powerDrawWatts: $0, systemWatts: $0) } ?? BatteryPanelTests.sample(.battery),
                timestamp: now)),
        ])
        if isNearlyFull {
            coordinator.activateAlert(.disk, since: now.addingTimeInterval(-200), isNewAlert: true, condition: "Samsung T7 is nearly full", detail: "")
        }
        return driver
    }
}
#endif
