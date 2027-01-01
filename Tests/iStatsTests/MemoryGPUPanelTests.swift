#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// The Memory and GPU panels (task 10.13). `CutawayPanelTests` has the checks that hold for every panel.
@MainActor
final class MemoryGPUPanelTests: XCTestCase {
    private static let memoryPanel = PanelDestination.category(.memory), gpuPanel = PanelDestination.category(.gpu)

    // MARK: - One moment, one truth

    /// The picture, the bar, the note of the card, the blocks, the table and Details say the same.
    func testEveryPartOfMemoryShowsTheSameReading() throws {
        let driver = Self.board(), coordinator = driver.coordinator
        let picture = MemoryFeed(coordinator: coordinator), now = MemoryNowFeed(coordinator: coordinator)
        let details = MemoryDetailsFeed(coordinator: coordinator, preferences: driver.preferences), table = AppTableFeed(reading: .memory, coordinator: coordinator)
        let frame = PanelFeed(destination: Self.memoryPanel, coordinator: coordinator, preferences: driver.preferences)
        func check(_ used: String, _ percent: String, _ apps: String, line: UInt = #line) throws {
            let reading = try XCTUnwrap(picture.reading), filling = try XCTUnwrap(now.filling), hour = try XCTUnwrap(now.hour)
            XCTAssertEqual(MemoryReading.text(reading.used), used, line: line)
            XCTAssertEqual(frame.bar.items.first { $0.destination == Self.memoryPanel }?.text, percent, line: line)
            XCTAssertEqual("\(Int((hour.points.last?.value ?? 0).rounded()))%", percent, line: line)
            XCTAssertEqual(now.filling?.total, apps, line: line)
            XCTAssertEqual(reading.cells?[.apps].map { MemoryReading.text($0.bytes) }, apps, line: line)
            XCTAssertEqual(details.reading?.rows.first?.value, reading.cells?[.wired].map { MemoryReading.text($0.bytes) }, line: line)
            for block in filling.blocks where !block.isOthers {
                let app = try XCTUnwrap(table.order.rows(matching: "").first { $0.app.id == block.id }?.app)
                XCTAssertEqual(block.value, AppText.value(Double(app.memoryBytes), of: .memory, width: .column), block.name, line: line)
            }
        }
        try check("23.4 GB", "65%", "15.8 GB")
        let blocks = try XCTUnwrap(now.filling).blocks
        XCTAssertEqual(blocks.prefix(4).map(\.name), ["Xcode", "Safari", "Figma", "Slack"])
        XCTAssertEqual(blocks.prefix(4).map(\.value), ["6.2 GB", "3.1 GB", "2.4 GB", "1.3 GB"])
        XCTAssertEqual(blocks.last?.name, "Others")
        coordinator.handleReadings([.memory(Sample(value: Self.memory(apps: 16.9), timestamp: Date().addingTimeInterval(1)))])
        PictureCostTests.pause(0.1)
        try check("24.5 GB", "68%", "16.9 GB")
    }

    func testEveryPartOfTheGPUShowsTheSameReading() throws {
        let driver = Self.board(), coordinator = driver.coordinator
        let picture = GPUFeed(coordinator: coordinator, preferences: driver.preferences), now = GPUNowFeed(coordinator: coordinator)
        let details = GPUDetailsFeed(coordinator: coordinator), table = AppTableFeed(reading: .graphics, coordinator: coordinator)
        let frame = PanelFeed(destination: Self.gpuPanel, coordinator: coordinator, preferences: driver.preferences)
        func check(_ load: String, _ memory: String, line: UInt = #line) throws {
            let reading = try XCTUnwrap(picture.reading)
            XCTAssertEqual(reading.percent.map { ChipReading.whole($0) + "%" }, load, line: line)
            XCTAssertEqual(frame.bar.items.first { $0.destination == Self.gpuPanel }?.text, load, line: line)
            XCTAssertEqual(details.reading?.engines.map(\.value), [reading.percent, reading.renderer, reading.tiler].map { ChipReading.whole($0 ?? -1) + "%" }, line: line)
            XCTAssertEqual(reading.memory, memory, line: line)
            XCTAssertEqual(now.chip?.memory, memory, line: line)
            for row in try XCTUnwrap(now.minute).rows {
                let app = try XCTUnwrap(table.order.rows(matching: "").first { $0.app.id == row.id }?.app)
                XCTAssertEqual(row.text, AppText.value(app.gpuPercent, of: .graphics), row.name, line: line)
                XCTAssertEqual(row.points.last?.value, row.value, line: line)
            }
        }
        try check("22%", "2.1 of 27 GB")
        XCTAssertEqual(now.minute?.rows.map(\.name), ["Figma", "WindowServer", "Safari"])
        XCTAssertEqual(now.minute?.rows.map(\.text), ["12%", "7%", "3%"])
        coordinator.handleReadings([.gpu(Sample(value: Self.gpu(load: 40.5, memory: 3), timestamp: Date().addingTimeInterval(1)))])
        PictureCostTests.pause(0.1)
        try check("41%", "3.0 of 27 GB")
    }

