#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// Whole Cutaway panels. A new panel adds one entry to `Panel.all`; the tests of the first part then cover it.
@MainActor
final class CutawayPanelTests: XCTestCase {

    /// A panel with the readings to draw it with.
    struct Panel {
        /// How much macOS reports.
        enum Readings: String, CaseIterable { case full, partial, none }

        let destination: PanelDestination
        var hasBattery = true
        let driver: @MainActor (Readings) -> InstrumentGalleryTelemetryDriver

        /// Overview has only one page.
        var tabs: [PopoverTab] { destination == .overview ? [.overview] : CutawayTabs.tabs(for: destination, hasBattery: hasBattery) }

        static let all = [Panel(destination: .category(.cpu)) { readings in
            switch readings {
            case .full: return CutawayPanelTests.board()
            // No kinds of core, no clock, no load, and no app was read.
            case .partial: return CutawayPanelTests.board(cores: [61, 58, 52, 49], isPartial: true)
            case .none: return CutawayShellTests.ShellState.missing.driver(for: .category(.cpu))
            }
        }, Panel(destination: .category(.memory)) { readings in
            switch readings {
            case .full: return MemoryGPUPanelTests.board()
            // No kinds of memory, no size of the swap, no pages, and no app was read.
            case .partial: return MemoryGPUPanelTests.board(memory: MemoryGPUPanelTests.memory(apps: 14, isPartial: true), hasApps: false)
            case .none: return CutawayShellTests.ShellState.missing.driver(for: .category(.memory))
            }
        }, Panel(destination: .category(.gpu)) { readings in
            switch readings {
            case .full: return MemoryGPUPanelTests.board()
            // No engines, no power, no device, and no app was read.
            case .partial: return MemoryGPUPanelTests.board(gpu: GPUSample(utilization: 22, tempCelsius: 51), hasApps: false)
            case .none: return CutawayShellTests.ShellState.missing.driver(for: .category(.gpu))
            }
        }, Panel(destination: .category(.thermal)) { CutawayHeatPanelTests.driver($0, for: .category(.thermal)) },
           Panel(destination: .category(.fan)) { CutawayHeatPanelTests.driver($0, for: .category(.fan)) },
           Panel(destination: .category(.network)) { NetworkDiskPanelTests.driver($0, for: .category(.network)) },
           Panel(destination: .category(.disk)) { NetworkDiskPanelTests.driver($0, for: .category(.disk)) },
           Panel(destination: .overview) { OverviewPanelTests.driver($0) }] + battery

        /// With and without a battery. Partial: no apps, no graphics, and a charger that says only how much arrives.
        static let battery = [Panel(destination: .category(.power)) { readings in
            switch readings {
            case .full: return BatteryPanelTests.board(.battery)
            case .partial: return BatteryPanelTests.board(.charging, isPartial: true)
            case .none: return CutawayShellTests.ShellState.missing.driver(for: .category(.power))
            }
        }, Panel(destination: .category(.power), hasBattery: false) { readings in
            switch readings {
            case .full: return BatteryPanelTests.board(.desktop)
            case .partial: return BatteryPanelTests.board(.desktop, isPartial: true)
            case .none:
                let driver = CutawayShellTests.ShellState.missing.driver(for: .category(.power))
                driver.coordinator.handleReadings([.power(Sample(value: PowerSample(hasBattery: false), timestamp: Date()))])
                return driver
            }
        }]

        @MainActor
        func view(_ driver: InstrumentGalleryTelemetryDriver, _ tab: PopoverTab) -> some View { CutawayShellTests.panel(destination, driver, tab: tab) }
    }

    // MARK: - Every panel

    func testEveryTabRendersWithFullPartialAndNoData() throws {
        for panel in Panel.all {
            for isDark in [false, true] {
                for tab in panel.tabs {
                    var seen: [Data] = []
                    for readings in Panel.Readings.allCases {
                        let name = "\(panel.destination.storageKey) \(tab) \(readings) dark \(isDark)"
                        let bitmap = try CutawayShellTests.bitmap(
                            panel.view(panel.driver(readings), tab), size: PanelLightArt.size, isDark: isDark, scale: 1, settle: 0.12)
                        let pixels = Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: bitmap.bytesPerRow * bitmap.pixelsHigh)
                        XCTAssertGreaterThan(Set(stride(from: 0, to: pixels.count - 4, by: 236).map { pixels[$0...($0 + 2)].map { $0 } }).count, 150, name)
                        XCTAssertFalse(seen.contains(pixels), "\(name) looks like other readings")
                        seen.append(pixels)
                    }
                }
            }
        }
    }

    /// Each tab says something of its own, and nothing waits to be built.
    func testNoTabIsAPlaceholder() async throws {
        for panel in Panel.all {
            for tab in panel.tabs {
                for readings in [Panel.Readings.full, .partial] {
                    let spoken = try await Self.spoken(panel.view(panel.driver(readings), tab), panel.destination)
                    XCTAssertFalse(spoken.contains { $0.contains("Not built yet") }, "\(panel.destination) \(tab)")
                    XCTAssertFalse(spoken.contains { $0.contains("nan") || $0.contains("nil") || $0.contains("inf%") }, "\(tab): \(spoken)")
                }
            }
        }
    }

    /// Without a new reading nothing is drawn, on every tab.
    func testNothingIsDrawnBetweenReadings() throws {
        for panel in Panel.all {
            for tab in panel.tabs {
                let window = Self.window(panel.view(panel.driver(.full), tab))
                defer { window.contentView = nil; window.close() }
                PictureCostTests.pause(0.8)
                let before = Self.drawings(in: window)
                PictureCostTests.pause(1.5)
                XCTAssertEqual(Self.drawings(in: window), before, "\(panel.destination) \(tab)")
            }
        }
    }

    // MARK: - CPU: one moment, one truth

    private static let cpu = PanelDestination.category(.cpu)

    /// The number at the top, the bar, the shares, the clusters, the rows and the table say the same.
    func testEveryPartShowsTheSameReading() throws {
        let driver = Self.board(), coordinator = driver.coordinator
        let chip = ChipFeed(coordinator: coordinator), details = CPUDetailsFeed(coordinator: coordinator)
        let now = CPUMinuteFeed(coordinator: coordinator, preferences: driver.preferences), table = AppTableFeed(reading: .cpu, coordinator: coordinator)
        let frame = PanelFeed(destination: Self.cpu, coordinator: coordinator, preferences: driver.preferences)
        func bar() -> String? { frame.bar.items.first { $0.destination == Self.cpu }?.text }

        func check(_ total: String, file: StaticString = #filePath, line: UInt = #line) throws {
            let reading = try XCTUnwrap(chip.reading), detail = try XCTUnwrap(details.reading), shares = try XCTUnwrap(detail.shares)
            XCTAssertEqual(ChipReading.whole(reading.totalPercent), total, file: file, line: line)
            XCTAssertEqual(bar(), total + "%", file: file, line: line)
            XCTAssertEqual("\(shares.apps + shares.macOS)", total, file: file, line: line)
            XCTAssertEqual(detail.cores.map(\.percent), reading.cores.map { ChipReading.whole($0.percent) + "%" }, file: file, line: line)
            let minute = try XCTUnwrap(now.minute), listed = table.order.rows(matching: "")
            for (index, row) in minute.rows.enumerated() where !row.isEverythingElse {
                let app = try XCTUnwrap(listed.first { $0.app.id == row.id }?.app)
                XCTAssertEqual(try XCTUnwrap(minute.value(index, at: nil)), app.cpuPercent, accuracy: 0.01, row.name, file: file, line: line)
            }
        }
        try check("34")
        let minute = try XCTUnwrap(now.minute)
        XCTAssertEqual(minute.rows.map(\.name), ["Xcode", "WindowServer", "Safari", "Everything else"])
        XCTAssertEqual(minute.rows.map(\.note), ["14 processes", "part of macOS", "23 processes", nil])
        XCTAssertEqual(minute.rows.indices.map { minute.value($0, at: nil).map(CPUNow.text) }, ["182%", "46%", "38%", "142%"])
        // 100% is one core: together they are the number at the top.
        XCTAssertEqual((minute.moments.last?.total ?? 0) / 12, 34, accuracy: 0.01)
        XCTAssertEqual(minute.change(0), 91)
        XCTAssertEqual(CPUAppRow.parts(minute, 0, at: nil).map(\.text), ["+91", "182%"])

        // Half a percent once rounded up in one place and down in another.
        coordinator.handleReadings([.cpu(Sample(value: Self.sample([34.5, 34.5], user: 24.5, system: 10), timestamp: Date().addingTimeInterval(1)))])
        PictureCostTests.pause(0.1)
        try check("35")
    }

    func testAChangeThatIsNotKnownIsNotShown() throws {
        let driver = Self.board(seconds: 20)
        let minute = try XCTUnwrap(CPUMinuteFeed(coordinator: driver.coordinator, preferences: driver.preferences).minute)
        XCTAssertNil(minute.before)
        XCTAssertEqual(CPUAppRow.parts(minute, 0, at: nil).map(\.text), ["182%"])
    }

    /// While iStats was paused nothing was read, so the chart has a gap there and never a number.
    func testAPauseIsAGap() throws {
        let driver = Self.board(skipping: 20...40)
        let minute = try XCTUnwrap(CPUMinuteFeed(coordinator: driver.coordinator, preferences: driver.preferences).minute)
        XCTAssertEqual(minute.drawn.count, minute.moments.count + 1)
        XCTAssertEqual(StackedCurve(moments: minute.drawn, longestGap: CPUMinute.longestGap).runs.count, 2)
        XCTAssertTrue(minute.moments.allSatisfy { $0.total.isFinite })
    }

    // MARK: - CPU: pointing

    /// Moving the pointer changes the rows and the time, and draws neither the picture, the frame, the chart nor the card.
    func testPointingChangesOnlyTheNumbers() throws {
        final class Counter { var count = 0 }
        let driver = Self.board(), pictures = Counter(), cards = Counter()
        let panel = CutawayPanel(
            destination: Self.cpu, rememberLastTab: false, coordinator: driver.coordinator, preferences: driver.preferences
        ) { stage in
            let _ = pictures.count += 1
            ChipPanelPicture(stage: stage, coordinator: driver.coordinator)
        } cards: { tab, moment in
            let _ = cards.count += 1
            CPUCards(tab: tab, moment: moment, coordinator: driver.coordinator, preferences: driver.preferences)
        }
        let window = Self.window(panel)
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.8)
        let pointer = try XCTUnwrap(DrawingGallery.views(ChartPointerView.self, in: window.contentView).first)
        func texts() -> [String] { DrawingGallery.views(ChartNumbersView.self, in: window.contentView).map(\.text) }
        let resting = ["Now", "+91 182%", "46%", "38%", "142%"]
        XCTAssertEqual(texts().map { $0.replacingOccurrences(of: #"^[+−]\d+ (?!182)"#, with: "", options: .regularExpression) }, resting)

        let before = Self.drawings(in: window) + [pictures.count, cards.count]
        let still = try CutawayChartTests.data(DrawingGallery.image(of: window, scale: 1))
        for step in 1...24 {
            pointer.point(atX: CGFloat(step) * 15)
            PictureCostTests.pause(0.01)
        }
        pointer.point(atX: StackedMinute.size.width / 2)
        PictureCostTests.pause(0.05)
        XCTAssertEqual(Self.drawings(in: window) + [pictures.count, cards.count], before)
        XCTAssertNotEqual(try CutawayChartTests.data(DrawingGallery.image(of: window, scale: 1)), still, "The pointer shows")

        // The rows are those of the moment under the pointer, and without a change.
        let minute = try XCTUnwrap(CPUMinuteFeed(coordinator: driver.coordinator, preferences: driver.preferences).minute)
        let moment = try XCTUnwrap(pointer.target?.scrub.model.moment)
        XCTAssertEqual(texts(), ["30 s ago"] + minute.rows.indices.map { minute.value($0, at: moment).map(CPUNow.text) ?? "—" })
        pointer.leave()
        PictureCostTests.pause(0.05)
        XCTAssertEqual(texts().first, "Now")
    }

    // MARK: - CPU: the chip

    func testArrowKeysChooseACore() throws {
        final class Chosen: ObservableObject { @Published var core = 0 }
        struct Chip: View {
            @ObservedObject var chosen: Chosen
            var body: some View { ChipPicture(reading: PictureCostTests.reading(tick: 3, cores: 12, efficiency: 6), selected: $chosen.core, cache: PictureCache()) }
        }
        let chosen = Chosen(), window = PictureCostTests.window(Chip(chosen: chosen))
        defer { window.close() }
        PictureCostTests.pause(0.5)
        let keys = try XCTUnwrap(DrawingGallery.views(ChipKeys.KeyView.self, in: window.contentView).first)
        XCTAssertTrue(keys.acceptsFirstResponder)
        func press(_ key: Int, _ code: UInt16) throws {
            keys.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: String(UnicodeScalar(key)!), charactersIgnoringModifiers: String(UnicodeScalar(key)!), isARepeat: false, keyCode: code)))
            PictureCostTests.pause(0.05)
        }
        for (key, code, core) in [
            (NSRightArrowFunctionKey, 124, 1), (NSRightArrowFunctionKey, 124, 6), (NSDownArrowFunctionKey, 125, 9),
            (NSRightArrowFunctionKey, 124, 10), (NSUpArrowFunctionKey, 126, 7), (NSLeftArrowFunctionKey, 123, 6), (NSUpArrowFunctionKey, 126, 6),
        ] as [(Int, UInt16, Int)] {
            try press(key, code)
            XCTAssertEqual(chosen.core, core)
        }
    }

    func testVoiceOverReadsThePanelInOrder() async throws {
        let now = try await Self.spoken(CutawayShellTests.panel(Self.cpu, Self.board()), Self.cpu)
        var last = -1
        for text in [
            "CPU, 34 percent. Xcode", "Efficiency", "Efficiency core 1, 61 percent at 2.1 GHz", "Efficiency core 2, 58 percent", "Efficiency core 6, 45 percent",
            "Performance", "Performance core 7, 38 percent", "Performance core 12, 3 percent", "CPU use of the apps over the last minute", "Xcode, 14 processes, 182%, 91 more than a minute ago",
            "Everything else, 142%",
        ] {
            let index = now.indices.first { $0 > last && now[$0].hasPrefix(text) }
            XCTAssertNotNil(index, "\(text) is missing after \(last) in \(now)")
            last = index ?? last
        }
        let details = try await Self.spoken(CutawayShellTests.panel(Self.cpu, Self.board(), tab: .detail), Self.cpu)
        for text in ["What the work is", "Waiting line", "Work for about 4 of 12 cores. Nothing has to wait.", "Clusters", "Performance core 12, 3%"] {
            XCTAssertTrue(details.contains { $0.hasPrefix(text) }, "\(text) is missing in \(details)")
        }
    }

    // MARK: - CPU: what macOS leaves out

    func testDetailsLeaveOutWhatIsNotKnown() throws {
        func details(_ sample: CPUSample) -> CPUDetailsReading { CPUDetailsReading(Sample(value: sample), history: [Sample(value: sample)]) }
        let full = details(Self.sample(Self.boardCores, user: 24, system: 10))
        XCTAssertEqual(full.clusters.map(\.name), ["Efficiency, 6 cores", "Performance, 6 cores"])
        XCTAssertEqual(full.clusters.map(\.value), ["52% at 2.1 GHz", "16% at 3.4 GHz"])
        let slow = details(Self.sample(Self.boardCores, user: 24, system: 10, hasClock: false))
        XCTAssertEqual(slow.clusters.map(\.value), ["52%", "16%"])
        let plain = details(Self.sample([61, 58, 52, 49], user: 24, system: 10, isPartial: true))
        XCTAssertTrue(plain.clusters.isEmpty)
        XCTAssertNil(plain.load)
        XCTAssertEqual(plain.cores.map(\.name), ["1", "2", "3", "4"])
    }

    // MARK: - CPU: against `top`

    /// The readings behind the panel and `top` over the same 10 seconds. `ISTATS_TOP=1`, on the real Mac.
    /// Prints numbers without the names of the apps.
    func testReadingsAgreeWithTop() async throws {
        guard ProcessInfo.processInfo.environment["ISTATS_TOP"] != nil else { throw XCTSkip("Set ISTATS_TOP=1") }
        let (cpu, apps, text) = try await Task.detached {
            let processor = CPUSampler(), processes = ProcessSampler()
            // The first look of `top` ends its first list, the second one comes 10 seconds later.
            let top = Process(), pipe = Pipe()
            top.executableURL = URL(fileURLWithPath: "/usr/bin/top")
            top.arguments = ["-l", "2", "-s", "10", "-stats", "pid,cpu"]
            top.standardOutput = pipe
            try top.run()
            try await Task.sleep(nanoseconds: 700_000_000)
            _ = try processor.sample()
            _ = processes.sample()
            try await Task.sleep(nanoseconds: 10_000_000_000)
            let result = (try processor.sample(), processes.sample().apps)
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            top.waitUntilExit()
            return (result.0, result.1, text)
        }.value
        let second = try XCTUnwrap(text.components(separatedBy: "Processes: ").last).split(separator: "\n")
        let usage = try XCTUnwrap(second.first { $0.hasPrefix("CPU usage") })
        let shares = usage.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        XCTAssertEqual(shares.count, 3)
        print(String(format: "TOP total %.1f (top %.1f), apps %.1f (%.1f), macOS %.1f (%.1f)", cpu.totalUsage, 100 - shares[2], cpu.user, shares[0], cpu.system, shares[1]))
        XCTAssertEqual(cpu.totalUsage, 100 - shares[2], accuracy: 3)
        var listed: [Int32: Double] = [:]
        for line in second {
            let words = line.split(separator: " ")
            if words.count == 2, let pid = Int32(words[0].filter(\.isNumber)), let value = Double(words[1]) { listed[pid] = value }
        }
        for (index, app) in apps.sorted(by: { $0.cpuPercent > $1.cpuPercent }).prefix(5).enumerated() {
            let expected = app.parts.reduce(0) { $0 + (listed[$1.pid] ?? 0) }
            print(String(format: "TOP app %d: %.1f (top %.1f), %d processes", index + 1, app.cpuPercent, expected, app.parts.count))
            XCTAssertEqual(app.cpuPercent, expected, accuracy: 5)
        }
    }

    // MARK: - Pictures to look at

    /// Writes PNG files of the CPU panel to the folder in `ISTATS_PANEL_DIR`, with the readings of the boards.
    func testWritesTheCPUPanel() throws {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_PANEL_DIR"] else { throw XCTSkip("Set ISTATS_PANEL_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for isDark in [false, true] {
            func write(_ name: String, _ driver: InstrumentGalleryTelemetryDriver, _ tab: PopoverTab = .overview, height: CGFloat = 788) throws {
                try CutawayShellTests.write(
                    CutawayShellTests.panel(Self.cpu, driver, tab: tab), size: CGSize(width: 420, height: height), isDark: isDark,
                    to: URL(fileURLWithPath: folder).appendingPathComponent("A-CPU\(name)\(isDark ? "-Dark" : "").png"))
            }
            func paused(_ driver: InstrumentGalleryTelemetryDriver) -> InstrumentGalleryTelemetryDriver {
                driver.coordinator.setSamplingPaused(true)
                return driver
            }
            for (name, tab) in [("-Now", PopoverTab.overview), ("-Apps", .apps), ("-Details", .detail), ("-History", .history)] {
                try write(name, Self.board(), tab)
                try write("-Paused\(name)", paused(Self.board()), tab)
            }
            try write("-First", CutawayShellTests.ShellState.first.driver(for: Self.cpu))
            try write("-Off", CutawayShellTests.ShellState.off.driver(for: Self.cpu))
            try write("-Missing", CutawayShellTests.ShellState.missing.driver(for: Self.cpu))
            try write("-NoApps", Self.board(hasApps: false))
            try write("-NoApps-Paused", paused(Self.board(hasApps: false)))
            for (cores, efficiency) in [(4, 0), (8, 4), (24, 8), (32, 8)] {
                let values = (0..<cores).map { $0 < efficiency ? 52 - 3 * Double($0) : max(4, 96 - 5 * Double($0 - efficiency)) }
                for (name, tab) in [("-Now", PopoverTab.overview), ("-Details", .detail)] {
                    try write("-\(cores)\(name)", Self.board(cores: values, efficiency: efficiency, isPartial: efficiency == 0), tab)
                }
            }
            for height in [700, 560] as [CGFloat] {
                try write("-Now-\(Int(height))", Self.board(), height: height)
                try write("-Details-\(Int(height))", Self.board(), .detail, height: height)
            }
        }
    }

    // MARK: - Helpers

    static func window(_ view: some View) -> NSWindow {
        DrawingGallery.window(view, size: CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight), isDark: false, scale: 1)
    }

    /// How often each layer of the picture and the charts, and each fixed picture, was drawn.
    static func drawings(in window: NSWindow) -> [Int] {
        DrawingGallery.views(NSView.self, in: window.contentView).compactMap { ($0 as? any CountedLiveLayer)?.changeCount }
            + DrawingGallery.views(KeptImageView.self, in: window.contentView).map(\.changeCount)
    }

    static func spoken(_ view: some View, _ destination: PanelDestination, pressing: String? = nil) async throws -> [String] {
        let item = GalleryCase(name: "panel", board: "") { _ in AnyView(view) }
        let part = GalleryPart(name: "panel", destination: destination, size: CGSize(width: 420, height: 788), cases: [item])
        return try await CutawayPartTests.spoken(item, of: part, pressing: pressing)
    }

    static let boardCores: [Double] = [61, 58, 52, 49, 47, 45, 38, 24, 14, 10, 7, 3]

    static func sample(
        _ cores: [Double], efficiency: Int = 6, user: Double, system: Double, isPartial: Bool = false, hasClock: Bool = true
    ) -> CPUSample {
        let total = cores.reduce(0, +) / Double(cores.count)
        return CPUSample(
            totalUsage: total, perCore: cores, user: user, system: system, idle: 100 - total,
            loadAverage: isPartial ? nil : LoadAverage(oneMinute: 4.21, fiveMinute: 3.87, fifteenMinute: 3.4),
            efficiencyCoreCount: isPartial ? nil : efficiency, performanceCoreCount: isPartial ? nil : cores.count - efficiency,
            performanceClockHz: isPartial || !hasClock ? nil : 3_400_000_000, efficiencyClockHz: isPartial || !hasClock ? nil : 2_100_000_000)
    }

    /// The readings of the board `A-CPU`, growing over the last minute, all of them invented.
    /// - Parameter seconds: How long iStats has been running.
    static func board(
        cores: [Double] = boardCores, efficiency: Int = 6, isPartial: Bool = false, hasApps: Bool? = nil, seconds: Int = 90,
        skipping: ClosedRange<Int>? = nil
    ) -> InstrumentGalleryTelemetryDriver {
        let now = Date()
        // Readings for the bottom bar, from before those that count.
        let driver = InstrumentGalleryTelemetryDriver(referenceDate: now.addingTimeInterval(-Double(seconds) - 20), seedSampleCount: 20)
        driver.preferences.byteUnitStandard = .si
        let coordinator = driver.coordinator
        // A panel asks for readings, and those must not be of this Mac.
        coordinator.samplesProcessesOnDemand = false
        let ages = stride(from: seconds, through: 0, by: -1).filter { skipping?.contains($0) != true }
        func busy(_ age: Int) -> Double {
            let x = 1 - Double(age) / 60
            return age >= 58 ? 0.5 : 1 - 0.5 * exp(-pow((x + 0.05) / 0.3, 2)) + 0.3 * exp(-pow((x - 0.42) / 0.13, 2)) * (1 - x)
        }
        coordinator.handleReadings(ages.map { age in
            let share = busy(age), values = cores.enumerated().map { core, value in
                age == 0 ? value : min(100, value * share * (1 + 0.12 * sin(Double(age) / 6 + Double(core))))
            }
            let total = values.reduce(0, +) / Double(values.count)
            return .cpu(Sample(
                value: Self.sample(values, efficiency: efficiency, user: total * 24 / 34, system: total * 10 / 34, isPartial: isPartial),
                timestamp: now.addingTimeInterval(-Double(age))))
        })
        let icons = FileManager.default.temporaryDirectory.appendingPathComponent("istats-panel-icons")
        let apps = CutawayAppTests.boardApps(at: now).map { app in
            AppUsage(
                id: app.id, name: app.name, bundleID: app.bundleID,
                appPath: app.name == "WindowServer" ? nil : try? CutawayAppTests.inventedIcon(app.name, in: icons), mainPID: app.mainPID,
                startDate: app.startDate, owner: app.owner, parts: app.parts)
        }
        if hasApps ?? !isPartial {
            coordinator.recordAppsForTesting(ages.filter { $0.isMultiple(of: 2) }.map { age in
                (now.addingTimeInterval(-Double(age)), apps.map { app in
                    AppUsage(
                        id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.appPath, mainPID: app.mainPID, startDate: app.startDate,
                        owner: app.owner, parts: app.parts.map {
                            .init(pid: $0.pid, name: $0.name, startDate: $0.startDate, cpuPercent: $0.cpuPercent * (age == 0 ? 1 : busy(age)))
                        })
                })
            }, seconds: 1)
            coordinator.updateProcessesForTesting(ProcessSample(skippedCount: 12, apps: apps))
        }
        return driver
    }
}
#endif