    // MARK: - Memory: pressure

    func testTheHourSaysWhenMemoryWasTight() throws {
        let hour = try XCTUnwrap(MemoryNowFeed(coordinator: Self.board().coordinator).hour)
        XCTAssertEqual(hour.tight.count, 1)
        XCTAssertTrue(hour.caption.hasPrefix("Normal now. Tight for 4 minutes at "), hour.caption)
        XCTAssertGreaterThan(hour.points.count, 58)
        XCTAssertEqual(hour.points.last?.timestamp, hour.end)
    }

    /// Four minutes are four minutes at every second of the clock, also while they are still going on.
    @MainActor
    func testTheLengthDoesNotDependOnTheTimeOfDay() {
        for shift in 0..<60 {
            for (ago, now, text) in [(1_500.0, MemoryPressure.normal, "Normal now. Tight for 4 minutes at then."), (0, .warning, "Tight now, for 4 minutes.")] {
                let end = 1_800_000_000 + Double(shift)
                var minutes = MinuteSeries(), last: ChartPoint?
                for age in stride(from: 3_600.0, through: 0, by: -5) {
                    let isTight = age >= ago && age < ago + 240
                    minutes.add(timestamp: end - age, value: isTight ? 1 : 0)
                    last = ChartPoint(timestamp: end - age, value: isTight ? 1 : 0)
                }
                let levels = HistorySeries.minutes(
                    minutes.buckets(duration: 3_780, bucketWidth: 60, referenceDate: Date(timeIntervalSince1970: end)), latest: last)
                XCTAssertEqual(MemoryHour(points: levels, levels: levels, now: now, end: end) { _ in "then" }.caption, text, "\(shift) s past the minute")
            }
        }
    }

    /// Swap in use at normal pressure is ordinary (ADR 0016): no word about it, no amber, no alert strip.
    func testSwapAtNormalPressureIsNoWarning() throws {
        let gigabyte = 1_073_741_824.0
        let sample = Self.memory(swap: 9 * gigabyte, of: 10 * gigabyte)
        let driver = Self.board(memory: sample, isTight: false), coordinator = driver.coordinator
        let hour = try XCTUnwrap(MemoryNowFeed(coordinator: coordinator).hour)
        XCTAssertEqual(hour.tight, [])
        XCTAssertEqual(hour.caption, "Normal for the last hour.")
        XCTAssertEqual(MemoryFeed(coordinator: coordinator).reading?.sentence, "Pressure is normal. In use, out of 36 GB.")
        XCTAssertNil(PanelFeed(destination: Self.memoryPanel, coordinator: coordinator, preferences: driver.preferences).state.strip)
        XCTAssertEqual(MemoryDetailsReading(sample, standard: .si).swap, "9.0 of 10.0 GB")
    }

    /// Moving the pointer changes the note of the card and draws nothing.
    func testPointingAtThePressureChangesOnlyTheNote() throws {
        let driver = Self.board()
        let window = CutawayPanelTests.window(CutawayShellTests.panel(Self.memoryPanel, driver))
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.8)
        let pointer = try XCTUnwrap(DrawingGallery.views(ChartPointerView.self, in: window.contentView).first)
        func note() -> [String] { DrawingGallery.views(ChartNumbersView.self, in: window.contentView).map(\.text) }
        XCTAssertEqual(note(), ["Last hour"])
        let before = CutawayPanelTests.drawings(in: window)
        for step in 1...24 {
            pointer.point(atX: CGFloat(step) * 15)
            PictureCostTests.pause(0.01)
        }
        pointer.point(atX: PressureLine.size.width / 2)
        PictureCostTests.pause(0.05)
        XCTAssertEqual(CutawayPanelTests.drawings(in: window), before)
        XCTAssertNotNil(try XCTUnwrap(note().first).range(of: #"^(29|30|31) min ago \d+%$"#, options: .regularExpression), "\(note())")
        pointer.leave()
        PictureCostTests.pause(0.05)
        XCTAssertEqual(note(), ["Last hour"])
    }

    // MARK: - Memory: what fills it

    /// Photos was opened 26 minutes ago and filled its memory then. Safari grew.
    func testOnlyRealGrowthHasABadge() throws {
        let filling = try XCTUnwrap(MemoryNowFeed(coordinator: Self.board().coordinator).filling)
        XCTAssertEqual(filling.blocks.filter { $0.badge != nil }.map(\.name), ["Safari"])
        XCTAssertEqual(filling.blocks.first { $0.name == "Safari" }?.badge, "+0.8")
        XCTAssertEqual(filling.sentence, "Safari grew by 0.8 GB in the last hour. The rest held steady.")
        XCTAssertGreaterThan(filling.line.count, 50)
    }

    func testBlocksFillTheCardAndHoldTheirWords() throws {
        let now = Date(), size = MemoryFilling.size
        for apps in [
            CutawayAppTests.boardApps(at: now), Array(CutawayAppTests.boardApps(at: now).prefix(1)), Array(CutawayAppTests.boardApps(at: now).prefix(2)),
            (0..<40).map { Self.app("App \($0)", gigabytes: 4 / Double($0 + 1)) }, (0..<30).map { Self.app("App \($0)", gigabytes: 0.4) },
        ] {
            let used = apps.reduce(0) { $0 + $1.memoryBytes }
            for total in [used, used + 3 << 30, nil] as [UInt64?] {
                let blocks = try XCTUnwrap(MemoryFilling(apps: apps, total: total, grown: [:], watched: 0, end: 0) { _ in [] }).blocks
                XCTAssertEqual(blocks.map { ($0.frame.width + 4) * ($0.frame.height + 4) }.reduce(0, +), (size.width + 4) * (size.height + 4), accuracy: 0.5)
                for block in blocks {
                    XCTAssertTrue(CGRect(origin: .zero, size: size).contains(block.frame), block.name)
                    XCTAssertGreaterThanOrEqual(block.frame.width, 87)
                    XCTAssertGreaterThanOrEqual(block.frame.height, 35)
                }
                XCTAssertLessThanOrEqual(blocks.filter(\.isOthers).count, 1)
            }
        }
        XCTAssertNil(MemoryFilling(apps: [], total: 5, grown: [:], watched: 0, end: 0) { _ in [] })
    }

    /// Compressed memory and swap count for an app, but not as memory of the apps.
    func testAppsThatAddUpToMoreAreExplained() throws {
        let apps = [Self.app("Ant", gigabytes: 9), Self.app("Bee", gigabytes: 4)]
        let filling = try XCTUnwrap(MemoryFilling(apps: apps, total: 8 << 30, grown: [:], watched: 3600, end: 0) { _ in [] })
        XCTAssertEqual(filling.sentence, "No app grew much in the last hour. The 13.0 GB include what is compressed or on the SSD.")
        XCTAssertEqual(filling.total, "13.0 GB", "the heading counts what the blocks show")
        XCTAssertEqual(filling.blocks.map(\.value), ["9.0 GB", "4.0 GB"])
    }

    // MARK: - Memory: choosing a kind

    func testArrowKeysChooseAKindOfMemory() throws {
        final class Chosen: ObservableObject { @Published var kind: MemoryCells.Kind? }
        struct Picture: View {
            @ObservedObject var chosen: Chosen
            var body: some View { MemoryPicture(reading: MemoryReading(MemoryGPUPanelTests.memory()), selected: $chosen.kind, cache: PictureCache()) }
        }
        let chosen = Chosen(), window = PictureCostTests.window(Picture(chosen: chosen))
        defer { window.close() }
        PictureCostTests.pause(0.5)
        let keys = try XCTUnwrap(DrawingGallery.views(MemoryKeys.KeyView.self, in: window.contentView).first)
        XCTAssertTrue(keys.acceptsFirstResponder)
        for (key, code, kind) in [
            (NSRightArrowFunctionKey, 124, .apps), (NSRightArrowFunctionKey, 124, .wired), (NSDownArrowFunctionKey, 125, .free),
            (NSLeftArrowFunctionKey, 123, .cached), (NSLeftArrowFunctionKey, 123, .cached), (NSUpArrowFunctionKey, 126, .apps),
            (NSUpArrowFunctionKey, 126, .apps), (NSRightArrowFunctionKey, 124, .wired), (NSRightArrowFunctionKey, 124, .compressed),
            // "In total" shows all kinds alike.
            (NSDownArrowFunctionKey, 125, nil), (NSUpArrowFunctionKey, 126, .compressed),
        ] as [(Int, UInt16, MemoryCells.Kind?)] {
            keys.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: String(UnicodeScalar(key)!), charactersIgnoringModifiers: String(UnicodeScalar(key)!), isARepeat: false, keyCode: code)))
            PictureCostTests.pause(0.05)
            XCTAssertEqual(chosen.kind, kind)
        }
    }

    // MARK: - VoiceOver

    private func expect(_ texts: [String], in spoken: [String], line: UInt = #line) {
        var last = -1
        for text in texts {
            let index = spoken.indices.first { $0 > last && spoken[$0].hasPrefix(text) }
            XCTAssertNotNil(index, "\(text) is missing after \(last) in \(spoken)", line: line)
            last = index ?? last
        }
    }

    func testVoiceOverReadsMemoryInOrder() async throws {
        expect([
            "Memory, 23.4 GB. Pressure is normal.", "Apps, 15.8 GB", "Free, 4.5 GB", "In total, 36 GB", "Pressure", "Memory in use over the last hour, from ",
            "now 65%", "Normal now. Tight for 4 minutes", "What is filling it", "Xcode, 6.2 GB", "Safari, 3.1 GB. Safari grew by 0.8 GB in the last hour.", "Figma, 2.4 GB",
            "Others, ", "Safari grew by 0.8 GB",
        ], in: try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.memoryPanel, Self.board()), Self.memoryPanel))
        expect([
            "Swap", "0.6 of 2.0 GB", "0 KB/s to the SSD, 12 KB/s back to memory", "How memory is held", "Wired", "Wired, 3.9 GB",
            "Compressed, 3.7 GB", "Active pages, 14.2 GB", "Inactive pages, 13.6 GB",
        ], in: try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.memoryPanel, Self.board(), tab: .detail), Self.memoryPanel))
    }

    func testVoiceOverReadsTheGPUInOrder() async throws {
        expect([
            "GPU, 22 percent.", "Tiler", "Memory, 2.1 of 27 GB", "Who is drawing", "Figma, 12% of the GPU", "WindowServer, 7% of the GPU", "Safari, 3% of the GPU",
            "Graphics memory", "2.1 of 27 GB",
        ], in: try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.gpuPanel, Self.board()), Self.gpuPanel))
        expect([
            "Engines", "Whole chip, 22%", "Renderer, 19%", "Tiler, 8%", "This GPU", "Metal device, Example GPU", "Copy Metal device", "Cores, 18", "Memory, Unified",
            "Displays, Built-in, Desk Display", "Driver resets, None",
        ], in: try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.gpuPanel, Self.board(), tab: .detail), Self.gpuPanel))
    }

    // MARK: - Opening an app

    /// A block and a row open the card of their app, and all others open the Apps tab.
    func testBlocksAndRowsOpenTheirApp() async throws {
        for (panel, label, app) in [(Self.memoryPanel, "Safari, 3.1 GB", "Safari"), (Self.gpuPanel, "Figma, 12% of the GPU", "Figma")] {
            let before = try await CutawayPanelTests.spoken(CutawayShellTests.panel(panel, Self.board()), panel)
            let after = try await CutawayPanelTests.spoken(CutawayShellTests.panel(panel, Self.board()), panel, pressing: label)
            XCTAssertFalse(before.contains { $0.hasPrefix("Quit") })
            XCTAssertTrue(after.contains { $0.hasPrefix("Quit") } && after.contains(app), "\(after)")
        }
        let apps = try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.memoryPanel, Self.board()), Self.memoryPanel, pressing: "Others, ")
        XCTAssertTrue(apps.contains { $0.hasPrefix("Helpers are counted") }, "\(apps)")
    }

    // MARK: - What macOS leaves out

    func testDetailsLeaveOutWhatIsNotKnown() {
        let part = MemoryDetailsReading(Self.memory(isPartial: true), standard: .si)
        XCTAssertEqual(part.rows.map(\.name), ["Wired", "Compressed"])
        XCTAssertEqual(part.swap, "614 MB")
        XCTAssertEqual(part.swapShare, 0)
        XCTAssertNil(part.out)
        XCTAssertEqual(MemoryDetailsReading.swap(0, of: 0), "Not in use")
        XCTAssertEqual(MemoryDetailsReading.swap(200 << 20, of: 2 << 30), "0.2 of 2.0 GB")
        XCTAssertEqual(MemoryDetailsReading.swap(20 << 20, of: 2 << 30), "20 MB of 2.0 GB")

        let plain = GPUDetailsReading(GPUSample(utilization: 22, deviceName: "Example GPU", isUnifiedMemory: false, displayCount: 2, recoveryCount: 3))
        XCTAssertEqual(plain.engines.map(\.name), ["Whole chip"])
        XCTAssertEqual(plain.device.map(\.name), ["Metal device", "Memory", "Displays", "Driver resets"])
        XCTAssertEqual(plain.device.map(\.value), ["Example GPU", "Its own", "2", "3"])
        XCTAssertEqual(GPUDetailsReading(GPUSample(tempCelsius: 51)).engines.map(\.value), ["—", "—", "—"])
        XCTAssertEqual(GPUDetailsReading.name(ofDisplay: "Desk (left) (2560×1440 @ 60Hz)"), "Desk (left)")
    }

    /// The board `A-GPU-Missing`: temperature and memory are known, the load is not.
    func testWithoutTheLoadTheListWaitsAndTheMemoryStays() async throws {
        let spoken = try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.gpuPanel, Self.board(gpu: Self.gpuWithoutLoad)), Self.gpuPanel)
        expect(["GPU", "Temperature, 51°", "Who is drawing", "This list comes back with the reading. iStats keeps asking ", "Try again", "Copy diagnostics", "Graphics memory"], in: spoken)
        XCTAssertFalse(spoken.contains { $0.hasPrefix("Figma") })
        XCTAssertEqual([1, 2, 2.5].map(GPUNow.often), ["every second", "every 2 seconds", "every 2.5 seconds"])
    }

    /// What was read before the GPU was turned off is not shown as if it were now.
    func testATurnedOffGPUShowsNoOldReadings() async throws {
        let spoken = try await CutawayPanelTests.spoken(
            CutawayShellTests.panel(Self.gpuPanel, CutawayShellTests.ShellState.off.driver(for: Self.gpuPanel)), Self.gpuPanel)
        expect(["Display, no reading", "Temperature, no reading", "Memory, no reading"], in: spoken)
    }

    func testAPauseIsAGapInTheMinute() throws {
        let minute = try XCTUnwrap(GPUNowFeed(coordinator: Self.board(skipping: 20...44).coordinator).minute)
        for row in minute.rows { XCTAssertEqual(row.points.filter { $0.value.isNaN }.count, 1, row.name) }
        XCTAssertEqual(minute, minute)
    }

    /// While nobody sees the panel no feed works, and all catch up at once.
    func testNothingHappensWhileNobodySeesThePanel() throws {
        let driver = Self.board(), coordinator = driver.coordinator
        let picture = MemoryFeed(coordinator: coordinator), now = MemoryNowFeed(coordinator: coordinator), gpu = GPUFeed(coordinator: coordinator, preferences: driver.preferences)
        let details = MemoryDetailsFeed(coordinator: coordinator, preferences: driver.preferences), chip = GPUNowFeed(coordinator: coordinator)
        func see(_ seen: Bool) {
            picture.setSeen(seen); now.setSeen(seen); gpu.setSeen(seen); details.setSeen(seen); chip.setSeen(seen)
        }
        see(false)
        let date = Date().addingTimeInterval(1)
        coordinator.handleReadings([.memory(Sample(value: Self.memory(apps: 17), timestamp: date)), .gpu(Sample(value: Self.gpu(load: 60, memory: 9), timestamp: date))])
        PictureCostTests.pause(0.1)
        XCTAssertEqual(now.filling?.total, "15.8 GB")
        XCTAssertEqual(picture.reading?.cells?[.apps].map { MemoryReading.text($0.bytes) }, "15.8 GB")
        XCTAssertEqual(gpu.reading?.percent, 22)
        XCTAssertEqual(chip.chip?.memory, "2.1 of 27 GB")
        see(true)
        XCTAssertEqual(now.filling?.total, "17.0 GB")
        XCTAssertEqual(picture.reading?.cells?[.apps].map { MemoryReading.text($0.bytes) }, "17.0 GB")
        XCTAssertEqual(gpu.reading?.percent, 60)
        XCTAssertEqual(chip.chip?.memory, "9.0 of 27 GB")
    }

    func testNoTextIsTooSmall() {
        XCTAssertTrue(Cutaway.Typography.ofMemoryAndGPU.allSatisfy { $0.size >= 11 })
        for destination in [Self.memoryPanel, Self.gpuPanel] {
            for isDark in [false, true] {
                XCTAssertGreaterThanOrEqual(
                    CutawayPalette.textOnAccent(for: destination, dark: isDark)
                        .contrastRatio(with: CutawayPalette.Skin(for: destination, dark: isDark).accent), 4.5)
            }
        }
    }

    // MARK: - Against `vm_stat` and `sysctl`

    /// The reading behind the panel beside the tools of macOS. `ISTATS_VM=1`, on the real Mac.
    func testReadingsAgreeWithVMStat() async throws {
        guard ProcessInfo.processInfo.environment["ISTATS_VM"] != nil else { throw XCTSkip("Set ISTATS_VM=1") }
        @Sendable nonisolated func run(_ path: String, _ arguments: [String]) throws -> String {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = pipe
            try process.run()
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return text
        }
        let sampler = MemorySampler()
        let (sample, pages, swap) = try await Task.detached {
            _ = try sampler.sample()
            return (try sampler.sample(), try run("/usr/bin/vm_stat", []), try run("/usr/sbin/sysctl", ["-n", "vm.swapusage"]))
        }.value
        let size = Double(try XCTUnwrap(pages.split(separator: "\n").first).split(whereSeparator: { !$0.isNumber }).last ?? "0") ?? 0
        func bytes(_ name: String) throws -> Double {
            let line = try XCTUnwrap(pages.split(separator: "\n").first { $0.hasPrefix(name) }, name)
            return try XCTUnwrap(Double(line.split(separator: ":")[1].filter(\.isNumber))) * size
        }
        let swaps = swap.split(separator: "M").compactMap { Double($0.split(separator: " ").last ?? "") }.map { $0 * 1_048_576 }
        let purgeable = try bytes("Pages purgeable")
        for (name, ours, theirs) in [
            ("wired", Double(sample.wired), try bytes("Pages wired down")), ("compressed", Double(sample.compressed), try bytes("Pages occupied by compressor")),
            ("active", Double(sample.active ?? 0), try bytes("Pages active")), ("inactive", Double(sample.inactive ?? 0), try bytes("Pages inactive")),
            ("apps", Double(sample.appMemory ?? 0), try bytes("Anonymous pages") - purgeable), ("cached", Double(sample.cached), try bytes("File-backed pages") + purgeable),
            ("swap total", Double(sample.swapTotal ?? 0), swaps[0]), ("swap used", Double(sample.swapUsed), swaps[1]),
        ] {
            print(String(format: "VM %@: %.0f MB, macOS %.0f MB, %.2f%% apart", name, ours / 1_048_576, theirs / 1_048_576, abs(ours - theirs) / max(theirs, 1) * 100))
            XCTAssertEqual(ours, theirs, accuracy: max(theirs * 0.02, 1_048_576), name)
        }
    }

    // MARK: - Pictures to look at

    // Two tests, so that they can run side by side.
    func testWritesTheMemoryPanel() throws { try write(Self.memoryPanel, "Memory") }
    func testWritesTheGPUPanel() throws { try write(Self.gpuPanel, "GPU") }

    /// Writes PNG files of a panel to the folder in `ISTATS_PANEL_DIR`, with the readings of the boards.
    private func write(_ panel: PanelDestination, _ title: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_PANEL_DIR"] else { throw XCTSkip("Set ISTATS_PANEL_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for isDark in [false, true] {
            func write(_ name: String, _ driver: InstrumentGalleryTelemetryDriver, _ tab: PopoverTab = .overview, height: CGFloat = 788) throws {
                try CutawayShellTests.write(
                    CutawayShellTests.panel(panel, driver, tab: tab), size: CGSize(width: 420, height: height), isDark: isDark,
                    to: URL(fileURLWithPath: folder).appendingPathComponent("A-\(title)\(name)\(isDark ? "-Dark" : "").png"))
            }
            func paused(_ driver: InstrumentGalleryTelemetryDriver) -> InstrumentGalleryTelemetryDriver {
                driver.coordinator.setSamplingPaused(true)
                return driver
            }
            for (name, tab) in [("-Now", PopoverTab.overview), ("-Apps", .apps), ("-Details", .detail), ("-History", .history)] {
                try write(name, Self.board(), tab)
                try write("-Paused\(name)", paused(Self.board()), tab)
            }
            for state in [CutawayShellTests.ShellState.first, .off, .missing] { try write("-\(state.rawValue.capitalized)", state.driver(for: panel)) }
            try write("-NoApps", Self.board(hasApps: false))
            for height in [700, 560] as [CGFloat] {
                try write("-Now-\(Int(height))", Self.board(), height: height)
                try write("-Details-\(Int(height))", Self.board(), .detail, height: height)
            }
            let partial: InstrumentGalleryTelemetryDriver
            if panel == Self.memoryPanel {
                partial = Self.board(memory: Self.memory(isPartial: true), hasApps: false)
                try write("-Tight", Self.board(memory: Self.memory(apps: 26, pressure: .critical)))
                let many = (0..<30).map { Self.app($0 == 0 ? "A very long name of an app" : "App \($0)", gigabytes: 3.4 / pow(Double($0 + 1), 0.7)) }
                try write("-Many", Self.board(apps: many, growing: many[3].id))
            } else {
                partial = Self.board(gpu: GPUSample(utilization: 22, tempCelsius: 51), hasApps: false)
                try write("-NoLoad", Self.board(gpu: Self.gpuWithoutLoad))
                try write("-NoLoad-Details", Self.board(gpu: Self.gpuWithoutLoad), .detail)
            }
            try write("-Partial", partial)
            try write("-Partial-Details", partial, .detail)
        }
    }

    // MARK: - Readings

    private static func bytes(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * 1_073_741_824) }

    static func app(_ name: String, gigabytes: Double, gpu: Double = 0) -> AppUsage {
        AppUsage(id: "com.example.\(name)", name: name, bundleID: "com.example.\(name)", mainPID: 1, startDate: Date().addingTimeInterval(-86_400), owner: .user, parts: [
            .init(pid: 1, name: name, memoryBytes: bytes(gigabytes), gpuPercent: gpu),
        ])
    }

    /// Of the board `A-Memory`.
    static func memory(
        apps: Double = 15.8, swap: Double = 0.6 * 1_073_741_824, of swapTotal: Double = 2 * 1_073_741_824, pressure: MemoryPressure = .normal, isPartial: Bool = false
    ) -> MemorySample {
        MemorySample(
            total: bytes(36), used: bytes(apps + 7.6), free: bytes(max(0, 20.3 - apps)), wired: bytes(3.9), compressed: bytes(3.7), cached: bytes(max(0, 8.1)),
            swapUsed: UInt64(swap), pressure: pressure, appMemory: isPartial ? nil : bytes(apps), active: isPartial ? nil : bytes(14.2),
            inactive: isPartial ? nil : bytes(13.6), swapTotal: isPartial ? nil : UInt64(swapTotal), swapInBytesPerSec: isPartial ? nil : 12_000,
            swapOutBytesPerSec: isPartial ? nil : 0)
    }

    /// Of the board `A-GPU`.
    static func gpu(load: Double = 22, memory: Double = 2.1) -> GPUSample {
        GPUSample(
            utilization: load, memoryUsed: bytes(memory), tempCelsius: 51, powerWatts: 4.6, coreCount: 18, deviceName: "Example GPU",
            recommendedMaxMemory: bytes(27), rendererUtilization: load * 19 / 22, tilerUtilization: load * 8 / 22, isUnifiedMemory: true, displayCount: 2,
            displayDescriptions: ["Built-in (1512×982 @ 120Hz)", "Desk Display (2560×1440 @ 60Hz)"], recoveryCount: 0, supportsRaytracing: true, metalFeatureSet: "Metal 3")
    }

    static let gpuWithoutLoad = GPUSample(memoryUsed: bytes(2.1), tempCelsius: 51, deviceName: "Example GPU", recommendedMaxMemory: bytes(27))

    /// The readings of the boards `A-Memory` and `A-GPU` after an hour, all of them invented.
    /// - Parameters:
    ///   - growing: The app that grew by 0.8 GB.
    ///   - skipping: Seconds ago without a reading.
    static func board(
        memory: MemorySample = memory(), gpu: GPUSample = gpu(), isTight: Bool = true, hasApps: Bool = true, apps invented: [AppUsage]? = nil,
        growing: String = "com.example.safari", skipping: ClosedRange<Int>? = nil
    ) -> InstrumentGalleryTelemetryDriver {
        let now = Date()
        let driver = InstrumentGalleryTelemetryDriver(referenceDate: now.addingTimeInterval(-3_700), seedSampleCount: 20)
        driver.preferences.byteUnitStandard = .si
        let coordinator = driver.coordinator
        // A panel asks for readings, and those must not be of this Mac.
        coordinator.samplesProcessesOnDemand = false
        let ages = (Array(stride(from: 3_600, to: 90, by: -10)) + Array(stride(from: 90, through: 0, by: -1))).filter { skipping?.contains($0) != true }
        coordinator.handleReadings(ages.flatMap { age -> [MetricReading] in
            let date = now.addingTimeInterval(-Double(age)), minute = Double(age) / 60
            let isNow = age == 0, wasTight = isTight && minute > 25 && minute <= 29
            let bump = exp(-pow((minute - 27) / 3, 2)), share = 1 + min(1, minute / 8) * (0.05 * sin(minute / 5) - 0.02 + (isTight ? 0.38 * bump : 0))
            let past = MemorySample(
                total: memory.total, used: UInt64(Double(memory.used) * share), free: 0, wired: memory.wired, compressed: memory.compressed, cached: 0, swapUsed: memory.swapUsed,
                pressure: wasTight ? .warning : .normal, appMemory: memory.appMemory)
            // Every line ends at its reading without a jump.
            let ending = min(1, Double(age) / 12)
            let busy = 1 + ending * (0.3 * sin(Double(age) / 9) - 0.2 + 1.1 * exp(-pow((Double(age) - 28) / 7, 2)))
            func scaled(_ value: Double?) -> Double? { value.map { min(100, $0 * busy) } }
            return [
                .memory(Sample(value: isNow ? memory : past, timestamp: date)),
                .gpu(Sample(value: isNow ? gpu : GPUSample(
                    utilization: scaled(gpu.utilization), rendererUtilization: scaled(gpu.rendererUtilization), tilerUtilization: scaled(gpu.tilerUtilization)), timestamp: date)),
            ]
        })
        guard hasApps else { return driver }
        let icons = FileManager.default.temporaryDirectory.appendingPathComponent("istats-panel-icons")
        let apps = invented ?? CutawayAppTests.boardApps(at: now).map { app in
            AppUsage(
                id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.name == "WindowServer" ? nil : try? CutawayAppTests.inventedIcon(app.name, in: icons),
                mainPID: app.mainPID, startDate: app.startDate, owner: app.owner, parts: app.parts)
        }
        let gigabyte = 1_073_741_824.0
        let moments = Array(stride(from: 3_600, to: 90, by: -30)).map { ($0, 30.0) } + Array(stride(from: 90, through: 0, by: -2)).map { ($0, 2.0) }
        for (age, seconds) in moments where skipping?.contains(age) != true {
            let past = apps.enumerated().map { index, app -> AppUsage in
                let opened = app.startDate.map { now.timeIntervalSince($0) - Double(age) } ?? 86_400
                // Growing, filling its memory in the first five minutes, or a little up and down.
                let memory = Double(app.memoryBytes)
                let was = age == 0 ? memory : app.id == growing ? memory - 0.83 * gigabyte * Double(age) / 3_600
                    : memory * min(1, max(0.1, opened / 300)) * (index == 0 ? 0.94 + 0.05 * cos(Double(age) / 520) : 1 + 0.01 * sin(Double(age) / 90))
                let drawing = 1 + min(1, Double(age) / 12) * 0.35 * sin(Double(age) / (6 + Double(index)) + Double(index))
                return AppUsage(
                    id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.appPath, mainPID: app.mainPID, startDate: app.startDate, owner: app.owner,
                    parts: app.parts.map {
                        .init(pid: $0.pid, name: $0.name, startDate: $0.startDate, cpuPercent: $0.cpuPercent,
                              memoryBytes: age == 0 ? $0.memoryBytes : UInt64(Double($0.memoryBytes) / memory * was), gpuPercent: $0.gpuPercent * drawing)
                    })
            }.filter { app in app.startDate.map { now.timeIntervalSince($0) > Double(age) } ?? true }
            coordinator.recordAppsForTesting([(now.addingTimeInterval(-Double(age)), past)], seconds: seconds)
        }
        coordinator.updateProcessesForTesting(ProcessSample(skippedCount: 12, apps: apps))
        return driver
    }
}
#endif
